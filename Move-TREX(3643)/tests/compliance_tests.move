#[test_only]
/// Port of Hardhat `test/unit/compliance.test.ts`, plus wallet-transfer (dispatchable hook) coverage.
module trex::compliance_tests {
    use aptos_framework::object;
    use aptos_framework::fungible_asset::{Metadata};
    use aptos_framework::primary_fungible_store;
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::identity;
    use trex::claim_issuer;
    use trex::claim_topics_registry as ctr;
    use trex::trusted_issuers_registry as tir;
    use trex::identity_registry as ir;
    use trex::modular_compliance as mc;
    use trex::test_module;

    fun meta(st: &h::Suite): object::Object<Metadata> { object::address_to_object<Metadata>(h::token(st)) }

    #[test(fx = @aptos_framework)]
    fun verified_to_verified(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 100);
        assert!(token::balance_of(h::token(&st), h::bob()) == 600, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun verified_to_unverified_charlie(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::alice()), h::token(&st), h::charlie(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun unverified_david_cannot_receive(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::alice()), h::token(&st), h::david(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun sender_without_claims_can_still_send(fx: &signer) {
        // Official v4.1.3 behaviour: only the receiver is identity-checked.
        let st = h::deploy_funded(fx);
        identity::remove_claim(&h::s(h::bob()), h::bob_id(&st), identity::claim_id(h::issuer(&st), h::kyc()));
        assert!(!ir::is_verified(h::ir(&st), h::bob()), 1);
        token::transfer(&h::s(h::bob()), h::token(&st), h::alice(), 100);
        assert!(token::balance_of(h::token(&st), h::bob()) == 400, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::token)]
    fun freezing_stops_non_compliant_sender(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_address_frozen(&h::s(h::agent()), h::token(&st), h::bob(), true);
        token::transfer(&h::s(h::bob()), h::token(&st), h::alice(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun revoked_then_renewed_claim(fx: &signer) {
        let st = h::deploy_funded(fx);
        claim_issuer::revoke_claim(&h::s(h::kyc_provider()), h::issuer(&st), identity::claim_id(h::issuer(&st), h::kyc()), h::bob_id(&st));
        assert!(!token::can_transfer(h::token(&st), h::alice(), h::bob(), 1), 1);
        h::issue_claim(h::bob(), h::bob_id(&st), h::issuer(&st), h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED;ref=TEST-BOB-0002");
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun transfer_to_unregistered_wallet(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::alice()), h::token(&st), h::outsider(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun self_issued_claim_never_verifies(fx: &signer) {
        let st = h::deploy_funded(fx);
        let me = h::charlie_id(&st);
        identity::add_claim(&h::s(h::charlie()), me, h::kyc(), 1, me, vector[], b"self-asserted", h::str(b""));
        assert!(identity::get_claim_ids_by_topic(me, h::kyc()).length() == 1, 1);
        assert!(!ir::is_verified(h::ir(&st), h::charlie()), 2);
    }

    #[test(fx = @aptos_framework)]
    fun registered_non_identity_address_is_not_verified(fx: &signer) {
        // Solidity: isVerified reverts on a non-ONCHAINID contract. Move: returns false (no abort).
        let st = h::deploy_funded(fx);
        ir::register_identity(&h::s(h::agent()), h::ir(&st), h::outsider(), h::mc(&st), h::us());
        assert!(!ir::is_verified(h::ir(&st), h::outsider()), 1);
    }

    #[test(fx = @aptos_framework)]
    fun admin_adds_trusted_issuer(fx: &signer) {
        let st = h::deploy_funded(fx);
        let (other, sk, pk) = h::new_claim_issuer(@0x777);
        h::issue_claim(h::charlie(), h::charlie_id(&st), other, &sk, pk, h::kyc(), b"x");
        assert!(!ir::is_verified(h::ir(&st), h::charlie()), 1);
        tir::add_trusted_issuer(&h::s(h::admin()), h::tir(&st), other, vector[h::kyc()]);
        token::transfer(&h::s(h::alice()), h::token(&st), h::charlie(), 5);
        assert!(token::balance_of(h::token(&st), h::charlie()) == 5, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun admin_removes_trusted_issuer(fx: &signer) {
        let st = h::deploy_funded(fx);
        tir::remove_trusted_issuer(&h::s(h::admin()), h::tir(&st), h::issuer(&st));
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun admin_changes_required_topics(fx: &signer) {
        let st = h::deploy_funded(fx);
        let a = h::s(h::admin());
        ctr::add_claim_topic(&a, h::ctr(&st), h::accredited());
        assert!(!token::can_transfer(h::token(&st), h::alice(), h::bob(), 1), 1);
        tir::update_issuer_claim_topics(&a, h::tir(&st), h::issuer(&st), vector[h::kyc(), h::accredited()]);
        h::issue_claim(h::bob(), h::bob_id(&st), h::issuer(&st), h::kyc_sk(&st), h::kyc_pk(&st), h::accredited(), b"ACCREDITED=YES");
        assert!(ir::is_verified(h::ir(&st), h::bob()) && !ir::is_verified(h::ir(&st), h::alice()), 2);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
        assert!(!token::can_transfer(h::token(&st), h::bob(), h::alice(), 1), 3);
    }

    #[test(fx = @aptos_framework)]
    fun compliance_module_blocks_and_unblocks(fx: &signer) {
        let st = h::deploy_funded(fx);
        test_module::block_module(&h::s(h::admin()), h::mc(&st), true);
        assert!(!token::can_transfer(h::token(&st), h::alice(), h::bob(), 1), 1);
        assert!(ir::is_verified(h::ir(&st), h::bob()), 2);
        test_module::block_module(&h::s(h::admin()), h::mc(&st), false);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun blocked_compliance_rejects_transfer(fx: &signer) {
        let st = h::deploy_funded(fx);
        test_module::block_module(&h::s(h::admin()), h::mc(&st), true);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 11, location = trex::token)]
    fun blocked_compliance_rejects_mint(fx: &signer) {
        let st = h::deploy_funded(fx);
        test_module::block_module(&h::s(h::admin()), h::mc(&st), true);
        token::mint(&h::s(h::agent()), h::token(&st), h::alice(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun removed_module_no_longer_participates(fx: &signer) {
        let st = h::deploy_funded(fx);
        test_module::block_module(&h::s(h::admin()), h::mc(&st), true);
        mc::remove_module(&h::s(h::admin()), h::mc(&st), test_module::id());
        assert!(mc::get_modules(h::mc(&st)).is_empty(), 1);
        assert!(!test_module::is_bound(h::mc(&st)), 2);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun charlie_becomes_compliant(fx: &signer) {
        let st = h::deploy_funded(fx);
        assert!(!token::can_transfer(h::token(&st), h::alice(), h::charlie(), 50), 1);
        h::verify_charlie(&st);
        token::transfer(&h::s(h::alice()), h::token(&st), h::charlie(), 50);
        assert!(token::balance_of(h::token(&st), h::charlie()) == 50, 2);
    }

    // ------------------------------------------------------------------ wallet transfers through the FA hooks

    #[test(fx = @aptos_framework)]
    fun wallet_transfer_between_verified_investors(fx: &signer) {
        let st = h::deploy_funded(fx);
        primary_fungible_store::transfer(&h::s(h::alice()), meta(&st), h::bob(), 250);
        assert!(token::balance_of(h::token(&st), h::alice()) == 750, 1);
        assert!(token::balance_of(h::token(&st), h::bob()) == 750, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun wallet_transfer_to_unverified_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        primary_fungible_store::transfer(&h::s(h::alice()), meta(&st), h::charlie(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::token)]
    fun wallet_transfer_while_paused_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::pause(&h::s(h::agent()), h::token(&st));
        primary_fungible_store::transfer(&h::s(h::alice()), meta(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 7, location = trex::token)]
    fun wallet_transfer_respects_partial_freeze(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::freeze_partial_tokens(&h::s(h::agent()), h::token(&st), h::alice(), 600);
        primary_fungible_store::transfer(&h::s(h::alice()), meta(&st), h::bob(), 401);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure]
    fun wallet_transfer_from_frozen_wallet_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_address_frozen(&h::s(h::agent()), h::token(&st), h::alice(), true);
        primary_fungible_store::transfer(&h::s(h::alice()), meta(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun wallet_transfer_respects_compliance(fx: &signer) {
        let st = h::deploy_funded(fx);
        test_module::block_module(&h::s(h::admin()), h::mc(&st), true);
        primary_fungible_store::transfer(&h::s(h::alice()), meta(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun withdraw_then_deposit_is_a_checked_transfer(fx: &signer) {
        let st = h::deploy_funded(fx);
        let fa = primary_fungible_store::withdraw(&h::s(h::alice()), meta(&st), 10);
        primary_fungible_store::deposit(h::bob(), fa);
        assert!(token::balance_of(h::token(&st), h::bob()) == 510, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 23, location = trex::token)]
    fun two_withdraws_in_flight_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        let a = primary_fungible_store::withdraw(&h::s(h::alice()), meta(&st), 10);
        let b = primary_fungible_store::withdraw(&h::s(h::alice()), meta(&st), 5);
        primary_fungible_store::deposit(h::bob(), a);
        primary_fungible_store::deposit(h::bob(), b);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 22, location = trex::token)]
    fun split_deposit_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        let fa = primary_fungible_store::withdraw(&h::s(h::alice()), meta(&st), 10);
        let part = aptos_framework::fungible_asset::extract(&mut fa, 4);
        primary_fungible_store::deposit(h::bob(), part);
        primary_fungible_store::deposit(h::bob(), fa);
    }
}
