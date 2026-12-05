"""ONCHAINID `ImplementationAuthority`: publishes the program digest every Identity may upgrade to.

Global `implementation` = program digest (see `common/authority.py`); identities read it with app_global_get_ex."""
from algopy import Bytes, GlobalState, arc4

from smart_contracts.common import errors as err
from smart_contracts.common.interfaces import Bytes32
from smart_contracts.common.roles import Ownable


class ImplementationAuthority(Ownable):
    def __init__(self) -> None:
        super().__init__()
        self.implementation = GlobalState(Bytes(), key="implementation")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, implementation: Bytes32, owner: arc4.Address) -> None:
        self._init_owner(owner.native)
        self.implementation.value = implementation.bytes
        arc4.emit("UpdatedImplementation(byte[32])", implementation)

    @arc4.abimethod
    def update_implementation(self, new_implementation: Bytes32) -> None:
        self.only_owner()
        assert new_implementation.bytes != Bytes32.from_bytes(b"\x00" * 32).bytes, err.ZERO_ADDRESS
        self.implementation.value = new_implementation.bytes
        arc4.emit("UpdatedImplementation(byte[32])", new_implementation)

    @arc4.abimethod(readonly=True)
    def get_implementation(self) -> Bytes32:
        return Bytes32.from_bytes(self.implementation.value)
