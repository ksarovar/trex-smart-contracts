"""Port of `proxy/authority/TREXImplementationAuthority.sol`.

A version maps the six suite contract kinds to program digests. The digests of the version in use are mirrored in
global state (`d_TOKEN`, `d_IR`, `d_IRS`, `d_CTR`, `d_TIR`, `d_MC`) so suite contracts can read them with
`app_global_get_ex` when they upgrade themselves (see common/authority.py), and so the TREXFactory knows which
uploaded programs it may deploy."""
import typing

from algopy import Application, BoxMap, Bytes, Global, GlobalState, Txn, UInt64, arc4, op, subroutine

from smart_contracts.common import errors as err
from smart_contracts.common.interfaces import (
    IIAFactory, IIdentityRegistry, IProxy, IToken, ITREXFactory, ITREXImplementationAuthority, TREXContracts, Version,
)
from smart_contracts.common.roles import Ownable

ZERO32 = b"\x00" * 32


@subroutine
def _vkey(v: Version) -> Bytes:
    return v.bytes


class TREXImplementationAuthority(Ownable):
    def __init__(self) -> None:
        super().__init__()
        self.reference = GlobalState(UInt64(0), key="reference")
        self.trex_factory = GlobalState(UInt64(0), key="trex_factory")
        self.ia_factory = GlobalState(UInt64(0), key="ia_factory")
        self.current_version = GlobalState(Bytes(), key="version")
        self.d_token = GlobalState(Bytes(), key="d_TOKEN")
        self.d_ir = GlobalState(Bytes(), key="d_IR")
        self.d_irs = GlobalState(Bytes(), key="d_IRS")
        self.d_ctr = GlobalState(Bytes(), key="d_CTR")
        self.d_tir = GlobalState(Bytes(), key="d_TIR")
        self.d_mc = GlobalState(Bytes(), key="d_MC")
        self.contracts = BoxMap(Bytes, TREXContracts, key_prefix=b"v")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, reference_status: bool, trex_factory: UInt64, ia_factory: UInt64, owner: arc4.Address) -> None:
        self._init_owner(owner.native)
        self.reference.value = UInt64(1) if reference_status else UInt64(0)
        self.trex_factory.value = trex_factory
        self.ia_factory.value = ia_factory
        arc4.emit("ImplementationAuthoritySet(bool,uint64)", arc4.Bool(reference_status), arc4.UInt64(trex_factory))
        arc4.emit("IAFactorySet(uint64)", arc4.UInt64(ia_factory))

    # ------------------------------------------------------------------ internals

    def _reference_of_factory(self, factory: UInt64) -> UInt64:
        if factory == 0:
            return UInt64(0)
        ia, _t = arc4.abi_call(ITREXFactory.get_implementation_authority, app_id=factory, fee=0)
        return ia.native

    def _is_complete(self, c: TREXContracts) -> bool:
        z = Bytes(ZERO32)
        return (c.token_implementation.bytes != z and c.ctr_implementation.bytes != z and c.ir_implementation.bytes != z
                and c.irs_implementation.bytes != z and c.tir_implementation.bytes != z and c.mc_implementation.bytes != z)

    def _use(self, version: Version) -> None:
        c = self.contracts[_vkey(version)].copy()
        self.current_version.value = version.bytes
        self.d_token.value = c.token_implementation.bytes
        self.d_ir.value = c.ir_implementation.bytes
        self.d_irs.value = c.irs_implementation.bytes
        self.d_ctr.value = c.ctr_implementation.bytes
        self.d_tir.value = c.tir_implementation.bytes
        self.d_mc.value = c.mc_implementation.bytes
        arc4.emit("VersionUpdated((uint8,uint8,uint8))", version)

    def _owner_of(self, app: UInt64) -> Bytes:
        value, exists = op.AppGlobal.get_ex_bytes(Application(app), b"owner")
        return value if exists else Bytes()

    def _ia_of(self, app: UInt64) -> UInt64:
        ia, _t = arc4.abi_call(IProxy.get_implementation_authority, app_id=app, fee=0)
        return ia.native

    # ------------------------------------------------------------------ owner

    @arc4.abimethod
    def set_trex_factory(self, trex_factory: UInt64) -> None:
        self.only_owner()
        me = Global.current_application_id.id
        assert self.reference.value == 1 and self._reference_of_factory(trex_factory) == me, err.ONLY_REFERENCE
        self.trex_factory.value = trex_factory
        arc4.emit("TREXFactorySet(uint64)", arc4.UInt64(trex_factory))

    @arc4.abimethod
    def set_ia_factory(self, ia_factory: UInt64) -> None:
        self.only_owner()
        me = Global.current_application_id.id
        assert self.reference.value == 1 and self._reference_of_factory(self.trex_factory.value) == me, err.ONLY_REFERENCE
        self.ia_factory.value = ia_factory
        arc4.emit("IAFactorySet(uint64)", arc4.UInt64(ia_factory))

    @arc4.abimethod
    def add_trex_version(self, version: Version, trex: TREXContracts) -> None:
        self.only_owner()
        assert self.reference.value == 1, err.ONLY_REFERENCE_ADDS
        assert _vkey(version) not in self.contracts, err.VERSION_EXISTS
        assert self._is_complete(trex), err.ZERO_ADDRESS
        self.contracts[_vkey(version)] = trex.copy()
        arc4.emit("TREXVersionAdded((uint8,uint8,uint8),(byte[32],byte[32],byte[32],byte[32],byte[32],byte[32]))", version, trex)

    @arc4.abimethod
    def add_and_use_trex_version(self, version: Version, trex: TREXContracts) -> None:
        self.add_trex_version(version, trex)
        self.use_trex_version(version)

    @arc4.abimethod
    def use_trex_version(self, version: Version) -> None:
        self.only_owner()
        assert version.bytes != self.current_version.value, err.VERSION_IN_USE
        assert _vkey(version) in self.contracts, err.VERSION_UNKNOWN
        self._use(version)

    @arc4.abimethod
    def fetch_version(self, version: Version) -> None:
        """Non-reference IAs copy a version from the reference IA."""
        assert self.reference.value == 0, err.REFERENCE_CANNOT_FETCH
        assert _vkey(version) not in self.contracts, err.VERSION_FETCHED
        reference = self._reference_of_factory(self.trex_factory.value)
        trex, _t = arc4.abi_call(ITREXImplementationAuthority.get_contracts, version, app_id=reference, fee=0)
        self.contracts[_vkey(version)] = trex.copy()
        arc4.emit("TREXVersionFetched((uint8,uint8,uint8),(byte[32],byte[32],byte[32],byte[32],byte[32],byte[32]))", version, trex)

    @arc4.abimethod
    def init_from_factory(self, version: Version, trex: TREXContracts) -> None:
        """Private IA set-up by its creator (the IAFactory), with the reference's current version passed down
        (`fetchVersion` cannot call the reference here: it is on the call stack and apps cannot be re-entered)."""
        assert Txn.sender == Global.creator_address and self.reference.value == 0, err.ONLY_REFERENCE_IA_DEPLOYS
        assert self.current_version.value.length == 0, err.VERSION_FETCHED
        assert self._is_complete(trex), err.ZERO_ADDRESS
        self.contracts[_vkey(version)] = trex.copy()
        arc4.emit("TREXVersionFetched((uint8,uint8,uint8),(byte[32],byte[32],byte[32],byte[32],byte[32],byte[32]))", version, trex)
        self._use(version)

    # ------------------------------------------------------------------ change authority of a suite

    @arc4.abimethod
    def change_implementation_authority(self, token: UInt64, new_implementation_authority: UInt64) -> None:
        assert token != 0, err.ZERO_ADDRESS
        new_ia = new_implementation_authority
        assert not (new_ia == 0 and self.reference.value == 0), err.ONLY_REFERENCE_DEPLOYS
        ir, _t1 = arc4.abi_call(IToken.identity_registry, app_id=token, fee=0)
        mc, _t2 = arc4.abi_call(IToken.compliance, app_id=token, fee=0)
        irs = self._get_u64(ir.native, Bytes(b"irs"))
        ctr = self._get_u64(ir.native, Bytes(b"ctr"))
        tir = self._get_u64(ir.native, Bytes(b"tir"))
        caller = Txn.sender.bytes
        assert (self._owner_of(token) == caller and self._owner_of(ir.native) == caller and self._owner_of(mc.native) == caller
                and self._owner_of(irs) == caller and self._owner_of(ctr) == caller and self._owner_of(tir) == caller), err.NOT_OWNER_OF_ALL
        me = Global.current_application_id.id
        if new_ia == 0:
            version = self.get_current_version()
            trex = self.get_contracts(version)
            created, _t3 = arc4.abi_call(IIAFactory.deploy_ia, arc4.UInt64(token), version, trex, app_id=self.ia_factory.value, fee=0)
            new_ia = created.native
        else:
            other_version, _t4 = arc4.abi_call(ITREXImplementationAuthority.get_current_version, app_id=new_ia, fee=0)
            assert other_version.bytes == self.current_version.value, err.IA_VERSION_MISMATCH
            other_ref, _t5 = arc4.abi_call(ITREXImplementationAuthority.is_reference_contract, app_id=new_ia, fee=0)
            reference = self._reference_of_factory(self.trex_factory.value)
            assert not (other_ref.native and new_ia != reference), err.IA_NOT_REFERENCE
            by_factory, _t6 = arc4.abi_call(IIAFactory.deployed_by_factory, arc4.UInt64(new_ia), app_id=self.ia_factory.value, fee=0)
            assert by_factory.native or new_ia == reference, err.IA_INVALID
        arc4.abi_call(IProxy.set_implementation_authority, arc4.UInt64(new_ia), app_id=token, fee=0)
        arc4.abi_call(IProxy.set_implementation_authority, arc4.UInt64(new_ia), app_id=ir.native, fee=0)
        arc4.abi_call(IProxy.set_implementation_authority, arc4.UInt64(new_ia), app_id=mc.native, fee=0)
        arc4.abi_call(IProxy.set_implementation_authority, arc4.UInt64(new_ia), app_id=ctr, fee=0)
        arc4.abi_call(IProxy.set_implementation_authority, arc4.UInt64(new_ia), app_id=tir, fee=0)
        if self._ia_of(irs) == me:
            arc4.abi_call(IProxy.set_implementation_authority, arc4.UInt64(new_ia), app_id=irs, fee=0)
        arc4.emit("ImplementationAuthorityChanged(uint64,uint64)", arc4.UInt64(token), arc4.UInt64(new_ia))

    def _get_u64(self, app: UInt64, key: Bytes) -> UInt64:
        value, exists = op.AppGlobal.get_ex_uint64(Application(app), key)
        return value if exists else UInt64(0)

    # ------------------------------------------------------------------ views

    @arc4.abimethod(readonly=True)
    def get_current_version(self) -> Version:
        v = self.current_version.value
        return Version.from_bytes(v if v.length == 3 else Bytes(b"\x00\x00\x00"))

    @arc4.abimethod(readonly=True)
    def get_contracts(self, version: Version) -> TREXContracts:
        z = arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(ZERO32)
        return self.contracts.get(_vkey(version), default=TREXContracts(z.copy(), z.copy(), z.copy(), z.copy(), z.copy(), z.copy())).copy()

    @arc4.abimethod(readonly=True)
    def get_token_implementation(self) -> arc4.StaticArray[arc4.Byte, typing.Literal[32]]:
        return arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(self.d_token.value if self.d_token.value.length == 32 else Bytes(ZERO32))

    @arc4.abimethod(readonly=True)
    def get_ctr_implementation(self) -> arc4.StaticArray[arc4.Byte, typing.Literal[32]]:
        return arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(self.d_ctr.value if self.d_ctr.value.length == 32 else Bytes(ZERO32))

    @arc4.abimethod(readonly=True)
    def get_ir_implementation(self) -> arc4.StaticArray[arc4.Byte, typing.Literal[32]]:
        return arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(self.d_ir.value if self.d_ir.value.length == 32 else Bytes(ZERO32))

    @arc4.abimethod(readonly=True)
    def get_irs_implementation(self) -> arc4.StaticArray[arc4.Byte, typing.Literal[32]]:
        return arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(self.d_irs.value if self.d_irs.value.length == 32 else Bytes(ZERO32))

    @arc4.abimethod(readonly=True)
    def get_tir_implementation(self) -> arc4.StaticArray[arc4.Byte, typing.Literal[32]]:
        return arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(self.d_tir.value if self.d_tir.value.length == 32 else Bytes(ZERO32))

    @arc4.abimethod(readonly=True)
    def get_mc_implementation(self) -> arc4.StaticArray[arc4.Byte, typing.Literal[32]]:
        return arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(self.d_mc.value if self.d_mc.value.length == 32 else Bytes(ZERO32))

    @arc4.abimethod(readonly=True)
    def get_trex_factory(self) -> UInt64:
        return self.trex_factory.value

    @arc4.abimethod(readonly=True)
    def get_ia_factory(self) -> UInt64:
        return self.ia_factory.value

    @arc4.abimethod(readonly=True)
    def is_reference_contract(self) -> bool:
        return self.reference.value == 1

    @arc4.abimethod(readonly=True)
    def get_reference_contract(self) -> UInt64:
        return self._reference_of_factory(self.trex_factory.value)

    @arc4.abimethod(readonly=True)
    def get_implementation(self, kind: arc4.String) -> arc4.StaticArray[arc4.Byte, typing.Literal[32]]:
        """Current digest for a kind: TOKEN, IR, IRS, CTR, TIR or MC."""
        value, exists = op.AppGlobal.get_ex_bytes(Global.current_application_id, b"d_" + kind.native.bytes)
        return arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(value if exists and value.length == 32 else Bytes(ZERO32))
