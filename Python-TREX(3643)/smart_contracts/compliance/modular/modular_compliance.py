"""Port of `compliance/modular/ModularCompliance.sol`: bound to one token, holds up to 25 modules (apps). Every
transfer asks each module `module_check`; after balances move, each module's action hook runs."""
from algopy import Application, Box, Bytes, Global, GlobalState, TransactionType, Txn, UInt64, arc4, op, urange

from smart_contracts.common import errors as err
from smart_contracts.common.authority import Upgradable
from smart_contracts.common.interfaces import IModule
from smart_contracts.common.roles import Ownable

Apps = arc4.DynamicArray[arc4.UInt64]


class ModularCompliance(Ownable, Upgradable):
    def __init__(self) -> None:
        Ownable.__init__(self)
        Upgradable.__init__(self)
        self.token_bound = GlobalState(UInt64(0), key="token")
        self.modules = Box(Apps, key=b"modules")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address, implementation_authority: UInt64) -> None:
        self._init_owner(owner.native)
        self._init_authority(implementation_authority, Bytes(b"MC"))

    def _only_token(self) -> None:
        assert self.token_bound.value != 0 and Global.caller_application_id == self.token_bound.value, err.NOT_BOUND_TOKEN

    def _module_list(self) -> Apps:
        return self.modules.get(default=Apps()).copy()

    def _is_bound(self, module: arc4.UInt64) -> bool:
        mods = self._module_list()
        for i in urange(mods.length):
            if mods[i] == module:
                return True
        return False

    # ------------------------------------------------------------------ token binding

    @arc4.abimethod
    def bind_token(self, token: arc4.UInt64) -> None:
        is_token = token.native != 0 and Global.caller_application_id == token.native
        assert Txn.sender == self.owner.value or (self.token_bound.value == 0 and is_token), err.ONLY_OWNER_OR_TOKEN
        assert token.native != 0, err.ZERO_ADDRESS
        self.token_bound.value = token.native
        arc4.emit("TokenBound(uint64)", token)

    @arc4.abimethod
    def unbind_token(self, token: arc4.UInt64) -> None:
        is_token = token.native != 0 and Global.caller_application_id == token.native
        assert Txn.sender == self.owner.value or is_token, err.ONLY_OWNER_OR_TOKEN
        assert token.native == self.token_bound.value, err.TOKEN_NOT_BOUND
        assert token.native != 0, err.ZERO_ADDRESS
        self.token_bound.value = UInt64(0)
        arc4.emit("TokenUnbound(uint64)", token)

    # ------------------------------------------------------------------ hooks (bound token only)

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self._only_token()
        assert from_.native != Global.zero_address and to.native != Global.zero_address, err.ZERO_ADDRESS
        assert amount.native > 0, err.NO_VALUE_TRANSFER
        mods = self._module_list()
        for i in urange(mods.length):
            arc4.abi_call(IModule.module_transfer_action, from_, to, amount, app_id=mods[i].native, fee=0)

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        self._only_token()
        assert to.native != Global.zero_address, err.ZERO_ADDRESS
        assert amount.native > 0, err.NO_VALUE_MINT
        mods = self._module_list()
        for i in urange(mods.length):
            arc4.abi_call(IModule.module_mint_action, to, amount, app_id=mods[i].native, fee=0)

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        self._only_token()
        assert from_.native != Global.zero_address, err.ZERO_ADDRESS
        assert amount.native > 0, err.NO_VALUE_BURN
        mods = self._module_list()
        for i in urange(mods.length):
            arc4.abi_call(IModule.module_burn_action, from_, amount, app_id=mods[i].native, fee=0)

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        mods = self._module_list()
        me = arc4.UInt64(Global.current_application_id.id)
        for i in urange(mods.length):
            ok, _t = arc4.abi_call(IModule.module_check, from_, to, amount, me, app_id=mods[i].native, fee=0)
            if not ok.native:
                return False
        return True

    # ------------------------------------------------------------------ modules (owner)

    @arc4.abimethod
    def add_module(self, module: arc4.UInt64) -> None:
        self.only_owner()
        assert module.native != 0, err.ZERO_ADDRESS
        assert not self._is_bound(module), err.MODULE_ALREADY_BOUND
        mods = self._module_list()
        assert mods.length < 25, err.TOO_MANY_MODULES
        me = arc4.UInt64(Global.current_application_id.id)
        plug, _t = arc4.abi_call(IModule.is_plug_and_play, app_id=module.native, fee=0)
        if not plug.native:
            can, _t2 = arc4.abi_call(IModule.can_compliance_bind, me, app_id=module.native, fee=0)
            assert can.native, err.CANNOT_BIND
        arc4.abi_call(IModule.bind_compliance, me, app_id=module.native, fee=0)
        mods.append(module)
        if self.modules:
            del self.modules.value
        self.modules.value = mods.copy()
        arc4.emit("ModuleAdded(uint64)", module)

    @arc4.abimethod
    def remove_module(self, module: arc4.UInt64) -> None:
        self.only_owner()
        assert module.native != 0, err.ZERO_ADDRESS
        assert self._is_bound(module), err.MODULE_NOT_BOUND
        arc4.abi_call(IModule.unbind_compliance, arc4.UInt64(Global.current_application_id.id), app_id=module.native, fee=0)
        mods = self._module_list()
        rest = Apps()
        for i in urange(mods.length):
            if mods[i] != module:
                rest.append(mods[i])
        del self.modules.value
        if rest.length > 0:
            self.modules.value = rest.copy()
        arc4.emit("ModuleRemoved(uint64)", module)

    @arc4.abimethod
    def call_module_function(self, module: arc4.UInt64, app_args: arc4.DynamicArray[arc4.DynamicBytes]) -> None:
        """`callModuleFunction(callData, module)`: `app_args` are the raw application arguments (selector first)."""
        self.only_owner()
        assert self._is_bound(module), err.CALL_ONLY_BOUND_MODULE
        op.ITxnCreate.begin()
        op.ITxnCreate.set_type_enum(TransactionType.ApplicationCall)
        op.ITxnCreate.set_application_id(module.native)
        for i in urange(app_args.length):
            op.ITxnCreate.set_application_args(app_args[i].native)
        op.ITxnCreate.set_fee(0)
        op.ITxnCreate.submit()
        selector = app_args[0].native if app_args.length > 0 else Bytes()
        arc4.emit("ModuleInteraction(uint64,byte[])", module, arc4.DynamicBytes(selector))

    # ------------------------------------------------------------------ views

    @arc4.abimethod(readonly=True)
    def is_module_bound(self, module: arc4.UInt64) -> bool:
        return self._is_bound(module)

    @arc4.abimethod(readonly=True)
    def get_modules(self) -> Apps:
        return self._module_list()

    @arc4.abimethod(readonly=True)
    def get_token_bound(self) -> UInt64:
        return self.token_bound.value
