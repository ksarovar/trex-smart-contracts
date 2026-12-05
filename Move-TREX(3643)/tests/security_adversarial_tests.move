#[test_only]
/// Port of Hardhat `test/security/adversarial.test.ts` (adapted to Move semantics).
module trex::security_adversarial_tests {
    use std::string;
    use aptos_std::string_utils;
    use trex::helpers::{Self as h};
    use trex::token;
    use trex::roles;
    use trex::identity;
    use trex::identity_registry as ir;
    use trex::identity_registry_storage as irs;
    use trex::trusted_issuers_registry as tir;
    use trex::claim_topics_registry as ctr;
    use trex::modular_compliance as mc;

    fun agent(): signer { h::s(h::agent()) }
    fun admin(): signer { h::s(h::admin()) }

    // ------------------------------------------------------------------ re-entrancy

    #[test(fx = @aptos_framework)]
    #[expected_failure]
    fun hostile_module_cannot_reenter_the_token(fx: &signer) {
        // A malicious module installed by the owner tries to call back into the token during a transfer.
        // The Aptos VM rejects module re-entrancy, so the whole transaction aborts: no theft is possible.
        let st = h::deploy_funded(fx);
        trex::hostile_adder::add(&admin(), h::mc(&st));
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 10);
    }

    #[test(fx = @aptos_framework)]
    fun removing_the_hostile_module_restores_service(fx: &signer) {
        let st = h::deploy_funded(fx);
        trex::hostile_adder::add(&admin(), h::mc(&st));
        mc::remove_module(&admin(), h::mc(&st), trex::hostile_module::id());
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 10);
        assert!(token::balance_of(h::token(&st), h::bob()) == 510, 1);
    }

    // ------------------------------------------------------------------ zero addresses

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 10, location = trex::token)]
    fun mint_to_zero(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::mint(&agent(), h::token(&st), @0x0, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun transfer_to_zero(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::alice()), h::token(&st), @0x0, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity_registry_storage)]
    fun register_zero_wallet(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::register_identity(&agent(), h::ir(&st), @0x0, h::charlie_id(&st), h::us());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity_registry_storage)]
    fun register_zero_identity(fx: &signer) {
        let st = h::deploy_funded(fx);
        ir::register_identity(&agent(), h::ir(&st), h::outsider(), @0x0, h::us());
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 4, location = trex::roles)]
    fun add_zero_agent(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::add_agent(&admin(), h::token(&st), @0x0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::roles)]
    fun transfer_ownership_to_zero(fx: &signer) {
        let st = h::deploy_funded(fx);
        roles::transfer_ownership(&admin(), h::token(&st), @0x0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::trusted_issuers_registry)]
    fun zero_trusted_issuer(fx: &signer) {
        let st = h::deploy_funded(fx);
        tir::add_trusted_issuer(&admin(), h::tir(&st), @0x0, vector[h::kyc()]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::identity_registry_storage)]
    fun bind_zero_registry(fx: &signer) {
        let st = h::deploy_funded(fx);
        irs::bind_identity_registry(&admin(), h::irs(&st), @0x0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 2, location = trex::modular_compliance)]
    fun compliance_bind_zero_token(fx: &signer) {
        let st = h::deploy_funded(fx);
        mc::bind_token(&admin(), h::mc(&st), @0x0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 3, location = trex::token)]
    fun token_with_zero_registry(fx: &signer) {
        let st = h::deploy_suite(fx);
        token::create_token(&admin(), h::admin(), @0x0, h::mc(&st), h::str(b"N"), h::str(b"S"), 0, @0x0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::token)]
    fun token_with_19_decimals(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = mc::create_compliance(&admin(), h::admin());
        token::create_token(&admin(), h::admin(), h::ir(&st), c, h::str(b"N"), h::str(b"S"), 19, @0x0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 4, location = trex::token)]
    fun token_with_empty_name(fx: &signer) {
        let st = h::deploy_suite(fx);
        let c = mc::create_compliance(&admin(), h::admin());
        token::create_token(&admin(), h::admin(), h::ir(&st), c, h::str(b""), h::str(b"S"), 0, @0x0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun admin_footgun_zero_identity_registry_halts_transfers(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::set_identity_registry(&admin(), h::token(&st), @0x0);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 1);
    }

    // ------------------------------------------------------------------ integer & boundary conditions

    #[test(fx = @aptos_framework)]
    fun exact_balance_transfer(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::bob()), h::token(&st), h::alice(), 500);
        assert!(token::balance_of(h::token(&st), h::bob()) == 0, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 9, location = trex::modular_compliance)]
    fun zero_transfer_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::transfer(&h::s(h::alice()), h::token(&st), h::bob(), 0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 24, location = trex::token)]
    fun zero_mint_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::mint(&agent(), h::token(&st), h::alice(), 0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 24, location = trex::token)]
    fun zero_burn_rejected(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::burn(&agent(), h::token(&st), h::alice(), 0);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure]
    fun supply_beyond_u64_aborts(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::mint(&agent(), t, h::alice(), 18446744073709551615 - 1500);
        assert!(token::total_supply(t) == 18446744073709551615, 1);
        token::mint(&agent(), t, h::bob(), 1); // arithmetic abort, never a silent wrap
    }

    #[test(fx = @aptos_framework)]
    fun max_allowance_is_decremented(fx: &signer) {
        let st = h::deploy_funded(fx);
        let t = h::token(&st);
        token::approve(&h::s(h::alice()), t, h::bob(), 18446744073709551615);
        token::transfer_from(&h::s(h::bob()), t, h::alice(), h::bob(), 7);
        assert!(token::allowance(t, h::alice(), h::bob()) == 18446744073709551615 - 7, 1);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 18, location = trex::token)]
    fun decrease_allowance_below_zero(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::approve(&h::s(h::alice()), h::token(&st), h::bob(), 5);
        token::decrease_allowance(&h::s(h::alice()), h::token(&st), h::bob(), 6);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 20, location = trex::token)]
    fun mismatched_batch_lengths(fx: &signer) {
        let st = h::deploy_funded(fx);
        token::batch_transfer(&h::s(h::alice()), h::token(&st), vector[h::bob(), h::bob()], vector[1]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 8, location = trex::token)]
    fun partially_valid_batch_aborts_entirely(fx: &signer) {
        // First leg is valid, second is not: the transaction aborts and Move discards every change.
        let st = h::deploy_funded(fx);
        token::batch_transfer(&h::s(h::alice()), h::token(&st), vector[h::bob(), h::charlie()], vector[10, 10]);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 1, location = trex::claim_topics_registry)]
    fun max_15_required_topics(fx: &signer) {
        let st = h::deploy_suite(fx);
        for (i in 10..24) { ctr::add_claim_topic(&admin(), h::ctr(&st), (i as u256)); };
        assert!(ctr::get_claim_topics(h::ctr(&st)).length() == 15, 1);
        ctr::add_claim_topic(&admin(), h::ctr(&st), 99);
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 5, location = trex::modular_compliance)]
    fun max_25_modules(fx: &signer) {
        let st = h::deploy_suite(fx);
        for (i in 0..24) {
            let id = string::utf8(b"extra-");
            id.append(string_utils::to_string(&i));
            trex::hostile_adder::add_test_module_copy(&admin(), h::mc(&st), id);
        };
        assert!(mc::get_modules(h::mc(&st)).length() == 25, 1);
        trex::hostile_adder::add_test_module_copy(&admin(), h::mc(&st), string::utf8(b"one-too-many"));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 4, location = trex::trusted_issuers_registry)]
    fun max_15_topics_per_issuer(fx: &signer) {
        let st = h::deploy_suite(fx);
        let topics = vector[];
        for (i in 1..17) { topics.push_back((i as u256)); };
        tir::update_issuer_claim_topics(&admin(), h::tir(&st), h::issuer(&st), topics);
    }

    // ------------------------------------------------------------------ claim forgery

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::identity)]
    fun replayed_signature_on_other_identity(fx: &signer) {
        let st = h::deploy_suite(fx);
        let (_, _, _, sig, data, _) = identity::get_claim(h::alice_id(&st), identity::claim_id(h::issuer(&st), h::kyc()));
        identity::add_claim(&h::s(h::charlie()), h::charlie_id(&st), h::kyc(), 1, h::issuer(&st), sig, data, h::str(b""));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::identity)]
    fun signature_for_other_topic(fx: &signer) {
        let st = h::deploy_suite(fx);
        let sig = h::sign_claim(h::kyc_sk(&st), h::kyc_pk(&st), h::charlie_id(&st), h::accredited(), b"x");
        identity::add_claim(&h::s(h::charlie()), h::charlie_id(&st), h::kyc(), 1, h::issuer(&st), sig, b"x", h::str(b""));
    }

    #[test(fx = @aptos_framework)]
    #[expected_failure(abort_code = 6, location = trex::identity)]
    fun malformed_signature(fx: &signer) {
        let st = h::deploy_suite(fx);
        identity::add_claim(&h::s(h::charlie()), h::charlie_id(&st), h::kyc(), 1, h::issuer(&st), x"00", b"x", h::str(b""));
    }
}

#[test_only]
/// A malicious compliance module: its check tries to read the token (call back into a module that is
/// already executing). Used to show the VM blocks module re-entrancy.
module trex::hostile_module {
    use std::string::{Self, String};
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};
    use trex::token;

    public fun id(): String { string::utf8(b"hostile") }
    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), true, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }
    #[persistent] public fun can_bind(_c: BindCtx): bool { true }
    #[persistent] public fun check(ctx: TransferCtx): bool { token::balance_of(cx::ctx_token(&ctx), cx::ctx_from(&ctx)) >= 0 }
    #[persistent] public fun on_transfer(_call: ComplianceCall, ctx: TransferCtx) { token::pause(&aptos_framework::account::create_signer_for_test(@0xA6), cx::ctx_token(&ctx)); }
    #[persistent] public fun on_mint(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent] public fun on_burn(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent] public fun on_bind(_call: ComplianceCall) {}
    #[persistent] public fun on_unbind(_call: ComplianceCall) {}
}

#[test_only]
module trex::hostile_adder {
    use std::string::String;
    use trex::modular_compliance as mc;
    public fun add(caller: &signer, compliance: address) { mc::add_module(caller, compliance, trex::hostile_module::descriptor()) }
    public fun add_test_module_copy(caller: &signer, compliance: address, id: String) {
        mc::add_module(caller, compliance, mc::new_module_descriptor(
            id, true,
            trex::test_module::can_bind, trex::test_module::check, trex::test_module::on_transfer,
            trex::test_module::on_mint, trex::test_module::on_burn, trex::test_module::on_bind, trex::test_module::on_unbind,
        ))
    }
}
