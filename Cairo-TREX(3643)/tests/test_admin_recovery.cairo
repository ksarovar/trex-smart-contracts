//! Port of Hardhat `test/unit/admin.test.ts` + `recovery.test.ts`: pause, freeze, forced transfer, wallet recovery.
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IERC734Dispatcher, IERC734DispatcherTrait, IIdentityRegistryDispatcherTrait, ITokenDispatcherTrait, ITokenSafeDispatcher,
    ITokenSafeDispatcherTrait,
};
use trex::utils::contract_key;

fn safe(s: Suite) -> ITokenSafeDispatcher { ITokenSafeDispatcher { contract_address: s.token } }

#[test]
#[feature("safe_dispatcher")]
fn pause_blocks_transfers_not_agent_ops() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).pause();
    assert!(token(s).paused());
    prank(s.token, alice());
    assert_err(safe(s).transfer(bob(), 1), errors::PAUSED);
    prank(s.token, agent());
    assert_err(safe(s).pause(), errors::PAUSED);
    // agent operations still work while paused
    prank(s.token, agent());
    token(s).mint(alice(), 1);
    prank(s.token, agent());
    token(s).forced_transfer(alice(), bob(), 1);
    prank(s.token, alice());
    assert_err(safe(s).unpause(), errors::NOT_AGENT);
    prank(s.token, agent());
    token(s).unpause();
    prank(s.token, agent());
    assert_err(safe(s).unpause(), errors::NOT_PAUSED);
    prank(s.token, alice());
    token(s).transfer(bob(), 1);
}

#[test]
#[feature("safe_dispatcher")]
fn wallet_freeze() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).set_address_frozen(alice(), true);
    assert!(token(s).is_frozen(alice()));
    prank(s.token, alice());
    assert_err(safe(s).transfer(bob(), 1), errors::WALLET_FROZEN);
    prank(s.token, bob());
    assert_err(safe(s).transfer(alice(), 1), errors::WALLET_FROZEN);
    prank(s.token, agent());
    token(s).set_address_frozen(alice(), false);
    prank(s.token, alice());
    token(s).transfer(bob(), 1);
    prank(s.token, agent());
    token(s).batch_set_address_frozen(array![alice(), bob()], array![true, true]);
    assert!(token(s).is_frozen(alice()) && token(s).is_frozen(bob()));
    prank(s.token, alice());
    assert_err(safe(s).set_address_frozen(bob(), false), errors::NOT_AGENT);
}

#[test]
#[feature("safe_dispatcher")]
fn partial_freeze() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).freeze_partial_tokens(alice(), 600);
    assert!(token(s).get_frozen_tokens(alice()) == 600);
    prank(s.token, alice());
    assert_err(safe(s).transfer(bob(), 401), errors::INSUFFICIENT_BALANCE);
    prank(s.token, alice());
    token(s).transfer(bob(), 400);
    prank(s.token, agent());
    assert_err(safe(s).freeze_partial_tokens(alice(), 1), errors::FREEZE_EXCEEDS_BALANCE);
    prank(s.token, agent());
    assert_err(safe(s).unfreeze_partial_tokens(alice(), 601), errors::UNFREEZE_EXCEEDS_FROZEN);
    prank(s.token, agent());
    token(s).unfreeze_partial_tokens(alice(), 600);
    assert!(token(s).get_frozen_tokens(alice()) == 0);
    prank(s.token, agent());
    token(s).batch_freeze_partial_tokens(array![alice(), bob()], array![10, 20]);
    prank(s.token, agent());
    token(s).batch_unfreeze_partial_tokens(array![alice(), bob()], array![5, 5]);
    assert!(token(s).get_frozen_tokens(alice()) == 5 && token(s).get_frozen_tokens(bob()) == 15);
}

#[test]
#[feature("safe_dispatcher")]
fn forced_transfer() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).freeze_partial_tokens(alice(), 900);
    prank(s.token, agent());
    // forced transfer can move frozen tokens (they are unfrozen as needed)
    token(s).forced_transfer(alice(), bob(), 500);
    assert!(token(s).balance_of(alice()) == 500 && token(s).get_frozen_tokens(alice()) == 500);
    prank(s.token, agent());
    assert_err(safe(s).forced_transfer(alice(), charlie(), 1), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, agent());
    assert_err(safe(s).forced_transfer(alice(), bob(), 501), errors::SENDER_BALANCE_TOO_LOW);
    prank(s.token, alice());
    assert_err(safe(s).forced_transfer(bob(), alice(), 1), errors::NOT_AGENT);
    prank(s.token, agent());
    token(s).batch_forced_transfer(array![alice(), bob()], array![bob(), alice()], array![100, 100]);
    assert!(token(s).balance_of(alice()) == 500);
}

#[test]
#[feature("safe_dispatcher")]
fn batch_length_mismatch() {
    let s = deploy_funded();
    prank(s.token, agent());
    assert_err(safe(s).batch_mint(array![alice()], array![1, 2]), errors::LENGTH_MISMATCH);
    prank(s.token, agent());
    assert_err(safe(s).batch_forced_transfer(array![alice()], array![bob(), bob()], array![1]), errors::LENGTH_MISMATCH);
    prank(s.token, alice());
    assert_err(safe(s).batch_transfer(array![bob()], array![]), errors::LENGTH_MISMATCH);
}

fn add_management_key(identity: starknet::ContractAddress, holder: starknet::ContractAddress, wallet: starknet::ContractAddress) {
    prank(identity, holder);
    IERC734Dispatcher { contract_address: identity }.add_key(contract_key(wallet), 1, 1);
}

#[test]
fn wallet_recovery_moves_balance_freeze_and_identity() {
    let s = deploy_funded();
    prank(s.token, agent());
    token(s).freeze_partial_tokens(alice(), 200);
    prank(s.token, agent());
    token(s).set_address_frozen(alice(), true);
    add_management_key(s.alice_id, alice(), alice_new());
    prank(s.token, agent());
    assert!(token(s).recovery_address(alice(), alice_new(), s.alice_id));
    assert!(token(s).balance_of(alice()) == 0);
    assert!(token(s).balance_of(alice_new()) == 1000);
    assert!(token(s).get_frozen_tokens(alice_new()) == 200);
    assert!(token(s).is_frozen(alice_new()));
    assert!(!ir(s).contains(alice()));
    assert!(ir(s).identity(alice_new()) == s.alice_id);
    assert!(ir(s).investor_country(alice_new()) == US);
    assert!(token(s).total_supply() == 1500);
}

#[test]
#[feature("safe_dispatcher")]
fn recovery_requires_key_and_balance() {
    let s = deploy_funded();
    prank(s.token, agent());
    assert_err(safe(s).recovery_address(alice(), alice_new(), s.alice_id), errors::RECOVERY_NOT_POSSIBLE);
    prank(s.token, agent());
    assert_err(safe(s).recovery_address(charlie(), alice_new(), s.charlie_id), errors::NO_TOKENS_TO_RECOVER);
    add_management_key(s.alice_id, alice(), alice_new());
    prank(s.token, alice());
    assert_err(safe(s).recovery_address(alice(), alice_new(), s.alice_id), errors::NOT_AGENT);
    // attacker's own identity cannot be used to steal Alice's tokens
    let evil_id = deploy_identity(attacker(), s.oid_ia);
    prank(s.token, agent());
    assert_err(safe(s).recovery_address(alice(), alice_new(), evil_id), errors::RECOVERY_NOT_POSSIBLE);
}
