"""Port of ONCHAINID `gateway/Gateway.sol`: deploys identities through the IdFactory (which it owns) when an approved
signer authorised the deployment, or for the caller's own wallet.

Signed digest = keccak256(abi.encode("Authorize ONCHAINID deployment", identityOwner, salt[, managementKeys], expiry)),
EIP-191 personal signature by an Ethereum signer (any EVM ONCHAINID gateway signer works unchanged).
Signers are approved after deployment (box storage needs a funded app account)."""
import typing

from algopy import BoxMap, Bytes, Global, GlobalState, TransactionType, UInt64, arc4, op, urange

from smart_contracts.common import errors as err
from smart_contracts.common.crypto import eth_signed_hash, recover_signer
from smart_contracts.common.encoding import abi_string_tail, abi_word, hex_of
from smart_contracts.common.interfaces import Bytes32, IIdFactory, IOwnable
from smart_contracts.common.roles import Ownable

EthAddress: typing.TypeAlias = arc4.StaticArray[arc4.Byte, typing.Literal[20]]
AUTHORIZE = b"Authorize ONCHAINID deployment"


class Gateway(Ownable):
    def __init__(self) -> None:
        super().__init__()
        self.id_factory_app = GlobalState(UInt64(0), key="id_factory")
        self.signers = BoxMap(Bytes, bool, key_prefix=b"g")
        self.revoked = BoxMap(Bytes, bool, key_prefix=b"r")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, id_factory: UInt64, owner: arc4.Address) -> None:
        assert id_factory != 0, err.ZERO_ADDRESS
        self._init_owner(owner.native)
        self.id_factory_app.value = id_factory

    def _check(self, digest: Bytes, expiry: arc4.UInt256, signature: Bytes) -> None:
        exp = op.btoi(expiry.bytes[24:32])
        assert exp == 0 or exp >= Global.latest_timestamp, err.EXPIRED_SIGNATURE
        signer = recover_signer(signature, eth_signed_hash(digest))
        assert signer.length == 20 and self.signers.get(signer, default=False), err.UNAPPROVED_SIGNER
        assert not self.revoked.get(op.sha256(signature), default=False), err.REVOKED_SIGNATURE

    # ------------------------------------------------------------------ signers / signatures (owner)

    @arc4.abimethod
    def approve_signer(self, signer: EthAddress) -> None:
        self.only_owner()
        assert signer.bytes != op.bzero(20), err.ZERO_ADDRESS
        assert not self.signers.get(signer.bytes, default=False), err.SIGNER_APPROVED
        self.signers[signer.bytes] = True
        arc4.emit("SignerApproved(byte[20])", signer)

    @arc4.abimethod
    def revoke_signer(self, signer: EthAddress) -> None:
        self.only_owner()
        assert signer.bytes != op.bzero(20), err.ZERO_ADDRESS
        assert self.signers.get(signer.bytes, default=False), err.SIGNER_NOT_APPROVED
        del self.signers[signer.bytes]
        arc4.emit("SignerRevoked(byte[20])", signer)

    @arc4.abimethod
    def revoke_signature(self, signature: arc4.DynamicBytes) -> None:
        self.only_owner()
        k = op.sha256(signature.native)
        assert not self.revoked.get(k, default=False), err.SIGNATURE_REVOKED
        self.revoked[k] = True
        arc4.emit("SignatureRevoked(byte[])", signature)

    @arc4.abimethod
    def approve_signature(self, signature: arc4.DynamicBytes) -> None:
        self.only_owner()
        k = op.sha256(signature.native)
        assert self.revoked.get(k, default=False), err.SIGNATURE_NOT_REVOKED
        del self.revoked[k]
        arc4.emit("SignatureApproved(byte[])", signature)

    # ------------------------------------------------------------------ deployments

    @arc4.abimethod
    def deploy_identity_with_salt(self, identity_owner: arc4.Address, salt: arc4.String, signature_expiry: arc4.UInt256,
                                  signature: arc4.DynamicBytes) -> UInt64:
        assert identity_owner.native != Global.zero_address, err.ZERO_ADDRESS
        salt_b = salt.native.bytes
        head = abi_word(UInt64(128)) + identity_owner.bytes + abi_word(UInt64(128 + 64)) + signature_expiry.bytes
        digest = op.keccak256(head + abi_string_tail(Bytes(AUTHORIZE)) + abi_string_tail(salt_b))
        self._check(digest, signature_expiry, signature.native)
        identity, _t = arc4.abi_call(IIdFactory.create_identity, identity_owner, salt, app_id=self.id_factory_app.value, fee=0)
        return identity.native

    @arc4.abimethod
    def deploy_identity_with_salt_and_management_keys(self, identity_owner: arc4.Address, salt: arc4.String,
                                                      management_keys: arc4.DynamicArray[Bytes32], signature_expiry: arc4.UInt256,
                                                      signature: arc4.DynamicBytes) -> UInt64:
        assert identity_owner.native != Global.zero_address, err.ZERO_ADDRESS
        salt_b = salt.native.bytes
        salt_tail = abi_string_tail(salt_b)
        keys = abi_word(management_keys.length)
        for i in urange(management_keys.length):
            keys += management_keys[i].bytes
        off2 = UInt64(160 + 64)
        head = (abi_word(UInt64(160)) + identity_owner.bytes + abi_word(off2) + abi_word(off2 + salt_tail.length)
                + signature_expiry.bytes)
        digest = op.keccak256(head + abi_string_tail(Bytes(AUTHORIZE)) + salt_tail + keys)
        self._check(digest, signature_expiry, signature.native)
        identity, _t = arc4.abi_call(IIdFactory.create_identity_with_management_keys, identity_owner, salt, management_keys,
                                     app_id=self.id_factory_app.value, fee=0)
        return identity.native

    @arc4.abimethod
    def deploy_identity_for_wallet(self, identity_owner: arc4.Address) -> UInt64:
        """Deploys an identity for `identity_owner` with salt = hex(owner) (no signature needed)."""
        assert identity_owner.native != Global.zero_address, err.ZERO_ADDRESS
        salt = arc4.String.from_bytes(arc4.UInt16(66).bytes + hex_of(identity_owner.bytes))
        identity, _t = arc4.abi_call(IIdFactory.create_identity, identity_owner, salt, app_id=self.id_factory_app.value, fee=0)
        return identity.native

    # ------------------------------------------------------------------ factory administration (owner)

    @arc4.abimethod
    def transfer_factory_ownership(self, new_owner: arc4.Address) -> None:
        self.only_owner()
        arc4.abi_call(IOwnable.transfer_ownership, new_owner, app_id=self.id_factory_app.value, fee=0)

    @arc4.abimethod
    def call_factory(self, app_args: arc4.DynamicArray[arc4.DynamicBytes]) -> None:
        """`callFactory(data)`: any IdFactory method as raw app args (selector first)."""
        self.only_owner()
        op.ITxnCreate.begin()
        op.ITxnCreate.set_type_enum(TransactionType.ApplicationCall)
        op.ITxnCreate.set_application_id(self.id_factory_app.value)
        for i in urange(app_args.length):
            op.ITxnCreate.set_application_args(app_args[i].native)
        op.ITxnCreate.set_fee(0)
        op.ITxnCreate.submit()

    @arc4.abimethod(readonly=True)
    def id_factory(self) -> UInt64:
        return self.id_factory_app.value

    @arc4.abimethod(readonly=True)
    def approved_signers(self, signer: EthAddress) -> bool:
        return self.signers.get(signer.bytes, default=False)

    @arc4.abimethod(readonly=True)
    def revoked_signatures(self, signature: arc4.DynamicBytes) -> bool:
        return self.revoked.get(op.sha256(signature.native), default=False)
