/// Port of `compliance/legacy/features/ApproveTransfer.sol`: every non-agent transfer (and mint) needs a
/// prior single-use approval by an admin (compliance owner or token agent).
/// `approveAndTransfer` lives in `trex::transfer_approval_router` (a module cannot be re-entered by the
/// compliance engine while it is executing the transfer itself).
module trex::transfer_approval_module {
    use std::bcs;
    use std::hash;
    use std::signer;
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};
    use trex::roles;

    /// can be called only by Admin address
    const E_NOT_ADMIN: u64 = 1;
    /// transfer already approved
    const E_ALREADY_APPROVED: u64 = 2;
    /// transfer not approved yet
    const E_NOT_APPROVED: u64 = 3;
    /// compliance already bound
    const E_ALREADY_BOUND: u64 = 4;

    const MODULE_ID: vector<u8> = b"trex::transfer_approval_module";

    struct State has key {
        bound: Table<address, bool>,
        /// compliance -> transfer id -> approved
        approvals: Table<address, Table<vector<u8>, bool>>,
    }

    #[event]
    struct TransferApproved has drop, store { compliance: address, from: address, to: address, amount: u64, token: address }
    #[event]
    struct ApprovalRemoved has drop, store { compliance: address, from: address, to: address, amount: u64, token: address }

    fun init_module(publisher: &signer) {
        move_to(publisher, State { bound: table::new(), approvals: table::new() });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }

    public fun id(): String { string::utf8(MODULE_ID) }

    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), true, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }

    #[view]
    /// `_calculateTransferID`: sha3_256(bcs(from) || bcs(to) || bcs(amount) || bcs(token))
    public fun transfer_id(from: address, to: address, amount: u64, token: address): vector<u8> {
        let b = bcs::to_bytes(&from);
        b.append(bcs::to_bytes(&to));
        b.append(bcs::to_bytes(&amount));
        b.append(bcs::to_bytes(&token));
        hash::sha3_256(b)
    }

    /// `onlyAdmin`: compliance owner or an agent of the bound token.
    fun assert_admin(caller: &signer, compliance: address): address {
        let who = signer::address_of(caller);
        let token = mc::get_token_bound(compliance);
        assert!(roles::is_owner(compliance, who) || (token != @0x0 && roles::is_agent(token, who)), E_NOT_ADMIN);
        token
    }

    fun table_for(s: &mut State, compliance: address): &mut Table<vector<u8>, bool> {
        if (!s.approvals.contains(compliance)) { s.approvals.add(compliance, table::new()); };
        s.approvals.borrow_mut(compliance)
    }

    public entry fun approve_transfer(caller: &signer, compliance: address, from: address, to: address, amount: u64) acquires State {
        let token = assert_admin(caller, compliance);
        let tid = transfer_id(from, to, amount, token);
        let t = table_for(&mut State[@trex], compliance);
        assert!(!(t.contains(tid) && *t.borrow(tid)), E_ALREADY_APPROVED);
        t.upsert(tid, true);
        event::emit(TransferApproved { compliance, from, to, amount, token });
    }

    public entry fun remove_approval(caller: &signer, compliance: address, from: address, to: address, amount: u64) acquires State {
        let token = assert_admin(caller, compliance);
        let tid = transfer_id(from, to, amount, token);
        let t = table_for(&mut State[@trex], compliance);
        assert!(t.contains(tid) && *t.borrow(tid), E_NOT_APPROVED);
        t.upsert(tid, false);
        event::emit(ApprovalRemoved { compliance, from, to, amount, token });
    }

    #[view]
    public fun is_transfer_approved(compliance: address, from: address, to: address, amount: u64, token: address): bool acquires State {
        let s = &State[@trex];
        if (!s.approvals.contains(compliance)) return false;
        let t = s.approvals.borrow(compliance);
        let tid = transfer_id(from, to, amount, token);
        t.contains(tid) && *t.borrow(tid)
    }

    #[persistent]
    public fun can_bind(_ctx: BindCtx): bool { true }

    #[persistent]
    /// `complianceCheckOnApproveTransfer`: agents are exempt; everyone else needs an approval.
    /// Note: like the legacy feature, mints (from = @0x0) also need an approval.
    public fun check(ctx: TransferCtx): bool acquires State {
        if (cx::ctx_from_is_agent(&ctx)) return true;
        is_transfer_approved(cx::ctx_compliance(&ctx), cx::ctx_from(&ctx), cx::ctx_to(&ctx), cx::ctx_amount(&ctx), cx::ctx_token(&ctx))
    }

    #[persistent]
    /// `_transferProcessed`: consume the approval.
    public fun on_transfer(call: ComplianceCall, ctx: TransferCtx) acquires State {
        let c = cx::call_compliance(&call);
        let (from, to, amount, token) = (cx::ctx_from(&ctx), cx::ctx_to(&ctx), cx::ctx_amount(&ctx), cx::ctx_token(&ctx));
        if (is_transfer_approved(c, from, to, amount, token)) {
            table_for(&mut State[@trex], c).upsert(transfer_id(from, to, amount, token), false);
            event::emit(ApprovalRemoved { compliance: c, from, to, amount, token });
        }
    }

    #[persistent]
    public fun on_mint(_call: ComplianceCall, _ctx: TransferCtx) {}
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
