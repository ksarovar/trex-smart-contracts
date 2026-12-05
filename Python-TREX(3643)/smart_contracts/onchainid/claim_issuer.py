"""ONCHAINID `ClaimIssuer`: an Identity (keys, claims) that signs claims for others and can revoke them.

`is_claim_valid` = the recovered signer is a CLAIM key of the issuer AND the signature is not revoked.
Revocations are keyed by sha256(signature)."""
from algopy import BoxMap, Bytes, UInt64, arc4, op

from smart_contracts.common import errors as err
from smart_contracts.common.interfaces import Bytes32, IIdentity
from smart_contracts.onchainid.identity_base import IdentityBase


class ClaimIssuer(IdentityBase):
    def __init__(self) -> None:
        super().__init__()
        self.revoked = BoxMap(Bytes, bool, key_prefix=b"r")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, initial_management_key: arc4.Address) -> None:
        self._init_identity(initial_management_key, False)

    @arc4.abimethod
    def revoke_claim_by_signature(self, signature: arc4.DynamicBytes) -> None:
        self.assert_can_interact()
        self.assert_manager()
        k = op.sha256(signature.native)
        assert not self.revoked.get(k, default=False), err.ALREADY_REVOKED
        self.revoked[k] = True
        arc4.emit("ClaimRevoked(byte[])", signature)

    @arc4.abimethod
    def revoke_claim(self, claim_id: Bytes32, identity: UInt64) -> bool:
        self.assert_can_interact()
        self.assert_manager()
        claim, _t = arc4.abi_call(IIdentity.get_claim, claim_id, app_id=identity, fee=0)
        sig = claim[3].copy()
        k = op.sha256(sig.native)
        assert not self.revoked.get(k, default=False), err.ALREADY_REVOKED
        self.revoked[k] = True
        arc4.emit("ClaimRevoked(byte[])", sig)
        return True

    @arc4.abimethod(readonly=True)
    def is_claim_revoked(self, sig: arc4.DynamicBytes) -> bool:
        return self.revoked.get(op.sha256(sig.native), default=False)

    @arc4.abimethod(readonly=True)
    def is_claim_valid(self, identity: UInt64, claim_topic: arc4.UInt256, sig: arc4.DynamicBytes, data: arc4.DynamicBytes) -> bool:
        if self.revoked.get(op.sha256(sig.native), default=False):
            return False
        return self._recovered_signer_has_claim_key(identity, claim_topic, sig.native, data.native)

    @arc4.abimethod(readonly=True)
    def version(self) -> arc4.String:
        return arc4.String("2.2.1")
