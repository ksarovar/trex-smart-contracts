"""Port of `compliance/legacy/features/ApproveTransfer.sol`: every (from, to, amount) needs a single-use approval by
an admin (owner or token agent); transfers from token agents are exempt.
transfer id = keccak256(abi.encode(from, to, amount, tokenAppAddress)).

`approveAndTransfer` (the compliance itself calling `token.transferFrom`) cannot exist on Algorand: the token would
call back into this compliance during the transfer, and apps cannot be re-entered. Equivalent: one atomic group
[compliance.approve_transfer(from, to, amount), token.transfer_from(from, to, amount) by an approved spender]."""
from algopy import Application, BoxMap, Bytes, UInt64, arc4, op

from smart_contracts.common import errors as err
from smart_contracts.common.crypto import word
from smart_contracts.compliance.legacy.basic_compliance import BasicCompliance


class ApproveTransferCompliance(BasicCompliance):
    def __init__(self) -> None:
        super().__init__()
        self.approved = BoxMap(Bytes, bool, key_prefix=b"ap")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_basic(owner.native)

    def _transfer_id(self, from_: arc4.Address, to: arc4.Address, amount: UInt64) -> Bytes:
        token = Application(self.token_bound_app.value).address.bytes
        return op.keccak256(from_.bytes + to.bytes + word(op.itob(amount)) + token)

    @arc4.abimethod
    def approve_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_admin()
        tid = self._transfer_id(from_, to, amount.native)
        assert not self.approved.get(tid, default=False), err.TRANSFER_APPROVED
        self.approved[tid] = True
        arc4.emit("TransferApproved(address,address,uint64,uint64)", from_, to, amount, arc4.UInt64(self.token_bound_app.value))

    @arc4.abimethod
    def remove_approval(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_admin()
        tid = self._transfer_id(from_, to, amount.native)
        assert self.approved.get(tid, default=False), err.TRANSFER_NOT_APPROVED
        del self.approved[tid]
        arc4.emit("ApprovalRemoved(address,address,uint64,uint64)", from_, to, amount, arc4.UInt64(self.token_bound_app.value))

    @arc4.abimethod(readonly=True)
    def is_transfer_approved(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.approved.get(self._transfer_id(from_, to, amount.native), default=False)

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()
        tid = self._transfer_id(from_, to, amount.native)
        if self.approved.get(tid, default=False):
            del self.approved[tid]
            arc4.emit("ApprovalRemoved(address,address,uint64,uint64)", from_, to, amount, arc4.UInt64(self.token_bound_app.value))

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None:
        self.only_token()

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        return self.compliance_check_on_approve_transfer(from_, to, amount)

    @arc4.abimethod(readonly=True)
    def compliance_check_on_approve_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> bool:
        if self._is_token_agent(from_.native):
            return True
        return self.approved.get(self._transfer_id(from_, to, amount.native), default=False)
