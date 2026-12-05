"""Port of `compliance/legacy/DefaultCompliance.sol`: allows everything (hooks are no-ops without `onlyToken`, as upstream)."""
from algopy import arc4

from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance


class DefaultCompliance(BasicCompliance):
    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        pass

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        pass

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        pass

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return True
