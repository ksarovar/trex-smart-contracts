"""Port of `compliance/legacy/features/MaxBalance.sol`: no identity may hold more than `max_balance`."""
from algopy import BoxMap, GlobalState, UInt64, arc4

from smart_contracts.common import errors as err
from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance


class MaxBalanceCompliance(BasicCompliance):
    def __init__(self) -> None:
        super().__init__()
        self.max = GlobalState(UInt64(0), key="max")
        self.id_balances = BoxMap(UInt64, UInt64, key_prefix=b"ib")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    @arc4.abimethod
    def set_max_balance(self, max: arc4.UInt64) -> None:
        self.only_owner()
        self.max.value = max.native
        arc4.emit("MaxBalanceSet(uint64)", max)

    @arc4.abimethod(readonly=True)
    def max_balance(self) -> UInt64:
        return self.max.value

    @arc4.abimethod(readonly=True)
    def id_balance(self, identity: arc4.UInt64) -> UInt64:
        return self.id_balances.get(identity.native, default=UInt64(0))

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()
        id_from = self.identity_of(from_.native)
        id_to = self.identity_of(to.native)
        self.id_balances[id_to] = self.id_balances.get(id_to, default=UInt64(0)) + amount.native
        self.id_balances[id_from] = self.id_balances.get(id_from, default=UInt64(0)) - amount.native
        assert self.id_balances[id_to] <= self.max.value, err.POST_TRANSFER_TOO_HIGH

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()
        id_to = self.identity_of(to.native)
        self.id_balances[id_to] = self.id_balances.get(id_to, default=UInt64(0)) + amount.native
        assert self.id_balances[id_to] <= self.max.value, err.POST_MINT_TOO_HIGH

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()
        id_from = self.identity_of(from_.native)
        self.id_balances[id_from] = self.id_balances.get(id_from, default=UInt64(0)) - amount.native

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.compliance_check_on_max_balance(from_, to, amount)

    @arc4.abimethod(readonly=True)
    def compliance_check_on_max_balance(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        if amount.native > self.max.value:
            return False
        return self.id_balances.get(self.identity_of(to.native), default=UInt64(0)) + amount.native <= self.max.value
