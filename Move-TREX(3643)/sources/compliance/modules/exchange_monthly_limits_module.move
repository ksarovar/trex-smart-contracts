/// Port of `compliance/legacy/features/ExchangeMonthlyLimits.sol`: limits how much an investor can send to
/// a tagged exchange ONCHAINID per 30 days.
///
/// DELIBERATE FIX: the Solidity legacy code calls `_increaseExchangeCounters(senderIdentity, receiverIdentity, v)`
/// although the parameters are `(exchangeID, investorID)`, so its 30-day counter never accumulates
/// (proved by the Hardhat test-bed). This port records the counter under [exchange][investor], so both the
/// per-transfer cap and the 30-day cap work as documented.
module trex::exchange_monthly_limits_module {
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::timestamp;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};

    /// ONCHAINID already tagged as exchange
    const E_ALREADY_EXCHANGE: u64 = 1;
    /// ONCHAINID not tagged as exchange
    const E_NOT_EXCHANGE: u64 = 2;
    /// compliance already bound
    const E_ALREADY_BOUND: u64 = 3;

    const MODULE_ID: vector<u8> = b"trex::exchange_monthly_limits_module";
    const MONTH: u64 = 2592000;

    struct CounterKey has copy, drop, store { exchange_id: address, investor_id: address }
    struct ExchangeTransferCounter has copy, drop, store { monthly_count: u64, monthly_timer: u64 }

    struct Config has store {
        exchange_monthly_limit: Table<address, u64>,
        exchange_counters: Table<CounterKey, ExchangeTransferCounter>,
        exchange_ids: Table<address, bool>,
    }

    struct State has key {
        bound: Table<address, bool>,
        configs: Table<address, Config>,
    }

    #[event]
    struct ExchangeMonthlyLimitUpdated has drop, store { compliance: address, exchange_id: address, new_exchange_monthly_limit: u64 }
    #[event]
    struct ExchangeIDAdded has drop, store { compliance: address, new_exchange_id: address }
    #[event]
    struct ExchangeIDRemoved has drop, store { compliance: address, exchange_id: address }

    fun init_module(publisher: &signer) {
        move_to(publisher, State { bound: table::new(), configs: table::new() });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }

    public fun id(): String { string::utf8(MODULE_ID) }

    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), true, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }

    fun config_mut(s: &mut State, compliance: address): &mut Config {
        if (!s.configs.contains(compliance)) {
            s.configs.add(compliance, Config { exchange_monthly_limit: table::new(), exchange_counters: table::new(), exchange_ids: table::new() });
        };
        s.configs.borrow_mut(compliance)
    }

    public entry fun set_exchange_monthly_limit(caller: &signer, compliance: address, exchange_id: address, new_limit: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"set_exchange_monthly_limit"));
        config_mut(&mut State[@trex], compliance).exchange_monthly_limit.upsert(exchange_id, new_limit);
        event::emit(ExchangeMonthlyLimitUpdated { compliance, exchange_id, new_exchange_monthly_limit: new_limit });
    }

    public entry fun add_exchange_id(caller: &signer, compliance: address, exchange_id: address) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"add_exchange_id"));
        assert!(!is_exchange_id(compliance, exchange_id), E_ALREADY_EXCHANGE);
        config_mut(&mut State[@trex], compliance).exchange_ids.upsert(exchange_id, true);
        event::emit(ExchangeIDAdded { compliance, new_exchange_id: exchange_id });
    }

    public entry fun remove_exchange_id(caller: &signer, compliance: address, exchange_id: address) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"remove_exchange_id"));
        assert!(is_exchange_id(compliance, exchange_id), E_NOT_EXCHANGE);
        config_mut(&mut State[@trex], compliance).exchange_ids.upsert(exchange_id, false);
        event::emit(ExchangeIDRemoved { compliance, exchange_id });
    }

    #[view]
    public fun is_exchange_id(compliance: address, exchange_id: address): bool acquires State {
        let s = &State[@trex];
        if (!s.configs.contains(compliance)) return false;
        let t = &s.configs.borrow(compliance).exchange_ids;
        t.contains(exchange_id) && *t.borrow(exchange_id)
    }

    fun counter(compliance: address, exchange_id: address, investor_id: address): ExchangeTransferCounter acquires State {
        let s = &State[@trex];
        let zero = ExchangeTransferCounter { monthly_count: 0, monthly_timer: 0 };
        if (!s.configs.contains(compliance)) return zero;
        let t = &s.configs.borrow(compliance).exchange_counters;
        let k = CounterKey { exchange_id, investor_id };
        if (t.contains(k)) *t.borrow(k) else zero
    }

    #[view]
    public fun get_monthly_counter(compliance: address, exchange_id: address, investor_id: address): u64 acquires State {
        counter(compliance, exchange_id, investor_id).monthly_count
    }

    #[view]
    public fun get_monthly_timer(compliance: address, exchange_id: address, investor_id: address): u64 acquires State {
        counter(compliance, exchange_id, investor_id).monthly_timer
    }

    #[view]
    public fun get_exchange_monthly_limit(compliance: address, exchange_id: address): u64 acquires State {
        let s = &State[@trex];
        if (!s.configs.contains(compliance)) return 0;
        let t = &s.configs.borrow(compliance).exchange_monthly_limit;
        if (t.contains(exchange_id)) *t.borrow(exchange_id) else 0
    }

    #[persistent]
    public fun can_bind(_ctx: BindCtx): bool { true }

    #[persistent]
    /// `complianceCheckOnExchangeMonthlyLimits`
    public fun check(ctx: TransferCtx): bool acquires State {
        let from = cx::ctx_from(&ctx);
        if (cx::ctx_from_is_agent(&ctx) || from == @0x0) return true;
        let c = cx::ctx_compliance(&ctx);
        let exchange = cx::ctx_to_identity(&ctx);
        if (!is_exchange_id(c, exchange)) return true;
        let v = cx::ctx_amount(&ctx);
        let limit = get_exchange_monthly_limit(c, exchange);
        if (v > limit) return false;
        let k = counter(c, exchange, cx::ctx_from_identity(&ctx));
        let month_finished = k.monthly_timer <= timestamp::now_seconds();
        !(!month_finished && k.monthly_count + v > limit)
    }

    #[persistent]
    public fun on_transfer(call: ComplianceCall, ctx: TransferCtx) acquires State {
        let c = cx::call_compliance(&call);
        let exchange = cx::ctx_to_identity(&ctx);
        if (!is_exchange_id(c, exchange) || cx::ctx_from_is_agent(&ctx)) return;
        let investor = cx::ctx_from_identity(&ctx);
        let v = cx::ctx_amount(&ctx);
        let now = timestamp::now_seconds();
        let k = counter(c, exchange, investor);
        if (k.monthly_timer <= now) { k.monthly_timer = now + MONTH; k.monthly_count = 0; };
        if (k.monthly_count + v <= get_exchange_monthly_limit(c, exchange)) { k.monthly_count = k.monthly_count + v; };
        config_mut(&mut State[@trex], c).exchange_counters.upsert(CounterKey { exchange_id: exchange, investor_id: investor }, k);
    }

    #[persistent]
    public fun on_mint(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent]
    public fun on_burn(_call: ComplianceCall, _ctx: TransferCtx) {}

    #[persistent]
    public fun on_bind(call: ComplianceCall) acquires State {
        let c = cx::call_compliance(&call);
        let s = &mut State[@trex];
        assert!(!(s.bound.contains(c) && *s.bound.borrow(c)), E_ALREADY_BOUND);
        s.bound.upsert(c, true);
    }

    #[persistent]
    public fun on_unbind(call: ComplianceCall) acquires State {
        State[@trex].bound.upsert(cx::call_compliance(&call), false);
    }
}
