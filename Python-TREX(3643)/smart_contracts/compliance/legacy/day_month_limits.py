"""Port of `compliance/legacy/features/DayMonthLimits.sol`: per-identity daily and monthly outflow limits
(token agents exempt). Time = latest block timestamp."""
from algopy import BoxMap, Global, GlobalState, UInt64, arc4

from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance

DAY = 86_400
MONTH = 2_592_000


class Counters(arc4.Struct):
    daily_count: arc4.UInt64
    monthly_count: arc4.UInt64
    daily_timer: arc4.UInt64
    monthly_timer: arc4.UInt64


class DayMonthLimitsCompliance(BasicCompliance):
    def __init__(self) -> None:
        super().__init__()
        self.daily = GlobalState(UInt64(0), key="daily")
        self.monthly = GlobalState(UInt64(0), key="monthly")
        self.counters = BoxMap(UInt64, Counters, key_prefix=b"uc")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    @arc4.abimethod
    def set_daily_limit(self, new_daily_limit: arc4.UInt64) -> None:
        self.only_owner()
        self.daily.value = new_daily_limit.native
        arc4.emit("DailyLimitUpdated(uint64)", new_daily_limit)

    @arc4.abimethod
    def set_monthly_limit(self, new_monthly_limit: arc4.UInt64) -> None:
        self.only_owner()
        self.monthly.value = new_monthly_limit.native
        arc4.emit("MonthlyLimitUpdated(uint64)", new_monthly_limit)

    @arc4.abimethod(readonly=True)
    def daily_limit(self) -> UInt64:
        return self.daily.value

    @arc4.abimethod(readonly=True)
    def monthly_limit(self) -> UInt64:
        return self.monthly.value

    def _counters(self, identity: UInt64) -> Counters:
        zero = arc4.UInt64(0)
        return self.counters.get(identity, default=Counters(zero, zero, zero, zero)).copy()

    @arc4.abimethod(readonly=True)
    def users_counters(self, identity: arc4.UInt64) -> Counters:
        return self._counters(identity.native)

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()
        identity = self.identity_of(from_.native)
        c = self._counters(identity)
        now = Global.latest_timestamp
        if c.daily_timer.native <= now:
            c.daily_timer = arc4.UInt64(now + DAY)
            c.daily_count = arc4.UInt64(0)
        if c.monthly_timer.native <= now:
            c.monthly_timer = arc4.UInt64(now + MONTH)
            c.monthly_count = arc4.UInt64(0)
        if c.daily_count.native + amount.native <= self.daily.value:
            c.daily_count = arc4.UInt64(c.daily_count.native + amount.native)
        if c.monthly_count.native + amount.native <= self.monthly.value:
            c.monthly_count = arc4.UInt64(c.monthly_count.native + amount.native)
        self.counters[identity] = c.copy()

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.compliance_check_on_day_month_limits(from_, to, amount)

    @arc4.abimethod(readonly=True)
    def compliance_check_on_day_month_limits(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        if self._is_token_agent(from_.native):
            return True
        value = amount.native
        if value > self.daily.value:
            return False
        c = self._counters(self.identity_of(from_.native))
        now = Global.latest_timestamp
        day_finished = c.daily_timer.native <= now
        month_finished = c.monthly_timer.native <= now
        if not day_finished and (c.daily_count.native + value > self.daily.value or c.monthly_count.native + value > self.monthly.value):
            return False
        if day_finished and value + c.monthly_count.native > self.monthly.value:
            return month_finished
        return True
