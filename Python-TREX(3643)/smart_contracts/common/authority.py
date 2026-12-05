"""Port of `proxy/AbstractProxy.sol` for Algorand.

Solidity: each suite contract is a proxy that `delegatecall`s the implementation named by the TREXImplementationAuthority.
Algorand: each suite contract is an updatable application that only accepts an `UpdateApplication` whose new approval
program matches the digest the implementation authority (IA) publishes for its kind (global key `d_<KIND>` of the IA).
Anyone may submit the update (the program is public); nobody can install anything else.

Program digest = sha512_256( sha512_256(page_0) || sha512_256(page_1) || ... ) over 4096-byte pages, as computed by
`scripts/trex.py: program_digest`."""
import abc
import typing

from algopy import ARC4Contract, Application, Bytes, Global, GlobalState, Txn, UInt64, arc4, op, subroutine, urange

from smart_contracts.common import errors as err



@subroutine
def ia_digest(ia: Application, kind: Bytes) -> Bytes:
    value, exists = op.AppGlobal.get_ex_bytes(ia, b"d_" + kind)
    return value if exists else Bytes()


@subroutine
def is_complete_authority(ia: Application) -> bool:
    for kind in (Bytes(b"TOKEN"), Bytes(b"IR"), Bytes(b"IRS"), Bytes(b"CTR"), Bytes(b"TIR"), Bytes(b"MC")):
        if ia_digest(ia, kind).length != 32:
            return False
    return True


@subroutine
def incoming_program_digest() -> Bytes:
    acc = Bytes()
    for i in urange(Txn.num_approval_program_pages):
        acc += op.sha512_256(Txn.approval_program_pages(i))
    return op.sha512_256(acc)


class Upgradable(ARC4Contract, abc.ABC):

    @abc.abstractmethod
    def _concrete(self) -> None:
        """Marks this base as abstract for the compiler; every deployable contract implements it (empty)."""

    def __init__(self) -> None:
        self.implementation_authority = GlobalState(UInt64(0), key="ia")
        self.kind = GlobalState(Bytes(), key="kind")

    @subroutine
    def _init_authority(self, ia: UInt64, kind: Bytes) -> None:
        self.implementation_authority.value = ia
        self.kind.value = kind
        if ia != 0:
            arc4.emit("ImplementationAuthoritySet(uint64)", arc4.UInt64(ia))

    @arc4.abimethod(readonly=True)
    def get_implementation_authority(self) -> UInt64:
        return self.implementation_authority.value

    @arc4.abimethod
    def set_implementation_authority(self, new_implementation_authority: UInt64) -> None:
        ia = self.implementation_authority.value
        assert ia != 0 and Global.caller_application_id == ia, err.ONLY_CURRENT_IA
        assert new_implementation_authority != 0, err.ZERO_ADDRESS
        assert is_complete_authority(Application(new_implementation_authority)), err.INVALID_IA
        self.implementation_authority.value = new_implementation_authority
        arc4.emit("ImplementationAuthoritySet(uint64)", arc4.UInt64(new_implementation_authority))

    @arc4.abimethod(allow_actions=["UpdateApplication"])
    def upgrade_to_authority_implementation(self) -> None:
        """Install the IA's current program for this contract's kind (anyone may call; storage is kept)."""
        assert self.implementation_authority.value != 0, err.INVALID_IA
        expected = ia_digest(Application(self.implementation_authority.value), self.kind.value)
        assert expected.length == 32 and incoming_program_digest() == expected, err.NOT_IA_VERSION
        arc4.emit("Upgraded(byte[32])", arc4.StaticArray[arc4.Byte, typing.Literal[32]].from_bytes(expected))
