/// Port of `compliance/legacy/features/DayMonthLimits.sol`: daily and 30-day limits per sender ONCHAINID.
/// Token agents are exempt. Like the legacy feature, mints (from = @0x0) are subject to the limits too.
module trex::time_transfer_limits_module {
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::timestamp;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};

    /// compliance already bound
    const E_ALREADY_BOUND: u64 = 1;

    const MODULE_ID: vector<u8> = b"trex::time_transfer_limits_module";
    const DAY: u64 = 86400;
    const MONTH: u64 = 2592000; // 30 days

    struct TransferCounter has copy, drop, store {
        daily_count: u64,
        monthly_count: u64,
        daily_timer: u64,
        monthly_timer: u64,
    }

    struct Config has store {
        daily_limit: u64,
        monthly_limit: u64,
        users_counters: Table<address, TransferCounter>,
    }

    struct State has key {
        bound: Table<address, bool>,
        configs: Table<address, Config>,
    }

    #[event]
    struct DailyLimitUpdated has drop, store { compliance: address, new_daily_limit: u64 }
    #[event]
    struct MonthlyLimitUpdated has drop, store { compliance: address, new_monthly_limit: u64 }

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
            s.configs.add(compliance, Config { daily_limit: 0, monthly_limit: 0, users_counters: table::new() });
        };
        s.configs.borrow_mut(compliance)
    }

    public entry fun set_daily_limit(caller: &signer, compliance: address, new_daily_limit: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"set_daily_limit"));
        config_mut(&mut State[@trex], compliance).daily_limit = new_daily_limit;
        event::emit(DailyLimitUpdated { compliance, new_daily_limit });
    }

    public entry fun set_monthly_limit(caller: &signer, compliance: address, new_monthly_limit: u64) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"set_monthly_limit"));
        config_mut(&mut State[@trex], compliance).monthly_limit = new_monthly_limit;
        event::emit(MonthlyLimitUpdated { compliance, new_monthly_limit });
    }

    #[view]
    public fun daily_limit(compliance: address): u64 acquires State {
        let s = &State[@trex];
        if (s.configs.contains(compliance)) s.configs.borrow(compliance).daily_limit else 0
    }

    #[view]
    public fun monthly_limit(compliance: address): u64 acquires State {
        let s = &State[@trex];
        if (s.configs.contains(compliance)) s.configs.borrow(compliance).monthly_limit else 0
    }

    #[view]
    /// `usersCounters(identity)`: (dailyCount, monthlyCount, dailyTimer, monthlyTimer)
    public fun users_counters(compliance: address, identity: address): (u64, u64, u64, u64) acquires State {
        let c = counter(compliance, identity);
        (c.daily_count, c.monthly_count, c.daily_timer, c.monthly_timer)
    }

    fun counter(compliance: address, identity: address): TransferCounter acquires State {
        let s = &State[@trex];
        if (!s.configs.contains(compliance)) return TransferCounter { daily_count: 0, monthly_count: 0, daily_timer: 0, monthly_timer: 0 };
        let t = &s.configs.borrow(compliance).users_counters;
        if (t.contains(identity)) *t.borrow(identity)
        else TransferCounter { daily_count: 0, monthly_count: 0, daily_timer: 0, monthly_timer: 0 }
    }

    #[persistent]
    public fun can_bind(_ctx: BindCtx): bool { true }

    #[persistent]
    /// `complianceCheckOnDayMonthLimits`
    public fun check(ctx: TransferCtx): bool acquires State {
        if (cx::ctx_from_is_agent(&ctx)) return true;
        let c = cx::ctx_compliance(&ctx);
        let v = cx::ctx_amount(&ctx);
        let (daily, monthly) = (daily_limit(c), monthly_limit(c));
        if (v > daily) return false;
        let k = counter(c, cx::ctx_from_identity(&ctx));
        let now = timestamp::now_seconds();
        let day_finished = k.daily_timer <= now;
        let month_finished = k.monthly_timer <= now;
        if (!day_finished && (k.daily_count + v > daily || k.monthly_count + v > monthly)) return false;
        if (day_finished && v + k.monthly_count > monthly) return month_finished;
        true
    }

    #[persistent]
    /// `_increaseCounters` (sender identity)
    public fun on_transfer(call: ComplianceCall, ctx: TransferCtx) acquires State {
        let c = cx::call_compliance(&call);
        let id = cx::ctx_from_identity(&ctx);
        let v = cx::ctx_amount(&ctx);
        let now = timestamp::now_seconds();
        let (daily, monthly) = (daily_limit(c), monthly_limit(c));
        let k = counter(c, id);
        if (k.daily_timer <= now) { k.daily_timer = now + DAY; k.daily_count = 0; };
        if (k.monthly_timer <= now) { k.monthly_timer = now + MONTH; k.monthly_count = 0; };
        if (k.daily_count + v <= daily) { k.daily_count = k.daily_count + v; };
        if (k.monthly_count + v <= monthly) { k.monthly_count = k.monthly_count + v; };
        config_mut(&mut State[@trex], c).users_counters.upsert(id, k);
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
