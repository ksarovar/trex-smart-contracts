//! Port of Hardhat `test/unit/legacy-compliance.test.ts`: the 8 legacy (pre-modular) T-REX compliance contracts,
//! each bound directly to the token with `set_compliance`.
use crate::helpers::*;
use snforge_std::start_cheat_block_timestamp_global;
use starknet::ContractAddress;
use trex::errors;
use trex::interfaces::{
    IApproveTransferDispatcher, IApproveTransferDispatcherTrait, IApproveTransferSafeDispatcher, IApproveTransferSafeDispatcherTrait,
    IBasicComplianceDispatcher, IBasicComplianceDispatcherTrait, IBasicComplianceSafeDispatcher, IBasicComplianceSafeDispatcherTrait,
    IComplianceDispatcher, IComplianceDispatcherTrait, ICountryRestrictionsDispatcher, ICountryRestrictionsDispatcherTrait,
    ICountryRestrictionsSafeDispatcher, ICountryRestrictionsSafeDispatcherTrait, ICountryWhitelistingDispatcher,
    ICountryWhitelistingDispatcherTrait, ICountryWhitelistingSafeDispatcher, ICountryWhitelistingSafeDispatcherTrait,
    IDayMonthLimitsDispatcher, IDayMonthLimitsDispatcherTrait, IExchangeMonthlyLimitsDispatcher, IExchangeMonthlyLimitsDispatcherTrait,
    IExchangeMonthlyLimitsSafeDispatcher, IExchangeMonthlyLimitsSafeDispatcherTrait, IMaxBalanceDispatcher, IMaxBalanceDispatcherTrait,
    ISupplyLimitDispatcher, ISupplyLimitDispatcherTrait, ITokenDispatcherTrait, ITokenSafeDispatcher, ITokenSafeDispatcherTrait,
};

const DAY: u64 = 86400;
const MONTH: u64 = 2592000;

fn bind_legacy(s: Suite, name: ByteArray) -> ContractAddress {
    let c = deploy(name, array![admin().into()]);
    prank(s.token, admin());
    token(s).set_compliance(c);
    c
}

fn tsafe(s: Suite) -> ITokenSafeDispatcher { ITokenSafeDispatcher { contract_address: s.token } }

#[test]
#[feature("safe_dispatcher")]
fn default_compliance_and_basic_component() {
    let s = deploy_funded();
    let c = bind_legacy(s, "DefaultCompliance");
    let b = IBasicComplianceDispatcher { contract_address: c };
    assert!(b.token_bound() == s.token && b.is_token_bound(s.token));
    assert!(IComplianceDispatcher { contract_address: c }.can_transfer(alice(), bob(), 1));
    prank(s.token, alice());
    token(s).transfer(bob(), 10);
    prank(c, admin());
    b.add_token_agent(charlie());
    assert!(b.is_token_agent(charlie()));
    let bs = IBasicComplianceSafeDispatcher { contract_address: c };
    prank(c, admin());
    assert_err(bs.add_token_agent(charlie()), errors::AGENT_REGISTERED);
    prank(c, alice());
    assert_err(bs.add_token_agent(alice()), owner_err());
    prank(c, admin());
    b.remove_token_agent(charlie());
    prank(c, admin());
    assert_err(bs.remove_token_agent(charlie()), errors::AGENT_NOT_REGISTERED);
}

#[test]
#[feature("safe_dispatcher")]
fn country_restrictions() {
    let s = deploy_funded();
    let c = bind_legacy(s, "CountryRestrictionsCompliance");
    let cr = ICountryRestrictionsDispatcher { contract_address: c };
    let crs = ICountryRestrictionsSafeDispatcher { contract_address: c };
    prank(c, admin());
    cr.add_country_restriction(GB);
    assert!(cr.is_country_restricted(GB));
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 1), errors::TRANSFER_NOT_POSSIBLE); // Bob is in GB
    prank(c, admin());
    assert_err(crs.add_country_restriction(GB), errors::COUNTRY_RESTRICTED);
    prank(c, agent());
    assert_err(crs.add_country_restriction(US), owner_err());
    prank(c, admin());
    cr.remove_country_restriction(GB);
    prank(c, admin());
    assert_err(crs.remove_country_restriction(GB), errors::COUNTRY_NOT_RESTRICTED);
    prank(s.token, alice());
    token(s).transfer(bob(), 1);
    prank(c, admin());
    cr.batch_restrict_countries(array![DE, FR]);
    assert!(cr.is_country_restricted(DE) && cr.is_country_restricted(FR));
    prank(c, admin());
    cr.batch_unrestrict_countries(array![DE, FR]);
    assert!(!cr.is_country_restricted(DE));
}

#[test]
#[feature("safe_dispatcher")]
fn country_whitelisting() {
    let s = deploy_funded();
    let c = bind_legacy(s, "CountryWhitelistingCompliance");
    let cw = ICountryWhitelistingDispatcher { contract_address: c };
    let cws = ICountryWhitelistingSafeDispatcher { contract_address: c };
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 1), errors::TRANSFER_NOT_POSSIBLE);
    prank(c, admin());
    cw.whitelist_country(GB);
    assert!(cw.is_country_whitelisted(GB));
    prank(s.token, alice());
    token(s).transfer(bob(), 1);
    prank(c, admin());
    assert_err(cws.whitelist_country(GB), errors::COUNTRY_WHITELISTED);
    prank(c, admin());
    cw.un_whitelist_country(GB);
    prank(c, admin());
    assert_err(cws.un_whitelist_country(GB), errors::COUNTRY_NOT_WHITELISTED);
    prank(c, admin());
    cw.batch_whitelist_countries(array![US, GB]);
    prank(c, admin());
    cw.batch_un_whitelist_countries(array![US]);
    assert!(!cw.is_country_whitelisted(US) && cw.is_country_whitelisted(GB));
}

#[test]
#[feature("safe_dispatcher")]
fn max_balance() {
    let s = deploy_suite();
    let c = bind_legacy(s, "MaxBalanceCompliance");
    let mb = IMaxBalanceDispatcher { contract_address: c };
    prank(c, admin());
    mb.set_max_balance(1000);
    assert!(mb.max_balance() == 1000);
    prank(s.token, agent());
    token(s).mint(alice(), 1000);
    prank(s.token, agent());
    token(s).mint(bob(), 600);
    assert!(mb.id_balance(s.alice_id) == 1000);
    prank(s.token, agent());
    assert_err(tsafe(s).mint(alice(), 1), errors::COMPLIANCE_NOT_FOLLOWED);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 401), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, alice());
    token(s).transfer(bob(), 400);
    assert!(mb.id_balance(s.bob_id) == 1000 && mb.id_balance(s.alice_id) == 600);
    prank(s.token, agent());
    token(s).burn(bob(), 100);
    assert!(mb.id_balance(s.bob_id) == 900);
}

#[test]
#[feature("safe_dispatcher")]
fn supply_limit() {
    let s = deploy_suite();
    let c = bind_legacy(s, "SupplyLimitCompliance");
    let sl = ISupplyLimitDispatcher { contract_address: c };
    prank(c, admin());
    sl.set_supply_limit(1500);
    assert!(sl.supply_limit() == 1500);
    prank(s.token, agent());
    token(s).mint(alice(), 1000);
    prank(s.token, agent());
    token(s).mint(bob(), 500);
    prank(s.token, agent());
    assert_err(tsafe(s).mint(alice(), 1), errors::CANNOT_MINT_MORE);
    prank(s.token, agent());
    token(s).burn(bob(), 10);
    prank(s.token, agent());
    token(s).mint(alice(), 10);
    assert!(token(s).total_supply() == 1500);
}

#[test]
#[feature("safe_dispatcher")]
fn approve_transfer() {
    let s = deploy_funded();
    let c = bind_legacy(s, "ApproveTransferCompliance");
    let at = IApproveTransferDispatcher { contract_address: c };
    let ats = IApproveTransferSafeDispatcher { contract_address: c };
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 100), errors::TRANSFER_NOT_POSSIBLE);
    prank(c, agent()); // token agents act as compliance admins
    at.approve_transfer(alice(), bob(), 100);
    assert!(at.compliance_check_on_approve_transfer(alice(), bob(), 100));
    prank(c, admin());
    assert_err(ats.approve_transfer(alice(), bob(), 100), errors::TRANSFER_APPROVED);
    prank(c, attacker());
    assert_err(ats.approve_transfer(attacker(), bob(), 1), errors::NOT_ADMIN);
    prank(s.token, alice());
    token(s).transfer(bob(), 100);
    // approvals are single use
    assert!(!at.compliance_check_on_approve_transfer(alice(), bob(), 100));
    prank(c, admin());
    at.approve_transfer(bob(), alice(), 5);
    prank(c, admin());
    at.remove_approval(bob(), alice(), 5);
    prank(c, admin());
    assert_err(ats.remove_approval(bob(), alice(), 5), errors::TRANSFER_NOT_APPROVED);
    // approve_and_transfer: the compliance is the spender
    prank(s.token, bob());
    token(s).approve(c, 50);
    prank(c, admin());
    at.approve_and_transfer(bob(), alice(), 50);
    assert!(token(s).balance_of(alice()) == 950);
}

#[test]
#[feature("safe_dispatcher")]
fn day_month_limits() {
    let s = deploy_funded();
    start_cheat_block_timestamp_global(1_000_000);
    let c = bind_legacy(s, "DayMonthLimitsCompliance");
    let dm = IDayMonthLimitsDispatcher { contract_address: c };
    prank(c, admin());
    dm.set_daily_limit(100);
    prank(c, admin());
    dm.set_monthly_limit(250);
    assert!(dm.daily_limit() == 100 && dm.monthly_limit() == 250);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 101), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, alice());
    token(s).transfer(bob(), 60);
    prank(s.token, alice());
    token(s).transfer(bob(), 40);
    let (d, m, _, _) = dm.users_counters(s.alice_id);
    assert!(d == 100 && m == 100);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 1), errors::TRANSFER_NOT_POSSIBLE);
    start_cheat_block_timestamp_global(1_000_000 + DAY);
    prank(s.token, alice());
    token(s).transfer(bob(), 100);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 1), errors::TRANSFER_NOT_POSSIBLE);
    start_cheat_block_timestamp_global(1_000_000 + 2 * DAY);
    prank(s.token, alice());
    token(s).transfer(bob(), 50);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 1), errors::TRANSFER_NOT_POSSIBLE); // month cap 250 hit
    start_cheat_block_timestamp_global(1_000_000 + MONTH);
    prank(s.token, alice());
    token(s).transfer(bob(), 100);
    // token agents are exempt
    prank(s.token, agent());
    token(s).forced_transfer(alice(), bob(), 300);
}

#[test]
#[feature("safe_dispatcher")]
fn exchange_monthly_limits() {
    let s = deploy_funded();
    start_cheat_block_timestamp_global(5_000_000);
    let c = bind_legacy(s, "ExchangeMonthlyLimitsCompliance");
    let ex = IExchangeMonthlyLimitsDispatcher { contract_address: c };
    let exs = IExchangeMonthlyLimitsSafeDispatcher { contract_address: c };
    // Bob's identity is tagged as an exchange with a 200/month limit per investor
    prank(c, admin());
    ex.add_exchange_id(s.bob_id);
    prank(c, admin());
    ex.set_exchange_monthly_limit(s.bob_id, 200);
    assert!(ex.is_exchange_id(s.bob_id) && ex.get_exchange_monthly_limit(s.bob_id) == 200);
    prank(c, admin());
    assert_err(exs.add_exchange_id(s.bob_id), errors::ALREADY_EXCHANGE);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 201), errors::TRANSFER_NOT_POSSIBLE);
    prank(s.token, alice());
    token(s).transfer(bob(), 150);
    // counter keyed [exchange][investor] (upstream argument-order bug fixed)
    assert!(ex.get_monthly_counter(s.bob_id, s.alice_id) == 150);
    assert!(ex.get_monthly_timer(s.bob_id, s.alice_id) == 5_000_000 + MONTH);
    prank(s.token, alice());
    assert_err(tsafe(s).transfer(bob(), 51), errors::TRANSFER_NOT_POSSIBLE);
    // transfers out of the exchange are not limited
    prank(s.token, bob());
    token(s).transfer(alice(), 600);
    start_cheat_block_timestamp_global(5_000_000 + MONTH);
    prank(s.token, alice());
    token(s).transfer(bob(), 200);
    prank(c, admin());
    ex.remove_exchange_id(s.bob_id);
    prank(c, admin());
    assert_err(exs.remove_exchange_id(s.bob_id), errors::NOT_EXCHANGE);
    prank(s.token, alice());
    token(s).transfer(bob(), 500);
}

#[test]
#[feature("safe_dispatcher")]
fn legacy_bind_only_owner_or_token() {
    let s = deploy_funded();
    let c = bind_legacy(s, "DefaultCompliance");
    let cs = trex::interfaces::IComplianceSafeDispatcher { contract_address: c };
    // upstream DefaultCompliance hooks are no-ops without `onlyToken`; calling them changes nothing
    prank(c, attacker());
    trex::interfaces::IComplianceSafeDispatcherTrait::created(cs, attacker(), 1).unwrap();
    prank(c, attacker());
    assert_err(trex::interfaces::IComplianceSafeDispatcherTrait::bind_token(cs, attacker()), errors::ONLY_OWNER_OR_TOKEN);
}
