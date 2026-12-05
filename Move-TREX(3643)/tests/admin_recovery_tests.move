#[test_only]
/// Port of Hardhat `test/unit/admin-recovery.test.ts`
module trex::admin_recovery_tests {
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::roles;
    use trex::identity;
    use trex::identity_registry as ir;

    fun agent(): signer { h::s(h::agent()) }

    #[test(fx = @aptos_framework)]
    fun added_agent_operates_removed_agent_cannot(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        roles::add_agent(&h::s(h::admin()), t, h::outsider());
        token::mint(&h::s(h::outsider()), t, h::alice(), 1);
        roles::remove_agent(&h::s(h::admin()), t, h::outsider());
        assert!(!roles::is_agent(t, h::outsider()), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun token_agent_is_not_ir_agent(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::add_agent(&h::s(h::admin()), h::token(&st), h::outsider());
        ir::delete_identity(&h::s(h::outsider()), h::ir(&st), h::bob());
    }

    // ------------------------------------------------------------------ pause

    #[test(fx = @aptos_framework)]
    fun pause_blocks_investors_not_agents(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::pause(&agent(), t);
        assert!(token::paused(t), 1);
        token::mint(&agent(), t, h::alice(), 1); // not gated by pause (official behaviour)
        token::forced_transfer(&agent(), t, h::alice(), h::bob(), 1);
        token::unpause(&agent(), t);
        token::transfer(&h::s(h::alice()), t, h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::token)]
    fun transfer_while_paused(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::pause(&agent(), h::token(&st));
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::token)]
    fun transfer_from_while_paused(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::approve(&h::s(h::alice()), t, h::bob(), 10);
        token::pause(&agent(), t);
        token::transfer_from(&h::s(h::bob()), t, h::alice(), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::token)]
    fun pause_twice(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::pause(&agent(), h::token(&st));
        token::pause(&agent(), h::token(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::token)]
    fun unpause_when_not_paused(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::unpause(&agent(), h::token(&st));
    }

    // ------------------------------------------------------------------ freezing

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::token)]
    fun frozen_wallet_cannot_receive(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_address_frozen(&agent(), h::token(&st), h::bob(), true);
        assert!(token::is_frozen(h::token(&st), h::bob()), 1);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun unfreeze_restores(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::set_address_frozen(&agent(), t, h::bob(), true);
        token::set_address_frozen(&agent(), t, h::bob(), false);
        token::transfer(&h::s(h::bob()), t, h::alice(), 1);
        token::batch_set_address_frozen(&agent(), t, vector[h::alice(), h::bob()], vector[true, true]);
        assert!(token::is_frozen(t, h::alice()) && token::is_frozen(t, h::bob()), 1);
    }

    #[test(fx = @aptos_framework)]
    fun partial_freeze_limits_transferable_balance(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::freeze_partial_tokens(&agent(), t, h::alice(), 600);
        assert!(token::get_frozen_tokens(t, h::alice()) == 600 && token::balance_of(t, h::alice()) == 1000, 1);
        token::transfer(&h::s(h::alice()), t, h::bob(), 400);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 7, location = trex::token)]
    fun partial_freeze_blocks_excess(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::freeze_partial_tokens(&agent(), h::token(&st), h::alice(), 600);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 401);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 13, location = trex::token)]
    fun freeze_more_than_balance(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::freeze_partial_tokens(&agent(), h::token(&st), h::bob(), 501);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 14, location = trex::token)]
    fun unfreeze_more_than_frozen(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::freeze_partial_tokens(&agent(), h::token(&st), h::bob(), 100);
        token::unfreeze_partial_tokens(&agent(), h::token(&st), h::bob(), 101);
    }

    #[test(fx = @aptos_framework)]
    fun batch_partial_freeze(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::batch_freeze_partial_tokens(&agent(), t, vector[h::alice(), h::bob()], vector[300, 200]);
        token::batch_unfreeze_partial_tokens(&agent(), t, vector[h::alice(), h::bob()], vector[100, 200]);
        assert!(token::get_frozen_tokens(t, h::alice()) == 200 && token::get_frozen_tokens(t, h::bob()) == 0, 1);
    }

    // ------------------------------------------------------------------ forced transfers

    #[test(fx = @aptos_framework)]
    fun forced_transfer_from_frozen_wallet(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::set_address_frozen(&agent(), t, h::alice(), true);
        token::forced_transfer(&agent(), t, h::alice(), h::bob(), 200);
        assert!(token::balance_of(t, h::alice()) == 800 && token::balance_of(t, h::bob()) == 700, 1);
    }

    #[test(fx = @aptos_framework)]
    fun forced_transfer_unfreezes_shortfall(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::freeze_partial_tokens(&agent(), t, h::alice(), 900);
        token::forced_transfer(&agent(), t, h::alice(), h::bob(), 300);
        assert!(token::get_frozen_tokens(t, h::alice()) == 700, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun forced_transfer_needs_verified_receiver(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::forced_transfer(&agent(), h::token(&st), h::alice(), h::charlie(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 9, location = trex::token)]
    fun forced_transfer_balance_too_low(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::forced_transfer(&agent(), h::token(&st), h::alice(), h::bob(), 1001);
    }

    #[test(fx = @aptos_framework)]
    fun batch_forced_transfer(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::batch_forced_transfer(&agent(), t, vector[h::alice(), h::bob()], vector[h::bob(), h::alice()], vector[10, 20]);
        assert!(token::balance_of(t, h::alice()) == 1010, 1);
    }

    // ------------------------------------------------------------------ recovery

    #[test(fx = @aptos_framework)]
    fun recovery_moves_everything(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        identity::add_key(&h::s(h::alice()), h::alice_id(&st), identity::address_key(h::alice_new()), 1, 1);
        token::freeze_partial_tokens(&agent(), t, h::alice(), 250);
        token::set_address_frozen(&agent(), t, h::alice(), true);
        token::recovery_address(&agent(), t, h::alice(), h::alice_new(), h::alice_id(&st));
        assert!(token::balance_of(t, h::alice()) == 0, 1);
        assert!(token::balance_of(t, h::alice_new()) == 1000, 2);
        assert!(token::get_frozen_tokens(t, h::alice_new()) == 250, 3);
        assert!(token::get_frozen_tokens(t, h::alice()) == 0, 4);
        assert!(token::is_frozen(t, h::alice_new()), 5);
        assert!(!ir::contains(h::ir(&st), h::alice()), 6);
        assert!(ir::identity(h::ir(&st), h::alice_new()) == h::alice_id(&st), 7);
        assert!(ir::investor_country(h::ir(&st), h::alice_new()) == h::us(), 8);
        assert!(ir::is_verified(h::ir(&st), h::alice_new()), 9);
        assert!(token::total_supply(t) == 1500, 10);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 16, location = trex::token)]
    fun recovery_without_management_key(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::recovery_address(&agent(), h::token(&st), h::alice(), h::attacker(), h::alice_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 15, location = trex::token)]
    fun recovery_of_empty_wallet(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::recovery_address(&agent(), h::token(&st), h::charlie(), h::alice_new(), h::alice_id(&st));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun recovery_by_non_agent(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::recovery_address(&h::s(h::alice()), h::token(&st), h::alice(), h::alice_new(), h::alice_id(&st));
    }

    // ------------------------------------------------------------------ identity replacement & removal

    #[test(fx = @aptos_framework)]
    fun identity_replacement(fx: &signer) {
        let st = h::deploy_funded(fx);
        let new_id = identity::create_identity(&h::s(h::admin()), h::alice());
        ir::update_identity(&agent(), h::ir(&st), h::alice(), new_id);
        assert!(ir::identity(h::ir(&st), h::alice()) == new_id, 1);
        assert!(!ir::is_verified(h::ir(&st), h::alice()), 2);
        h::issue_claim(h::alice(), new_id, h::issuer(&st), h::kyc_sk(&st), h::kyc_pk(&st), h::kyc(), b"KYC=PASSED");
        token::transfer(&h::s(h::bob()), h::token(&st), h::alice(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun investor_removal_and_clawback(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        ir::delete_identity(&agent(), h::ir(&st), h::bob());
        assert!(!token::can_transfer(t, h::alice(), h::bob(), 1), 1);
        assert!(token::balance_of(t, h::bob()) == 500, 2);
        token::forced_transfer(&agent(), t, h::bob(), h::alice(), 500);
        assert!(token::balance_of(t, h::bob()) == 0, 3);
        ir::register_identity(&agent(), h::ir(&st), h::bob(), h::bob_id(&st), h::gb());
        assert!(ir::is_verified(h::ir(&st), h::bob()), 4);
    }
}
