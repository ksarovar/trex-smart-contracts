//! Port of Hardhat `test/unit/identity.test.ts` + registries: KYC states, IR/IRS/CTR/TIR management.
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IClaimIssuerDispatcher, IClaimIssuerDispatcherTrait, IClaimTopicsRegistryDispatcher, IClaimTopicsRegistryDispatcherTrait,
    IClaimTopicsRegistrySafeDispatcher, IClaimTopicsRegistrySafeDispatcherTrait, IERC735Dispatcher, IERC735DispatcherTrait,
    IIdentityRegistryDispatcherTrait, IIdentityRegistrySafeDispatcher, IIdentityRegistrySafeDispatcherTrait,
    IIdentityRegistryStorageDispatcher, IIdentityRegistryStorageDispatcherTrait, IIdentityRegistryStorageSafeDispatcher,
    IIdentityRegistryStorageSafeDispatcherTrait, ITokenDispatcherTrait, ITokenSafeDispatcher, ITokenSafeDispatcherTrait, ITrustedIssuersRegistryDispatcher,
    ITrustedIssuersRegistryDispatcherTrait, ITrustedIssuersRegistrySafeDispatcher, ITrustedIssuersRegistrySafeDispatcherTrait,
};

fn irs_safe(s: Suite) -> IIdentityRegistryStorageSafeDispatcher { IIdentityRegistryStorageSafeDispatcher { contract_address: s.irs } }
fn ir_safe(s: Suite) -> IIdentityRegistrySafeDispatcher { IIdentityRegistrySafeDispatcher { contract_address: s.ir } }
fn tir(s: Suite) -> ITrustedIssuersRegistryDispatcher { ITrustedIssuersRegistryDispatcher { contract_address: s.tir } }
fn ctr(s: Suite) -> IClaimTopicsRegistryDispatcher { IClaimTopicsRegistryDispatcher { contract_address: s.ctr } }

#[test]
fn kyc_states() {
    let s = deploy_suite();
    assert!(ir(s).is_verified(alice()));
    assert!(ir(s).is_verified(bob()));
    assert!(!ir(s).is_verified(charlie())); // no claim
    assert!(!ir(s).is_verified(david())); // signing key retired
    assert!(!ir(s).is_verified(outsider())); // not registered
    verify_charlie(s);
    assert!(ir(s).is_verified(charlie()));
}

#[test]
fn registry_getters() {
    let s = deploy_suite();
    assert!(ir(s).identity(alice()) == s.alice_id);
    assert!(ir(s).investor_country(bob()) == GB);
    assert!(ir(s).contains(charlie()) && !ir(s).contains(outsider()));
    assert!(ir(s).issuers_registry() == s.tir);
    assert!(ir(s).topics_registry() == s.ctr);
    assert!(ir(s).identity_storage() == s.irs);
    let irs = IIdentityRegistryStorageDispatcher { contract_address: s.irs };
    assert!(irs.linked_identity_registries() == array![s.ir]);
    assert!(irs.stored_identity(david()) == s.david_id);
    assert!(irs.stored_investor_country(david()) == FR);
}

#[test]
#[feature("safe_dispatcher")]
fn register_update_delete() {
    let s = deploy_suite();
    let id = deploy_identity(outsider(), s.oid_ia);
    prank(s.ir, agent());
    ir(s).register_identity(outsider(), id, JP);
    assert!(ir(s).contains(outsider()));
    prank(s.ir, agent());
    assert_err(ir_safe(s).register_identity(outsider(), id, JP), errors::ALREADY_STORED);
    prank(s.ir, agent());
    assert_err(ir_safe(s).register_identity(attacker(), zero(), JP), errors::ZERO_ADDRESS);
    prank(s.ir, agent());
    ir(s).update_country(outsider(), DE);
    prank(s.ir, agent());
    ir(s).update_identity(outsider(), s.charlie_id);
    assert!(ir(s).investor_country(outsider()) == DE && ir(s).identity(outsider()) == s.charlie_id);
    prank(s.ir, agent());
    ir(s).delete_identity(outsider());
    assert!(!ir(s).contains(outsider()));
    prank(s.ir, agent());
    assert_err(ir_safe(s).delete_identity(outsider()), errors::NOT_STORED);
    prank(s.ir, agent());
    assert_err(ir_safe(s).update_country(outsider(), US), errors::NOT_STORED);
    prank(s.ir, alice());
    assert_err(ir_safe(s).register_identity(attacker(), id, US), errors::NOT_AGENT);
    prank(s.ir, agent());
    assert_err(ir_safe(s).batch_register_identity(array![attacker()], array![id, id], array![US]), errors::LENGTH_MISMATCH);
}

#[test]
#[feature("safe_dispatcher")]
fn irs_only_bound_registries_write() {
    let s = deploy_suite();
    prank(s.irs, agent());
    assert_err(irs_safe(s).add_identity_to_storage(outsider(), s.alice_id, US), errors::NOT_AGENT);
    prank(s.irs, agent());
    assert_err(irs_safe(s).bind_identity_registry(agent()), owner_err());
    prank(s.irs, admin());
    irs_safe(s).unbind_identity_registry(s.ir).unwrap();
    assert!(IIdentityRegistryStorageDispatcher { contract_address: s.irs }.linked_identity_registries().len() == 0);
    prank(s.irs, admin());
    assert_err(irs_safe(s).unbind_identity_registry(s.ir), errors::IR_NOT_STORED);
    // the IR has lost write access to the storage
    prank(s.ir, agent());
    assert_err(ir_safe(s).update_country(alice(), JP), errors::NOT_AGENT);
}

#[test]
#[feature("safe_dispatcher")]
fn registry_wiring_setters_owner_only() {
    let s = deploy_suite();
    prank(s.ir, agent());
    assert_err(ir_safe(s).set_identity_registry_storage(s.irs), owner_err());
    prank(s.ir, admin());
    ir(s).set_claim_topics_registry(s.ctr);
    prank(s.ir, admin());
    ir(s).set_trusted_issuers_registry(s.tir);
    prank(s.ir, admin());
    ir(s).set_identity_registry_storage(s.irs);
}

#[test]
#[feature("safe_dispatcher")]
fn claim_topics_registry() {
    let s = deploy_suite();
    let safe = IClaimTopicsRegistrySafeDispatcher { contract_address: s.ctr };
    prank(s.ctr, admin());
    assert_err(safe.add_claim_topic(KYC), errors::TOPIC_EXISTS);
    prank(s.ctr, agent());
    assert_err(safe.add_claim_topic(ACCREDITED), owner_err());
    prank(s.ctr, admin());
    ctr(s).add_claim_topic(ACCREDITED);
    assert!(ctr(s).get_claim_topics() == array![KYC, ACCREDITED]);
    // nobody holds ACCREDITED -> nobody verified
    assert!(!ir(s).is_verified(alice()));
    prank(s.ctr, admin());
    ctr(s).remove_claim_topic(ACCREDITED);
    assert!(ir(s).is_verified(alice()));
    let mut i: u256 = 100;
    while i < 114 {
        prank(s.ctr, admin());
        ctr(s).add_claim_topic(i);
        i += 1;
    }
    prank(s.ctr, admin());
    assert_err(safe.add_claim_topic(999), errors::TOO_MANY_TOPICS);
}

#[test]
fn no_required_topics_means_registered_is_verified() {
    let s = deploy_suite();
    prank(s.ctr, admin());
    ctr(s).remove_claim_topic(KYC);
    assert!(ir(s).is_verified(charlie()));
    assert!(!ir(s).is_verified(outsider()));
}

#[test]
#[feature("safe_dispatcher")]
fn trusted_issuers_registry() {
    let s = deploy_suite();
    let safe = ITrustedIssuersRegistrySafeDispatcher { contract_address: s.tir };
    assert!(tir(s).is_trusted_issuer(s.issuer));
    assert!(tir(s).get_trusted_issuers() == array![s.issuer]);
    assert!(tir(s).get_trusted_issuers_for_claim_topic(KYC) == array![s.issuer]);
    assert!(tir(s).has_claim_topic(s.issuer, KYC) && !tir(s).has_claim_topic(s.issuer, ACCREDITED));
    prank(s.tir, admin());
    assert_err(safe.add_trusted_issuer(s.issuer, array![KYC]), errors::ISSUER_EXISTS);
    let issuer2 = deploy_claim_issuer(kyc_provider());
    prank(s.tir, admin());
    assert_err(safe.add_trusted_issuer(issuer2, array![]), errors::EMPTY_TOPICS);
    prank(s.tir, agent());
    assert_err(safe.add_trusted_issuer(issuer2, array![KYC]), owner_err());
    prank(s.tir, admin());
    tir(s).add_trusted_issuer(issuer2, array![KYC, ACCREDITED]);
    assert!(tir(s).get_trusted_issuers_for_claim_topic(KYC).len() == 2);
    prank(s.tir, admin());
    tir(s).update_issuer_claim_topics(issuer2, array![ACCREDITED]);
    assert!(tir(s).get_trusted_issuer_claim_topics(issuer2) == array![ACCREDITED]);
    assert!(tir(s).get_trusted_issuers_for_claim_topic(KYC) == array![s.issuer]);
    // de-trusting the KYC provider un-verifies everybody
    prank(s.tir, admin());
    tir(s).update_issuer_claim_topics(s.issuer, array![ACCREDITED]);
    assert!(!ir(s).is_verified(alice()));
    prank(s.tir, admin());
    tir(s).remove_trusted_issuer(s.issuer);
    assert!(!tir(s).is_trusted_issuer(s.issuer));
    prank(s.tir, admin());
    assert_err(safe.remove_trusted_issuer(s.issuer), errors::NOT_TRUSTED);
    prank(s.tir, admin());
    assert_err(safe.get_trusted_issuer_claim_topics(s.issuer), errors::ISSUER_DOES_NOT_EXIST);
}

#[test]
#[feature("safe_dispatcher")]
fn revoked_claim_unverifies_holder() {
    let s = deploy_funded();
    let ids = IERC735Dispatcher { contract_address: s.alice_id }.get_claim_ids_by_topic(KYC);
    prank(s.issuer, kyc_provider());
    IClaimIssuerDispatcher { contract_address: s.issuer }.revoke_claim(*ids.at(0), s.alice_id);
    assert!(!ir(s).is_verified(alice()));
    // Alice can no longer receive tokens
    prank(s.token, bob());
    let r = ITokenSafeDispatcher { contract_address: s.token }.transfer(alice(), 1);
    assert_err(r, errors::TRANSFER_NOT_POSSIBLE);
    assert!(token(s).balance_of(alice()) == 1000);
}

#[test]
fn claim_removed_by_holder_unverifies() {
    let s = deploy_suite();
    let ids = IERC735Dispatcher { contract_address: s.bob_id }.get_claim_ids_by_topic(KYC);
    prank(s.bob_id, bob());
    IERC735Dispatcher { contract_address: s.bob_id }.remove_claim(*ids.at(0));
    assert!(!ir(s).is_verified(bob()));
}

#[test]
fn claim_from_untrusted_issuer_does_not_verify() {
    let s = deploy_suite();
    let rogue = deploy_claim_issuer(attacker());
    let k = new_key();
    add_claim_key(rogue, attacker(), k);
    issue_claim(s.charlie_id, charlie(), rogue, k, KYC, "KYC=PASSED;forged");
    assert!(!ir(s).is_verified(charlie()));
}
