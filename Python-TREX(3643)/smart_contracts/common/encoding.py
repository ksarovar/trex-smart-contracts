"""Small encoding helpers shared by gateways and factories."""
from algopy import Bytes, UInt64, op, subroutine, urange


@subroutine
def hex_of(b: Bytes) -> Bytes:
    """Lower-case hex of `b`, prefixed with 0x (Solidity `Strings.toHexString`)."""
    digits = Bytes(b"0123456789abcdef")
    out = Bytes(b"0x")
    for i in urange(b.length):
        v = op.getbyte(b, i)
        out += digits[v // 16] + digits[v % 16]
    return out


@subroutine
def abi_string_tail(s: Bytes) -> Bytes:
    """`abi.encode` tail of a string/bytes value: length word + data right-padded to 32 bytes."""
    pad = (32 - s.length % 32) % 32
    return op.bzero(24) + op.itob(s.length) + s + op.bzero(pad)


@subroutine
def abi_word(v: UInt64) -> Bytes:
    return op.bzero(24) + op.itob(v)
