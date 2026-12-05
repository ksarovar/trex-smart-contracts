"""Port of `proxy/authority/IAFactory.sol`: the reference IA deploys a private (non-reference) IA for one token,
pinned to the reference's current version and owned by the token owner. The IA program is embedded at compile
time (`compile_contract`). Fund this app: it pays the new IA's minimum balance (0.3 ALGO per IA)."""
from algopy import Application, BoxMap, Global, GlobalState, UInt64, arc4, compile_contract, itxn, op

from smart_contracts.common import errors as err
from smart_contracts.common.interfaces import IOwnable, ITREXFactory, ITREXImplementationAuthority, TREXContracts, Version
from smart_contracts.proxy.trex_implementation_authority import TREXImplementationAuthority

IA_FUNDING = 300_000


class IAFactory(arc4.ARC4Contract):
    def __init__(self) -> None:
        self.trex_factory = GlobalState(UInt64(0), key="trex_factory")
        self.deployed = BoxMap(UInt64, bool, key_prefix=b"d")

    @arc4.abimethod(create="require")
    def create(self, trex_factory: UInt64) -> None:
        self.trex_factory.value = trex_factory

    @arc4.baremethod(allow_actions=["NoOp"])
    def pad(self) -> None:
        """Empty NoOp for pooling resource references / budget in a group."""

    @arc4.abimethod
    def deploy_ia(self, token: arc4.UInt64, version: Version, trex: TREXContracts) -> UInt64:
        """Called by the reference IA with its current version (passed down: the reference cannot be re-entered)."""
        reference, _t = arc4.abi_call(ITREXFactory.get_implementation_authority, app_id=self.trex_factory.value, fee=0)
        assert Global.caller_application_id != 0 and Global.caller_application_id == reference.native, err.ONLY_REFERENCE_IA_DEPLOYS
        me = Global.current_application_address
        create_txn = arc4.arc4_create(
            TREXImplementationAuthority.create, False, self.trex_factory.value, Global.current_application_id.id, arc4.Address(me),
            compiled=compile_contract(TREXImplementationAuthority), fee=0,
        )
        new_ia = create_txn.created_app
        itxn.Payment(receiver=new_ia.address, amount=IA_FUNDING, fee=0).submit()
        arc4.abi_call(ITREXImplementationAuthority.init_from_factory, version, trex, app_id=new_ia, fee=0)
        owner, _exists = op.AppGlobal.get_ex_bytes(Application(token.native), b"owner")
        arc4.abi_call(IOwnable.transfer_ownership, arc4.Address(owner), app_id=new_ia, fee=0)
        self.deployed[new_ia.id] = True
        arc4.emit("ImplementationAuthorityDeployed(uint64)", arc4.UInt64(new_ia.id))
        return new_ia.id

    @arc4.abimethod(readonly=True)
    def deployed_by_factory(self, ia: arc4.UInt64) -> bool:
        return self.deployed.get(ia.native, default=False)
