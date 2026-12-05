//! Port of Hardhat `test/unit/token.test.ts`
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IAgentRoleDispatcher, IAgentRoleDispatcherTrait, IAgentRoleSafeDispatcher, IAgentRoleSafeDispatcherTrait, IModularComplianceDispatcher,
    IModularComplianceDispatcherTrait, IOwnableDispatcher, IOwnableDispatcherTrait, IOwnableSafeDispatcher, IOwnableSafeDispatcherTrait,
    ITokenCamelDispatcher, ITokenCamelDispatcherTrait, ITokenDispatcherTrait, ITokenSafeDispatcher, ITokenSafeDispatcherTrait,
};

fn safe(s: Suite) -> ITokenSafeDispatcher { ITokenSafeDispatcher { contract_address: s.token } }

#[test]
fn metadata_and_wiring() {
    let s = deploy_suite();
    let t = token(s);
    assert!(t.name() == "Test Security Token");
    assert!(t.symbol() == "TST");
    assert!(t.decimals() == 0);
    assert!(t.version() == "4.1.3");
    assert!(t.onchain_id() == s.token_identity);
    assert!(t.total_supply() == 0);
    assert!(t.identity_registry() == s.ir);
    assert!(t.compliance() == s.mc);
    assert!(IModularComplianceDispatcher { contract_address: s.mc }.get_token_bound() == s.token);
    assert!(!t.paused());
}

#[test]
#[feature("safe_dispatcher")]
fn owner_updates_token_information() {
    let s = deploy_suite();
    prank(s.token, admin());
    token(s).set_name("Renamed Test Token");
    prank(s.token, admin());
    token(s).set_symbol("RTT");
    prank(s.token, admin());
    token(s).set_onchain_id(zero());
    assert!(token(s).name() == "Renamed Test Token");
    assert!(token(s).symbol() == "RTT");
    assert!(token(s).onchain_id() == zero());
    prank(s.token, agent());
    assert_err(safe(s).set_name("x"), owner_err());
    prank(s.token, admin());
    assert_err(safe(s).set_symbol(""), errors::EMPTY_STRING);
}

#[test]
#[feature("safe_dispatcher")]
fn minting() {
    let s = deploy_suite();
    prank(s.token, agent());
    token(s).mint(alice(), 1000);
    assert!(token(s).balance_of(alice()) == 1000);
    assert!(token(s).total_supply() == 1000);
    prank(s.token, agent());
    assert_err(safe(s).mint(charlie(), 1), errors::NOT_VERIFIED);
    prank(s.token, agent());
    assert_err(safe(s).mint(david(), 1), errors::NOT_VERIFIED);
    prank(s.token, agent());
    assert_err(safe(s).mint(outsider(), 1), errors::NOT_VERIFIED);
    prank(s.token, admin());
    assert_err(safe(s).mint(alice(), 1), errors::NOT_AGENT);
    prank(s.token, alice());
    assert_err(safe(s).mint(alice(), 1), errors::NOT_AGENT);
}

#[test]
fn batch_mint() {
    let s = deploy_suite();
    prank(s.token, agent());
    token(s).batch_mint(array![alice(), bob()], array![10, 20]);
    assert!(token(s).balance_of(alice()) == 10 && token(s).balance_of(bob()) == 20);
    assert!(token(s).total_supply() == 30);
}

#[test]
#[feature("safe_dispatcher")]
fn burning() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).burn(alice(), 100);
    assert!(token(s).balance_of(alice()) == 900);
    assert!(token(s).total_supply() == 1400);
    prank(s.token, agent());
    assert_err(safe(s).burn(bob(), 501), errors::BURN_EXCEEDS_BALANCE);
    prank(s.token, alice());
    assert_err(safe(s).burn(bob(), 1), errors::NOT_AGENT);
}

#[test]
fn burning_into_frozen_tokens_unfreezes_shortfall() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).freeze_partial_tokens(alice(), 900);
    prank(s.token, agent());
    token(s).burn(alice(), 300);
    assert!(token(s).get_frozen_tokens(alice()) == 700);
    assert!(token(s).balance_of(alice()) == 700);
}

#[test]
fn batch_burn() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).batch_burn(array![alice(), bob()], array![1, 2]);
    assert!(token(s).total_supply() == 1497);
}

#[test]
#[feature("safe_dispatcher")]
fn transfers() {
    let s = deploy_funded();
    prank(s.token, alice());
    token(s).transfer(bob(), 300);
    assert!(token(s).balance_of(alice()) == 700 && token(s).balance_of(bob()) == 800);
    assert!(token(s).total_supply() == 1500);
    prank(s.token, alice());
    assert_err(safe(s).transfer(bob(), 701), errors::INSUFFICIENT_BALANCE);
    prank(s.token, alice());
    token(s).batch_transfer(array![bob(), bob()], array![100, 50]);
    assert!(token(s).balance_of(bob()) == 950);
}

#[test]
#[feature("safe_dispatcher")]
fn approvals_and_transfer_from() {
    let s = deploy_funded();
    prank(s.token, alice());
    token(s).approve(charlie(), 100);
    prank(s.token, alice());
    token(s).increase_allowance(charlie(), 50);
    prank(s.token, alice());
    token(s).decrease_allowance(charlie(), 120);
    assert!(token(s).allowance(alice(), charlie()) == 30);
    prank(s.token, alice());
    token(s).approve(charlie(), 400);
    // the spender (Charlie) does not need to be verified
    prank(s.token, charlie());
    token(s).transfer_from(alice(), bob(), 300);
    assert!(token(s).allowance(alice(), charlie()) == 100);
    assert!(token(s).balance_of(alice()) == 700 && token(s).balance_of(bob()) == 800);
    prank(s.token, charlie());
    assert_err(safe(s).transfer_from(alice(), bob(), 101), errors::INSUFFICIENT_ALLOWANCE);
    prank(s.token, charlie());
    assert_err(safe(s).transfer_from(alice(), charlie(), 10), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, alice());
    assert_err(safe(s).approve(zero(), 1), errors::APPROVE_TO_ZERO);
    prank(s.token, alice());
    assert_err(safe(s).decrease_allowance(charlie(), 101), errors::ALLOWANCE_BELOW_ZERO);
}

#[test]
fn camel_case_entry_points() {
    let s = deploy_funded();
    let camel = ITokenCamelDispatcher { contract_address: s.token };
    assert!(camel.totalSupply() == 1500);
    assert!(camel.balanceOf(alice()) == 1000);
    prank(s.token, alice());
    token(s).approve(bob(), 5);
    prank(s.token, bob());
    camel.transferFrom(alice(), bob(), 5);
    assert!(camel.balanceOf(bob()) == 505);
}

#[test]
fn balances_sum_to_supply() {
    let s = deploy_funded();
    let t = token(s);
    let sum = || t.balance_of(alice()) + t.balance_of(bob());
    assert!(sum() == t.total_supply());
    prank(s.token, alice());
    t.transfer(bob(), 123);
    assert!(sum() == t.total_supply());
    prank(s.token, agent());
    t.burn(bob(), 23);
    prank(s.token, agent());
    t.mint(alice(), 77);
    assert!(sum() == t.total_supply() && t.total_supply() == 1554);
}

#[test]
#[feature("safe_dispatcher")]
fn ownership_and_agents() {
    let s = deploy_suite();
    let roles = IAgentRoleDispatcher { contract_address: s.token };
    let safe_roles = IAgentRoleSafeDispatcher { contract_address: s.token };
    assert!(IOwnableDispatcher { contract_address: s.token }.owner() == admin());
    assert!(roles.is_agent(agent()) && !roles.is_agent(admin()));
    prank(s.token, admin());
    roles.add_agent(bob());
    assert!(roles.is_agent(bob()));
    prank(s.token, admin());
    assert_err(safe_roles.add_agent(bob()), errors::ALREADY_AGENT);
    prank(s.token, admin());
    roles.remove_agent(bob());
    prank(s.token, admin());
    assert_err(safe_roles.remove_agent(bob()), errors::NOT_AN_AGENT);
    prank(s.token, agent());
    assert_err(safe_roles.add_agent(agent()), owner_err());
    prank(s.token, agent());
    assert_err(IOwnableSafeDispatcher { contract_address: s.token }.transfer_ownership(agent()), owner_err());
    prank(s.token, admin());
    IOwnableDispatcher { contract_address: s.token }.transfer_ownership(bob());
    prank(s.token, bob());
    token(s).set_name("New Owner Name");
    assert!(token(s).name() == "New Owner Name");
    prank(s.token, admin());
    assert_err(safe(s).set_name("x"), owner_err());
}
