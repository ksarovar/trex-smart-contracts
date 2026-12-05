"""ONCHAINID `Identity` (+ `IdentityProxy`): an investor's (or token's) on-chain identity.

`implementation_authority` is the ONCHAINID ImplementationAuthority app (0 = not upgradable). A MANAGEMENT key may
install the authority's current program with `upgrade_to_authority_implementation` (UpdateApplication)."""
from algopy import Application, Global, GlobalState, UInt64, arc4, op

from smart_contracts.common import errors as err
from smart_contracts.common.authority import incoming_program_digest
from smart_contracts.common.interfaces import Bytes32
from smart_contracts.onchainid.identity_base import IdentityBase


class Identity(IdentityBase):
    def __init__(self) -> None:
        super().__init__()
        self.oid_implementation_authority = GlobalState(UInt64(0), key="oid_ia")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, initial_management_key: arc4.Address, is_library: bool, implementation_authority: UInt64) -> None:
        self._init_identity(initial_management_key, is_library)
        self.oid_implementation_authority.value = implementation_authority

    @arc4.abimethod(readonly=True)
    def is_claim_valid(self, identity: UInt64, claim_topic: arc4.UInt256, sig: arc4.DynamicBytes, data: arc4.DynamicBytes) -> bool:
        """Self-issued claims: valid if the recovered signer is a CLAIM key of this identity."""
        return self._recovered_signer_has_claim_key(identity, claim_topic, sig.native, data.native)

    @arc4.abimethod(readonly=True)
    def version(self) -> arc4.String:
        return arc4.String("2.2.1")

    @arc4.abimethod(readonly=True)
    def implementation_authority(self) -> UInt64:
        return self.oid_implementation_authority.value

    @arc4.abimethod(allow_actions=["UpdateApplication"])
    def upgrade_to_authority_implementation(self) -> None:
        self.assert_can_interact()
        self.assert_manager()
        ia = self.oid_implementation_authority.value
        assert ia != 0, err.INVALID_IA
        expected, exists = op.AppGlobal.get_ex_bytes(Application(ia), b"implementation")
        assert exists and incoming_program_digest() == expected, err.NOT_IA_VERSION
        arc4.emit("Upgraded(byte[32])", Bytes32.from_bytes(expected))
