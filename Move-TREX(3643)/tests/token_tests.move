#[test_only]
/// Port of Hardhat `test/unit/token.test.ts`
module trex::token_tests {
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::roles;
    use trex::modular_compliance as mc;

    // ------------------------------------------------------------------ deployment & metadata

    #[test(fx = @aptos_framework)]
    fun metadata_and_wiring(fx: &signer) {
        let st = h::deploy_suite(fx);
        let t = h::token(&st);
        assert!(token::name(t) == h::str(b"Test Security Token"), 1);
        assert!(token::symbol(t) == h::str(b"TST"), 2);
        assert!(token::decimals(t) == 0, 3);
        assert!(token::version() == h::str(b"4.1.3"), 4);
        assert!(token::onchain_id(t) == h::token_identity(&st), 5);
        assert!(token::total_supply(t) == 0, 6);
        assert!(token::balance_of(t, h::alice()) == 0, 7);
        assert!(token::identity_registry(t) == h::ir(&st), 8);
        assert!(token::compliance(t) == h::mc(&st), 9);
        assert!(mc::get_token_bound(h::mc(&st)) == t, 10);
        assert!(!token::paused(t), 11);
    }

    #[test(fx = @aptos_framework)]
    fun owner_updates_token_information(fx: &signer) {
        let st = h::deploy_suite(fx);
        let t = h::token(&st);
        token::set_name(&h::s(h::admin()), t, h::str(b"Renamed Test Token"));
        token::set_symbol(&h::s(h::admin()), t, h::str(b"RTT"));
        assert!(token::name(t) == h::str(b"Renamed Test Token"), 1);
        assert!(token::symbol(t) == h::str(b"RTT"), 2);
        token::set_onchain_id(&h::s(h::admin()), t, @0x0);
        assert!(token::onchain_id(t) == @0x0, 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun agent_cannot_set_name(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::set_name(&h::s(h::agent()), h::token(&st), h::str(b"x"));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 4, location = trex::token)]
    fun empty_symbol_rejected(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::set_symbol(&h::s(h::admin()), h::token(&st), h::str(b""));
    }

    // ------------------------------------------------------------------ minting

    #[test(fx = @aptos_framework)]
    fun agent_mints_to_verified_investor(fx: &signer) {
        let st = h::deploy_suite(fx);
        let t = h::token(&st);
        token::mint(&h::s(h::agent()), t, h::alice(), 1000);
        assert!(token::balance_of(t, h::alice()) == 1000, 1);
        assert!(token::total_supply(t) == 1000, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 10, location = trex::token)]
    fun mint_to_charlie_refused(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::mint(&h::s(h::agent()), h::token(&st), h::charlie(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 10, location = trex::token)]
    fun mint_to_david_refused(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::mint(&h::s(h::agent()), h::token(&st), h::david(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 10, location = trex::token)]
    fun mint_to_outsider_refused(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::mint(&h::s(h::agent()), h::token(&st), h::outsider(), 1);
    }

    #[test(fx = @aptos_framework)]
    fun batch_mint(fx: &signer) {
        let st = h::deploy_suite(fx);
        let t = h::token(&st);
        token::batch_mint(&h::s(h::agent()), t, vector[h::alice(), h::bob()], vector[10, 20]);
        assert!(token::balance_of(t, h::alice()) == 10 && token::balance_of(t, h::bob()) == 20, 1);
        assert!(token::total_supply(t) == 30, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun owner_cannot_mint(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::mint(&h::s(h::admin()), h::token(&st), h::alice(), 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun investor_cannot_mint(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::mint(&h::s(h::alice()), h::token(&st), h::alice(), 1);
    }

    // ------------------------------------------------------------------ burning

    #[test(fx = @aptos_framework)]
    fun agent_burns(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::burn(&h::s(h::agent()), t, h::alice(), 100);
        assert!(token::balance_of(t, h::alice()) == 900, 1);
        assert!(token::total_supply(t) == 1400, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 12, location = trex::token)]
    fun cannot_burn_more_than_balance(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::burn(&h::s(h::agent()), h::token(&st), h::bob(), 501);
    }

    #[test(fx = @aptos_framework)]
    fun burning_into_frozen_tokens_unfreezes_shortfall(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::freeze_partial_tokens(&h::s(h::agent()), t, h::alice(), 900);
        token::burn(&h::s(h::agent()), t, h::alice(), 300); // free 100 -> unfreeze 200
        assert!(token::get_frozen_tokens(t, h::alice()) == 700, 1);
        assert!(token::balance_of(t, h::alice()) == 700, 2);
    }

    #[test(fx = @aptos_framework)]
    fun batch_burn(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::batch_burn(&h::s(h::agent()), t, vector[h::alice(), h::bob()], vector[1, 2]);
        assert!(token::total_supply(t) == 1497, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::roles)]
    fun investor_cannot_burn(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::burn(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    // ------------------------------------------------------------------ transfers

    #[test(fx = @aptos_framework)]
    fun transfer_between_verified_investors(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::transfer(&h::s(h::alice()), t, h::bob(), 300);
        assert!(token::balance_of(t, h::alice()) == 700, 1);
        assert!(token::balance_of(t, h::bob()) == 800, 2);
        assert!(token::total_supply(t) == 1500, 3);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 7, location = trex::token)]
    fun transfer_above_free_balance(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1001);
    }

    #[test(fx = @aptos_framework)]
    fun batch_transfer(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::batch_transfer(&h::s(h::alice()), t, vector[h::bob(), h::bob()], vector[100, 50]);
        assert!(token::balance_of(t, h::bob()) == 650, 1);
    }

    // ------------------------------------------------------------------ approvals & transfer_from

    #[test(fx = @aptos_framework)]
    fun approve_increase_decrease(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::approve(&h::s(h::alice()), t, h::charlie(), 100);
        assert!(token::allowance(t, h::alice(), h::charlie()) == 100, 1);
        token::increase_allowance(&h::s(h::alice()), t, h::charlie(), 50);
        assert!(token::allowance(t, h::alice(), h::charlie()) == 150, 2);
        token::decrease_allowance(&h::s(h::alice()), t, h::charlie(), 120);
        assert!(token::allowance(t, h::alice(), h::charlie()) == 30, 3);
    }

    #[test(fx = @aptos_framework)]
    fun transfer_from_by_unverified_spender(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::approve(&h::s(h::alice()), t, h::charlie(), 400);
        token::transfer_from(&h::s(h::charlie()), t, h::alice(), h::bob(), 300);
        assert!(token::allowance(t, h::alice(), h::charlie()) == 100, 1);
        assert!(token::balance_of(t, h::alice()) == 700 && token::balance_of(t, h::bob()) == 800, 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 17, location = trex::token)]
    fun transfer_from_above_allowance(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::approve(&h::s(h::alice()), t, h::charlie(), 10);
        token::transfer_from(&h::s(h::charlie()), t, h::alice(), h::bob(), 11);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun transfer_from_to_unverified(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::approve(&h::s(h::alice()), t, h::bob(), 100);
        token::transfer_from(&h::s(h::bob()), t, h::alice(), h::charlie(), 10);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 19, location = trex::token)]
    fun approve_to_zero_address(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::approve(&h::s(h::alice()), h::token(&st), @0x0, 1);
    }

    // ------------------------------------------------------------------ invariants & roles

    fun sum(t: address): u64 { token::balance_of(t, h::alice()) + token::balance_of(t, h::bob()) }

    #[test(fx = @aptos_framework)]
    fun balances_always_sum_to_supply(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        assert!(sum(t) == token::total_supply(t), 1);
        token::transfer(&h::s(h::alice()), t, h::bob(), 123);
        assert!(sum(t) == token::total_supply(t), 2);
        token::burn(&h::s(h::agent()), t, h::bob(), 23);
        assert!(sum(t) == token::total_supply(t), 3);
        token::mint(&h::s(h::agent()), t, h::alice(), 77);
        assert!(sum(t) == token::total_supply(t) && token::total_supply(t) == 1554, 4);
    }

    #[test(fx = @aptos_framework)]
    fun roles_are_distinct(fx: &signer) {
        let st = h::deploy_suite(fx);
        let t = h::token(&st);
        assert!(roles::owner(t) == h::admin(), 1);
        assert!(roles::is_agent(t, h::agent()), 2);
        assert!(!roles::is_agent(t, h::admin()), 3);
    }

    #[test(fx = @aptos_framework)]
    fun owner_adds_and_removes_agents(fx: &signer) {
        let st = h::deploy_suite(fx);
        let t = h::token(&st);
        roles::add_agent(&h::s(h::admin()), t, h::bob());
        assert!(roles::is_agent(t, h::bob()), 1);
        roles::remove_agent(&h::s(h::admin()), t, h::bob());
        assert!(!roles::is_agent(t, h::bob()), 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::roles)]
    fun duplicate_agent_rejected(fx: &signer) {
        let st = h::deploy_suite(fx);
        roles::add_agent(&h::s(h::admin()), h::token(&st), h::agent());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::roles)]
    fun removing_non_agent_rejected(fx: &signer) {
        let st = h::deploy_suite(fx);
        roles::remove_agent(&h::s(h::admin()), h::token(&st), h::bob());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun agent_cannot_take_ownership(fx: &signer) {
        let st = h::deploy_suite(fx);
        roles::transfer_ownership(&h::s(h::agent()), h::token(&st), h::agent());
    }

    #[test(fx = @aptos_framework)]
    fun ownership_transfer(fx: &signer) {
        let st = h::deploy_suite(fx);
        let t = h::token(&st);
        roles::transfer_ownership(&h::s(h::admin()), t, h::bob());
        assert!(roles::owner(t) == h::bob(), 1);
        token::set_name(&h::s(h::bob()), t, h::str(b"New Owner Name"));
        assert!(token::name(t) == h::str(b"New Owner Name"), 2);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::roles)]
    fun old_owner_loses_powers(fx: &signer) {
        let st = h::deploy_suite(fx);
        roles::transfer_ownership(&h::s(h::admin()), h::token(&st), h::bob());
        token::set_name(&h::s(h::admin()), h::token(&st), h::str(b"x"));
    }
}
