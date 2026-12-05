//! Port of Hardhat `test/security/adversarial.test.ts` + property tests (snforge fuzzer).
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IComplianceSafeDispatcher, IComplianceSafeDispatcherTrait, IERC734Dispatcher, IERC734DispatcherTrait, IERC734SafeDispatcher,
    IERC734SafeDispatcherTrait, IERC735Dispatcher, IERC735DispatcherTrait, IERC735SafeDispatcher, IERC735SafeDispatcherTrait, IIdentityRegistryDispatcherTrait,
    ITokenDispatcherTrait, ITokenSafeDispatcher, ITokenSafeDispatcherTrait,
};
use trex::utils::contract_key;

fn tsafe(s: Suite) -> ITokenSafeDispatcher { ITokenSafeDispatcher { contract_address: s.token } }

#[test]
#[feature("safe_dispatcher")]
fn unverified_wallets_cannot_receive_by_any_path() {
    let s = deploy_funded();
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(attacker(), 1), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, alice());
    token(s).approve(attacker(), 100);
    prank(s.token, attacker());
    assert_err(tsafe(s).transfer_from(alice(), attacker(), 1), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, alice());
    assert_err(tsafe(s).batch_transfer(array![bob(), attacker()], array![1, 1]), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, agent());
    assert_err(tsafe(s).forced_transfer(alice(), attacker(), 1), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, agent());
    assert_err(tsafe(s).mint(attacker(), 1), errors::NOT_VERIFIED);
    assert!(token(s).balance_of(attacker()) == 0);
}

#[test]
#[feature("safe_dispatcher")]
fn attacker_cannot_register_with_victims_identity_or_self_verify() {
    let s = deploy_funded();
    // attacker deploys own identity and self-issues a KYC claim: not from a trusted issuer
    let evil = deploy_identity(attacker(), s.oid_ia);
    prank(evil, attacker());
    IERC735Dispatcher { contract_address: evil }.add_claim(KYC, 1, evil, "", "KYC=PASSED", "");
    prank(s.ir, agent());
    ir(s).register_identity(attacker(), evil, US);
    assert!(!ir(s).is_verified(attacker()));
    // attacker copies Alice's valid claim into own identity: bound to Alice's identity, rejected
    let ids = IERC735Dispatcher { contract_address: s.alice_id }.get_claim_ids_by_topic(KYC);
    let (_, _, _, sig, data, _) = IERC735Dispatcher { contract_address: s.alice_id }.get_claim(*ids.at(0));
    prank(evil, attacker());
    let r = IERC735SafeDispatcher { contract_address: evil }.add_claim(KYC, 1, s.issuer, sig, data, "");
    assert_err(r, errors::INVALID_CLAIM);
    // attacker cannot add himself as key on Alice's identity
    prank(s.alice_id, attacker());
    let r = IERC734SafeDispatcher { contract_address: s.alice_id }.add_key(contract_key(attacker()), 1, 1);
    assert_err(r, errors::NOT_MANAGER);
}

#[test]
#[feature("safe_dispatcher")]
fn spoofed_compliance_hooks_and_double_spend() {
    let s = deploy_funded();
    let c = IComplianceSafeDispatcher { contract_address: s.mc };
    prank(s.mc, attacker());
    assert_err(c.transferred(alice(), attacker(), 1000), errors::NOT_BOUND_TOKEN);
    prank(s.token, alice());
    token(s).approve(charlie(), 600);
    prank(s.token, alice());
    token(s).transfer(bob(), 500);
    // allowance exceeds remaining balance -> cannot overdraw
    prank(s.token, charlie());
    assert_err(tsafe(s).transfer_from(alice(), bob(), 600), errors::INSUFFICIENT_BALANCE);
    assert!(token(s).total_supply() == 1500);
}

#[test]
#[feature("safe_dispatcher")]
fn frozen_tokens_cannot_be_spent_via_allowance() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).freeze_partial_tokens(alice(), 1000);
    prank(s.token, alice());
    token(s).approve(bob(), 1000);
    prank(s.token, bob());
    assert_err(tsafe(s).transfer_from(alice(), bob(), 1), errors::INSUFFICIENT_BALANCE);
}

#[test]
fn self_transfer_keeps_balance() {
    let s = deploy_funded();
    prank(s.token, alice());
    token(s).transfer(alice(), 400);
    assert!(token(s).balance_of(alice()) == 1000);
}

#[test]
#[feature("safe_dispatcher")]
fn zero_value_transfer_rejected_by_compliance() {
    let s = deploy_funded();
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 0), errors::NO_VALUE_TRANSFER);
}

#[test]
#[feature("safe_dispatcher")]
fn recovery_cannot_hijack_with_unrelated_key() {
    let s = deploy_funded();
    // attacker gets a management key on HIS identity, then asks to recover Alice into his wallet using Alice's ONCHAINID
    prank(s.token, agent());
    assert_err(tsafe(s).recovery_address(alice(), attacker(), s.alice_id), errors::RECOVERY_NOT_POSSIBLE);
    // after Alice herself authorises the new wallet, recovery works
    prank(s.alice_id, alice());
    IERC734Dispatcher { contract_address: s.alice_id }.add_key(contract_key(alice_new()), 1, 1);
    prank(s.token, agent());
    token(s).recovery_address(alice(), alice_new(), s.alice_id);
    assert!(token(s).balance_of(alice_new()) == 1000);
}

#[test]
#[fuzzer(runs: 12)]
fn fuzz_transfers_conserve_supply(a: u16, b: u16) {
    let s = deploy_funded();
    let x: u256 = (a % 1000).into() + 1;
    let y: u256 = (b % 500).into() + 1;
    prank(s.token, alice());
    token(s).transfer(bob(), x);
    prank(s.token, bob());
    token(s).transfer(alice(), y);
    assert!(token(s).balance_of(alice()) + token(s).balance_of(bob()) == token(s).total_supply());
    assert!(token(s).total_supply() == 1500);
    assert!(token(s).balance_of(alice()) == 1000 - x + y);
}

#[test]
#[fuzzer(runs: 12)]
#[feature("safe_dispatcher")]
fn fuzz_free_balance_bound(frozen: u16, amount: u16) {
    let s = deploy_funded();
    let f: u256 = (frozen % 1001).into();
    let a: u256 = (amount % 1001).into() + 1;
    prank(s.token, agent());
    token(s).freeze_partial_tokens(alice(), f);
    prank(s.token, alice());
    let r = tsafe(s).transfer(bob(), a);
    if a <= 1000 - f {
        assert!(r.is_ok());
        assert!(token(s).balance_of(alice()) == 1000 - a);
    } else {
        assert_err(r, errors::INSUFFICIENT_BALANCE);
        assert!(token(s).balance_of(alice()) == 1000);
    }
}

#[test]
#[fuzzer(runs: 12)]
fn fuzz_mint_burn_accounting(m: u32, b: u32) {
    let s = deploy_funded();
    let mint_amt: u256 = (m % 1_000_000).into() + 1;
    prank(s.token, agent());
    token(s).mint(bob(), mint_amt);
    let burn_amt: u256 = (b.into() % (mint_amt + 500)) + 1;
    prank(s.token, agent());
    token(s).burn(bob(), burn_amt);
    assert!(token(s).total_supply() == 1500 + mint_amt - burn_amt);
    assert!(token(s).balance_of(bob()) == 500 + mint_amt - burn_amt);
}
