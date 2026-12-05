"""Port of `compliance/legacy/features/ExchangeMonthlyLimits.sol`: per-investor monthly limit for transfers INTO
identities tagged as exchanges (token agents exempt). Counter keyed [exchange][investor] on write and read (the
upstream contract writes [investor][exchange] and reads [exchange][investor]; fixed as in the other ports)."""
from algopy import BoxMap, Bytes, Global, UInt64, arc4, op

from smart_contracts.common import errors as err
from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance

MONTH = 2_592_000


class ExchangeCounter(arc4.Struct):
    monthly_count: arc4.UInt64
    monthly_timer: arc4.UInt64


class ExchangeMonthlyLimitsCompliance(BasicCompliance):
    def __init__(self) -> None:
        super().__init__()
        self.exchanges = BoxMap(UInt64, bool, key_prefix=b"ex")
        self.limits = BoxMap(UInt64, UInt64, key_prefix=b"el")
        self.counters = BoxMap(Bytes, ExchangeCounter, key_prefix=b"ec")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    def _key(self, exchange_id: UInt64, investor_id: UInt64) -> Bytes:
        return op.itob(exchange_id) + op.itob(investor_id)

    def _counter(self, exchange_id: UInt64, investor_id: UInt64) -> ExchangeCounter:
        return self.counters.get(self._key(exchange_id, investor_id), default=ExchangeCounter(arc4.UInt64(0), arc4.UInt64(0))).copy()

    @arc4.abimethod
    def set_exchange_monthly_limit(self, exchange_id: arc4.UInt64, new_exchange_monthly_limit: arc4.UInt64) -> None:
        self.only_owner()
        self.limits[exchange_id.native] = new_exchange_monthly_limit.native
        arc4.emit("ExchangeMonthlyLimitUpdated(uint64,uint64)", exchange_id, new_exchange_monthly_limit)

    @arc4.abimethod
    def add_exchange_id(self, exchange_id: arc4.UInt64) -> None:
        self.only_owner()
        assert not self.exchanges.get(exchange_id.native, default=False), err.ALREADY_EXCHANGE
        self.exchanges[exchange_id.native] = True
        arc4.emit("ExchangeIDAdded(uint64)", exchange_id)

    @arc4.abimethod
    def remove_exchange_id(self, exchange_id: arc4.UInt64) -> None:
        self.only_owner()
        assert self.exchanges.get(exchange_id.native, default=False), err.NOT_EXCHANGE
        del self.exchanges[exchange_id.native]
        arc4.emit("ExchangeIDRemoved(uint64)", exchange_id)

    @arc4.abimethod(readonly=True)
    def is_exchange_id(self, exchange_id: arc4.UInt64) -> bool:
        return self.exchanges.get(exchange_id.native, default=False)

    @arc4.abimethod(readonly=True)
    def get_monthly_counter(self, exchange_id: arc4.UInt64, investor_id: arc4.UInt64) -> UInt64:
        return self._counter(exchange_id.native, investor_id.native).monthly_count.native

    @arc4.abimethod(readonly=True)
    def get_monthly_timer(self, exchange_id: arc4.UInt64, investor_id: arc4.UInt64) -> UInt64:
        return self._counter(exchange_id.native, investor_id.native).monthly_timer.native

    @arc4.abimethod(readonly=True)
    def get_exchange_monthly_limit(self, exchange_id: arc4.UInt64) -> UInt64:
        return self.limits.get(exchange_id.native, default=UInt64(0))

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()
        sender_id = self.identity_of(from_.native)
        receiver_id = self.identity_of(to.native)
        if self.exchanges.get(receiver_id, default=False) and not self._is_token_agent(from_.native):
            c = self._counter(receiver_id, sender_id)
            now = Global.latest_timestamp
            if c.monthly_timer.native <= now:
                c.monthly_timer = arc4.UInt64(now + MONTH)
                c.monthly_count = arc4.UInt64(0)
            if c.monthly_count.native + amount.native <= self.limits.get(receiver_id, default=UInt64(0)):
                c.monthly_count = arc4.UInt64(c.monthly_count.native + amount.native)
            self.counters[self._key(receiver_id, sender_id)] = c.copy()

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.compliance_check_on_exchange_monthly_limits(from_, to, amount)

    @arc4.abimethod(readonly=True)
    def compliance_check_on_exchange_monthly_limits(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        if from_.native == Global.zero_address or self._is_token_agent(from_.native):
            return True
        receiver_id = self.identity_of(to.native)
        if not self.exchanges.get(receiver_id, default=False):
            return True
        limit = self.limits.get(receiver_id, default=UInt64(0))
        if amount.native > limit:
            return False
        c = self._counter(receiver_id, self.identity_of(from_.native))
        month_finished = c.monthly_timer.native <= Global.latest_timestamp
        return not (not month_finished and c.monthly_count.native + amount.native > limit)
