"""Port of `factory/TREXGateway.sol`: controlled (or public) suite deployment through the TREXFactory it owns, with
optional deployment fees and per-deployer discounts.

Fees: Algorand has no allowances, so the deployer pays in the same atomic group - the transaction right before the
gateway call must transfer `calculate_fee(sender)` of the fee asset (ASA id; 0 = ALGO) from the sender to the fee
collector. Salt = hex(owner) + token name (as upstream)."""
from algopy import Account, BoxMap, Global, GlobalState, TransactionType, Txn, UInt64, arc4, gtxn, subroutine, urange

from smart_contracts.common import errors as err
from smart_contracts.common.encoding import hex_of
from smart_contracts.common.interfaces import ClaimDetails, IOwnable, ITREXFactoryDeploy, TokenDetails
from smart_contracts.common.roles import AgentRole


class TREXGateway(AgentRole):
    def __init__(self) -> None:
        super().__init__()
        self.factory = GlobalState(UInt64(0), key="factory")
        self.public_deployment = GlobalState(UInt64(0), key="public")
        self.fee_enabled = GlobalState(UInt64(0), key="fee_enabled")
        self.fee_amount = GlobalState(UInt64(0), key="fee")
        self.fee_asset = GlobalState(UInt64(0), key="fee_asset")
        self.fee_collector = GlobalState(Account(), key="fee_collector")
        self.deployers = BoxMap(Account, bool, key_prefix=b"d")
        self.discounts = BoxMap(Account, UInt64, key_prefix=b"c")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, factory: UInt64, public_deployment_status: bool, owner: arc4.Address) -> None:
        self._init_owner(owner.native)
        self.factory.value = factory
        self.public_deployment.value = UInt64(1) if public_deployment_status else UInt64(0)
        arc4.emit("FactorySet(uint64)", arc4.UInt64(factory))
        arc4.emit("PublicDeploymentStatusSet(bool)", arc4.Bool(public_deployment_status))

    @subroutine
    def only_admin(self) -> None:
        assert self._is_agent(Txn.sender) or Txn.sender == self.owner.value, err.ONLY_ADMIN

    # ------------------------------------------------------------------ owner settings

    @arc4.abimethod
    def set_factory(self, factory: UInt64) -> None:
        self.only_owner()
        assert factory != 0, err.ZERO_ADDRESS
        self.factory.value = factory
        arc4.emit("FactorySet(uint64)", arc4.UInt64(factory))

    @arc4.abimethod
    def set_public_deployment_status(self, is_enabled: bool) -> None:
        self.only_owner()
        current = self.public_deployment.value == 1
        assert not (is_enabled and current), err.PUBLIC_ENABLED
        assert not (not is_enabled and not current), err.PUBLIC_DISABLED
        self.public_deployment.value = UInt64(1) if is_enabled else UInt64(0)
        arc4.emit("PublicDeploymentStatusSet(bool)", arc4.Bool(is_enabled))

    @arc4.abimethod
    def transfer_factory_ownership(self, new_owner: arc4.Address) -> None:
        self.only_owner()
        arc4.abi_call(IOwnable.transfer_ownership, new_owner, app_id=self.factory.value, fee=0)

    @arc4.abimethod
    def enable_deployment_fee(self, is_enabled: bool) -> None:
        self.only_owner()
        current = self.fee_enabled.value == 1
        assert not (is_enabled and current), err.FEES_ENABLED
        assert not (not is_enabled and not current), err.FEES_DISABLED
        self.fee_enabled.value = UInt64(1) if is_enabled else UInt64(0)
        arc4.emit("DeploymentFeeEnabled(bool)", arc4.Bool(is_enabled))

    @arc4.abimethod
    def set_deployment_fee(self, fee: UInt64, fee_asset: UInt64, fee_collector: arc4.Address) -> None:
        """`fee_asset` = ASA id of the fee token (0 = ALGO)."""
        self.only_owner()
        assert fee_collector.native != Global.zero_address, err.ZERO_ADDRESS
        self.fee_amount.value = fee
        self.fee_asset.value = fee_asset
        self.fee_collector.value = fee_collector.native
        arc4.emit("DeploymentFeeSet(uint64,uint64,address)", arc4.UInt64(fee), arc4.UInt64(fee_asset), fee_collector)

    # ------------------------------------------------------------------ deployers / discounts (admins)

    @subroutine
    def _add_deployer(self, deployer: Account) -> None:
        assert not self.deployers.get(deployer, default=False), err.DEPLOYER_EXISTS
        self.deployers[deployer] = True
        arc4.emit("DeployerAdded(address)", arc4.Address(deployer))

    @subroutine
    def _remove_deployer(self, deployer: Account) -> None:
        assert self.deployers.get(deployer, default=False), err.DEPLOYER_NOT_EXISTS
        del self.deployers[deployer]
        arc4.emit("DeployerRemoved(address)", arc4.Address(deployer))

    @subroutine
    def _apply_discount(self, deployer: Account, discount: UInt64) -> None:
        assert discount <= 10_000, err.DISCOUNT_RANGE
        self.discounts[deployer] = discount
        arc4.emit("FeeDiscountApplied(address,uint64)", arc4.Address(deployer), arc4.UInt64(discount))

    @arc4.abimethod
    def add_deployer(self, deployer: arc4.Address) -> None:
        self.only_admin()
        self._add_deployer(deployer.native)

    @arc4.abimethod
    def batch_add_deployer(self, deployers: arc4.DynamicArray[arc4.Address]) -> None:
        self.only_admin()
        assert deployers.length <= 500, err.BATCH_MAX
        for i in urange(deployers.length):
            self._add_deployer(deployers[i].native)

    @arc4.abimethod
    def remove_deployer(self, deployer: arc4.Address) -> None:
        self.only_admin()
        self._remove_deployer(deployer.native)

    @arc4.abimethod
    def batch_remove_deployer(self, deployers: arc4.DynamicArray[arc4.Address]) -> None:
        self.only_admin()
        assert deployers.length <= 500, err.BATCH_MAX
        for i in urange(deployers.length):
            self._remove_deployer(deployers[i].native)

    @arc4.abimethod
    def apply_fee_discount(self, deployer: arc4.Address, discount: UInt64) -> None:
        self.only_admin()
        self._apply_discount(deployer.native, discount)

    @arc4.abimethod
    def batch_apply_fee_discount(self, deployers: arc4.DynamicArray[arc4.Address], discounts: arc4.DynamicArray[arc4.UInt64]) -> None:
        self.only_admin()
        assert deployers.length <= 500, err.BATCH_MAX
        assert deployers.length == discounts.length, err.LENGTH_MISMATCH
        for i in urange(deployers.length):
            self._apply_discount(deployers[i].native, discounts[i].native)

    # ------------------------------------------------------------------ deployment

    @arc4.abimethod
    def deploy_trex_suite(self, token_details: TokenDetails, claim_details: ClaimDetails) -> UInt64:
        caller = Txn.sender
        public = self.public_deployment.value == 1
        is_deployer = self.deployers.get(caller, default=False)
        assert public or is_deployer, err.PUBLIC_NOT_ALLOWED
        assert not public or caller == token_details.owner.native or is_deployer, err.CANNOT_DEPLOY_ON_BEHALF
        fee_applied = UInt64(0)
        if self.fee_enabled.value == 1 and self.fee_amount.value > 0 and self.discounts.get(caller, default=UInt64(0)) < 10_000:
            fee_applied = self.calculate_fee(arc4.Address(caller))
            self._assert_fee_paid(caller, fee_applied)
        salt = arc4.String.from_bytes(arc4.UInt16(66 + token_details.name.native.bytes.length).bytes
                                      + hex_of(token_details.owner.bytes) + token_details.name.native.bytes)
        token, _t = arc4.abi_call(ITREXFactoryDeploy.deploy_trex_suite, salt, token_details, claim_details,
                                  app_id=self.factory.value, fee=0)
        arc4.emit("GatewaySuiteDeploymentProcessed(address,address,uint64)", arc4.Address(caller), token_details.owner,
                  arc4.UInt64(fee_applied))
        return token.native

    @arc4.abimethod
    def batch_deploy_trex_suite(self, token_details: arc4.DynamicArray[TokenDetails], claim_details: arc4.DynamicArray[ClaimDetails]) -> None:
        """Up to 5 suites; with fees on, the preceding group transaction must pay the sum of the fees."""
        assert token_details.length <= 5, err.BATCH_MAX
        assert token_details.length == claim_details.length, err.LENGTH_MISMATCH
        caller = Txn.sender
        public = self.public_deployment.value == 1
        is_deployer = self.deployers.get(caller, default=False)
        assert public or is_deployer, err.PUBLIC_NOT_ALLOWED
        total_fee = UInt64(0)
        for i in urange(token_details.length):
            details = token_details[i].copy()
            assert not public or caller == details.owner.native or is_deployer, err.CANNOT_DEPLOY_ON_BEHALF
            if self.fee_enabled.value == 1 and self.fee_amount.value > 0 and self.discounts.get(caller, default=UInt64(0)) < 10_000:
                total_fee += self.calculate_fee(arc4.Address(caller))
        if total_fee > 0:
            self._assert_fee_paid(caller, total_fee)
        for i in urange(token_details.length):
            details = token_details[i].copy()
            salt = arc4.String.from_bytes(arc4.UInt16(66 + details.name.native.bytes.length).bytes + hex_of(details.owner.bytes)
                                          + details.name.native.bytes)
            arc4.abi_call(ITREXFactoryDeploy.deploy_trex_suite, salt, details, claim_details[i].copy(), app_id=self.factory.value, fee=0)
            arc4.emit("GatewaySuiteDeploymentProcessed(address,address,uint64)", arc4.Address(caller), details.owner, arc4.UInt64(0))

    @subroutine
    def _assert_fee_paid(self, payer: Account, amount: UInt64) -> None:
        assert Txn.group_index > 0, err.FEE_NOT_PAID
        idx = Txn.group_index - 1
        if self.fee_asset.value == 0:
            pay = gtxn.PaymentTransaction(idx)
            assert pay.sender == payer and pay.receiver == self.fee_collector.value and pay.amount >= amount, err.FEE_NOT_PAID
        else:
            axfer = gtxn.AssetTransferTransaction(idx)
            assert (axfer.sender == payer and axfer.asset_receiver == self.fee_collector.value and axfer.asset_amount >= amount
                    and axfer.xfer_asset.id == self.fee_asset.value), err.FEE_NOT_PAID

    # ------------------------------------------------------------------ views

    @arc4.abimethod(readonly=True)
    def get_public_deployment_status(self) -> bool:
        return self.public_deployment.value == 1

    @arc4.abimethod(readonly=True)
    def get_factory(self) -> UInt64:
        return self.factory.value

    @arc4.abimethod(readonly=True)
    def get_deployment_fee(self) -> arc4.Tuple[arc4.UInt64, arc4.UInt64, arc4.Address]:
        return arc4.Tuple((arc4.UInt64(self.fee_amount.value), arc4.UInt64(self.fee_asset.value), arc4.Address(self.fee_collector.value)))

    @arc4.abimethod(readonly=True)
    def is_deployment_fee_enabled(self) -> bool:
        return self.fee_enabled.value == 1

    @arc4.abimethod(readonly=True)
    def is_deployer(self, deployer: arc4.Address) -> bool:
        return self.deployers.get(deployer.native, default=False)

    @arc4.abimethod(readonly=True)
    def calculate_fee(self, deployer: arc4.Address) -> UInt64:
        fee = self.fee_amount.value
        discount = self.discounts.get(deployer.native, default=UInt64(0))
        return fee - (discount * fee) // 10_000
