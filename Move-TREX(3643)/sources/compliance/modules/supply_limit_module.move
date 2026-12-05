/// Port of `compliance/legacy/features/SupplyLimit.sol`: total supply cap, enforced after a mint
/// ("cannot mint more tokens"), exactly like the legacy feature.
module trex::supply_limit_module {
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};

    /// cannot mint more tokens
    const E_SUPPLY_LIMIT: u64 = 1;
    /// compliance already bound
    const E_ALREADY_BOUND: u64 = 2;

    const MODULE_ID: vector<u8> = b"trex::supply_limit_module";

    struct State has key {
        bound: Table<address, bool>,
        supply_limit: Table<address, u64>,
    }

    #[event]
    struct SupplyLimitSet has drop, store { compliance: address, limit: u64 }

    fun init_module(publisher: &signer) {
        move_to(publisher, State { bound: table::new(), supply_limit: table::new() });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }

    public fun id(): String { string::utf8(MODULE_ID) }

    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), true, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }

    public entry fun set_supply_limit(caller: &signer, compliance: address, limit: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"set_supply_limit"));
        State[@trex].supply_limit.upsert(compliance, limit);
        event::emit(SupplyLimitSet { compliance, limit });
    }

    #[view]
    public fun supply_limit(compliance: address): u64 acquires State {
        let t = &State[@trex].supply_limit;
        if (t.contains(compliance)) *t.borrow(compliance) else 0
    }

    #[persistent]
    public fun can_bind(_ctx: BindCtx): bool { true }

    #[persistent]
    /// `complianceCheckOnSupplyLimit` always returns true; the cap is enforced in the mint hook.
    public fun check(_ctx: TransferCtx): bool { true }

    #[persistent]
    public fun on_transfer(_call: ComplianceCall, _ctx: TransferCtx) {}

    #[persistent]
    /// `ctx.total_supply` is the supply after the mint.
    public fun on_mint(call: ComplianceCall, ctx: TransferCtx) acquires State {
        assert!(cx::ctx_total_supply(&ctx) <= supply_limit(cx::call_compliance(&call)), E_SUPPLY_LIMIT);
    }

    #[persistent]
    public fun on_burn(_call: ComplianceCall, _ctx: TransferCtx) {}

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
