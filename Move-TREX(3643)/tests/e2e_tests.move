#[test_only]
/// Port of Hardhat `test/integration/kyc-lifecycle.e2e.test.ts`: one sequential story on a fresh ecosystem.
module trex::e2e_tests {
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::identity;
    use trex::claim_issuer;
    use trex::identity_registry as ir;
    use trex::claim_topics_registry as ctr;
    use trex::trusted_issuers_registry as tir;

    #[test(fx = @aptos_framework)]
    fun kyc_lifecycle(fx: &signer) {
        // 1. deploy the ecosystem (no investors)
        let st = h::deploy_infrastructure(fx);
        let (t, reg, issuer) = (h::token(&st), h::ir(&st), h::issuer(&st));
        assert!(token::total_supply(t) == 0, 1);
        assert!(ctr::get_claim_topics(h::ctr(&st)) == vector[h::kyc()], 2);
        assert!(tir::get_trusted_issuers(h::tir(&st)) == vector[issuer], 3);
        assert!(!ir::contains(reg, h::alice()), 4);

        // 2. create Alice and Bob identities
        let alice_id = identity::create_identity(&h::s(h::admin()), h::alice());
        let bob_id = identity::create_identity(&h::s(h::admin()), h::bob());

        // 3. issue valid KYC claims
        h::issue_claim(h::alice(), alice_id, issuer, h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED;ref=TEST-ALICE-0001");
        let bob_sig = h::issue_claim(h::bob(), bob_id, issuer, h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED;ref=TEST-BOB-0001");

        // 4. register both investors
        ir::register_identity(&h::s(h::agent()), reg, h::alice(), alice_id, h::us());
        ir::register_identity(&h::s(h::agent()), reg, h::bob(), bob_id, h::gb());
        assert!(ir::is_verified(reg, h::alice()) && ir::is_verified(reg, h::bob()), 5);

        // 5. mint 1,000 to Alice
        token::mint(&h::s(h::agent()), t, h::alice(), 1000);
        assert!(token::total_supply(t) == 1000, 6);

        // 6-7. Alice -> Bob 300, verify balances
        token::transfer(&h::s(h::alice()), t, h::bob(), 300);
        assert!(token::balance_of(t, h::alice()) == 700 && token::balance_of(t, h::bob()) == 300, 7);

        // 8. revoke Bob's claim
        claim_issuer::revoke_claim(&h::s(h::kyc_provider()), issuer, identity::claim_id(issuer, h::kyc()), bob_id);
        assert!(claim_issuer::is_claim_revoked(issuer, bob_sig), 8);
        assert!(!ir::is_verified(reg, h::bob()), 9);

        // 9-10. another transfer to Bob is rejected
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 100), 10);
        assert!(token::balance_of(t, h::alice()) == 700 && token::balance_of(t, h::bob()) == 300, 11);

        // 11. issue a new valid claim to Bob (new data -> new signature)
        let renewed = h::issue_claim(h::bob(), bob_id, issuer, h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED;ref=TEST-BOB-0002");
        assert!(renewed != bob_sig, 12);
        assert!(ir::is_verified(reg, h::bob()), 13);

        // 12-13. the transfer now succeeds
        token::transfer(&h::s(h::alice()), t, h::bob(), 100);
        assert!(token::balance_of(t, h::alice()) == 600 && token::balance_of(t, h::bob()) == 400, 14);
        assert!(token::total_supply(t) == 1000, 15);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::identity)]
    fun resubmitting_revoked_claim_fails(fx: &signer) {
        let st = h::deploy_infrastructure(fx);
        let issuer = h::issuer(&st);
        let bob_id = identity::create_identity(&h::s(h::admin()), h::bob());
        let sig = h::issue_claim(h::bob(), bob_id, issuer, h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED");
        claim_issuer::revoke_claim_by_signature(&h::s(h::kyc_provider()), issuer, sig);
        identity::add_claim(&h::s(h::bob()), bob_id, h::kyc(), 1, issuer, sig, b"KYC=PASSED", h::str(b""));
    }
}
