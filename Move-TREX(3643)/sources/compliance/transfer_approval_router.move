/// `ApproveTransfer.approveAndTransfer`: approve a transfer and execute it as spender in one call.
/// In Solidity the compliance contract itself is the spender; here a dedicated router object is.
/// The `from` wallet must first `token::approve(router_address(), amount)`.
module trex::transfer_approval_router {
    use aptos_framework::object::{Self, ExtendRef};
    use trex::modular_compliance as mc;
    use trex::transfer_approval_module;
    use trex::token;

    struct Router has key { extend_ref: ExtendRef, router: address }

    fun init_module(publisher: &signer) {
        let cref = object::create_named_object(publisher, b"trex::transfer_approval_router");
        move_to(publisher, Router { extend_ref: object::generate_extend_ref(&cref), router: object::address_from_constructor_ref(&cref) });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }

    #[view]
    /// Address that investors approve as spender.
    public fun router_address(): address acquires Router {
        Router[@trex].router
    }

    public entry fun approve_and_transfer(caller: &signer, compliance: address, from: address, to: address, amount: u64) acquires Router {
        transfer_approval_module::approve_transfer(caller, compliance, from, to, amount);
        let s = object::generate_signer_for_extending(&Router[@trex].extend_ref);
        token::transfer_from(&s, mc::get_token_bound(compliance), from, to, amount);
    }
}
