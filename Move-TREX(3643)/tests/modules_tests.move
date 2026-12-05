#[test_only]
/// Port of Hardhat `test/unit/compliance-modules.test.ts` (every rule of the official package + max holders).
module trex::modules_tests {
    use aptos_framework::object;
    use aptos_framework::fungible_asset::Metadata;
    use aptos_framework::primary_fungible_store;
    use aptos_framework::timestamp;
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::modular_compliance as mc;
    use trex::compliance_modules as cm;
    use trex::country_restrict_module as crm;
    use trex::country_allow_module as cam;
    use trex::max_balance_module as mbm;
    use trex::max_holders_module as mhm;
    use trex::supply_limit_module as slm;
    use trex::transfer_approval_module as tam;
    use trex::transfer_approval_router as router;
    use trex::time_transfer_limits_module as ttl;
    use trex::exchange_monthly_limits_module as eml;
    use trex::identity_registry as ir;

    const DAY: u64 = 86400;

    fun admin(): signer { h::s(h::admin()) }
    fun agent(): signer { h::s(h::agent()) }

    // ------------------------------------------------------------------ country restrictions

    #[test(fx = @aptos_framework)]
    fun country_restriction_blocks_receivers(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        cm::add_country_restrict_module(&admin(), c);
        crm::add_country_restriction(&admin(), c, h::gb());
        assert!(crm::is_country_restricted(c, h::gb()), 1);
        token::mint(&agent(), t, h::alice(), 100); // US allowed
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 10), 2); // GB blocked
        crm::remove_country_restriction(&admin(), c, h::gb());
        token::transfer(&h::s(h::alice()), t, h::bob(), 10);
        assert!(token::balance_of(t, h::bob()) == 10, 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 11, location = trex::token)]
    fun country_restriction_blocks_mint(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_country_restrict_module(&admin(), h::mc(&st));
        crm::add_country_restriction(&admin(), h::mc(&st), h::gb());
        token::mint(&agent(), h::token(&st), h::bob(), 100);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 13, location = trex::modular_compliance)]
    fun only_compliance_owner_configures(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_country_restrict_module(&admin(), h::mc(&st));
        crm::add_country_restriction(&h::s(h::alice()), h::mc(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 7, location = trex::modular_compliance)]
    fun configuring_unbound_module_rejected(fx: &signer) {
        let st = h::deploy_suite(fx);
        crm::add_country_restriction(&admin(), h::mc(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::country_restrict_module)]
    fun batch_restriction_atomic(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = h::mc(&st);
        cm::add_country_restrict_module(&admin(), c);
        crm::batch_restrict_countries(&admin(), c, vector[h::gb(), h::de()]);
        crm::batch_restrict_countries(&admin(), c, vector[h::fr(), h::gb()]);
    }

    // ------------------------------------------------------------------ country allow-list

    #[test(fx = @aptos_framework)]
    fun country_allow_list(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        cm::add_country_allow_module(&admin(), c);
        assert!(!token::can_transfer(t, @0x0, h::alice(), 1), 1);
        cam::whitelist_country(&admin(), c, h::us());
        token::mint(&agent(), t, h::alice(), 100);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 1), 2);
        cam::whitelist_country(&admin(), c, h::gb());
        token::transfer(&h::s(h::alice()), t, h::bob(), 1);
    }

    // ------------------------------------------------------------------ max balance

    #[test(fx = @aptos_framework)]
    fun max_balance_per_identity(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        cm::add_max_balance_module(&admin(), c);
        mbm::set_max_balance(&admin(), c, 1000);
        token::mint(&agent(), t, h::alice(), 1000);
        assert!(mbm::id_balance(c, h::alice_id(&st)) == 1000, 1);
        token::transfer(&h::s(h::alice()), t, h::bob(), 600);
        assert!(mbm::id_balance(c, h::bob_id(&st)) == 600, 2);
        token::mint(&agent(), t, h::bob(), 400);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 1), 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 11, location = trex::token)]
    fun max_balance_blocks_mint_above_cap(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_max_balance_module(&admin(), h::mc(&st));
        mbm::set_max_balance(&admin(), h::mc(&st), 1000);
        token::mint(&agent(), h::token(&st), h::alice(), 1000);
        token::mint(&agent(), h::token(&st), h::alice(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::modular_compliance)]
    fun max_balance_not_bindable_with_supply(fx: &signer) {
        let st = h::deploy_funded(fx);
        cm::add_max_balance_module(&admin(), h::mc(&st));
    }

    // ------------------------------------------------------------------ supply limit

    #[test(fx = @aptos_framework)]
    fun supply_limit(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        cm::add_supply_limit_module(&admin(), c);
        slm::set_supply_limit(&admin(), c, 1500);
        token::mint(&agent(), t, h::alice(), 1000);
        token::mint(&agent(), t, h::bob(), 500);
        token::burn(&agent(), t, h::bob(), 100);
        token::mint(&agent(), t, h::alice(), 100);
        assert!(token::total_supply(t) == 1500, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::supply_limit_module)]
    fun supply_limit_blocks_extra_mint(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_supply_limit_module(&admin(), h::mc(&st));
        slm::set_supply_limit(&admin(), h::mc(&st), 1500);
        token::mint(&agent(), h::token(&st), h::alice(), 1500);
        token::mint(&agent(), h::token(&st), h::bob(), 1);
    }

    // ------------------------------------------------------------------ transfer approval

    #[test(fx = @aptos_framework)]
    fun approvals_are_single_use(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        token::mint(&agent(), t, h::alice(), 1000);
        cm::add_transfer_approval_module(&admin(), c);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 100), 1);
        tam::approve_transfer(&agent(), c, h::alice(), h::bob(), 100); // token agent counts as admin
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 99), 2); // amount must match
        token::transfer(&h::s(h::alice()), t, h::bob(), 100);
        assert!(!tam::is_transfer_approved(c, h::alice(), h::bob(), 100, t), 3); // consumed
        assert!(token::balance_of(t, h::bob()) == 100, 4);
        tam::approve_transfer(&admin(), c, h::alice(), h::bob(), 5);
        tam::remove_approval(&admin(), c, h::alice(), h::bob(), 5);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 5), 5);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::transfer_approval_module)]
    fun approval_by_non_admin(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_transfer_approval_module(&admin(), h::mc(&st));
        tam::approve_transfer(&h::s(h::attacker()), h::mc(&st), h::alice(), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun approve_and_transfer_through_router(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        token::mint(&agent(), t, h::alice(), 1000);
        cm::add_transfer_approval_module(&admin(), c);
        token::approve(&h::s(h::alice()), t, router::router_address(), 70);
        router::approve_and_transfer(&admin(), c, h::alice(), h::bob(), 70);
        assert!(token::balance_of(t, h::bob()) == 70, 1);
        assert!(token::allowance(t, h::alice(), router::router_address()) == 0, 2);
    }

    // ------------------------------------------------------------------ day / month limits (time based)

    #[test(fx = @aptos_framework)]
    fun daily_and_monthly_limits(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        token::mint(&agent(), t, h::alice(), 1000); // limits also apply to mints, so mint first
        cm::add_time_transfer_limits_module(&admin(), c);
        ttl::set_daily_limit(&admin(), c, 100);
        ttl::set_monthly_limit(&admin(), c, 250);
        let a = h::s(h::alice());
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 101), 1);
        token::transfer(&a, t, h::bob(), 100); // day 1
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 1), 2);
        timestamp::fast_forward_seconds(DAY);
        token::transfer(&a, t, h::bob(), 100); // day 2, month 200
        timestamp::fast_forward_seconds(DAY);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 100), 3);
        token::transfer(&a, t, h::bob(), 50); // month 250
        timestamp::fast_forward_seconds(DAY);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 1), 4);
        timestamp::fast_forward_seconds(30 * DAY);
        token::transfer(&a, t, h::bob(), 100); // new window
        token::forced_transfer(&agent(), t, h::alice(), h::bob(), 300); // agents exempt
        assert!(token::balance_of(t, h::bob()) == 650, 5);
        let (dc, mcnt, _, _) = ttl::users_counters(c, h::alice_id(&st));
        assert!(dc == 100 && mcnt == 100, 6);
    }

    #[test(fx = @aptos_framework)]
    fun day_limit_enforced_on_wallet_transfers(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        token::mint(&agent(), t, h::alice(), 1000);
        cm::add_time_transfer_limits_module(&admin(), c);
        ttl::set_daily_limit(&admin(), c, 100);
        ttl::set_monthly_limit(&admin(), c, 1000);
        let m = object::address_to_object<Metadata>(t);
        primary_fungible_store::transfer(&h::s(h::alice()), m, h::bob(), 100);
        let (dc, _, _, _) = ttl::users_counters(c, h::alice_id(&st));
        assert!(dc == 100, 1);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 1), 2);
    }

    // ------------------------------------------------------------------ exchange monthly limits (fixed)

    #[test(fx = @aptos_framework)]
    fun exchange_per_transfer_and_monthly_caps(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        token::mint(&agent(), t, h::alice(), 1000);
        cm::add_exchange_monthly_limits_module(&admin(), c);
        let bob_id = h::bob_id(&st);
        eml::add_exchange_id(&admin(), c, bob_id);
        eml::set_exchange_monthly_limit(&admin(), c, bob_id, 100);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 101), 1);
        token::transfer(&h::s(h::alice()), t, h::bob(), 60);
        token::transfer(&h::s(h::alice()), t, h::bob(), 40);
        // FIX vs Solidity legacy: the counter accumulates under [exchange][investor]
        assert!(eml::get_monthly_counter(c, bob_id, h::alice_id(&st)) == 100, 2);
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 1), 3);
        timestamp::fast_forward_seconds(30 * DAY + 1);
        token::transfer(&h::s(h::alice()), t, h::bob(), 100);
    }

    // ------------------------------------------------------------------ max holders (project example)

    #[test(fx = @aptos_framework)]
    fun max_holders(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        cm::add_max_holders_module(&admin(), c);
        mhm::set_holder_limit(&admin(), c, 2);
        h::verify_charlie(&st);
        token::mint(&agent(), t, h::alice(), 1000);
        token::mint(&agent(), t, h::bob(), 500);
        assert!(mhm::get_holder_count(c) == 2, 1);
        assert!(!token::can_transfer(t, h::alice(), h::charlie(), 1), 2);
        token::transfer(&h::s(h::alice()), t, h::bob(), 1); // existing holder ok
        token::transfer(&h::s(h::bob()), t, h::alice(), 501); // Bob exits
        assert!(mhm::get_holder_count(c) == 1, 3);
        token::transfer(&h::s(h::alice()), t, h::charlie(), 10);
        assert!(mhm::get_holder_count(c) == 2, 4);
    }

    #[test(fx = @aptos_framework)]
    fun max_holders_tracks_wallet_transfers_and_burns(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        cm::add_max_holders_module(&admin(), c);
        mhm::set_holder_limit(&admin(), c, 5);
        token::mint(&agent(), t, h::alice(), 10);
        let m = object::address_to_object<Metadata>(t);
        primary_fungible_store::transfer(&h::s(h::alice()), m, h::bob(), 10);
        assert!(mhm::get_holder_count(c) == 1, 1);
        token::burn(&agent(), t, h::bob(), 10);
        assert!(mhm::get_holder_count(c) == 0, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::modular_compliance)]
    fun max_holders_not_bindable_with_supply(fx: &signer) {
        let st = h::deploy_funded(fx);
        cm::add_max_holders_module(&admin(), h::mc(&st));
    }

    // ------------------------------------------------------------------ engine

    #[test(fx = @aptos_framework)]
    fun module_management(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = h::mc(&st);
        cm::add_country_restrict_module(&admin(), c);
        cm::add_supply_limit_module(&admin(), c);
        assert!(mc::get_modules(c).length() == 3, 1); // TestModule + 2
        assert!(mc::is_module_bound(c, crm::id()) && crm::is_compliance_bound(c), 2);
        mc::remove_module(&admin(), c, crm::id());
        assert!(!mc::is_module_bound(c, crm::id()) && !crm::is_compliance_bound(c), 3);
        assert!(ir::is_verified(h::ir(&st), h::alice()), 4);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 4, location = trex::modular_compliance)]
    fun module_added_twice(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_supply_limit_module(&admin(), h::mc(&st));
        cm::add_supply_limit_module(&admin(), h::mc(&st));
    }

    #[test(fx = @aptos_framework)]
    fun legacy_token_agent_list(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = h::mc(&st);
        assert!(mc::is_token_agent(c, h::agent()), 1); // token agent
        assert!(!mc::is_token_agent(c, h::outsider()), 2);
        mc::add_token_agent(&admin(), c, h::outsider());
        assert!(mc::is_token_agent(c, h::outsider()), 3);
        mc::remove_token_agent(&admin(), c, h::outsider());
        assert!(!mc::is_token_agent(c, h::outsider()), 4);
        assert!(mc::is_token_bound(c, h::token(&st)), 5);
    }
}
