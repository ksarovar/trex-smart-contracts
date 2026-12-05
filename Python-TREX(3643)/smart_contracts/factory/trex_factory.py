"""Port of `factory/TREXFactory.sol`: deploys and wires a complete suite in one application call.

Programs: the owner uploads the approval programs of the six suite contract kinds into boxes (`upload_program`,
chunked) and seals each one (`seal_program`), which recomputes its digest on-chain. `deploy_trex_suite` creates each
contract from the program whose digest the TREXImplementationAuthority currently publishes for its kind, so a suite
always runs exactly the code of the authority's version. Send the call in a group with extra (pad) app calls for
resource references and inner-transaction capacity, and fund this app: it pays the new contracts' minimum balances.

Algorand application ids are not deterministic, so the salt is a uniqueness key only (no CREATE2 address)."""
from algopy import (
    Application, BoxMap, Bytes, Global, GlobalState, TransactionType, UInt64, arc4, itxn, op, subroutine, urange,
)

from smart_contracts.common import errors as err
from smart_contracts.common.authority import is_complete_authority
from smart_contracts.common.interfaces import (
    Bytes32, ClaimDetails, IClaimTopicsRegistry, IIdentityRegistry, IIdentityRegistryStorage, IIdFactory, IModularCompliance,
    IOwnable, IToken, ITrustedIssuersRegistry, TokenDetails,
)
from smart_contracts.common.roles import Ownable

# `#pragma version 11; pushint 1; return` - identical for every contract
CLEAR_PROGRAM = b"\x0b\x81\x01\x43"
Args = arc4.DynamicArray[arc4.DynamicBytes]


class ProgramInfo(arc4.Struct):
    size: arc4.UInt64
    global_uints: arc4.UInt64
    global_bytes: arc4.UInt64
    sealed: arc4.Bool


class TREXFactory(Ownable):
    def __init__(self) -> None:
        super().__init__()
        self.implementation_authority = GlobalState(UInt64(0), key="trex_ia")
        self.id_factory = GlobalState(UInt64(0), key="id_factory")
        self.programs = BoxMap(Bytes32, Bytes, key_prefix=b"p")
        self.program_info = BoxMap(Bytes32, ProgramInfo, key_prefix=b"i")
        self.token_deployed = BoxMap(Bytes, UInt64, key_prefix=b"t")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, implementation_authority: UInt64, id_factory: UInt64, owner: arc4.Address) -> None:
        self._init_owner(owner.native)
        self.implementation_authority.value = implementation_authority
        self.id_factory.value = id_factory
        arc4.emit("ImplementationAuthoritySet(uint64)", arc4.UInt64(implementation_authority))
        arc4.emit("IdFactorySet(uint64)", arc4.UInt64(id_factory))

    # ------------------------------------------------------------------ programs

    @arc4.abimethod
    def upload_program(self, digest: Bytes32, offset: UInt64, chunk: arc4.DynamicBytes, total_size: UInt64,
                       global_uints: UInt64, global_bytes: UInt64) -> None:
        self.only_owner()
        if digest not in self.program_info:
            _created = self.programs.box(digest).create(size=total_size)
            self.program_info[digest] = ProgramInfo(arc4.UInt64(total_size), arc4.UInt64(global_uints), arc4.UInt64(global_bytes),
                                                    arc4.Bool(False))
        assert not self.program_info[digest].sealed.native, err.ALREADY_INITIALIZED
        self.programs.box(digest).replace(offset, chunk.native)

    @arc4.abimethod
    def seal_program(self, digest: Bytes32) -> None:
        """Recompute the digest of the uploaded program (sha512_256 over per-page sha512_256) and freeze it."""
        self.only_owner()
        box = self.programs.box(digest)
        n = box.length
        acc = Bytes()
        for start in urange(0, n, 4096):
            size = n - start if n - start < 4096 else UInt64(4096)
            acc += op.sha512_256(box.extract(start, size))
        assert op.sha512_256(acc) == digest.bytes, err.PROGRAM_UNKNOWN
        self.program_info[digest].sealed = arc4.Bool(True)
        arc4.emit("ProgramSealed(byte[32],uint64)", digest, arc4.UInt64(n))

    @arc4.abimethod(readonly=True)
    def is_program_sealed(self, digest: Bytes32) -> bool:
        return digest in self.program_info and self.program_info[digest].sealed.native

    @subroutine
    def _current_digest(self, kind: Bytes) -> Bytes32:
        value, exists = op.AppGlobal.get_ex_bytes(Application(self.implementation_authority.value), b"d_" + kind)
        assert exists and value.length == 32, err.INVALID_IA
        return Bytes32.from_bytes(value)

    @subroutine
    def _create_app(self, kind: Bytes, args: Args) -> Application:
        """Create a suite contract of `kind` from its sealed program. `args` = ARC-4 application arguments
        (selector first, then one encoded argument each)."""
        digest = self._current_digest(kind)
        assert digest in self.program_info and self.program_info[digest].sealed.native, err.PROGRAM_UNKNOWN
        info = self.program_info[digest].copy()
        box = self.programs.box(digest)
        n = box.length
        op.ITxnCreate.begin()
        op.ITxnCreate.set_type_enum(TransactionType.ApplicationCall)
        for start in urange(0, n, 4096):
            op.ITxnCreate.set_approval_program_pages(box.extract(start, n - start if n - start < 4096 else UInt64(4096)))
        op.ITxnCreate.set_clear_state_program_pages(Bytes(CLEAR_PROGRAM))
        op.ITxnCreate.set_global_num_uint(info.global_uints.native)
        op.ITxnCreate.set_global_num_byte_slice(info.global_bytes.native)
        op.ITxnCreate.set_extra_program_pages((n + 4 - 1) // 2048)
        for i in urange(args.length):
            op.ITxnCreate.set_application_args(args[i].native)
        op.ITxnCreate.set_fee(0)
        op.ITxnCreate.submit()
        app = op.ITxn.created_application_id()
        arc4.emit("Deployed(uint64)", arc4.UInt64(app.id))
        return app

    # ------------------------------------------------------------------ deployment

    @arc4.abimethod
    def deploy_trex_suite(self, salt: arc4.String, token_details: TokenDetails, claim_details: ClaimDetails) -> UInt64:
        self.only_owner()
        key = op.sha256(salt.native.bytes)
        assert key not in self.token_deployed, err.TOKEN_DEPLOYED
        assert claim_details.issuers.length == claim_details.issuer_claims.length, err.CLAIM_PATTERN
        assert claim_details.issuers.length <= 5, err.MAX_ISSUERS
        assert claim_details.claim_topics.length <= 5, err.MAX_TOPICS
        assert token_details.ir_agents.length <= 5 and token_details.token_agents.length <= 5, err.MAX_AGENTS
        assert token_details.compliance_modules.length <= 30, err.MAX_MODULE_ACTIONS
        assert token_details.compliance_modules.length >= token_details.compliance_settings.length, err.COMPLIANCE_PATTERN

        me = arc4.DynamicBytes(Global.current_application_address.bytes)
        ia = arc4.DynamicBytes(arc4.UInt64(self.implementation_authority.value).bytes)
        base = Args(arc4.DynamicBytes(arc4.arc4_signature("create(address,uint64)void")), me.copy(), ia.copy())
        tir = self._create_app(Bytes(b"TIR"), base.copy())
        ctr = self._create_app(Bytes(b"CTR"), base.copy())
        mc = self._create_app(Bytes(b"MC"), base.copy())
        irs_id = token_details.irs.native
        new_irs = irs_id == 0
        if new_irs:
            irs_id = self._create_app(Bytes(b"IRS"), base.copy()).id
        ir = self._create_app(Bytes(b"IR"), Args(
            arc4.DynamicBytes(arc4.arc4_signature("create(address,uint64,uint64,uint64,uint64)void")), me.copy(), ia.copy(),
            arc4.DynamicBytes(arc4.UInt64(tir.id).bytes), arc4.DynamicBytes(arc4.UInt64(ctr.id).bytes),
            arc4.DynamicBytes(arc4.UInt64(irs_id).bytes)))
        token = self._create_app(Bytes(b"TOKEN"), Args(
            arc4.DynamicBytes(arc4.arc4_signature("create(address,uint64,uint64,uint64,string,string,uint64,uint64)void")), me.copy(),
            ia.copy(), arc4.DynamicBytes(arc4.UInt64(ir.id).bytes), arc4.DynamicBytes(arc4.UInt64(mc.id).bytes),
            arc4.DynamicBytes(token_details.name.bytes), arc4.DynamicBytes(token_details.symbol.bytes),
            arc4.DynamicBytes(arc4.UInt64(token_details.decimals.native).bytes), arc4.DynamicBytes(token_details.onchain_id.bytes)))
        for app, amount in ((tir, UInt64(300_000)), (ctr, UInt64(200_000)), (mc, UInt64(300_000)), (ir, UInt64(300_000)),
                            (token, UInt64(600_000))):
            itxn.Payment(receiver=app.address, amount=amount, fee=0).submit()
        if new_irs:
            itxn.Payment(receiver=Application(irs_id).address, amount=500_000, fee=0).submit()

        if token_details.onchain_id.native == 0:
            token_id, _t = arc4.abi_call(IIdFactory.create_token_identity, arc4.UInt64(token.id), token_details.owner, salt,
                                         app_id=self.id_factory.value, fee=0)
            arc4.abi_call(IToken.set_onchain_id, token_id, app_id=token, fee=0)
        for i in urange(claim_details.claim_topics.length):
            arc4.abi_call(IClaimTopicsRegistry.add_claim_topic, claim_details.claim_topics[i], app_id=ctr, fee=0)
        for i in urange(claim_details.issuers.length):
            arc4.abi_call(ITrustedIssuersRegistry.add_trusted_issuer, claim_details.issuers[i], claim_details.issuer_claims[i].copy(),
                          app_id=tir, fee=0)
        arc4.abi_call(IIdentityRegistryStorage.bind_identity_registry, arc4.UInt64(ir.id), app_id=irs_id, fee=0)
        arc4.abi_call(IIdentityRegistry.add_agent, arc4.Address(token.address), app_id=ir, fee=0)
        for i in urange(token_details.ir_agents.length):
            arc4.abi_call(IIdentityRegistry.add_agent, token_details.ir_agents[i], app_id=ir, fee=0)
        for i in urange(token_details.token_agents.length):
            arc4.abi_call(IToken.add_agent, token_details.token_agents[i], app_id=token, fee=0)
        for i in urange(token_details.compliance_modules.length):
            module = token_details.compliance_modules[i]
            bound, _t2 = arc4.abi_call(IModularCompliance.is_module_bound, module, app_id=mc, fee=0)
            if not bound.native:
                arc4.abi_call(IModularCompliance.add_module, module, app_id=mc, fee=0)
            if i < token_details.compliance_settings.length:
                arc4.abi_call(IModularCompliance.call_module_function, module, token_details.compliance_settings[i].copy(), app_id=mc, fee=0)
        itxn.ApplicationCall(app_id=token, app_args=(arc4.arc4_signature("bootstrap()uint64"),), fee=0).submit()
        self.token_deployed[key] = token.id
        for app in (token, ir, tir, ctr, mc):
            arc4.abi_call(IOwnable.transfer_ownership, token_details.owner, app_id=app, fee=0)
        arc4.emit("TREXSuiteDeployed(uint64,uint64,uint64,uint64,uint64,uint64,string)", arc4.UInt64(token.id), arc4.UInt64(ir.id),
                  arc4.UInt64(irs_id), arc4.UInt64(tir.id), arc4.UInt64(ctr.id), arc4.UInt64(mc.id), salt)
        return token.id

    # ------------------------------------------------------------------ admin

    @arc4.abimethod
    def recover_contract_ownership(self, contract: UInt64, new_owner: arc4.Address) -> None:
        self.only_owner()
        arc4.abi_call(IOwnable.transfer_ownership, new_owner, app_id=contract, fee=0)

    @arc4.abimethod
    def set_implementation_authority(self, implementation_authority: UInt64) -> None:
        self.only_owner()
        assert implementation_authority != 0, err.ZERO_ADDRESS
        assert is_complete_authority(Application(implementation_authority)), err.INVALID_IA
        self.implementation_authority.value = implementation_authority
        arc4.emit("ImplementationAuthoritySet(uint64)", arc4.UInt64(implementation_authority))

    @arc4.abimethod
    def set_id_factory(self, id_factory: UInt64) -> None:
        self.only_owner()
        assert id_factory != 0, err.ZERO_ADDRESS
        self.id_factory.value = id_factory
        arc4.emit("IdFactorySet(uint64)", arc4.UInt64(id_factory))

    @arc4.abimethod(readonly=True)
    def get_implementation_authority(self) -> UInt64:
        return self.implementation_authority.value

    @arc4.abimethod(readonly=True)
    def get_id_factory(self) -> UInt64:
        return self.id_factory.value

    @arc4.abimethod(readonly=True)
    def get_token(self, salt: arc4.String) -> UInt64:
        return self.token_deployed.get(op.sha256(salt.native.bytes), default=UInt64(0))
