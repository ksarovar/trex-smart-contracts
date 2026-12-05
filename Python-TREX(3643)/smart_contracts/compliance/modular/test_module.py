"""Port of `compliance/modular/modules/TestModule.sol` (official test helper): a per-compliance switch that blocks
every transfer, used to exercise the module plumbing."""
from algopy import BoxMap, GlobalState, UInt64, arc4

from smart_contracts.common import errors as err
from smart_contracts.compliance.modular.abstract_module import AbstractModule


class TestModule(AbstractModule):
    def __init__(self) -> None:
        super().__init__()
        self.initialized = GlobalState(UInt64(0), key="init")
        self.compliance_data = BoxMap(UInt64, UInt64, key_prefix=b"d")
        self.blocked = BoxMap(UInt64, bool, key_prefix=b"b")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod
    def initialize(self) -> None:
        assert self.initialized.value == 0, err.ALREADY_INITIALIZED
        self.initialized.value = UInt64(1)

    @arc4.abimethod
    def do_something(self, value: arc4.UInt64) -> None:
        c = self.only_compliance_call()
        self.compliance_data[c] = value.native

    @arc4.abimethod
    def block_module(self, blocked: arc4.Bool) -> None:
        c = self.only_compliance_call()
        self.blocked[c] = blocked.native

    @arc4.abimethod
    def module_transfer_action(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64) -> None:
        self.assert_compliance_call()

    @arc4.abimethod
    def module_mint_action(self, to: arc4.Address, value: arc4.UInt64) -> None:
        self.assert_compliance_call()

    @arc4.abimethod
    def module_burn_action(self, from_: arc4.Address, value: arc4.UInt64) -> None:
        self.assert_compliance_call()

    @arc4.abimethod(readonly=True)
    def module_check(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64, compliance: arc4.UInt64) -> bool:
        return not self.blocked.get(compliance.native, default=False)

    @arc4.abimethod(readonly=True)
    def get_compliance_data(self, compliance: arc4.UInt64) -> UInt64:
        return self.compliance_data.get(compliance.native, default=UInt64(0))

    @arc4.abimethod(readonly=True)
    def can_compliance_bind(self, compliance: arc4.UInt64) -> bool:
        return True

    @arc4.abimethod(readonly=True)
    def is_plug_and_play(self) -> bool:
        return True

    @arc4.abimethod(readonly=True)
    def name(self) -> arc4.String:
        return arc4.String("TestModule")
