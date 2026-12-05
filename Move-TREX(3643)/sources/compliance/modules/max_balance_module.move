/// Port of `compliance/legacy/features/MaxBalance.sol`: maximum balance per investor ONCHAINID.
/// Also provides `preset_module_state` (from the T-REX modular MaxBalanceModule) for migrating
/// existing holders before binding to a token that already has supply.
module trex::max_balance_module {
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};
    use trex::token;

    /// post-transfer balance too high
    const E_POST_TRANSFER_BALANCE_TOO_HIGH: u64 = 1;
    /// post-minting balance too high
    const E_POST_MINTING_BALANCE_TOO_HIGH: u64 = 2;
    /// compliance already bound
    const E_ALREADY_BOUND: u64 = 3;
    /// identity balance underflow (Solidity: arithmetic panic)
    const E_UNDERFLOW: u64 = 4;
    /// array lengths differ
    const E_LENGTH_MISMATCH: u64 = 5;

    const MODULE_ID: vector<u8> = b"trex::max_balance_module";

    struct Config has store {
        max_balance: u64,
        id_balance: Table<address, u64>,
    }

    struct State has key {
        bound: Table<address, bool>,
        configs: Table<address, Config>,
    }

    #[event]
    struct MaxBalanceSet has drop, store { compliance: address, max_balance: u64 }
    #[event]
    struct IDBalancePreSet has drop, store { compliance: address, identity: address, balance: u64 }

    fun init_module(publisher: &signer) {
        move_to(publisher, State { bound: table::new(), configs: table::new() });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }

    public fun id(): String { string::utf8(MODULE_ID) }

    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), false, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }

    fun config_mut(s: &mut State, compliance: address): &mut Config {
        if (!s.configs.contains(compliance)) {
            s.configs.add(compliance, Config { max_balance: 0, id_balance: table::new() });
        };
        s.configs.borrow_mut(compliance)
    }

    public entry fun set_max_balance(caller: &signer, compliance: address, max: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"set_max_balance"));
        config_mut(&mut State[@trex], compliance).max_balance = max;
        event::emit(MaxBalanceSet { compliance, max_balance: max });
    }

    public entry fun preset_module_state(caller: &signer, compliance: address, identity: address, balance: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"preset_module_state"));
        config_mut(&mut State[@trex], compliance).id_balance.upsert(identity, balance);
        event::emit(IDBalancePreSet { compliance, identity, balance });
    }

    public entry fun batch_preset_module_state(caller: &signer, compliance: address, identities: vector<address>, balances: vector<u64>) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"batch_preset_module_state"));
        assert!(identities.length() == balances.length(), E_LENGTH_MISMATCH);
        for (i in 0..identities.length()) {
            config_mut(&mut State[@trex], compliance).id_balance.upsert(identities[i], balances[i]);
            event::emit(IDBalancePreSet { compliance, identity: identities[i], balance: balances[i] });
        }
    }

    #[view]
    public fun max_balance(compliance: address): u64 acquires State {
        let s = &State[@trex];
        if (s.configs.contains(compliance)) s.configs.borrow(compliance).max_balance else 0
    }

    #[view]
    /// `IDBalance(identity)`
    public fun id_balance(compliance: address, identity: address): u64 acquires State {
        let s = &State[@trex];
        if (!s.configs.contains(compliance)) return 0;
        let t = &s.configs.borrow(compliance).id_balance;
        if (t.contains(identity)) *t.borrow(identity) else 0
    }

    fun add(compliance: address, identity: address, v: u64): u64 acquires State {
        let t = &mut config_mut(&mut State[@trex], compliance).id_balance;
        let cur = if (t.contains(identity)) *t.borrow(identity) else 0;
        t.upsert(identity, cur + v);
        cur + v
    }

    fun sub(compliance: address, identity: address, v: u64) acquires State {
        let t = &mut config_mut(&mut State[@trex], compliance).id_balance;
        let cur = if (t.contains(identity)) *t.borrow(identity) else 0;
        assert!(cur >= v, E_UNDERFLOW);
        t.upsert(identity, cur - v);
    }

    // ------------------------------------------------------------------ module hooks

    #[persistent]
    /// Not plug-and-play: only bindable while the token is unbound or has no supply.
    public fun can_bind(ctx: BindCtx): bool {
        let t = cx::bind_ctx_token(&ctx);
        t == @0x0 || token::total_supply(t) == 0
    }

    #[persistent]
    /// `complianceCheckOnMaxBalance`
    public fun check(ctx: TransferCtx): bool acquires State {
        let c = cx::ctx_compliance(&ctx);
        let v = cx::ctx_amount(&ctx);
        let max = max_balance(c);
        if (v > max) return false;
        id_balance(c, cx::ctx_to_identity(&ctx)) + v <= max
    }

    #[persistent]
    public fun on_transfer(call: ComplianceCall, ctx: TransferCtx) acquires State {
        let c = cx::call_compliance(&call);
        let v = cx::ctx_amount(&ctx);
        let to_balance = add(c, cx::ctx_to_identity(&ctx), v);
        sub(c, cx::ctx_from_identity(&ctx), v);
        assert!(to_balance <= max_balance(c), E_POST_TRANSFER_BALANCE_TOO_HIGH);
    }

    #[persistent]
    public fun on_mint(call: ComplianceCall, ctx: TransferCtx) acquires State {
        let c = cx::call_compliance(&call);
        let to_balance = add(c, cx::ctx_to_identity(&ctx), cx::ctx_amount(&ctx));
        assert!(to_balance <= max_balance(c), E_POST_MINTING_BALANCE_TOO_HIGH);
    }

    #[persistent]
    public fun on_burn(call: ComplianceCall, ctx: TransferCtx) acquires State {
        sub(cx::call_compliance(&call), cx::ctx_from_identity(&ctx), cx::ctx_amount(&ctx));
    }

    #[persistent]
    public fun on_bind(call: ComplianceCall) acquires State {
        let c = cx::call_compliance(&call);
        let s = &mut State[@trex];
        assert!(!(s.bound.contains(c) && *s.bound.borrow(c)), E_ALREADY_BOUND);
        s.bound.upsert(c, true);
    }

    #[persistent]
    public fun on_unbind(call: ComplianceCall) acquires State {
        State[@trex].bound.upsert(cx::call_compliance(&call), false);
    }
}
