/// Port of the project's `ExampleMaxHoldersModule.sol` (NOT part of the official package): caps the
/// number of wallets holding the token. A mint or transfer that would create a new holder is refused once
/// the limit is reached. Must be bound before any supply exists. Forced transfers skip `check`.
module trex::max_holders_module {
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};
    use trex::token;

    /// compliance already bound
    const E_ALREADY_BOUND: u64 = 1;

    const MODULE_ID: vector<u8> = b"trex::max_holders_module";

    struct State has key {
        bound: Table<address, bool>,
        holder_limit: Table<address, u64>,
        holder_count: Table<address, u64>,
    }

    #[event]
    struct HolderLimitSet has drop, store { compliance: address, limit: u64 }

    fun init_module(publisher: &signer) {
        move_to(publisher, State { bound: table::new(), holder_limit: table::new(), holder_count: table::new() });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }

    public fun id(): String { string::utf8(MODULE_ID) }

    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), false, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }

    public entry fun set_holder_limit(caller: &signer, compliance: address, limit: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"set_holder_limit"));
        State[@trex].holder_limit.upsert(compliance, limit);
        event::emit(HolderLimitSet { compliance, limit });
    }

    #[view]
    public fun get_holder_limit(compliance: address): u64 acquires State {
        let t = &State[@trex].holder_limit;
        if (t.contains(compliance)) *t.borrow(compliance) else 0
    }

    #[view]
    public fun get_holder_count(compliance: address): u64 acquires State {
        let t = &State[@trex].holder_count;
        if (t.contains(compliance)) *t.borrow(compliance) else 0
    }

    fun inc(c: address) acquires State {
        let n = get_holder_count(c);
        State[@trex].holder_count.upsert(c, n + 1);
    }

    fun dec(c: address) acquires State {
        let n = get_holder_count(c);
        State[@trex].holder_count.upsert(c, n - 1);
    }

    #[persistent]
    public fun can_bind(ctx: BindCtx): bool {
        let t = cx::bind_ctx_token(&ctx);
        t == @0x0 || token::total_supply(t) == 0
    }

    #[persistent]
    /// balances in `ctx` are BEFORE the operation here
    public fun check(ctx: TransferCtx): bool acquires State {
        if (cx::ctx_from(&ctx) == cx::ctx_to(&ctx)) return true;
        if (cx::ctx_to_balance(&ctx) > 0) return true; // not a new holder
        let c = cx::ctx_compliance(&ctx);
        get_holder_count(c) < get_holder_limit(c)
    }

    #[persistent]
    /// balances in `ctx` are AFTER the operation here
    public fun on_transfer(call: ComplianceCall, ctx: TransferCtx) acquires State {
        if (cx::ctx_from(&ctx) == cx::ctx_to(&ctx)) return;
        let c = cx::call_compliance(&call);
        if (cx::ctx_to_balance(&ctx) == cx::ctx_amount(&ctx)) inc(c);
        if (cx::ctx_from_balance(&ctx) == 0) dec(c);
    }

    #[persistent]
    public fun on_mint(call: ComplianceCall, ctx: TransferCtx) acquires State {
        if (cx::ctx_to_balance(&ctx) == cx::ctx_amount(&ctx)) inc(cx::call_compliance(&call));
    }

    #[persistent]
    public fun on_burn(call: ComplianceCall, ctx: TransferCtx) acquires State {
        if (cx::ctx_from_balance(&ctx) == 0) dec(cx::call_compliance(&call));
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
