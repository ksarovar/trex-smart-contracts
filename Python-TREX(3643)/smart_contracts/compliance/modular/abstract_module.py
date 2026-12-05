"""Port of `compliance/modular/modules/AbstractModule(Upgradable).sol`: binding bookkeeping shared by all modules.

A module is called by the compliance app (inner call), so `Global.caller_application_id` is the compliance."""
import abc

from algopy import Application, ARC4Contract, BoxMap, Global, Txn, UInt64, arc4, subroutine

from smart_contracts.common import errors as err


class AbstractModule(ARC4Contract, abc.ABC):

    @abc.abstractmethod
    def _concrete(self) -> None:
        """Marks this base as abstract for the compiler; every deployable contract implements it (empty)."""

    def __init__(self) -> None:
        self.compliance_bound = BoxMap(UInt64, bool, key_prefix=b"cb")

    @subroutine
    def only_compliance_call(self) -> UInt64:
        """`onlyComplianceCall`: returns the calling (bound) compliance app id."""
        caller = Global.caller_application_id
        assert caller != 0 and self.compliance_bound.get(caller, default=False), err.ONLY_BOUND_COMPLIANCE
        return caller

    @subroutine
    def assert_compliance_call(self) -> None:
        caller = Global.caller_application_id
        assert caller != 0 and self.compliance_bound.get(caller, default=False), err.ONLY_BOUND_COMPLIANCE

    @arc4.baremethod(create="allow")
    def create_or_pad(self) -> None:
        """Bare NoOp: creates the module (no constructor arguments) or, later, lets clients add this app to a
        transaction group to pool resource references and budget."""

    @arc4.abimethod
    def bind_compliance(self, compliance: arc4.UInt64) -> None:
        assert compliance.native != 0, err.ZERO_ADDRESS
        assert not self.compliance_bound.get(compliance.native, default=False), err.COMPLIANCE_ALREADY_BOUND
        assert Global.caller_application_id == compliance.native, err.ONLY_COMPLIANCE
        self.compliance_bound[compliance.native] = True
        arc4.emit("ComplianceBound(uint64)", compliance)

    @arc4.abimethod
    def unbind_compliance(self, compliance: arc4.UInt64) -> None:
        self.assert_compliance_call()
        assert compliance.native != 0, err.ZERO_ADDRESS
        assert Global.caller_application_id == compliance.native, err.ONLY_COMPLIANCE
        del self.compliance_bound[compliance.native]
        arc4.emit("ComplianceUnbound(uint64)", compliance)

    @arc4.abimethod(readonly=True)
    def is_compliance_bound(self, compliance: arc4.UInt64) -> bool:
        return self.compliance_bound.get(compliance.native, default=False)
