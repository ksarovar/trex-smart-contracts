"""Port of `compliance/legacy/features/SupplyLimit.sol`: minting may not push the supply above the limit."""
from algopy import GlobalState, UInt64, arc4

from smart_contracts.common import errors as err
from smart_contracts.common.token_state import token_supply
from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance


class SupplyLimitCompliance(BasicCompliance):
    def __init__(self) -> None:
        super().__init__()
        self.limit = GlobalState(UInt64(0), key="limit")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    @arc4.abimethod
    def set_supply_limit(self, limit: arc4.UInt64) -> None:
        self.only_owner()
        self.limit.value = limit.native
        arc4.emit("SupplyLimitSet(uint64)", limit)

    @arc4.abimethod(readonly=True)
    def supply_limit(self) -> UInt64:
        return self.limit.value

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()
        assert token_supply(self.token_bound_app.value) <= self.limit.value, err.CANNOT_MINT_MORE

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.compliance_check_on_supply_limit(from_, to, amount)

    @arc4.abimethod(readonly=True)
    def compliance_check_on_supply_limit(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return True
