"""Port of the project's `modules/ExampleMaxHoldersModule.sol`: caps the number of token holders per compliance.

Not plug-and-play: it can only bind before any token is issued (it counts holders from zero). Hooks run after the
token moved the balances; balances are read from the token (compliance -> bound token -> balance_of)."""
from algopy import Application, BoxMap, UInt64, arc4, op

from smart_contracts.common.token_state import token_balance, token_supply
from smart_contracts.compliance.modular.abstract_module import AbstractModule


class ExampleMaxHoldersModule(AbstractModule):
    def __init__(self) -> None:
        super().__init__()
        self.holder_limit = BoxMap(UInt64, UInt64, key_prefix=b"l")
        self.holder_count = BoxMap(UInt64, UInt64, key_prefix=b"n")

    def _token(self, compliance: UInt64) -> UInt64:
        """Bound token of a compliance, read from its global state (`token`) - no call, see common/token_state.py."""
        value, exists = op.AppGlobal.get_ex_uint64(Application(compliance), b"token")
        return value if exists else UInt64(0)

    def _balance(self, compliance: UInt64, account: arc4.Address) -> UInt64:
        return token_balance(self._token(compliance), account.native)

    def _concrete(self) -> None:
        pass

    @arc4.abimethod
    def set_holder_limit(self, limit: arc4.UInt64) -> None:
        c = self.only_compliance_call()
        self.holder_limit[c] = limit.native
        arc4.emit("HolderLimitSet(uint64,uint64)", arc4.UInt64(c), limit)

    @arc4.abimethod
    def module_transfer_action(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64) -> None:
        c = self.only_compliance_call()
        if from_ == to:
            return
        count = self.holder_count.get(c, default=UInt64(0))
        if self._balance(c, to) == value.native:
            count += 1
        if self._balance(c, from_) == 0:
            count -= 1
        self.holder_count[c] = count

    @arc4.abimethod
    def module_mint_action(self, to: arc4.Address, value: arc4.UInt64) -> None:
        c = self.only_compliance_call()
        if self._balance(c, to) == value.native:
            self.holder_count[c] = self.holder_count.get(c, default=UInt64(0)) + 1

    @arc4.abimethod
    def module_burn_action(self, from_: arc4.Address, value: arc4.UInt64) -> None:
        c = self.only_compliance_call()
        if self._balance(c, from_) == 0:
            self.holder_count[c] = self.holder_count.get(c, default=UInt64(0)) - 1

    @arc4.abimethod(readonly=True)
    def module_check(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64, compliance: arc4.UInt64) -> bool:
        if from_ == to:
            return True
        if self._balance(compliance.native, to) > 0:
            return True
        return self.holder_count.get(compliance.native, default=UInt64(0)) < self.holder_limit.get(compliance.native, default=UInt64(0))

    @arc4.abimethod(readonly=True)
    def get_holder_limit(self, compliance: arc4.UInt64) -> UInt64:
        return self.holder_limit.get(compliance.native, default=UInt64(0))

    @arc4.abimethod(readonly=True)
    def get_holder_count(self, compliance: arc4.UInt64) -> UInt64:
        return self.holder_count.get(compliance.native, default=UInt64(0))

    @arc4.abimethod(readonly=True)
    def can_compliance_bind(self, compliance: arc4.UInt64) -> bool:
        token = self._token(compliance.native)
        if token == 0:
            return True
        return token_supply(token) == 0

    @arc4.abimethod(readonly=True)
    def is_plug_and_play(self) -> bool:
        return False

    @arc4.abimethod(readonly=True)
    def name(self) -> arc4.String:
        return arc4.String("ExampleMaxHoldersModule")
