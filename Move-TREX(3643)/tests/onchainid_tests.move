#[test_only]
/// ONCHAINID IdFactory, Gateway, Verifier and ERC-734 execute/approve.
module trex::onchainid_tests {
    use aptos_std::ed25519;
    use aptos_framework::timestamp;
    use trex::helpers::{Self as h};
    use trex::identity;
    use trex::id_factory;
    use trex::id_gateway;
    use trex::verifier;
    use trex::roles;

    // ------------------------------------------------------------------ IdFactory

    #[test(fx = @aptos_framework)]
    fun factory_creates_deterministic_identities(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        let predicted = id_factory::predict_identity_address(f, h::str(b"alice-1"));
        let id = id_factory::create_identity_for(&a, f, h::alice(), h::str(b"alice-1"));
        assert!(id == predicted, 1);
        assert!(id_factory::get_identity(f, h::alice()) == id, 2);
        assert!(id_factory::get_wallets(f, id) == vector[h::alice()], 3);
        assert!(id_factory::is_salt_taken(f, h::str(b"OIDalice-1")), 4);
        assert!(identity::key_has_purpose(id, identity::address_key(h::alice()), 1), 5);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::id_factory)]
    fun salt_reuse(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        id_factory::create_identity(&a, f, h::alice(), h::str(b"s"));
        id_factory::create_identity(&a, f, h::bob(), h::str(b"s"));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::id_factory)]
    fun wallet_already_linked(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        id_factory::create_identity(&a, f, h::alice(), h::str(b"s1"));
        id_factory::create_identity(&a, f, h::alice(), h::str(b"s2"));
    }

    #[test(fx = @aptos_framework)]
    fun identity_with_management_keys(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        let id = id_factory::create_identity_with_management_keys_for(&a, f, h::alice(), h::str(b"k"), vector[h::bob(), h::charlie()]);
        assert!(identity::key_has_purpose(id, identity::address_key(h::bob()), 1), 1);
        assert!(!identity::key_has_purpose(id, identity::address_key(h::alice()), 1), 2);
        assert!(id_factory::get_identity(f, h::alice()) == id, 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::id_factory)]
    fun wallet_in_management_keys(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        id_factory::create_identity_with_management_keys(&a, f, h::alice(), h::str(b"k"), vector[h::alice()]);
    }

    #[test(fx = @aptos_framework)]
    fun link_and_unlink_wallets(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        let id = id_factory::create_identity_for(&a, f, h::alice(), h::str(b"s"));
        id_factory::link_wallet(&h::s(h::alice()), f, h::alice_new());
        assert!(id_factory::get_identity(f, h::alice_new()) == id, 1);
        assert!(id_factory::get_wallets(f, id).length() == 2, 2);
        id_factory::unlink_wallet(&h::s(h::alice_new()), f, h::alice());
        assert!(id_factory::get_identity(f, h::alice()) == @0x0, 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 15, location = trex::id_factory)]
    fun cannot_unlink_self(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        id_factory::create_identity(&a, f, h::alice(), h::str(b"s"));
        id_factory::unlink_wallet(&h::s(h::alice()), f, h::alice());
    }

    #[test(fx = @aptos_framework)]
    fun token_identity_by_registered_factory(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        id_factory::add_token_factory(&a, f, @0x7F);
        assert!(id_factory::is_token_factory(f, @0x7F), 1);
        let id = id_factory::create_token_identity_for(&h::s(@0x7F), f, @0x70C, h::bob(), h::str(b"t"));
        assert!(id_factory::get_identity(f, @0x70C) == id && id_factory::get_token(f, id) == @0x70C, 2);
        id_factory::remove_token_factory(&a, f, @0x7F);
        assert!(!id_factory::is_token_factory(f, @0x7F), 3);
    }

    // ------------------------------------------------------------------ ONCHAINID Gateway

    fun gateway_setup(fx: &signer): (address, address, ed25519::SecretKey, vector<u8>) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        let f = id_factory::create_factory(&a, h::admin());
        let (sk, pk) = h::new_keys();
        let g = id_gateway::create_gateway(&a, f, vector[pk]);
        roles::transfer_ownership(&a, f, g);
        (f, g, sk, pk)
    }

    fun sign(sk: &ed25519::SecretKey, pk: vector<u8>, digest: vector<u8>): vector<u8> {
        let out = pk;
        out.append(ed25519::signature_to_bytes(&ed25519::sign_arbitrary_bytes(sk, digest)));
        out
    }

    #[test(fx = @aptos_framework)]
    fun gateway_deploys_with_signed_authorization(fx: &signer) {
        let (f, g, sk, pk) = gateway_setup(fx);
        let sig = sign(&sk, pk, id_gateway::deployment_digest(h::alice(), h::str(b"a1"), 0));
        id_gateway::deploy_identity_with_salt(&h::s(h::outsider()), g, h::alice(), h::str(b"a1"), 0, sig);
        assert!(id_factory::get_identity(f, h::alice()) != @0x0, 1);
        id_gateway::deploy_identity_for_wallet(&h::s(h::bob()), g, h::bob());
        assert!(id_factory::get_identity(f, h::bob()) != @0x0, 2);
    }

    #[test(fx = @aptos_framework)]
    fun gateway_with_management_keys(fx: &signer) {
        let (f, g, sk, pk) = gateway_setup(fx);
        let keys = vector[h::charlie()];
        let sig = sign(&sk, pk, id_gateway::deployment_with_keys_digest(h::alice(), h::str(b"a1"), keys, 0));
        id_gateway::deploy_identity_with_salt_and_management_keys(&h::s(h::outsider()), g, h::alice(), h::str(b"a1"), keys, 0, sig);
        let id = id_factory::get_identity(f, h::alice());
        assert!(identity::key_has_purpose(id, identity::address_key(h::charlie()), 1), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::id_gateway)]
    fun gateway_rejects_unapproved_signer(fx: &signer) {
        let (_, g, _, _) = gateway_setup(fx);
        let (rogue_sk, rogue_pk) = h::new_keys();
        let sig = sign(&rogue_sk, rogue_pk, id_gateway::deployment_digest(h::alice(), h::str(b"a1"), 0));
        id_gateway::deploy_identity_with_salt(&h::s(h::outsider()), g, h::alice(), h::str(b"a1"), 0, sig);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::id_gateway)]
    fun gateway_rejects_expired_signature(fx: &signer) {
        let (_, g, sk, pk) = gateway_setup(fx);
        timestamp::fast_forward_seconds(1000);
        let sig = sign(&sk, pk, id_gateway::deployment_digest(h::alice(), h::str(b"a1"), 10));
        id_gateway::deploy_identity_with_salt(&h::s(h::outsider()), g, h::alice(), h::str(b"a1"), 10, sig);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 7, location = trex::id_gateway)]
    fun gateway_rejects_revoked_signature(fx: &signer) {
        let (_, g, sk, pk) = gateway_setup(fx);
        let sig = sign(&sk, pk, id_gateway::deployment_digest(h::alice(), h::str(b"a1"), 0));
        id_gateway::revoke_signature(&h::s(h::admin()), g, sig);
        assert!(id_gateway::revoked_signatures(g, sig), 1);
        id_gateway::deploy_identity_with_salt(&h::s(h::outsider()), g, h::alice(), h::str(b"a1"), 0, sig);
    }

    #[test(fx = @aptos_framework)]
    fun gateway_signer_management(fx: &signer) {
        let (f, g, _, pk) = gateway_setup(fx);
        let a = h::s(h::admin());
        id_gateway::revoke_signer(&a, g, pk);
        assert!(!id_gateway::approved_signers(g, pk), 1);
        id_gateway::approve_signer(&a, g, pk);
        assert!(id_gateway::approved_signers(g, pk), 2);
        id_gateway::transfer_factory_ownership(&a, g, h::admin());
        assert!(roles::owner(f) == h::admin(), 3);
    }

    // ------------------------------------------------------------------ Verifier

    #[test(fx = @aptos_framework)]
    fun standalone_verifier(fx: &signer) {
        let st = h::deploy_suite(fx);
        let a = h::s(h::admin());
        let v = verifier::create_verifier(&a);
        assert!(verifier::verify(v, h::charlie_id(&st)), 1); // no topics -> everyone
        verifier::add_claim_topic(&a, v, h::kyc());
        assert!(!verifier::verify(v, h::alice_id(&st)), 2); // no issuer yet
        verifier::add_trusted_issuer(&a, v, h::issuer(&st), vector[h::kyc()]);
        assert!(verifier::verify(v, h::alice_id(&st)) && !verifier::verify(v, h::charlie_id(&st)), 3);
        assert!(verifier::is_claim_topic_required(v, h::kyc()) && verifier::has_claim_topic(v, h::issuer(&st), h::kyc()), 4);
        verifier::assert_verified_sender(v, h::alice_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 10, location = trex::verifier)]
    fun verifier_rejects_unverified_sender(fx: &signer) {
        let st = h::deploy_suite(fx);
        let a = h::s(h::admin());
        let v = verifier::create_verifier(&a);
        verifier::add_claim_topic(&a, v, h::kyc());
        verifier::add_trusted_issuer(&a, v, h::issuer(&st), vector[h::kyc()]);
        verifier::assert_verified_sender(v, h::charlie_id(&st));
    }

    // ------------------------------------------------------------------ ERC-734 execute / approve

    #[test(fx = @aptos_framework)]
    fun manager_execution_is_auto_approved(fx: &signer) {
        let st = h::deploy_suite(fx);
        let id = h::alice_id(&st);
        identity::execute_add_key(&h::s(h::alice()), id, identity::address_key(h::outsider()), 2, 1);
        let (ok, to_self, approved, executed) = identity::get_execution(id, 0);
        assert!(ok && to_self && approved && executed, 1);
        assert!(identity::key_has_purpose(id, identity::address_key(h::outsider()), 2), 2);
    }

    #[test(fx = @aptos_framework)]
    fun stranger_request_waits_for_manager(fx: &signer) {
        let st = h::deploy_suite(fx);
        let id = h::alice_id(&st);
        identity::execute_add_key(&h::s(h::outsider()), id, identity::address_key(h::outsider()), 3, 1);
        let (_, _, approved, executed) = identity::get_execution(id, 0);
        assert!(!approved && !executed, 1);
        identity::approve(&h::s(h::alice()), id, 0, true);
        assert!(identity::key_has_purpose(id, identity::address_key(h::outsider()), 3), 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 9, location = trex::identity)]
    fun execution_cannot_run_twice(fx: &signer) {
        let st = h::deploy_suite(fx);
        let id = h::alice_id(&st);
        identity::execute_add_key(&h::s(h::alice()), id, identity::address_key(h::outsider()), 2, 1);
        identity::approve(&h::s(h::alice()), id, 0, true);
    }

    #[test(fx = @aptos_framework)]
    fun action_key_approves_external_call(fx: &signer) {
        let st = h::deploy_suite(fx);
        let id = h::alice_id(&st);
        identity::add_key(&h::s(h::alice()), id, identity::address_key(h::outsider()), 2, 1); // ACTION key
        // external call made by the identity itself: the identity approves the token to spend nothing (marker)
        let token_addr = trex::helpers::token(&st);
        let exec_id = identity::execute(&h::s(h::outsider()), id, identity::action_call(|s| trex::token::approve(s, token_addr, @0xBEEF, 7)));
        let (_, to_self, approved, executed) = identity::get_execution(id, exec_id);
        assert!(!to_self && approved && executed, 1);
        assert!(trex::token::allowance(token_addr, id, @0xBEEF) == 7, 2);
    }
}
