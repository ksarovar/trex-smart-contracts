#!/usr/bin/env python3
"""
Standard-library-only reference implementations used by the scripts (no pip installs):

  * keccak256 (Ethereum variant, not hashlib's sha3_256)
  * secp256k1 ECDSA signing with RFC 6979 deterministic nonces, 65-byte r||s||v signatures
  * Solidity abi.encode for the parameter kinds ONCHAINID uses (word, bytes, word[])
  * ONCHAINID helpers matching src/utils.cairo: address_key, claim_data_hash, eth_signed_hash
  * Cairo calldata serialisation (felt, u256, bool, ByteArray, arrays)

These are for local demos and tooling. For production claim signing, use the KYC provider's HSM / KMS signer
(any Ethereum-compatible secp256k1 signer works, because the format is the one ONCHAINID uses on EVM chains).

Self-test:  python3 scripts/eth_ref.py
"""
import hashlib
import hmac

# ------------------------------------------------------------------ keccak256

_RC = [
    0x0000000000000001, 0x0000000000008082, 0x800000000000808A, 0x8000000080008000, 0x000000000000808B,
    0x0000000080000001, 0x8000000080008081, 0x8000000000008009, 0x000000000000008A, 0x0000000000000088,
    0x0000000080008009, 0x000000008000000A, 0x000000008000808B, 0x800000000000008B, 0x8000000000008089,
    0x8000000000008003, 0x8000000000008002, 0x8000000000000080, 0x000000000000800A, 0x800000008000000A,
    0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
]
_ROT = [[0, 36, 3, 41, 18], [1, 44, 10, 45, 2], [62, 6, 43, 15, 61], [28, 55, 25, 21, 56], [27, 20, 39, 8, 14]]
_M = (1 << 64) - 1


def _rol(v, n):
    return ((v << n) | (v >> (64 - n))) & _M if n else v


def _keccak_f(a):
    for rc in _RC:
        c = [a[x][0] ^ a[x][1] ^ a[x][2] ^ a[x][3] ^ a[x][4] for x in range(5)]
        d = [c[(x - 1) % 5] ^ _rol(c[(x + 1) % 5], 1) for x in range(5)]
        a = [[a[x][y] ^ d[x] for y in range(5)] for x in range(5)]
        b = [[0] * 5 for _ in range(5)]
        for x in range(5):
            for y in range(5):
                b[y][(2 * x + 3 * y) % 5] = _rol(a[x][y], _ROT[x][y])
        a = [[b[x][y] ^ ((~b[(x + 1) % 5][y]) & b[(x + 2) % 5][y]) for y in range(5)] for x in range(5)]
        a[0][0] ^= rc
    return a


def keccak256(data: bytes) -> bytes:
    rate = 136
    msg = bytearray(data) + b"\x01"
    while len(msg) % rate:
        msg.append(0)
    msg[-1] |= 0x80
    a = [[0] * 5 for _ in range(5)]
    for off in range(0, len(msg), rate):
        block = msg[off:off + rate]
        for i in range(rate // 8):
            a[i % 5][i // 5] ^= int.from_bytes(block[8 * i:8 * i + 8], "little")
        a = _keccak_f(a)
    out = b"".join(a[i % 5][i // 5].to_bytes(8, "little") for i in range(4))
    return out


# ------------------------------------------------------------------ secp256k1

P = 2**256 - 2**32 - 977
N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
G = (0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798,
     0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8)


def _add(p1, p2):
    if p1 is None:
        return p2
    if p2 is None:
        return p1
    if p1[0] == p2[0] and (p1[1] + p2[1]) % P == 0:
        return None
    if p1 == p2:
        lam = 3 * p1[0] * p1[0] * pow(2 * p1[1], -1, P) % P
    else:
        lam = (p2[1] - p1[1]) * pow(p2[0] - p1[0], -1, P) % P
    x = (lam * lam - p1[0] - p2[0]) % P
    return x, (lam * (p1[0] - x) - p1[1]) % P


def _mul(k, pt=G):
    r = None
    while k:
        if k & 1:
            r = _add(r, pt)
        pt = _add(pt, pt)
        k >>= 1
    return r


def public_key(priv: int):
    return _mul(priv)


def eth_address(priv: int) -> int:
    x, y = public_key(priv)
    return int.from_bytes(keccak256(x.to_bytes(32, "big") + y.to_bytes(32, "big"))[12:], "big")


def _rfc6979_k(priv: int, h: int) -> int:
    x = priv.to_bytes(32, "big")
    hb = (h % N).to_bytes(32, "big")
    v, k = b"\x01" * 32, b"\x00" * 32
    k = hmac.new(k, v + b"\x00" + x + hb, hashlib.sha256).digest()
    v = hmac.new(k, v, hashlib.sha256).digest()
    k = hmac.new(k, v + b"\x01" + x + hb, hashlib.sha256).digest()
    v = hmac.new(k, v, hashlib.sha256).digest()
    while True:
        v = hmac.new(k, v, hashlib.sha256).digest()
        cand = int.from_bytes(v, "big")
        if 1 <= cand < N:
            return cand
        k = hmac.new(k, v + b"\x00", hashlib.sha256).digest()
        v = hmac.new(k, v, hashlib.sha256).digest()


def sign_hash(priv: int, h: int) -> bytes:
    """65-byte r||s||v (v = 27/28, low-s) over a 32-byte hash, as `ecrecover` / ONCHAINID expect."""
    k = _rfc6979_k(priv, h)
    rp = _mul(k)
    r = rp[0] % N
    s = pow(k, -1, N) * (h + r * priv) % N
    parity = rp[1] & 1
    if s > N // 2:
        s = N - s
        parity ^= 1
    return r.to_bytes(32, "big") + s.to_bytes(32, "big") + bytes([27 + parity])


# ------------------------------------------------------------------ abi.encode / ONCHAINID

def word(v: int) -> bytes:
    return int(v).to_bytes(32, "big")


def abi_encode(params) -> bytes:
    """params: list of ("word", int) | ("bytes", bytes) | ("words", [int])"""
    head, tail = b"", b""
    hsize = 32 * len(params)
    for kind, val in params:
        if kind == "word":
            head += word(val)
        elif kind == "bytes":
            head += word(hsize + len(tail))
            tail += word(len(val)) + val + b"\x00" * ((32 - len(val) % 32) % 32)
        elif kind == "words":
            head += word(hsize + len(tail))
            tail += word(len(val)) + b"".join(word(w) for w in val)
        else:
            raise ValueError(kind)
    return head + tail


def keccak_int(data: bytes) -> int:
    return int.from_bytes(keccak256(data), "big")


def address_key(addr: int) -> int:
    """ONCHAINID key: keccak256(abi.encode(address)) (Starknet addresses are encoded as the full felt)."""
    return keccak_int(word(addr))


def eth_signed_hash(h: int) -> int:
    return keccak_int(b"\x19Ethereum Signed Message:\n32" + word(h))


def claim_data_hash(identity: int, topic: int, data: bytes) -> int:
    return keccak_int(abi_encode([("word", identity), ("word", topic), ("bytes", data)]))


def sign_claim(priv: int, identity: int, topic: int, data: bytes) -> bytes:
    return sign_hash(priv, eth_signed_hash(claim_data_hash(identity, topic, data)))


# ------------------------------------------------------------------ Cairo serialisation

def felt(v) -> str:
    return hex(int(v, 0) if isinstance(v, str) else int(v))


def u256(v: int):
    v = int(v)
    return [hex(v & ((1 << 128) - 1)), hex(v >> 128)]


def boolean(b: bool):
    return ["0x1" if b else "0x0"]


def byte_array(b) -> list:
    if isinstance(b, str):
        b = b.encode()
    full = [b[i:i + 31] for i in range(0, len(b) - len(b) % 31, 31)]
    pending = b[len(full) * 31:]
    out = [hex(len(full))] + [hex(int.from_bytes(w, "big")) for w in full]
    out += [hex(int.from_bytes(pending, "big") if pending else 0), hex(len(pending))]
    return out


def array(items, enc=felt) -> list:
    out = [hex(len(items))]
    for it in items:
        e = enc(it)
        out += e if isinstance(e, list) else [e]
    return out


def short_string(s: str) -> int:
    return int.from_bytes(s.encode(), "big")


# ------------------------------------------------------------------ self-test

if __name__ == "__main__":
    assert keccak256(b"").hex() == "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470"
    assert keccak256(b"abc").hex() == "4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45"
    # well-known test vector: private key 1 -> 0x7E5F4552091A69125d5DfCb7b8C2659029395Bdf
    assert eth_address(1) == 0x7E5F4552091A69125D5DFCB7B8C2659029395BDF
    sig = sign_hash(1, keccak_int(b"hello"))
    assert len(sig) == 65 and sig[64] in (27, 28)
    assert byte_array("abc") == ["0x0", hex(0x616263), "0x3"]
    print("eth_ref self-test OK")
