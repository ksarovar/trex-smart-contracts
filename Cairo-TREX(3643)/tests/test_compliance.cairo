//! Port of Hardhat `test/unit/compliance.test.ts` + `modules.test.ts`: ModularCompliance, TestModule, ExampleMaxHoldersModule.
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IComplianceDispatcher, IComplianceDispatcherTrait, IComplianceSafeDispatcher, IComplianceSafeDispatcherTrait, IMaxHoldersModuleDispatcher,
    IMaxHoldersModuleDispatcherTrait, IModularComplianceDispatcher, IModularComplianceDispatcherTrait, IModularComplianceSafeDispatcher,
    IModularComplianceSafeDispatcherTrait, IModuleDispatcher, IModuleDispatcherTrait, IModuleSafeDispatcher, IModuleSafeDispatcherTrait,
    ITestModuleSafeDispatcher, ITestModuleSafeDispatcherTrait, ITokenDispatcherTrait, ITokenSafeDispatcher, ITokenSafeDispatcherTrait,
};

fn mc(s: Suite) -> IModularComplianceDispatcher { IModularComplianceDispatcher { contract_address: s.mc } }
fn mc_safe(s: Suite) -> IModularComplianceSafeDispatcher { IModularComplianceSafeDispatcher { contract_address: s.mc } }
fn tsafe(s: Suite) -> ITokenSafeDispatcher { ITokenSafeDispatcher { contract_address: s.token } }

fn block(s: Suite, blocked: bool) {
    prank(s.mc, admin());
    mc(s).call_module_function(selector!("block_module"), array![blocked.into()].span(), s.test_module);
}

#[test]
fn module_wiring() {
    let s = deploy_suite();
    assert!(mc(s).get_modules() == array![s.test_module]);
    assert!(mc(s).is_module_bound(s.test_module));
    let m = IModuleDispatcher { contract_address: s.test_module };
    assert!(m.is_compliance_bound(s.mc));
    assert!(m.is_plug_and_play() && m.can_compliance_bind(s.mc));
    assert!(m.name() == "TestModule");
}

#[test]
#[feature("safe_dispatcher")]
fn blocking_module_stops_transfers_and_mints() {
    let s = deploy_funded();
    block(s, true);
    assert!(!IComplianceDispatcher { contract_address: s.mc }.can_transfer(alice(), bob(), 1));
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 1), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, agent());
    assert_err(tsafe(s).mint(alice(), 1), errors::COMPLIANCE_NOT_FOLLOWED);
    // forced transfers bypass compliance checks (only identity is checked)
    prank(s.token, agent());
    token(s).forced_transfer(alice(), bob(), 1);
    block(s, false);
    prank(s.token, alice());
    token(s).transfer(bob(), 1);
}

#[test]
#[feature("safe_dispatcher")]
fn module_management() {
    let s = deploy_suite();
    prank(s.mc, admin());
    assert_err(mc_safe(s).add_module(s.test_module), errors::MODULE_ALREADY_BOUND);
    prank(s.mc, agent());
    assert_err(mc_safe(s).add_module(outsider()), owner_err());
    prank(s.mc, admin());
    assert_err(mc_safe(s).add_module(zero()), errors::ZERO_ADDRESS);
    prank(s.mc, admin());
    mc(s).remove_module(s.test_module);
    assert!(mc(s).get_modules().len() == 0);
    assert!(!IModuleDispatcher { contract_address: s.test_module }.is_compliance_bound(s.mc));
    prank(s.mc, admin());
    assert_err(mc_safe(s).remove_module(s.test_module), errors::MODULE_NOT_BOUND);
    prank(s.mc, admin());
    assert_err(mc_safe(s).call_module_function(selector!("block_module"), array![1].span(), s.test_module), errors::CALL_ONLY_BOUND_MODULE);
}

#[test]
#[feature("safe_dispatcher")]
fn module_limit_25() {
    let s = deploy_suite();
    let mut i: u32 = 0;
    while i < 24 {
        let m = deploy("TestModule", array![]);
        prank(s.mc, admin());
        mc(s).add_module(m);
        i += 1;
    }
    assert!(mc(s).get_modules().len() == 25);
    let extra = deploy("TestModule", array![]);
    prank(s.mc, admin());
    assert_err(mc_safe(s).add_module(extra), errors::TOO_MANY_MODULES);
}

#[test]
#[feature("safe_dispatcher")]
fn hooks_only_from_bound_token() {
    let s = deploy_funded();
    let c = IComplianceSafeDispatcher { contract_address: s.mc };
    prank(s.mc, attacker());
    assert_err(c.transferred(alice(), attacker(), 1), errors::NOT_BOUND_TOKEN);
    prank(s.mc, attacker());
    assert_err(c.created(attacker(), 1), errors::NOT_BOUND_TOKEN);
    prank(s.mc, attacker());
    assert_err(c.destroyed(alice(), 1), errors::NOT_BOUND_TOKEN);
    prank(s.mc, attacker());
    assert_err(c.bind_token(attacker()), errors::ONLY_OWNER_OR_TOKEN);
    prank(s.mc, attacker());
    assert_err(c.unbind_token(s.token), errors::ONLY_OWNER_OR_TOKEN);
    prank(s.mc, s.token);
    assert_err(c.transferred(alice(), bob(), 0), errors::NO_VALUE_TRANSFER);
}

#[test]
#[feature("safe_dispatcher")]
fn module_calls_only_through_compliance() {
    let s = deploy_suite();
    let tm = ITestModuleSafeDispatcher { contract_address: s.test_module };
    prank(s.test_module, attacker());
    assert_err(tm.block_module(true), errors::ONLY_BOUND_COMPLIANCE);
    let m = IModuleSafeDispatcher { contract_address: s.test_module };
    prank(s.test_module, attacker());
    assert_err(m.module_transfer_action(alice(), bob(), 1), errors::ONLY_BOUND_COMPLIANCE);
    prank(s.test_module, attacker());
    assert_err(m.bind_compliance(outsider()), errors::ONLY_COMPLIANCE);
    prank(s.test_module, s.mc);
    assert_err(m.bind_compliance(s.mc), errors::COMPLIANCE_ALREADY_BOUND);
    prank(s.mc, admin());
    mc(s).call_module_function(selector!("do_something"), array![42, 0].span(), s.test_module);
}

#[test]
#[feature("safe_dispatcher")]
fn compliance_rebinding() {
    let s = deploy_funded();
    let mc2 = deploy("ModularCompliance", array![admin().into(), s.ia.into()]);
    prank(s.token, admin());
    token(s).set_compliance(mc2);
    assert!(token(s).compliance() == mc2);
    assert!(mc(s).get_token_bound() == zero());
    assert!(IModularComplianceDispatcher { contract_address: mc2 }.get_token_bound() == s.token);
    prank(s.token, alice());
    token(s).transfer(bob(), 1);
    prank(s.token, agent());
    let r = tsafe(s).set_compliance(s.mc);
    assert_err(r, owner_err());
}

fn deploy_max_holders(s: Suite, limit: u256) -> starknet::ContractAddress {
    let m = deploy("ExampleMaxHoldersModule", array![]);
    prank(s.mc, admin());
    mc(s).add_module(m);
    prank(s.mc, admin());
    mc(s).call_module_function(selector!("set_holder_limit"), array![limit.low.into(), limit.high.into()].span(), m);
    m
}

#[test]
#[feature("safe_dispatcher")]
fn max_holders_module() {
    let s = deploy_suite();
    let m = deploy_max_holders(s, 2);
    let mh = IMaxHoldersModuleDispatcher { contract_address: m };
    assert!(mh.get_holder_limit(s.mc) == 2);
    assert!(IModuleDispatcher { contract_address: m }.name() == "ExampleMaxHoldersModule");
    assert!(!IModuleDispatcher { contract_address: m }.is_plug_and_play());
    prank(s.token, agent());
    token(s).mint(alice(), 100);
    prank(s.token, agent());
    token(s).mint(bob(), 100);
    assert!(mh.get_holder_count(s.mc) == 2);
    verify_charlie(s);
    prank(s.token, agent());
    assert_err(tsafe(s).mint(charlie(), 1), errors::COMPLIANCE_NOT_FOLLOWED);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(charlie(), 1), errors::TRANSFER_NOT_POSSIBLE);
    // moving to an existing holder is fine
    prank(s.token, alice());
    token(s).transfer(bob(), 100);
    assert!(mh.get_holder_count(s.mc) == 1);
    prank(s.token, bob());
    token(s).transfer(charlie(), 10);
    assert!(mh.get_holder_count(s.mc) == 2);
    prank(s.token, agent());
    token(s).burn(charlie(), 10);
    assert!(mh.get_holder_count(s.mc) == 1);
}

#[test]
#[feature("safe_dispatcher")]
fn max_holders_cannot_bind_after_issuance() {
    let s = deploy_funded();
    let m = deploy("ExampleMaxHoldersModule", array![]);
    assert!(!IModuleDispatcher { contract_address: m }.can_compliance_bind(s.mc));
    prank(s.mc, admin());
    assert_err(mc_safe(s).add_module(m), errors::CANNOT_BIND);
}
