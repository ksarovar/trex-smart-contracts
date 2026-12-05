#[test_only]
/// Test fixture: deploys the complete suite with the same actors and states as the Hardhat test-bed.
///   Alice, Bob : registered + valid KYC claim       -> verified
///   Charlie    : registered, no claim                -> not verified
///   David      : claim signed by a key later retired -> not verified ("expired")
/// All data is dummy test data.
module trex::helpers {
    use std::signer;
    use std::string::{Self, String};
    use aptos_std::ed25519::{Self, SecretKey};
    use aptos_framework::account;
    use aptos_framework::timestamp;
    use trex::roles;
    use trex::identity;
    use trex::claim_issuer;
    use trex::claim_topics_registry as ctr;
    use trex::trusted_issuers_registry as tir;
    use trex::identity_registry_storage as irs;
    use trex::identity_registry as ir;
    use trex::modular_compliance as mc;
    use trex::token;

    // ------------------------------------------------------------------ constants

    public fun kyc(): u256 { 1 }
    public fun accredited(): u256 { 2 }
    public fun us(): u16 { 840 }
    public fun gb(): u16 { 826 }
    public fun de(): u16 { 276 }
    public fun fr(): u16 { 250 }
    public fun jp(): u16 { 392 }

    public fun admin(): address { @0xAD }
    public fun agent(): address { @0xA6 }
    public fun kyc_provider(): address { @0xC1 }
    public fun alice(): address { @0xA11CE }
    public fun bob(): address { @0xB0B }
    public fun charlie(): address { @0xC4A }
    public fun david(): address { @0xDA }
    public fun attacker(): address { @0xBAD }
    public fun alice_new(): address { @0xA2 }
    public fun outsider(): address { @0x0FF }

    public fun s(a: address): signer { account::create_signer_for_test(a) }
    public fun str(b: vector<u8>): String { string::utf8(b) }

    struct Suite has drop {
        token: address,
        ir: address,
        irs: address,
        tir: address,
        ctr: address,
        mc: address,
        claim_issuer: address,
        token_identity: address,
        alice_id: address,
        bob_id: address,
        charlie_id: address,
        david_id: address,
        kyc_sk: SecretKey,
        kyc_pk: vector<u8>,
        retired_pk: vector<u8>,
    }

    public fun token(s: &Suite): address { s.token }
    public fun ir(s: &Suite): address { s.ir }
    public fun irs(s: &Suite): address { s.irs }
    public fun tir(s: &Suite): address { s.tir }
    public fun ctr(s: &Suite): address { s.ctr }
    public fun mc(s: &Suite): address { s.mc }
    public fun issuer(s: &Suite): address { s.claim_issuer }
    public fun token_identity(s: &Suite): address { s.token_identity }
    public fun alice_id(s: &Suite): address { s.alice_id }
    public fun bob_id(s: &Suite): address { s.bob_id }
    public fun charlie_id(s: &Suite): address { s.charlie_id }
    public fun david_id(s: &Suite): address { s.david_id }
    public fun kyc_pk(s: &Suite): vector<u8> { s.kyc_pk }
    public fun retired_pk(s: &Suite): vector<u8> { s.retired_pk }
    public fun kyc_sk(s: &Suite): &SecretKey { &s.kyc_sk }

    // ------------------------------------------------------------------ framework + package init

    public fun init_framework(fx: &signer) {
        timestamp::set_time_has_started_for_testing(fx);
        let t = s(@trex);
        trex::country_restrict_module::init_for_test(&t);
        trex::country_allow_module::init_for_test(&t);
        trex::max_balance_module::init_for_test(&t);
        trex::max_holders_module::init_for_test(&t);
        trex::supply_limit_module::init_for_test(&t);
        trex::transfer_approval_module::init_for_test(&t);
        trex::time_transfer_limits_module::init_for_test(&t);
        trex::exchange_monthly_limits_module::init_for_test(&t);
        trex::transfer_approval_router::init_for_test(&t);
        trex::test_module::init_for_test(&t);
    }

    // ------------------------------------------------------------------ claims

    /// Claim signature as stored on-chain: ed25519 public key || ed25519 signature.
    public fun sign_claim(sk: &SecretKey, pk: vector<u8>, identity_address: address, topic: u256, data: vector<u8>): vector<u8> {
        let sig = ed25519::sign_arbitrary_bytes(sk, identity::claim_digest(identity_address, topic, data));
        let out = pk;
        out.append(ed25519::signature_to_bytes(&sig));
        out
    }

    /// Holder stores a claim signed by `sk` for the given issuer.
    public fun issue_claim(holder: address, identity_address: address, issuer: address, sk: &SecretKey, pk: vector<u8>, topic: u256, data: vector<u8>): vector<u8> {
        let sig = sign_claim(sk, pk, identity_address, topic, data);
        identity::add_claim(&s(holder), identity_address, topic, 1, issuer, sig, data, str(b""));
        sig
    }

    public fun new_keys(): (SecretKey, vector<u8>) {
        let (sk, vpk) = ed25519::generate_keys();
        (sk, ed25519::validated_public_key_to_bytes(&vpk))
    }

    /// A ClaimIssuer managed by `manager` with one fresh CLAIM key.
    public fun new_claim_issuer(manager: address): (address, SecretKey, vector<u8>) {
        let issuer = claim_issuer::create_claim_issuer(&s(manager), manager);
        let (sk, pk) = new_keys();
        identity::add_key(&s(manager), issuer, pk, identity::purpose_claim(), identity::key_type_ed25519());
        (issuer, sk, pk)
    }

    // ------------------------------------------------------------------ suite

    /// Infrastructure only: no investors, zero supply, token unpaused.
    public fun deploy_infrastructure(fx: &signer): Suite {
        init_framework(fx);
        let a = s(admin());
        // claim issuer with an active key and a key that will be retired
        let (issuer, kyc_sk, kyc_pk) = new_claim_issuer(kyc_provider());
        let (_retired_sk, retired_pk) = new_keys();
        identity::add_key(&s(kyc_provider()), issuer, retired_pk, identity::purpose_claim(), identity::key_type_ed25519());

        let ctr_a = ctr::create_registry(&a, admin());
        let tir_a = tir::create_registry(&a, admin());
        let irs_a = irs::create_storage(&a, admin());
        let ir_a = ir::create_registry(&a, admin(), tir_a, ctr_a, irs_a);
        irs::bind_identity_registry(&a, irs_a, ir_a);
        let mc_a = mc::create_compliance(&a, admin());
        trex::test_module_adder::add_to(&a, mc_a);
        let token_identity = identity::create_identity(&a, admin());
        tir::add_trusted_issuer(&a, tir_a, issuer, vector[kyc()]);
        ctr::add_claim_topic(&a, ctr_a, kyc());
        let token_a = token::create_token(&a, admin(), ir_a, mc_a, str(b"Test Security Token"), str(b"TST"), 0, token_identity);
        roles::add_agent(&a, token_a, agent());
        roles::add_agent(&a, ir_a, agent());
        roles::add_agent(&a, ir_a, token_a);
        token::unpause(&s(agent()), token_a);
        Suite {
            token: token_a, ir: ir_a, irs: irs_a, tir: tir_a, ctr: ctr_a, mc: mc_a,
            claim_issuer: issuer, token_identity,
            alice_id: @0x0, bob_id: @0x0, charlie_id: @0x0, david_id: @0x0,
            kyc_sk, kyc_pk, retired_pk,
        }
    }

    /// Full suite: Alice/Bob verified, Charlie/David not. Zero supply.
    public fun deploy_suite(fx: &signer): Suite {
        let st = deploy_infrastructure(fx);
        let a = s(admin());
        st.alice_id = identity::create_identity(&a, alice());
        st.bob_id = identity::create_identity(&a, bob());
        st.charlie_id = identity::create_identity(&a, charlie());
        st.david_id = identity::create_identity(&a, david());
        issue_claim(alice(), st.alice_id, st.claim_issuer, &st.kyc_sk, st.kyc_pk, kyc(), b"KYC=PASSED;ref=TEST-ALICE-0001");
        issue_claim(bob(), st.bob_id, st.claim_issuer, &st.kyc_sk, st.kyc_pk, kyc(), b"KYC=PASSED;ref=TEST-BOB-0001");
        // David: claim signed by the retired key, which the issuer then removes
        let (retired_sk, retired_pk) = new_keys();
        identity::add_key(&s(kyc_provider()), st.claim_issuer, retired_pk, identity::purpose_claim(), identity::key_type_ed25519());
        issue_claim(david(), st.david_id, st.claim_issuer, &retired_sk, retired_pk, kyc(), b"KYC=PASSED;ref=TEST-DAVID-0001");
        identity::remove_key(&s(kyc_provider()), st.claim_issuer, retired_pk, identity::purpose_claim());
        st.retired_pk = retired_pk;
        ir::batch_register_identity(
            &s(agent()), st.ir,
            vector[alice(), bob(), charlie(), david()],
            vector[st.alice_id, st.bob_id, st.charlie_id, st.david_id],
            vector[us(), gb(), de(), fr()],
        );
        st
    }

    /// Full suite + Alice 1000, Bob 500.
    public fun deploy_funded(fx: &signer): Suite {
        let st = deploy_suite(fx);
        token::mint(&s(agent()), st.token, alice(), 1000);
        token::mint(&s(agent()), st.token, bob(), 500);
        st
    }

    /// Give Charlie a valid KYC claim from the suite issuer.
    public fun verify_charlie(st: &Suite) {
        issue_claim(charlie(), st.charlie_id, st.claim_issuer, &st.kyc_sk, st.kyc_pk, kyc(), b"KYC=PASSED;ref=TEST-CHARLIE");
    }

    public fun addr(sg: &signer): address { signer::address_of(sg) }
}
