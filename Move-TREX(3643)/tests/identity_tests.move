#[test_only]
/// Port of Hardhat `test/unit/identity-kyc.test.ts`
module trex::identity_tests {
    use trex::helpers::{Self as h};
    use trex::identity;
    use trex::claim_issuer;
    use trex::claim_topics_registry as ctr;
    use trex::trusted_issuers_registry as tir;
    use trex::identity_registry as ir;
    use trex::identity_registry_storage as irs;

    // ------------------------------------------------------------------ identity creation

    #[test(fx = @aptos_framework)]
    fun investor_wallet_is_management_key(fx: &signer) {
        let st = h::deploy_suite(fx);
        let wallets = vector[h::alice(), h::bob(), h::charlie(), h::david()];
        let ids = vector[h::alice_id(&st), h::bob_id(&st), h::charlie_id(&st), h::david_id(&st)];
        for (i in 0..4) {
            assert!(identity::key_has_purpose(ids[i], identity::address_key(wallets[i]), 1), 1);
            assert!(!identity::key_has_purpose(ids[i], identity::address_key(h::attacker()), 1), 2);
        };
    }

    #[test(fx = @aptos_framework)]
    fun manager_adds_and_removes_keys(fx: &signer) {
        let st = h::deploy_suite(fx);
        let id = h::alice_id(&st);
        let k = identity::address_key(h::outsider());
        identity::add_key(&h::s(h::alice()), id, k, 2, 1);
        assert!(identity::key_has_purpose(id, k, 2), 1);
        assert!(!identity::key_has_purpose(id, k, 3), 2);
        assert!(identity::get_key_purposes(id, k) == vector[2], 3);
        assert!(identity::get_keys_by_purpose(id, 2) == vector[k], 4);
        identity::add_key(&h::s(h::alice()), id, k, 3, 1);
        let (purposes, key_type, key) = identity::get_key(id, k);
        assert!(purposes == vector[2, 3] && key_type == 1 && key == k, 5);
        identity::remove_key(&h::s(h::alice()), id, k, 2);
        assert!(identity::get_key_purposes(id, k) == vector[3], 6);
        identity::remove_key(&h::s(h::alice()), id, k, 3);
        let (p2, _, _) = identity::get_key(id, k);
        assert!(p2.is_empty(), 7);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::identity)]
    fun key_already_has_purpose(fx: &signer) {
        let st = h::deploy_suite(fx);
        identity::add_key(&h::s(h::alice()), h::alice_id(&st), identity::address_key(h::alice()), 1, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 4, location = trex::identity)]
    fun remove_unknown_key(fx: &signer) {
        let st = h::deploy_suite(fx);
        identity::remove_key(&h::s(h::alice()), h::alice_id(&st), identity::address_key(h::outsider()), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::identity)]
    fun remove_missing_purpose(fx: &signer) {
        let st = h::deploy_suite(fx);
        identity::remove_key(&h::s(h::alice()), h::alice_id(&st), identity::address_key(h::alice()), 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun non_manager_cannot_add_key(fx: &signer) {
        let st = h::deploy_suite(fx);
        identity::add_key(&h::s(h::attacker()), h::alice_id(&st), identity::address_key(h::attacker()), 1, 1);
    }

    // ------------------------------------------------------------------ claims

    #[test(fx = @aptos_framework)]
    fun stored_claim_is_valid(fx: &signer) {
        let st = h::deploy_suite(fx);
        let cid = identity::claim_id(h::issuer(&st), h::kyc());
        let (topic, scheme, issuer, sig, data, _) = identity::get_claim(h::alice_id(&st), cid);
        assert!(topic == h::kyc() && scheme == 1 && issuer == h::issuer(&st), 1);
        assert!(data == b"KYC=PASSED;ref=TEST-ALICE-0001", 2);
        assert!(claim_issuer::is_claim_valid(h::issuer(&st), h::alice_id(&st), h::kyc(), sig, data), 3);
        assert!(identity::get_claim_ids_by_topic(h::alice_id(&st), h::kyc()) == vector[cid], 4);
        // a claim is bound to its identity: the same signature is invalid for another identity
        assert!(!claim_issuer::is_claim_valid(h::issuer(&st), h::bob_id(&st), h::kyc(), sig, data), 5);
    }

    #[test(fx = @aptos_framework)]
    fun issuing_claim_verifies_investor(fx: &signer) {
        let st = h::deploy_suite(fx);
        assert!(!ir::is_verified(h::ir(&st), h::charlie()), 1);
        h::verify_charlie(&st);
        assert!(ir::is_verified(h::ir(&st), h::charlie()), 2);
    }

    #[test(fx = @aptos_framework)]
    fun reissuing_claim_replaces_it(fx: &signer) {
        let st = h::deploy_suite(fx);
        h::issue_claim(h::alice(), h::alice_id(&st), h::issuer(&st), h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED;ref=TEST-ALICE-0002");
        assert!(identity::get_claim_ids_by_topic(h::alice_id(&st), h::kyc()).length() == 1, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::identity)]
    fun claim_signed_by_unknown_key_rejected(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (rogue_sk, rogue_pk) = h::new_keys();
        h::issue_claim(h::charlie(), h::charlie_id(&st), h::issuer(&st), &rogue_sk, rogue_pk, h::kyc(), b"x");
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::identity)]
    fun only_claim_key_can_add_claims(fx: &signer) {
        let st = h::deploy_suite(fx);
        let sig = h::sign_claim(h::kyc_sk(&st), h::kyc_pk(&st), h::charlie_id(&st), h::kyc(), b"x");
        identity::add_claim(&h::s(h::attacker()), h::charlie_id(&st), h::kyc(), 1, h::issuer(&st), sig, b"x", h::str(b""));
    }

    #[test(fx = @aptos_framework)]
    fun holder_removes_claim(fx: &signer) {
        let st = h::deploy_suite(fx);
        identity::remove_claim(&h::s(h::bob()), h::bob_id(&st), identity::claim_id(h::issuer(&st), h::kyc()));
        assert!(!ir::is_verified(h::ir(&st), h::bob()), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 7, location = trex::identity)]
    fun removing_missing_claim(fx: &signer) {
        let st = h::deploy_suite(fx);
        let cid = identity::claim_id(h::issuer(&st), h::kyc());
        identity::remove_claim(&h::s(h::bob()), h::bob_id(&st), cid);
        identity::remove_claim(&h::s(h::bob()), h::bob_id(&st), cid);
    }

    #[test(fx = @aptos_framework)]
    fun issuer_revokes_claim(fx: &signer) {
        let st = h::deploy_suite(fx);
        let cid = identity::claim_id(h::issuer(&st), h::kyc());
        let (_, _, _, sig, _, _) = identity::get_claim(h::bob_id(&st), cid);
        claim_issuer::revoke_claim(&h::s(h::kyc_provider()), h::issuer(&st), cid, h::bob_id(&st));
        assert!(claim_issuer::is_claim_revoked(h::issuer(&st), sig), 1);
        let (topic, _, _, _, _, _) = identity::get_claim(h::bob_id(&st), cid);
        assert!(topic == h::kyc(), 2); // still stored
        assert!(!ir::is_verified(h::ir(&st), h::bob()), 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 12, location = trex::identity)]
    fun double_revocation(fx: &signer) {
        let st = h::deploy_suite(fx);
        let cid = identity::claim_id(h::issuer(&st), h::kyc());
        claim_issuer::revoke_claim(&h::s(h::kyc_provider()), h::issuer(&st), cid, h::bob_id(&st));
        claim_issuer::revoke_claim(&h::s(h::kyc_provider()), h::issuer(&st), cid, h::bob_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun only_issuer_manager_can_revoke(fx: &signer) {
        let st = h::deploy_suite(fx);
        claim_issuer::revoke_claim(&h::s(h::attacker()), h::issuer(&st), identity::claim_id(h::issuer(&st), h::kyc()), h::bob_id(&st));
    }

    #[test(fx = @aptos_framework)]
    fun david_retired_key_until_renewed(fx: &signer) {
        let st = h::deploy_suite(fx);
        let cid = identity::claim_id(h::issuer(&st), h::kyc());
        let (topic, _, _, sig, data, _) = identity::get_claim(h::david_id(&st), cid);
        assert!(topic == h::kyc(), 1);
        assert!(!identity::key_has_purpose(h::issuer(&st), h::retired_pk(&st), 3), 2);
        assert!(!claim_issuer::is_claim_valid(h::issuer(&st), h::david_id(&st), h::kyc(), sig, data), 3);
        assert!(!ir::is_verified(h::ir(&st), h::david()), 4);
        h::issue_claim(h::david(), h::david_id(&st), h::issuer(&st), h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED;ref=TEST-DAVID-0002");
        assert!(ir::is_verified(h::ir(&st), h::david()), 5);
    }

    // ------------------------------------------------------------------ trusted issuers

    #[test(fx = @aptos_framework)]
    fun kyc_issuer_listed(fx: &signer) {
        let st = h::deploy_suite(fx);
        let i = h::issuer(&st);
        assert!(tir::get_trusted_issuers(h::tir(&st)) == vector[i], 1);
        assert!(tir::is_trusted_issuer(h::tir(&st), i), 2);
        assert!(tir::get_trusted_issuer_claim_topics(h::tir(&st), i) == vector[h::kyc()], 3);
        assert!(tir::get_trusted_issuers_for_claim_topic(h::tir(&st), h::kyc()) == vector[i], 4);
    }

    #[test(fx = @aptos_framework)]
    fun owner_manages_trusted_issuers(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (other, _, _) = h::new_claim_issuer(@0x777);
        let a = h::s(h::admin());
        tir::add_trusted_issuer(&a, h::tir(&st), other, vector[h::kyc()]);
        tir::update_issuer_claim_topics(&a, h::tir(&st), other, vector[h::kyc(), h::accredited()]);
        assert!(tir::has_claim_topic(h::tir(&st), other, h::accredited()), 1);
        tir::remove_trusted_issuer(&a, h::tir(&st), other);
        assert!(!tir::is_trusted_issuer(h::tir(&st), other), 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::trusted_issuers_registry)]
    fun duplicate_trusted_issuer(fx: &signer) {
        let st = h::deploy_suite(fx);
        tir::add_trusted_issuer(&h::s(h::admin()), h::tir(&st), h::issuer(&st), vector[h::kyc()]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::trusted_issuers_registry)]
    fun empty_topic_list(fx: &signer) {
        let st = h::deploy_suite(fx);
        tir::add_trusted_issuer(&h::s(h::admin()), h::tir(&st), @0x777, vector[]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::trusted_issuers_registry)]
    fun remove_untrusted_issuer(fx: &signer) {
        let st = h::deploy_suite(fx);
        tir::remove_trusted_issuer(&h::s(h::admin()), h::tir(&st), @0x777);
    }

    #[test(fx = @aptos_framework)]
    fun untrusted_issuer_claims_do_not_verify(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (other, sk, pk) = h::new_claim_issuer(@0x777);
        let sig = h::issue_claim(h::charlie(), h::charlie_id(&st), other, &sk, pk, h::kyc(), b"x");
        assert!(claim_issuer::is_claim_valid(other, h::charlie_id(&st), h::kyc(), sig, b"x"), 1);
        assert!(!ir::is_verified(h::ir(&st), h::charlie()), 2);
    }

    // ------------------------------------------------------------------ required topics

    #[test(fx = @aptos_framework)]
    fun owner_manages_topics(fx: &signer) {
        let st = h::deploy_suite(fx);
        ctr::add_claim_topic(&h::s(h::admin()), h::ctr(&st), h::accredited());
        assert!(ctr::get_claim_topics(h::ctr(&st)) == vector[h::kyc(), h::accredited()], 1);
        ctr::remove_claim_topic(&h::s(h::admin()), h::ctr(&st), h::accredited());
        assert!(ctr::get_claim_topics(h::ctr(&st)) == vector[h::kyc()], 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::claim_topics_registry)]
    fun duplicate_topic(fx: &signer) {
        let st = h::deploy_suite(fx);
        ctr::add_claim_topic(&h::s(h::admin()), h::ctr(&st), h::kyc());
    }

    #[test(fx = @aptos_framework)]
    fun new_topic_without_issuer_unverifies_everyone(fx: &signer) {
        let st = h::deploy_suite(fx);
        ctr::add_claim_topic(&h::s(h::admin()), h::ctr(&st), h::accredited());
        assert!(!ir::is_verified(h::ir(&st), h::alice()) && !ir::is_verified(h::ir(&st), h::bob()), 1);
    }

    #[test(fx = @aptos_framework)]
    fun zero_topics_verifies_every_registered_identity(fx: &signer) {
        let st = h::deploy_suite(fx);
        ctr::remove_claim_topic(&h::s(h::admin()), h::ctr(&st), h::kyc());
        assert!(ir::is_verified(h::ir(&st), h::charlie()), 1);
        assert!(ir::is_verified(h::ir(&st), h::david()), 2);
        assert!(!ir::is_verified(h::ir(&st), h::outsider()), 3);
    }

    // ------------------------------------------------------------------ registration

    #[test(fx = @aptos_framework)]
    fun agent_registers_identity(fx: &signer) {
        let st = h::deploy_suite(fx);
        let id = identity::create_identity(&h::s(h::admin()), h::outsider());
        ir::register_identity(&h::s(h::agent()), h::ir(&st), h::outsider(), id, h::jp());
        assert!(ir::contains(h::ir(&st), h::outsider()), 1);
        assert!(ir::identity(h::ir(&st), h::outsider()) == id, 2);
        assert!(ir::investor_country(h::ir(&st), h::outsider()) == h::jp(), 3);
        assert!(irs::stored_identity(h::irs(&st), h::outsider()) == id, 4);
        assert!(!ir::is_verified(h::ir(&st), h::outsider()), 5);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::identity_registry_storage)]
    fun wallet_registered_twice(fx: &signer) {
        let st = h::deploy_suite(fx);
        ir::register_identity(&h::s(h::agent()), h::ir(&st), h::alice(), h::alice_id(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    fun agent_updates_country_and_deletes(fx: &signer) {
        let st = h::deploy_suite(fx);
        ir::update_country(&h::s(h::agent()), h::ir(&st), h::alice(), h::jp());
        assert!(ir::investor_country(h::ir(&st), h::alice()) == h::jp(), 1);
        ir::delete_identity(&h::s(h::agent()), h::ir(&st), h::bob());
        assert!(!ir::contains(h::ir(&st), h::bob()) && !ir::is_verified(h::ir(&st), h::bob()), 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::identity_registry_storage)]
    fun delete_twice(fx: &signer) {
        let st = h::deploy_suite(fx);
        ir::delete_identity(&h::s(h::agent()), h::ir(&st), h::bob());
        ir::delete_identity(&h::s(h::agent()), h::ir(&st), h::bob());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun owner_is_not_ir_agent(fx: &signer) {
        let st = h::deploy_suite(fx);
        ir::register_identity(&h::s(h::admin()), h::ir(&st), h::outsider(), h::charlie_id(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    fun eligibility_matrix(fx: &signer) {
        let st = h::deploy_suite(fx);
        let r = h::ir(&st);
        assert!(ir::is_verified(r, h::alice()) && ir::is_verified(r, h::bob()), 1);
        assert!(!ir::is_verified(r, h::charlie()) && !ir::is_verified(r, h::david()) && !ir::is_verified(r, h::outsider()), 2);
        assert!(ir::contains(r, h::charlie()) && ir::contains(r, h::david()) && !ir::contains(r, h::outsider()), 3);
    }
}
