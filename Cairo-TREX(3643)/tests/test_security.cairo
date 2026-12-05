//! Port of Hardhat `test/security/access-control.test.ts`: every privileged entry point rejects an unprivileged caller
//! with the expected reason.
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IAgentRoleSafeDispatcher, IAgentRoleSafeDispatcherTrait, IClaimTopicsRegistrySafeDispatcher, IClaimTopicsRegistrySafeDispatcherTrait,
    IIdentityRegistrySafeDispatcher, IIdentityRegistrySafeDispatcherTrait, IIdentityRegistryStorageSafeDispatcher,
    IIdentityRegistryStorageSafeDispatcherTrait, IModularComplianceSafeDispatcher, IModularComplianceSafeDispatcherTrait,
    IOwnableSafeDispatcher, IOwnableSafeDispatcherTrait, ITREXImplementationAuthoritySafeDispatcher,
    ITREXImplementationAuthoritySafeDispatcherTrait, ITokenSafeDispatcher, ITokenSafeDispatcherTrait, ITrustedIssuersRegistrySafeDispatcher,
    ITrustedIssuersRegistrySafeDispatcherTrait,
};

#[test]
#[feature("safe_dispatcher")]
fn token_agent_functions_reject_non_agents() {
    let s = deploy_funded();
    let t = ITokenSafeDispatcher { contract_address: s.token };
    let callers = array![attacker(), alice(), admin()]; // even the owner is not an agent
    for c in callers.span() {
        let who = *c;
        prank(s.token, who);
        assert_err(t.mint(who, 1), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.burn(alice(), 1), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.pause(), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.set_address_frozen(alice(), true), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.freeze_partial_tokens(alice(), 1), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.unfreeze_partial_tokens(alice(), 1), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.forced_transfer(alice(), bob(), 1), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.recovery_address(alice(), who, s.alice_id), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.batch_mint(array![who], array![1]), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.batch_burn(array![alice()], array![1]), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.batch_forced_transfer(array![alice()], array![bob()], array![1]), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.batch_set_address_frozen(array![alice()], array![true]), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.batch_freeze_partial_tokens(array![alice()], array![1]), errors::NOT_AGENT);
        prank(s.token, who);
        assert_err(t.batch_unfreeze_partial_tokens(array![alice()], array![1]), errors::NOT_AGENT);
    };
}

#[test]
#[feature("safe_dispatcher")]
fn token_owner_functions_reject_agents_and_strangers() {
    let s = deploy_funded();
    let t = ITokenSafeDispatcher { contract_address: s.token };
    for c in array![attacker(), agent()].span() {
        let who = *c;
        prank(s.token, who);
        assert_err(t.set_name("x"), owner_err());
        prank(s.token, who);
        assert_err(t.set_symbol("x"), owner_err());
        prank(s.token, who);
        assert_err(t.set_onchain_id(who), owner_err());
        prank(s.token, who);
        assert_err(t.set_identity_registry(who), owner_err());
        prank(s.token, who);
        assert_err(t.set_compliance(who), owner_err());
        prank(s.token, who);
        assert_err(IAgentRoleSafeDispatcher { contract_address: s.token }.add_agent(who), owner_err());
        prank(s.token, who);
        assert_err(IAgentRoleSafeDispatcher { contract_address: s.token }.remove_agent(agent()), owner_err());
        prank(s.token, who);
        assert_err(IOwnableSafeDispatcher { contract_address: s.token }.transfer_ownership(who), owner_err());
        prank(s.token, who);
        assert_err(IOwnableSafeDispatcher { contract_address: s.token }.renounce_ownership(), owner_err());
    };
}

#[test]
#[feature("safe_dispatcher")]
fn registry_functions_reject_strangers() {
    let s = deploy_suite();
    let ir = IIdentityRegistrySafeDispatcher { contract_address: s.ir };
    prank(s.ir, attacker());
    assert_err(ir.register_identity(attacker(), s.alice_id, US), errors::NOT_AGENT);
    prank(s.ir, attacker());
    assert_err(ir.batch_register_identity(array![attacker()], array![s.alice_id], array![US]), errors::NOT_AGENT);
    prank(s.ir, attacker());
    assert_err(ir.update_identity(alice(), s.charlie_id), errors::NOT_AGENT);
    prank(s.ir, attacker());
    assert_err(ir.update_country(alice(), JP), errors::NOT_AGENT);
    prank(s.ir, attacker());
    assert_err(ir.delete_identity(alice()), errors::NOT_AGENT);
    prank(s.ir, attacker());
    assert_err(ir.set_identity_registry_storage(attacker()), owner_err());
    prank(s.ir, attacker());
    assert_err(ir.set_claim_topics_registry(attacker()), owner_err());
    prank(s.ir, attacker());
    assert_err(ir.set_trusted_issuers_registry(attacker()), owner_err());

    let irs = IIdentityRegistryStorageSafeDispatcher { contract_address: s.irs };
    prank(s.irs, attacker());
    assert_err(irs.add_identity_to_storage(attacker(), s.alice_id, US), errors::NOT_AGENT);
    prank(s.irs, attacker());
    assert_err(irs.modify_stored_identity(alice(), s.charlie_id), errors::NOT_AGENT);
    prank(s.irs, attacker());
    assert_err(irs.modify_stored_investor_country(alice(), JP), errors::NOT_AGENT);
    prank(s.irs, attacker());
    assert_err(irs.remove_identity_from_storage(alice()), errors::NOT_AGENT);
    prank(s.irs, attacker());
    assert_err(irs.bind_identity_registry(attacker()), owner_err());
    prank(s.irs, attacker());
    assert_err(irs.unbind_identity_registry(s.ir), owner_err());

    let ctr = IClaimTopicsRegistrySafeDispatcher { contract_address: s.ctr };
    prank(s.ctr, attacker());
    assert_err(ctr.add_claim_topic(7), owner_err());
    prank(s.ctr, attacker());
    assert_err(ctr.remove_claim_topic(KYC), owner_err());

    let tir = ITrustedIssuersRegistrySafeDispatcher { contract_address: s.tir };
    prank(s.tir, attacker());
    assert_err(tir.add_trusted_issuer(attacker(), array![KYC]), owner_err());
    prank(s.tir, attacker());
    assert_err(tir.remove_trusted_issuer(s.issuer), owner_err());
    prank(s.tir, attacker());
    assert_err(tir.update_issuer_claim_topics(s.issuer, array![7]), owner_err());
}

#[test]
#[feature("safe_dispatcher")]
fn compliance_and_authority_reject_strangers() {
    let s = deploy_suite();
    let mc = IModularComplianceSafeDispatcher { contract_address: s.mc };
    prank(s.mc, attacker());
    assert_err(mc.add_module(attacker()), owner_err());
    prank(s.mc, attacker());
    assert_err(mc.remove_module(s.test_module), owner_err());
    prank(s.mc, attacker());
    assert_err(mc.call_module_function(selector!("block_module"), array![1].span(), s.test_module), owner_err());
    let ia = ITREXImplementationAuthoritySafeDispatcher { contract_address: s.ia };
    prank(s.ia, attacker());
    assert_err(ia.add_trex_version(v413(), trex_contracts()), owner_err());
    prank(s.ia, attacker());
    assert_err(ia.use_trex_version(v413()), owner_err());
    prank(s.ia, attacker());
    assert_err(ia.set_trex_factory(attacker()), owner_err());
    prank(s.ia, attacker());
    assert_err(ia.set_ia_factory(attacker()), owner_err());
}
