#[test_only]
/// TREXFactory / TREXGateway (port of the Hardhat production-deploy rehearsal + official factory/gateway behaviour).
module trex::factory_tests {
    use std::option;
    use aptos_framework::fungible_asset;
    use aptos_framework::object;
    use aptos_framework::primary_fungible_store;
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::roles;
    use trex::identity;
    use trex::id_factory;
    use trex::identity_registry as ir;
    use trex::identity_registry_storage as irs;
    use trex::trusted_issuers_registry as tir;
    use trex::claim_topics_registry as ctr;
    use trex::modular_compliance as mc;
    use trex::trex_factory;
    use trex::trex_gateway;
    use trex::country_restrict_module as crm;

    const OWNER: address = @0x0E;
    const TOKEN_AGENT: address = @0x7A;
    const IR_AGENT: address = @0x1A;

    /// Infrastructure as the production script deploys it: IdFactory + TREXFactory registered in it.
    fun infra(fx: &signer): (address, address, address) {
        h::init_framework(fx);
        let deployer = h::s(h::admin());
        let idf = id_factory::create_factory(&deployer, h::admin());
        let f = trex_factory::create_factory(&deployer, idf);
        id_factory::add_token_factory(&deployer, idf, f);
        let (issuer, _, _) = h::new_claim_issuer(h::kyc_provider());
        (idf, f, issuer)
    }

    fun deploy(f: address, issuer: address, salt: vector<u8>) {
        trex_factory::deploy_trex_suite(
            &h::s(h::admin()), f, h::str(salt), OWNER, h::str(b"Rehearsal Token"), h::str(b"RST"), 0, @0x0, @0x0,
            vector[IR_AGENT], vector[TOKEN_AGENT], vector[h::kyc()], vector[issuer], vector[vector[h::kyc()]],
        );
    }

    #[test(fx = @aptos_framework)]
    fun factory_deploys_and_wires_the_suite(fx: &signer) {
        let (idf, f, issuer) = infra(fx);
        deploy(f, issuer, b"token-v1");
        let t = trex_factory::get_token(f, h::str(b"token-v1"));
        assert!(t == trex_factory::predict_address(f, h::str(b"token-v1"), h::str(b"TOKEN")), 1);
        let reg = token::identity_registry(t);
        let c = token::compliance(t);
        let storage = ir::identity_storage(reg);
        assert!(roles::owner(t) == OWNER && roles::owner(reg) == OWNER && roles::owner(c) == OWNER, 2);
        assert!(roles::owner(ir::issuers_registry(reg)) == OWNER && roles::owner(ir::topics_registry(reg)) == OWNER, 3);
        assert!(roles::owner(storage) == f, 4); // IRS stays with the factory (official design)
        assert!(roles::is_agent(t, TOKEN_AGENT) && roles::is_agent(reg, IR_AGENT) && roles::is_agent(reg, t), 5);
        assert!(!roles::is_agent(t, h::admin()), 6);
        assert!(ctr::get_claim_topics(ir::topics_registry(reg)) == vector[h::kyc()], 7);
        assert!(tir::is_trusted_issuer(ir::issuers_registry(reg), issuer), 8);
        assert!(mc::get_token_bound(c) == t, 9);
        assert!(token::paused(t) && token::total_supply(t) == 0, 10);
        let oid = token::onchain_id(t);
        assert!(oid != @0x0 && id_factory::get_token(idf, oid) == t, 11);
        assert!(identity::key_has_purpose(oid, identity::address_key(OWNER), 1), 12);
        assert!(irs::linked_identity_registries(storage) == vector[reg], 13);
    }

    #[test(fx = @aptos_framework)]
    fun factory_token_works_end_to_end(fx: &signer) {
        let (_, f, _) = infra(fx);
        let (issuer, sk, pk) = h::new_claim_issuer(@0xC2);
        deploy(f, issuer, b"token-v1");
        let t = trex_factory::get_token(f, h::str(b"token-v1"));
        let reg = token::identity_registry(t);
        let a_id = identity::create_identity(&h::s(OWNER), h::alice());
        let b_id = identity::create_identity(&h::s(OWNER), h::bob());
        h::issue_claim(h::alice(), a_id, issuer, &sk, pk, h::kyc(), b"KYC=PASSED");
        h::issue_claim(h::bob(), b_id, issuer, &sk, pk, h::kyc(), b"KYC=PASSED");
        ir::register_identity(&h::s(IR_AGENT), reg, h::alice(), a_id, h::fr());
        ir::register_identity(&h::s(IR_AGENT), reg, h::bob(), b_id, h::fr());
        token::mint(&h::s(TOKEN_AGENT), t, h::alice(), 100);
        token::unpause(&h::s(TOKEN_AGENT), t);
        token::transfer(&h::s(h::alice()), t, h::bob(), 40);
        assert!(token::balance_of(t, h::bob()) == 40, 1);
    }

    #[test(fx = @aptos_framework)]
    fun owner_recovers_irs_from_factory(fx: &signer) {
        let (_, f, issuer) = infra(fx);
        deploy(f, issuer, b"token-v1");
        let storage = ir::identity_storage(token::identity_registry(trex_factory::get_token(f, h::str(b"token-v1"))));
        trex_factory::recover_contract_ownership(&h::s(h::admin()), f, storage, OWNER);
        assert!(roles::owner(storage) == OWNER, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::trex_factory)]
    fun same_salt_twice(fx: &signer) {
        let (_, f, issuer) = infra(fx);
        deploy(f, issuer, b"token-v1");
        deploy(f, issuer, b"token-v1");
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::trex_factory)]
    fun invalid_claim_pattern(fx: &signer) {
        let (_, f, issuer) = infra(fx);
        trex_factory::deploy_trex_suite(&h::s(h::admin()), f, h::str(b"x"), OWNER, h::str(b"N"), h::str(b"S"), 0, @0x0, @0x0,
            vector[], vector[], vector[h::kyc()], vector[issuer], vector[]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::trex_factory)]
    fun too_many_agents(fx: &signer) {
        let (_, f, _) = infra(fx);
        trex_factory::deploy_trex_suite(&h::s(h::admin()), f, h::str(b"x"), OWNER, h::str(b"N"), h::str(b"S"), 0, @0x0, @0x0,
            vector[@0x1, @0x2, @0x3, @0x4, @0x5, @0x6], vector[], vector[], vector[], vector[]);
    }

    #[test(fx = @aptos_framework)]
    fun factory_adds_and_configures_modules(fx: &signer) {
        let (_, f, issuer) = infra(fx);
        let d = trex_factory::new_suite_details(OWNER, h::str(b"Mod Token"), h::str(b"MOD"), 0, @0x0, @0x0,
            vector[], vector[TOKEN_AGENT], vector[h::kyc()], vector[issuer], vector[vector[h::kyc()]]);
        let t = trex_factory::deploy_suite(&h::s(h::admin()), f, h::str(b"mod-v1"), d,
            vector[crm::descriptor()],
            vector[|s, c| crm::add_country_restriction(s, c, 408)]);
        let c = token::compliance(t);
        assert!(mc::is_module_bound(c, crm::id()), 1);
        assert!(crm::is_country_restricted(c, 408), 2);
    }

    #[test(fx = @aptos_framework)]
    fun shared_identity_storage(fx: &signer) {
        let (_, f, issuer) = infra(fx);
        deploy(f, issuer, b"token-a");
        let storage = ir::identity_storage(token::identity_registry(trex_factory::get_token(f, h::str(b"token-a"))));
        trex_factory::deploy_trex_suite(&h::s(h::admin()), f, h::str(b"token-b"), OWNER, h::str(b"B"), h::str(b"B"), 0, storage, @0x0,
            vector[], vector[], vector[], vector[], vector[]);
        assert!(irs::linked_identity_registries(storage).length() == 2, 1);
    }

    // ------------------------------------------------------------------ gateway

    fun gateway(fx: &signer, is_public: bool): (address, address, address) {
        let (_, f, issuer) = infra(fx);
        let g = trex_gateway::create_gateway(&h::s(h::admin()), f, is_public);
        roles::transfer_ownership(&h::s(h::admin()), f, g);
        (g, f, issuer)
    }

    fun gw_deploy(caller: address, g: address, owner: address, name: vector<u8>) {
        trex_gateway::deploy_trex_suite(&h::s(caller), g, owner, h::str(name), h::str(b"GW"), 0, @0x0, @0x0,
            vector[], vector[], vector[], vector[], vector[]);
    }

    #[test(fx = @aptos_framework)]
    fun approved_deployer_deploys_on_behalf(fx: &signer) {
        let (g, f, _) = gateway(fx, false);
        trex_gateway::add_deployer(&h::s(h::admin()), g, h::bob());
        gw_deploy(h::bob(), g, OWNER, b"Gateway Token");
        let salt = trex::utils::concat(trex::utils::address_to_hex_string(OWNER), h::str(b"Gateway Token"));
        let t = trex_factory::get_token(f, salt);
        assert!(t != @0x0 && roles::owner(t) == OWNER, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 11, location = trex::trex_gateway)]
    fun private_gateway_rejects_strangers(fx: &signer) {
        let (g, _, _) = gateway(fx, false);
        gw_deploy(h::bob(), g, h::bob(), b"T");
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 12, location = trex::trex_gateway)]
    fun public_gateway_cannot_deploy_on_behalf(fx: &signer) {
        let (g, _, _) = gateway(fx, true);
        gw_deploy(h::bob(), g, OWNER, b"T");
    }

    #[test(fx = @aptos_framework)]
    fun public_gateway_self_deploy_with_fee_and_discount(fx: &signer) {
        let (g, _, _) = gateway(fx, true);
        // a plain fungible asset used as fee token
        let cref = object::create_named_object(&h::s(@0xFEE), b"FEE");
        primary_fungible_store::create_primary_store_enabled_fungible_asset(&cref, option::none(), h::str(b"Fee"), h::str(b"FEE"), 0, h::str(b""), h::str(b""));
        let mint = fungible_asset::generate_mint_ref(&cref);
        let fee_token = object::address_from_constructor_ref(&cref);
        primary_fungible_store::mint(&mint, h::bob(), 1000);
        let a = h::s(h::admin());
        trex_gateway::set_deployment_fee(&a, g, 100, fee_token, @0xC011);
        trex_gateway::enable_deployment_fee(&a, g, true);
        trex_gateway::apply_fee_discount(&a, g, h::bob(), 2500); // 25%
        assert!(trex_gateway::calculate_fee(g, h::bob()) == 75, 1);
        gw_deploy(h::bob(), g, h::bob(), b"Bob Token");
        let m = object::address_to_object<fungible_asset::Metadata>(fee_token);
        assert!(primary_fungible_store::balance(@0xC011, m) == 75, 2);
        assert!(primary_fungible_store::balance(h::bob(), m) == 925, 3);
    }

    #[test(fx = @aptos_framework)]
    fun gateway_admin_functions(fx: &signer) {
        let (g, f, _) = gateway(fx, false);
        let a = h::s(h::admin());
        roles::add_agent(&a, g, h::agent());
        trex_gateway::batch_add_deployer(&h::s(h::agent()), g, vector[@0x101, @0x102]);
        assert!(trex_gateway::is_deployer(g, @0x101), 1);
        trex_gateway::batch_remove_deployer(&h::s(h::agent()), g, vector[@0x101]);
        assert!(!trex_gateway::is_deployer(g, @0x101), 2);
        trex_gateway::set_public_deployment_status(&a, g, true);
        assert!(trex_gateway::get_public_deployment_status(g), 3);
        trex_gateway::transfer_factory_ownership(&a, g, h::admin());
        assert!(roles::owner(f) == h::admin(), 4);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::trex_gateway)]
    fun public_status_already_enabled(fx: &signer) {
        let (g, _, _) = gateway(fx, true);
        trex_gateway::set_public_deployment_status(&h::s(h::admin()), g, true);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 10, location = trex::trex_gateway)]
    fun discount_out_of_range(fx: &signer) {
        let (g, _, _) = gateway(fx, true);
        trex_gateway::apply_fee_discount(&h::s(h::admin()), g, h::bob(), 10001);
    }

    #[test(fx = @aptos_framework)]
    fun named_infrastructure_addresses_are_predictable(fx: &signer) {
        h::init_framework(fx);
        let a = h::s(h::admin());
        id_factory::create_named(&a, b"trex-id-factory");
        let idf = id_factory::named_address(h::admin(), b"trex-id-factory");
        trex_factory::create_named(&a, idf, b"trex-factory");
        let f = trex_factory::named_address(h::admin(), b"trex-factory");
        assert!(trex_factory::get_id_factory(f) == idf, 1);
        assert!(roles::owner(idf) == h::admin() && roles::owner(f) == h::admin(), 2);
        trex_gateway::create_named(&a, f, false, b"trex-gateway");
        let g = trex_gateway::named_address(h::admin(), b"trex-gateway");
        assert!(trex_gateway::get_factory(g) == f, 3);
    }
}
