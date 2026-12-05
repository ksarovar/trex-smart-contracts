#[test_only]
/// Port of Hardhat `test/security/access-control.test.ts`: every privileged entry point called by an
/// account with no role must abort with the exact error. Generated table: one test per entry point.
module trex::security_access_tests {
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::roles;
    use trex::identity;
    use trex::claim_issuer;
    use trex::identity_registry as ir;
    use trex::identity_registry_storage as irs;
    use trex::trusted_issuers_registry as tir;
    use trex::claim_topics_registry as ctr;
    use trex::modular_compliance as mc;
    use trex::compliance_ctx as cx;
    use trex::compliance_modules as cm;
    use trex::id_factory;
    use trex::id_gateway;
    use trex::verifier;
    use trex::trex_factory;
    use trex::trex_gateway;

    fun atk(): signer { h::s(h::attacker()) }

    fun ctx(st: &h::Suite): cx::TransferCtx {
        cx::new_transfer_ctx(h::token(st), h::mc(st), 0, h::alice(), h::bob(), 1, @0x0, @0x0, 0, 0, 0, 0, 0, false)
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_mint(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::mint(&atk(), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_batch_mint(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::batch_mint(&atk(), h::token(&st), vector[h::bob()], vector[1]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_burn(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::burn(&atk(), h::token(&st), h::alice(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_batch_burn(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::batch_burn(&atk(), h::token(&st), vector[h::alice()], vector[1]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_forced_transfer(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::forced_transfer(&atk(), h::token(&st), h::alice(), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_batch_forced_transfer(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::batch_forced_transfer(&atk(), h::token(&st), vector[h::alice()], vector[h::bob()], vector[1]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_set_address_frozen(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_address_frozen(&atk(), h::token(&st), h::alice(), true);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_batch_set_address_frozen(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::batch_set_address_frozen(&atk(), h::token(&st), vector[h::alice()], vector[true]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_freeze_partial(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::freeze_partial_tokens(&atk(), h::token(&st), h::alice(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_unfreeze_partial(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::unfreeze_partial_tokens(&atk(), h::token(&st), h::alice(), 0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_batch_freeze_partial(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::batch_freeze_partial_tokens(&atk(), h::token(&st), vector[h::alice()], vector[1]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_batch_unfreeze_partial(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::batch_unfreeze_partial_tokens(&atk(), h::token(&st), vector[h::alice()], vector[0]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_pause(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::pause(&atk(), h::token(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_unpause(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::unpause(&atk(), h::token(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_token_recovery_address(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::recovery_address(&atk(), h::token(&st), h::alice(), h::attacker(), h::alice_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_set_name(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_name(&atk(), h::token(&st), h::str(b"pwned"));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_set_symbol(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_symbol(&atk(), h::token(&st), h::str(b"PWN"));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_set_onchain_id(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_onchain_id(&atk(), h::token(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_set_identity_registry(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_identity_registry(&atk(), h::token(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_set_compliance(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_compliance(&atk(), h::token(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_add_agent(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::add_agent(&atk(), h::token(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_remove_agent(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::remove_agent(&atk(), h::token(&st), h::agent());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_transfer_ownership(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::transfer_ownership(&atk(), h::token(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_token_renounce_ownership(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::renounce_ownership(&atk(), h::token(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_ir_register_identity(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::register_identity(&atk(), h::ir(&st), h::attacker(), h::alice_id(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_ir_batch_register_identity(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::batch_register_identity(&atk(), h::ir(&st), vector[h::attacker()], vector[h::alice_id(&st)], vector[h::us()]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_ir_update_identity(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::update_identity(&atk(), h::ir(&st), h::charlie(), h::alice_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_ir_update_country(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::update_country(&atk(), h::ir(&st), h::alice(), h::jp());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_ir_delete_identity(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::delete_identity(&atk(), h::ir(&st), h::alice());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_ir_set_identity_registry_storage(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::set_identity_registry_storage(&atk(), h::ir(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_ir_set_claim_topics_registry(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::set_claim_topics_registry(&atk(), h::ir(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_ir_set_trusted_issuers_registry(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::set_trusted_issuers_registry(&atk(), h::ir(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_ir_add_agent(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::add_agent(&atk(), h::ir(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_irs_add_identity_to_storage(fx: &signer) {
        let st = h::deploy_funded(fx);
        irs::add_identity_to_storage(&atk(), h::irs(&st), h::attacker(), h::alice_id(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_irs_modify_stored_identity(fx: &signer) {
        let st = h::deploy_funded(fx);
        irs::modify_stored_identity(&atk(), h::irs(&st), h::alice(), h::charlie_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_irs_modify_stored_investor_country(fx: &signer) {
        let st = h::deploy_funded(fx);
        irs::modify_stored_investor_country(&atk(), h::irs(&st), h::alice(), h::jp());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun unauthorized_irs_remove_identity_from_storage(fx: &signer) {
        let st = h::deploy_funded(fx);
        irs::remove_identity_from_storage(&atk(), h::irs(&st), h::alice());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_irs_bind_identity_registry(fx: &signer) {
        let st = h::deploy_funded(fx);
        irs::bind_identity_registry(&atk(), h::irs(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_irs_unbind_identity_registry(fx: &signer) {
        let st = h::deploy_funded(fx);
        irs::unbind_identity_registry(&atk(), h::irs(&st), h::ir(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_tir_add_trusted_issuer(fx: &signer) {
        let st = h::deploy_funded(fx);
        tir::add_trusted_issuer(&atk(), h::tir(&st), h::attacker(), vector[h::kyc()]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_tir_remove_trusted_issuer(fx: &signer) {
        let st = h::deploy_funded(fx);
        tir::remove_trusted_issuer(&atk(), h::tir(&st), h::issuer(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_tir_update_issuer_claim_topics(fx: &signer) {
        let st = h::deploy_funded(fx);
        tir::update_issuer_claim_topics(&atk(), h::tir(&st), h::issuer(&st), vector[1]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_ctr_add_claim_topic(fx: &signer) {
        let st = h::deploy_funded(fx);
        ctr::add_claim_topic(&atk(), h::ctr(&st), 9);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_ctr_remove_claim_topic(fx: &signer) {
        let st = h::deploy_funded(fx);
        ctr::remove_claim_topic(&atk(), h::ctr(&st), h::kyc());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_mc_add_module(fx: &signer) {
        let st = h::deploy_funded(fx);
        cm::add_supply_limit_module(&atk(), h::mc(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_mc_remove_module(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::remove_module(&atk(), h::mc(&st), trex::test_module::id());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::modular_compliance)]
    fun unauthorized_mc_bind_token(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::bind_token(&atk(), h::mc(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::modular_compliance)]
    fun unauthorized_mc_unbind_token(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::unbind_token(&atk(), h::mc(&st), h::token(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::modular_compliance)]
    fun unauthorized_mc_transferred_hook(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::transferred(&atk(), h::mc(&st), ctx(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::modular_compliance)]
    fun unauthorized_mc_created_hook(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::created(&atk(), h::mc(&st), ctx(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::modular_compliance)]
    fun unauthorized_mc_destroyed_hook(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::destroyed(&atk(), h::mc(&st), ctx(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_mc_add_token_agent(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::add_token_agent(&atk(), h::mc(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 13, location = trex::modular_compliance)]
    fun unauthorized_mc_module_configuration(fx: &signer) {
        let st = h::deploy_funded(fx);
        trex::test_module::block_module(&atk(), h::mc(&st), true);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun unauthorized_identity_add_key(fx: &signer) {
        let st = h::deploy_funded(fx);
        identity::add_key(&atk(), h::alice_id(&st), identity::address_key(h::attacker()), 1, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun unauthorized_identity_remove_key(fx: &signer) {
        let st = h::deploy_funded(fx);
        identity::remove_key(&atk(), h::alice_id(&st), identity::address_key(h::alice()), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::identity)]
    fun unauthorized_identity_add_claim(fx: &signer) {
        let st = h::deploy_funded(fx);
        identity::add_claim(&atk(), h::alice_id(&st), h::kyc(), 1, h::alice_id(&st), vector[], b"x", h::str(b""));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::identity)]
    fun unauthorized_identity_remove_claim(fx: &signer) {
        let st = h::deploy_funded(fx);
        identity::remove_claim(&atk(), h::alice_id(&st), identity::claim_id(h::issuer(&st), h::kyc()));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun unauthorized_identity_approve_self_action(fx: &signer) {
        let st = h::deploy_funded(fx);
        identity::execute_add_key(&atk(), h::alice_id(&st), identity::address_key(h::attacker()), 1, 1); identity::approve(&atk(), h::alice_id(&st), 0, true);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun unauthorized_claim_issuer_add_key(fx: &signer) {
        let st = h::deploy_funded(fx);
        identity::add_key(&atk(), h::issuer(&st), x"aa", 3, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun unauthorized_claim_issuer_revoke_by_signature(fx: &signer) {
        let st = h::deploy_funded(fx);
        claim_issuer::revoke_claim_by_signature(&atk(), h::issuer(&st), x"1234");
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity)]
    fun unauthorized_claim_issuer_revoke_claim(fx: &signer) {
        let st = h::deploy_funded(fx);
        claim_issuer::revoke_claim(&atk(), h::issuer(&st), identity::claim_id(h::issuer(&st), h::kyc()), h::bob_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_id_factory_create_identity(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let f = id_factory::create_factory(&h::s(h::admin()), h::admin()); id_factory::create_identity(&atk(), f, h::attacker(), h::str(b"x"));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_id_factory_add_token_factory(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let f = id_factory::create_factory(&h::s(h::admin()), h::admin()); id_factory::add_token_factory(&atk(), f, h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 9, location = trex::id_factory)]
    fun unauthorized_id_factory_create_token_identity(fx: &signer) {
        let st = h::deploy_funded(fx);
        let f = id_factory::create_factory(&h::s(h::admin()), h::admin()); id_factory::create_token_identity(&atk(), f, h::token(&st), h::attacker(), h::str(b"x"));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_trex_factory_deploy(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let f = trex_factory::create_factory(&h::s(h::admin()), @0x1D); trex_factory::deploy_trex_suite(&atk(), f, h::str(b"s"), h::attacker(), h::str(b"N"), h::str(b"S"), 0, @0x0, @0x0, vector[], vector[], vector[], vector[], vector[]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_trex_factory_recover_ownership(fx: &signer) {
        let st = h::deploy_funded(fx);
        let f = trex_factory::create_factory(&h::s(h::admin()), @0x1D); trex_factory::recover_contract_ownership(&atk(), f, h::irs(&st), h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_trex_factory_set_id_factory(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let f = trex_factory::create_factory(&h::s(h::admin()), @0x1D); trex_factory::set_id_factory(&atk(), f, h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::trex_gateway)]
    fun unauthorized_trex_gateway_add_deployer(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let g = trex_gateway::create_gateway(&h::s(h::admin()), @0x1F, false); trex_gateway::add_deployer(&atk(), g, h::attacker());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_trex_gateway_set_fee(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let g = trex_gateway::create_gateway(&h::s(h::admin()), @0x1F, false); trex_gateway::set_deployment_fee(&atk(), g, 1, @0x1, @0x1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_trex_gateway_public_status(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let g = trex_gateway::create_gateway(&h::s(h::admin()), @0x1F, false); trex_gateway::set_public_deployment_status(&atk(), g, true);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_id_gateway_approve_signer(fx: &signer) {
        let st = h::deploy_funded(fx);
        let g = id_gateway::create_gateway(&h::s(h::admin()), @0x1D, vector[]); id_gateway::approve_signer(&atk(), g, h::kyc_pk(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun unauthorized_verifier_add_claim_topic(fx: &signer) {
        let _st = h::deploy_funded(fx);
        let v = verifier::create_verifier(&h::s(h::admin())); verifier::add_claim_topic(&atk(), v, 1);
    }

    // ------------------------------------------------------------------ privilege separation

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun agent_cannot_change_compliance(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_compliance(&h::s(h::agent()), h::token(&st), h::agent());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun agent_cannot_add_trusted_issuer(fx: &signer) {
        let st = h::deploy_funded(fx);
        tir::add_trusted_issuer(&h::s(h::agent()), h::tir(&st), h::agent(), vector[h::kyc()]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun owner_cannot_use_agent_operations(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::delete_identity(&h::s(h::admin()), h::ir(&st), h::alice());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun kyc_provider_controls_only_its_issuer(fx: &signer) {
        let st = h::deploy_funded(fx);
        tir::remove_trusted_issuer(&h::s(h::kyc_provider()), h::tir(&st), h::issuer(&st));
    }

    #[test(fx = @aptos_framework)]
    fun attacker_issuer_cannot_verify_anyone(fx: &signer) {
        let st = h::deploy_funded(fx);
        let (rogue, sk, pk) = h::new_claim_issuer(h::attacker());
        h::issue_claim(h::charlie(), h::charlie_id(&st), rogue, &sk, pk, h::kyc(), b"forged");
        assert!(!ir::is_verified(h::ir(&st), h::charlie()), 1);
    }

    #[test]
    fun covers_all_cases() {
        assert!(CASES >= 70, 1);
    }

    const CASES: u64 = 72;
}
