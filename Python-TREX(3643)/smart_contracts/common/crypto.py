"""Ethereum-compatible helpers used by ONCHAINID: abi.encode words, keccak claim hashes, EIP-191, secp256k1 recovery.

Algorand accounts and application accounts are 32-byte public keys, so they are encoded exactly like an EVM
`abi.encode(address)` word. Claims signed by any Ethereum signer (HSM, KMS, ethers) verify on Algorand unchanged."""
from algopy import Bytes, UInt64, op, subroutine


@subroutine
def word(v: Bytes) -> Bytes:
    """Left-pad to a 32-byte ABI word."""
    return op.bzero(32 - v.length) + v


@subroutine
def abi_bytes_tail(data: Bytes) -> Bytes:
    """Tail of a dynamic `bytes` parameter: length word + data right-padded to 32 bytes."""
    pad = (32 - data.length % 32) % 32
    return word(op.itob(data.length)) + data + op.bzero(pad)


@subroutine
def address_key(account32: Bytes) -> Bytes:
    """ERC-734 key of an address: keccak256(abi.encode(address))."""
    return op.keccak256(word(account32))


@subroutine
def claim_id(issuer32: Bytes, topic32: Bytes) -> Bytes:
    """ERC-735 claim id: keccak256(abi.encode(issuer, topic))."""
    return op.keccak256(word(issuer32) + topic32)


@subroutine
def claim_data_hash(identity32: Bytes, topic32: Bytes, data: Bytes) -> Bytes:
    """keccak256(abi.encode(identity, topic, data)) - the hash an ONCHAINID claim signer signs."""
    return op.keccak256(word(identity32) + topic32 + word(op.itob(96)) + abi_bytes_tail(data))


@subroutine
def eth_signed_hash(h: Bytes) -> Bytes:
    return op.keccak256(Bytes(b"\x19Ethereum Signed Message:\n32") + h)


@subroutine
def recover_signer(sig: Bytes, h: Bytes) -> Bytes:
    """20-byte Ethereum address that produced the 65-byte r||s||v signature over `h`; empty bytes if malformed."""
    if sig.length != 65:
        return Bytes()
    v = op.btoi(sig[64:65])
    rec_id = UInt64(0)
    if v == 28 or v == 1:
        rec_id = UInt64(1)
    elif v != 27 and v != 0:
        return Bytes()
    x, y = op.ecdsa_pk_recover(op.ECDSA.Secp256k1, h, rec_id, sig[0:32], sig[32:64])
    return op.keccak256(x + y)[12:32]
