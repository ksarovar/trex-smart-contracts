#[test_only]
/// Extra tests for secondary functions (batch / remove / views / error paths) of lower-covered modules.
module trex::coverage_tests {
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::roles;
    use trex::verifier;
    use trex::identity_registry as ir;
    use trex::identity_registry_storage as irs;
    use trex::compliance_modules as cm;
    use trex::country_allow_module as cam;
    use trex::country_restrict_module as crm;
    use trex::max_balance_module as mbm;
    use trex::supply_limit_module as slm;
    use trex::exchange_monthly_limits_module as eml;
    use trex::trex_gateway;
    use trex::id_factory;
    use trex::trex_factory;

    fun admin(): signer { h::s(h::admin()) }

    #[test(fx = @aptos_framework)]
    fun country_allow_batch_and_removal(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = h::mc(&st);
        cm::add_country_allow_module(&admin(), c);
        cam::batch_whitelist_countries(&admin(), c, vector[h::us(), h::gb(), h::de()]);
        assert!(cam::is_country_whitelisted(c, h::de()), 1);
        cam::un_whitelist_country(&admin(), c, h::de());
        cam::batch_un_whitelist_countries(&admin(), c, vector[h::gb()]);
        assert!(!cam::is_country_whitelisted(c, h::gb()) && cam::is_country_whitelisted(c, h::us()), 2);
        assert!(cam::is_compliance_bound(c), 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::country_allow_module)]
    fun country_allow_duplicate(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_country_allow_module(&admin(), h::mc(&st));
        cam::whitelist_country(&admin(), h::mc(&st), h::us());
        cam::whitelist_country(&admin(), h::mc(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::country_allow_module)]
    fun country_allow_remove_missing(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_country_allow_module(&admin(), h::mc(&st));
        cam::un_whitelist_country(&admin(), h::mc(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    fun country_restrict_batch_unrestrict(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = h::mc(&st);
        cm::add_country_restrict_module(&admin(), c);
        crm::batch_restrict_countries(&admin(), c, vector[h::gb(), h::de()]);
        crm::batch_unrestrict_countries(&admin(), c, vector[h::gb(), h::de()]);
        assert!(!crm::is_country_restricted(c, h::gb()), 1);
    }

    #[test(fx = @aptos_framework)]
    fun max_balance_preset_and_burn(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (t, c) = (h::token(&st), h::mc(&st));
        cm::add_max_balance_module(&admin(), c);
        mbm::set_max_balance(&admin(), c, 500);
        assert!(mbm::max_balance(c) == 500, 1);
        mbm::preset_module_state(&admin(), c, @0x1D1, 7);
        mbm::batch_preset_module_state(&admin(), c, vector[@0x1D2, @0x1D3], vector[1, 2]);
        assert!(mbm::id_balance(c, @0x1D1) == 7 && mbm::id_balance(c, @0x1D3) == 2, 2);
        token::mint(&h::s(h::agent()), t, h::alice(), 300);
        token::burn(&h::s(h::agent()), t, h::alice(), 100);
        assert!(mbm::id_balance(c, h::alice_id(&st)) == 200, 3);
    }

    #[test(fx = @aptos_framework)]
    fun supply_limit_view(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_supply_limit_module(&admin(), h::mc(&st));
        slm::set_supply_limit(&admin(), h::mc(&st), 42);
        assert!(slm::supply_limit(h::mc(&st)) == 42, 1);
    }

    #[test(fx = @aptos_framework)]
    fun exchange_ids_management(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = h::mc(&st);
        cm::add_exchange_monthly_limits_module(&admin(), c);
        eml::add_exchange_id(&admin(), c, @0xE1);
        assert!(eml::is_exchange_id(c, @0xE1), 1);
        eml::remove_exchange_id(&admin(), c, @0xE1);
        assert!(!eml::is_exchange_id(c, @0xE1), 2);
        assert!(eml::get_monthly_timer(c, @0xE1, @0x1) == 0 && eml::get_exchange_monthly_limit(c, @0xE1) == 0, 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::exchange_monthly_limits_module)]
    fun exchange_remove_unknown(fx: &signer) {
        let st = h::deploy_suite(fx);
        cm::add_exchange_monthly_limits_module(&admin(), h::mc(&st));
        eml::remove_exchange_id(&admin(), h::mc(&st), @0xE1);
    }

    #[test(fx = @aptos_framework)]
    fun verifier_full_management(fx: &signer) {
        let st = h::deploy_suite(fx);
        let v = verifier::create_verifier(&admin());
        verifier::add_claim_topic(&admin(), v, h::kyc());
        verifier::add_claim_topic(&admin(), v, h::accredited());
        verifier::remove_claim_topic(&admin(), v, h::accredited());
        assert!(verifier::required_claim_topics(v) == vector[h::kyc()], 1);
        verifier::add_trusted_issuer(&admin(), v, h::issuer(&st), vector[h::kyc()]);
        verifier::update_issuer_claim_topics(&admin(), v, h::issuer(&st), vector[h::kyc(), h::accredited()]);
        assert!(verifier::get_trusted_issuer_claim_topics(v, h::issuer(&st)) == vector[h::kyc(), h::accredited()], 2);
        assert!(verifier::get_trusted_issuers(v) == vector[h::issuer(&st)], 3);
        assert!(verifier::get_trusted_issuers_for_claim_topic(v, h::accredited()) == vector[h::issuer(&st)], 4);
        assert!(verifier::is_trusted_issuer(v, h::issuer(&st)), 5);
        verifier::remove_trusted_issuer(&admin(), v, h::issuer(&st));
        assert!(!verifier::is_trusted_issuer(v, h::issuer(&st)) && !verifier::verify(v, h::alice_id(&st)), 6);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::verifier)]
    fun verifier_duplicate_topic(fx: &signer) {
        h::init_framework(fx);
        let v = verifier::create_verifier(&admin());
        verifier::add_claim_topic(&admin(), v, 1);
        verifier::add_claim_topic(&admin(), v, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 4, location = trex::verifier)]
    fun verifier_duplicate_issuer(fx: &signer) {
        h::init_framework(fx);
        let v = verifier::create_verifier(&admin());
        verifier::add_trusted_issuer(&admin(), v, @0x15, vector[1]);
        verifier::add_trusted_issuer(&admin(), v, @0x15, vector[1]);
    }

    #[test(fx = @aptos_framework)]
    fun registry_owner_setters_and_storage_unbind(fx: &signer) {
        let st = h::deploy_suite(fx);
        let r = h::ir(&st);
        ir::set_claim_topics_registry(&admin(), r, h::ctr(&st));
        ir::set_trusted_issuers_registry(&admin(), r, h::tir(&st));
        ir::set_identity_registry_storage(&admin(), r, h::irs(&st));
        assert!(ir::version() == h::str(b"4.1.3"), 1);
        irs::unbind_identity_registry(&admin(), h::irs(&st), r);
        assert!(irs::linked_identity_registries(h::irs(&st)).is_empty(), 2);
        assert!(!roles::is_agent(h::irs(&st), r), 3);
    }

    #[test(fx = @aptos_framework)]
    fun gateway_more_admin_paths(fx: &signer) {
        h::init_framework(fx);
        let a = admin();
        let idf = id_factory::create_factory(&a, h::admin());
        let f = trex_factory::create_factory(&a, idf);
        let g = trex_gateway::create_gateway(&a, f, false);
        trex_gateway::set_factory(&a, g, f);
        trex_gateway::add_deployer(&a, g, @0xD1);
        trex_gateway::remove_deployer(&a, g, @0xD1);
        trex_gateway::batch_apply_fee_discount(&a, g, vector[@0xD1, @0xD2], vector[100, 200]);
        trex_gateway::set_deployment_fee(&a, g, 1000, @0xFEE, @0xC011);
        trex_gateway::enable_deployment_fee(&a, g, true);
        assert!(trex_gateway::is_deployment_fee_enabled(g), 1);
        trex_gateway::enable_deployment_fee(&a, g, false);
        let (fee, tok, col) = trex_gateway::get_deployment_fee(g);
        assert!(fee == 1000 && tok == @0xFEE && col == @0xC011, 2);
        assert!(trex_gateway::calculate_fee(g, @0xD2) == 980, 3);
        assert!(!trex_gateway::is_deployer(g, @0xD1), 4);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::trex_gateway)]
    fun gateway_duplicate_deployer(fx: &signer) {
        h::init_framework(fx);
        let g = trex_gateway::create_gateway(&admin(), @0xF, false);
        trex_gateway::add_deployer(&admin(), g, @0xD1);
        trex_gateway::add_deployer(&admin(), g, @0xD1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::trex_gateway)]
    fun gateway_fees_already_disabled(fx: &signer) {
        h::init_framework(fx);
        let g = trex_gateway::create_gateway(&admin(), @0xF, false);
        trex_gateway::enable_deployment_fee(&admin(), g, false);
    }
}
