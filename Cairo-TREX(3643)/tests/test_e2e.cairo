//! Port of Hardhat `test/e2e/lifecycle.test.ts`: a complete issuance lifecycle on one suite (dummy data):
//! onboarding -> issuance -> secondary trading -> compliance change -> KYC expiry -> lost wallet -> redemption.
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IClaimIssuerDispatcher, IClaimIssuerDispatcherTrait, IERC734Dispatcher, IERC734DispatcherTrait, IERC735Dispatcher,
    IERC735DispatcherTrait, IIdentityRegistryDispatcherTrait, IModularComplianceDispatcher, IModularComplianceDispatcherTrait,
    ITokenDispatcherTrait, ITokenSafeDispatcher, ITokenSafeDispatcherTrait,
};
use trex::utils::contract_key;

#[test]
#[feature("safe_dispatcher")]
fn full_issuance_lifecycle() {
    let s = deploy_suite();
    let t = token(s);
    let ts = ITokenSafeDispatcher { contract_address: s.token };
    // 1. onboarding: Charlie gets KYC, becomes eligible
    assert!(!ir(s).is_verified(charlie()));
    verify_charlie(s);
    assert!(ir(s).is_verified(charlie()));
    // 2. primary issuance
    prank(s.token, agent());
    t.batch_mint(array![alice(), bob(), charlie()], array![1000, 500, 250]);
    assert!(t.total_supply() == 1750);
    // 3. secondary trading, incl. allowance-based settlement
    prank(s.token, alice());
    t.transfer(bob(), 100);
    prank(s.token, charlie());
    t.approve(alice(), 50);
    prank(s.token, alice());
    t.transfer_from(charlie(), bob(), 50);
    assert!(t.balance_of(bob()) == 650 && t.balance_of(charlie()) == 200);
    // 4. issuer plugs in an extra compliance module mid-life and uses it to halt trading, then removes it
    let m = deploy("TestModule", array![]);
    prank(s.mc, admin());
    IModularComplianceDispatcher { contract_address: s.mc }.add_module(m);
    prank(s.mc, admin());
    IModularComplianceDispatcher { contract_address: s.mc }.call_module_function(selector!("block_module"), array![1].span(), m);
    prank(s.token, alice());
    assert_err(ts.transfer(bob(), 1), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.mc, admin());
    IModularComplianceDispatcher { contract_address: s.mc }.remove_module(m);
    // 5. Charlie's KYC is revoked: he keeps tokens, but cannot receive more
    let ids = IERC735Dispatcher { contract_address: s.charlie_id }.get_claim_ids_by_topic(KYC);
    prank(s.issuer, kyc_provider());
    IClaimIssuerDispatcher { contract_address: s.issuer }.revoke_claim(*ids.at(0), s.charlie_id);
    prank(s.token, alice());
    assert_err(ts.transfer(charlie(), 1), errors::TRANSFER_NOT_POSSIBLE);
    // he can still send to verified holders
    prank(s.token, charlie());
    t.transfer(alice(), 100);
    // 6. regulator freeze + forced transfer (court order)
    prank(s.token, agent());
    t.set_address_frozen(charlie(), true);
    prank(s.token, charlie());
    assert_err(ts.transfer(alice(), 1), errors::WALLET_FROZEN);
    prank(s.token, agent());
    t.forced_transfer(charlie(), alice(), 100);
    assert!(t.balance_of(charlie()) == 0);
    // 7. Bob loses his wallet; recovery to a new wallet after he authorises it on his ONCHAINID
    prank(s.bob_id, bob());
    IERC734Dispatcher { contract_address: s.bob_id }.add_key(contract_key(alice_new()), 1, 1);
    prank(s.token, agent());
    t.recovery_address(bob(), alice_new(), s.bob_id);
    assert!(t.balance_of(alice_new()) == 650 && !ir(s).contains(bob()));
    assert!(ir(s).is_verified(alice_new()));
    // 8. maturity: pause, redeem (burn) everything
    prank(s.token, agent());
    t.pause();
    let alice_balance = t.balance_of(alice());
    prank(s.token, agent());
    t.batch_burn(array![alice(), alice_new()], array![alice_balance, 650]);
    assert!(t.total_supply() == 0);
}
