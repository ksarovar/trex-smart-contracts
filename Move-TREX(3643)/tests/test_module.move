#[test_only]
/// Port of `compliance/modular/modules/TestModule.sol` (official test helper): a switchable block.
module trex::test_module {
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};

    const MODULE_ID: vector<u8> = b"TestModule";

    struct State has key {
        blocked: Table<address, bool>,
        data: Table<address, u64>,
        bound: Table<address, bool>,
    }

    public fun init_for_test(publisher: &signer) {
        move_to(publisher, State { blocked: table::new(), data: table::new(), bound: table::new() });
    }

    public fun id(): String { string::utf8(MODULE_ID) }

    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), true, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }

    /// `blockModule` (via callModuleFunction in Solidity)
    public entry fun block_module(caller: &signer, compliance: address, blocked: bool) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"block_module"));
        State[@trex].blocked.upsert(compliance, blocked);
    }

    /// `doSomething`
    public entry fun do_something(caller: &signer, compliance: address, value: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"do_something"));
        State[@trex].data.upsert(compliance, value);
    }

    public fun is_bound(compliance: address): bool acquires State {
        let t = &State[@trex].bound;
        t.contains(compliance) && *t.borrow(compliance)
    }

    #[persistent] public fun can_bind(_c: BindCtx): bool { true }
    #[persistent] public fun check(ctx: TransferCtx): bool acquires State {
        let t = &State[@trex].blocked;
        let c = cx::ctx_compliance(&ctx);
        !(t.contains(c) && *t.borrow(c))
    }
    #[persistent] public fun on_transfer(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent] public fun on_mint(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent] public fun on_burn(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent] public fun on_bind(call: ComplianceCall) acquires State { State[@trex].bound.upsert(cx::call_compliance(&call), true); }
    #[persistent] public fun on_unbind(call: ComplianceCall) acquires State { State[@trex].bound.upsert(cx::call_compliance(&call), false); }
}

#[test_only]
/// Adds TestModule from outside the module itself (Aptos forbids re-entering a module that is executing).
module trex::test_module_adder {
    use trex::modular_compliance as mc;
    public fun add_to(caller: &signer, compliance: address) { mc::add_module(caller, compliance, trex::test_module::descriptor()) }
}
