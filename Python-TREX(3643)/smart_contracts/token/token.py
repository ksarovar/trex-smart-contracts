"""Port of `token/Token.sol` (T-REX 4.1.3) as an ARC-20 Smart ASA.

The security token is a real Algorand Standard Asset created by this app (`bootstrap`) with default_frozen = true and
manager / reserve / freeze / clawback = the app account. Holders opt in to the ASA, but their holdings stay frozen, so
the only way tokens move is a clawback issued by this app after the T-REX checks (identity registry + compliance).

  * unissued supply sits in the app account (the ASA reserve); mint / burn move units out of / back into it
  * `total_supply` = circulating supply = ASA total - reserve balance
  * wallet freeze and partial freeze are T-REX state (boxes); ASA-level freeze stays on for everyone
  * ARC-20 entry points (`asset_transfer`, `asset_freeze`, `account_freeze`, getters) map onto the T-REX functions
"""
import typing

from algopy import (
    Account, Asset, BoxMap, Bytes, Global, GlobalState, String, Txn, UInt64, arc4, itxn, op, subroutine, urange,
)

from smart_contracts.common import errors as err
from smart_contracts.common.authority import Upgradable
from smart_contracts.common.crypto import address_key
from smart_contracts.common.interfaces import Bytes32, ICompliance, IIdentity, IIdentityRegistry
from smart_contracts.common.roles import AgentRole

MAX_SUPPLY = 18_446_744_073_709_551_615
Addresses = arc4.DynamicArray[arc4.Address]
Amounts = arc4.DynamicArray[arc4.UInt64]
AssetConfig: typing.TypeAlias = arc4.Tuple[
    arc4.UInt64, arc4.UInt32, arc4.Bool, arc4.String, arc4.String, arc4.String, arc4.DynamicBytes, arc4.Address, arc4.Address,
    arc4.Address, arc4.Address,
]


class Token(AgentRole, Upgradable):
    def __init__(self) -> None:
        AgentRole.__init__(self)
        Upgradable.__init__(self)
        self.asset = GlobalState(UInt64(0), key="asset")
        self.token_name = GlobalState(Bytes(), key="name")
        self.token_symbol = GlobalState(Bytes(), key="symbol")
        self.token_decimals = GlobalState(UInt64(0), key="decimals")
        self.token_onchain_id = GlobalState(UInt64(0), key="onchain_id")
        self.identity_registry_app = GlobalState(UInt64(0), key="ir")
        self.compliance_app = GlobalState(UInt64(0), key="compliance")
        self.token_paused = GlobalState(UInt64(1), key="paused")
        self.frozen = BoxMap(Account, bool, key_prefix=b"f")
        self.frozen_tokens = BoxMap(Account, UInt64, key_prefix=b"z")
        self.allowances = BoxMap(Bytes, UInt64, key_prefix=b"a")

    # ------------------------------------------------------------------ lifecycle

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address, implementation_authority: UInt64, identity_registry: UInt64, compliance: UInt64,
               name: arc4.String, symbol: arc4.String, decimals: UInt64, onchain_id: UInt64) -> None:
        """`init(...)`. The token starts paused (as upstream); call `bootstrap` once the app account is funded."""
        assert identity_registry != 0 and compliance != 0, err.ZERO_ADDRESS
        assert name.native.bytes.length != 0 and symbol.native.bytes.length != 0, err.EMPTY_STRING
        assert decimals <= 18, err.DECIMALS
        self._init_owner(owner.native)
        self._init_authority(implementation_authority, Bytes(b"TOKEN"))
        self.token_name.value = name.native.bytes
        self.token_symbol.value = symbol.native.bytes
        self.token_decimals.value = decimals
        self.token_onchain_id.value = onchain_id
        self.identity_registry_app.value = identity_registry
        self.compliance_app.value = compliance
        arc4.emit("IdentityRegistryAdded(uint64)", arc4.UInt64(identity_registry))
        arc4.emit("UpdatedTokenInformation(string,string,uint64,string,uint64)", name, symbol, arc4.UInt64(decimals),
                  arc4.String("4.1.3"), arc4.UInt64(onchain_id))

    @arc4.abimethod
    def bootstrap(self) -> UInt64:
        """Create the Smart ASA (needs ~0.2 ALGO in the app account) and bind the compliance. Owner, once."""
        self.only_owner()
        assert self.asset.value == 0, err.ALREADY_INITIALIZED
        me = Global.current_application_address
        name = self.token_name.value
        unit = self.token_symbol.value
        created = itxn.AssetConfig(
            total=MAX_SUPPLY, decimals=self.token_decimals.value, default_frozen=True,
            unit_name=unit if unit.length <= 8 else unit[0:8], asset_name=name if name.length <= 32 else name[0:32],
            url=b"", manager=me, reserve=me, freeze=me, clawback=me, fee=0,
        ).submit().created_asset
        self.asset.value = created.id
        arc4.abi_call(ICompliance.bind_token, arc4.UInt64(Global.current_application_id.id), app_id=self.compliance_app.value, fee=0)
        arc4.emit("ComplianceAdded(uint64)", arc4.UInt64(self.compliance_app.value))
        return created.id

    # ------------------------------------------------------------------ internals

    @subroutine
    def _asset(self) -> Asset:
        assert self.asset.value != 0, err.NOT_BOOTSTRAPPED
        return Asset(self.asset.value)

    @subroutine
    def _balance(self, account: Account) -> UInt64:
        if self.asset.value == 0:
            return UInt64(0)
        bal, opted = op.AssetHoldingGet.asset_balance(account, self.asset.value)
        return bal if opted else UInt64(0)

    @subroutine
    def _frozen_of(self, account: Account) -> UInt64:
        return self.frozen_tokens.get(account, default=UInt64(0))

    @subroutine
    def _is_frozen(self, account: Account) -> bool:
        return self.frozen.get(account, default=False)

    @subroutine
    def _move(self, from_: Account, to: Account, amount: UInt64) -> None:
        """Clawback `amount` units of the ASA from `from_` to `to` (either may be the reserve = this app)."""
        asset = self._asset()
        _bal, opted = op.AssetHoldingGet.asset_balance(to, asset)
        assert opted, err.NOT_OPTED_IN
        itxn.AssetTransfer(xfer_asset=asset, asset_sender=from_, asset_receiver=to, asset_amount=amount, fee=0).submit()
        sender = arc4.Address(Global.zero_address) if from_ == Global.current_application_address else arc4.Address(from_)
        receiver = arc4.Address(Global.zero_address) if to == Global.current_application_address else arc4.Address(to)
        arc4.emit("Transfer(address,address,uint64)", sender, receiver, arc4.UInt64(amount))

    @subroutine
    def _is_verified(self, account: Account) -> bool:
        ok, _t = arc4.abi_call(IIdentityRegistry.is_verified, arc4.Address(account), app_id=self.identity_registry_app.value, fee=0)
        return ok.native

    @subroutine
    def _can_transfer(self, from_: Account, to: Account, amount: UInt64) -> bool:
        ok, _t = arc4.abi_call(ICompliance.can_transfer, arc4.Address(from_), arc4.Address(to), arc4.UInt64(amount),
                               app_id=self.compliance_app.value, fee=0)
        return ok.native

    @subroutine
    def _transferred(self, from_: Account, to: Account, amount: UInt64) -> None:
        arc4.abi_call(ICompliance.transferred, arc4.Address(from_), arc4.Address(to), arc4.UInt64(amount), app_id=self.compliance_app.value, fee=0)

    @subroutine
    def _assert_not_paused(self) -> None:
        assert self.token_paused.value == 0, err.PAUSED

    @subroutine
    def _transfer_checked(self, from_: Account, to: Account, amount: UInt64) -> None:
        self._assert_not_paused()
        assert not self._is_frozen(to) and not self._is_frozen(from_), err.WALLET_FROZEN
        assert amount <= self._balance(from_) - self._frozen_of(from_), err.INSUFFICIENT_BALANCE
        assert self._is_verified(to) and self._can_transfer(from_, to, amount), err.TRANSFER_NOT_POSSIBLE
        self._move(from_, to, amount)
        self._transferred(from_, to, amount)

    @subroutine
    def _unfreeze_shortfall(self, user: Account, amount: UInt64) -> None:
        free = self._balance(user) - self._frozen_of(user)
        if amount > free:
            to_unfreeze = amount - free
            self.frozen_tokens[user] = self._frozen_of(user) - to_unfreeze
            arc4.emit("TokensUnfrozen(address,uint64)", arc4.Address(user), arc4.UInt64(to_unfreeze))

    @subroutine
    def _forced_transfer(self, from_: Account, to: Account, amount: UInt64) -> None:
        assert self._balance(from_) >= amount, err.SENDER_BALANCE_TOO_LOW
        self._unfreeze_shortfall(from_, amount)
        assert self._is_verified(to), err.TRANSFER_NOT_POSSIBLE
        self._move(from_, to, amount)
        self._transferred(from_, to, amount)

    @subroutine
    def _mint(self, to: Account, amount: UInt64) -> None:
        assert self._is_verified(to), err.NOT_VERIFIED
        assert self._can_transfer(Global.zero_address, to, amount), err.COMPLIANCE_NOT_FOLLOWED
        self._move(Global.current_application_address, to, amount)
        arc4.abi_call(ICompliance.created, arc4.Address(to), arc4.UInt64(amount), app_id=self.compliance_app.value, fee=0)

    @subroutine
    def _burn(self, user: Account, amount: UInt64) -> None:
        assert self._balance(user) >= amount, err.BURN_EXCEEDS_BALANCE
        self._unfreeze_shortfall(user, amount)
        self._move(user, Global.current_application_address, amount)
        arc4.abi_call(ICompliance.destroyed, arc4.Address(user), arc4.UInt64(amount), app_id=self.compliance_app.value, fee=0)

    @subroutine
    def _set_frozen(self, user: Account, freeze: bool) -> None:
        self.frozen[user] = freeze
        arc4.emit("AddressFrozen(address,bool,address)", arc4.Address(user), arc4.Bool(freeze), arc4.Address(Txn.sender))

    @subroutine
    def _freeze_partial(self, user: Account, amount: UInt64) -> None:
        assert self._balance(user) >= self._frozen_of(user) + amount, err.FREEZE_EXCEEDS_BALANCE
        self.frozen_tokens[user] = self._frozen_of(user) + amount
        arc4.emit("TokensFrozen(address,uint64)", arc4.Address(user), arc4.UInt64(amount))

    @subroutine
    def _unfreeze_partial(self, user: Account, amount: UInt64) -> None:
        assert self._frozen_of(user) >= amount, err.UNFREEZE_EXCEEDS_FROZEN
        self.frozen_tokens[user] = self._frozen_of(user) - amount
        arc4.emit("TokensUnfrozen(address,uint64)", arc4.Address(user), arc4.UInt64(amount))

    @subroutine
    def _allowance_key(self, owner: Account, spender: Account) -> Bytes:
        return op.sha512_256(owner.bytes + spender.bytes)

    @subroutine
    def _approve(self, owner: Account, spender: Account, amount: UInt64) -> None:
        assert spender != Global.zero_address, err.ZERO_ADDRESS
        self.allowances[self._allowance_key(owner, spender)] = amount
        arc4.emit("Approval(address,address,uint64)", arc4.Address(owner), arc4.Address(spender), arc4.UInt64(amount))

    @subroutine
    def _allowance(self, owner: Account, spender: Account) -> UInt64:
        return self.allowances.get(self._allowance_key(owner, spender), default=UInt64(0))

    @subroutine
    def _set_compliance(self, compliance: UInt64) -> None:
        me = arc4.UInt64(Global.current_application_id.id)
        if self.compliance_app.value != 0 and self.asset.value != 0:
            arc4.abi_call(ICompliance.unbind_token, me, app_id=self.compliance_app.value, fee=0)
        self.compliance_app.value = compliance
        if self.asset.value != 0:
            arc4.abi_call(ICompliance.bind_token, me, app_id=compliance, fee=0)
        arc4.emit("ComplianceAdded(uint64)", arc4.UInt64(compliance))

    # ------------------------------------------------------------------ ERC-20

    @arc4.abimethod(readonly=True)
    def name(self) -> arc4.String:
        return arc4.String(String.from_bytes(self.token_name.value))

    @arc4.abimethod(readonly=True)
    def symbol(self) -> arc4.String:
        return arc4.String(String.from_bytes(self.token_symbol.value))

    @arc4.abimethod(readonly=True)
    def decimals(self) -> UInt64:
        return self.token_decimals.value

    @arc4.abimethod(readonly=True)
    def total_supply(self) -> UInt64:
        if self.asset.value == 0:
            return UInt64(0)
        return UInt64(MAX_SUPPLY) - self._balance(Global.current_application_address)

    @arc4.abimethod(readonly=True)
    def balance_of(self, account: arc4.Address) -> UInt64:
        return self._balance(account.native)

    @arc4.abimethod(readonly=True)
    def allowance(self, owner: arc4.Address, spender: arc4.Address) -> UInt64:
        return self._allowance(owner.native, spender.native)

    @arc4.abimethod
    def transfer(self, to: arc4.Address, amount: UInt64) -> bool:
        self._transfer_checked(Txn.sender, to.native, amount)
        return True

    @arc4.abimethod
    def approve(self, spender: arc4.Address, amount: UInt64) -> bool:
        self._approve(Txn.sender, spender.native, amount)
        return True

    @arc4.abimethod
    def increase_allowance(self, spender: arc4.Address, added_value: UInt64) -> bool:
        self._approve(Txn.sender, spender.native, self._allowance(Txn.sender, spender.native) + added_value)
        return True

    @arc4.abimethod
    def decrease_allowance(self, spender: arc4.Address, subtracted_value: UInt64) -> bool:
        current = self._allowance(Txn.sender, spender.native)
        assert current >= subtracted_value, err.ALLOWANCE_BELOW_ZERO
        self._approve(Txn.sender, spender.native, current - subtracted_value)
        return True

    @arc4.abimethod
    def transfer_from(self, from_: arc4.Address, to: arc4.Address, amount: UInt64) -> bool:
        self._assert_not_paused()
        assert not self._is_frozen(to.native) and not self._is_frozen(from_.native), err.WALLET_FROZEN
        assert amount <= self._balance(from_.native) - self._frozen_of(from_.native), err.INSUFFICIENT_BALANCE
        assert self._is_verified(to.native) and self._can_transfer(from_.native, to.native, amount), err.TRANSFER_NOT_POSSIBLE
        current = self._allowance(from_.native, Txn.sender)
        assert current >= amount, err.INSUFFICIENT_ALLOWANCE
        self._approve(from_.native, Txn.sender, current - amount)
        self._move(from_.native, to.native, amount)
        self._transferred(from_.native, to.native, amount)
        return True

    # ------------------------------------------------------------------ T-REX information (owner)

    @arc4.abimethod
    def set_name(self, name: arc4.String) -> None:
        """Updates the T-REX name; the underlying ASA's name is immutable on Algorand."""
        self.only_owner()
        assert name.native.bytes.length != 0, err.EMPTY_STRING
        self.token_name.value = name.native.bytes
        self._emit_information()

    @arc4.abimethod
    def set_symbol(self, symbol: arc4.String) -> None:
        self.only_owner()
        assert symbol.native.bytes.length != 0, err.EMPTY_STRING
        self.token_symbol.value = symbol.native.bytes
        self._emit_information()

    @arc4.abimethod
    def set_onchain_id(self, onchain_id: UInt64) -> None:
        self.only_owner()
        self.token_onchain_id.value = onchain_id
        self._emit_information()

    @subroutine
    def _emit_information(self) -> None:
        arc4.emit("UpdatedTokenInformation(string,string,uint64,string,uint64)", arc4.String(String.from_bytes(self.token_name.value)),
                  arc4.String(String.from_bytes(self.token_symbol.value)), arc4.UInt64(self.token_decimals.value), arc4.String("4.1.3"),
                  arc4.UInt64(self.token_onchain_id.value))

    @arc4.abimethod
    def set_identity_registry(self, identity_registry: UInt64) -> None:
        self.only_owner()
        self.identity_registry_app.value = identity_registry
        arc4.emit("IdentityRegistryAdded(uint64)", arc4.UInt64(identity_registry))

    @arc4.abimethod
    def set_compliance(self, compliance: UInt64) -> None:
        self.only_owner()
        self._set_compliance(compliance)

    @arc4.abimethod(readonly=True)
    def onchain_id(self) -> UInt64:
        return self.token_onchain_id.value

    @arc4.abimethod(readonly=True)
    def version(self) -> arc4.String:
        return arc4.String("4.1.3")

    @arc4.abimethod(readonly=True)
    def identity_registry(self) -> UInt64:
        return self.identity_registry_app.value

    @arc4.abimethod(readonly=True)
    def compliance(self) -> UInt64:
        return self.compliance_app.value

    @arc4.abimethod(readonly=True)
    def paused(self) -> bool:
        return self.token_paused.value == 1

    @arc4.abimethod(readonly=True)
    def is_frozen(self, user_address: arc4.Address) -> bool:
        return self._is_frozen(user_address.native)

    @arc4.abimethod(readonly=True)
    def get_frozen_tokens(self, user_address: arc4.Address) -> UInt64:
        return self._frozen_of(user_address.native)

    @arc4.abimethod(readonly=True)
    def asset_id(self) -> UInt64:
        return self.asset.value

    # ------------------------------------------------------------------ agent

    @arc4.abimethod
    def pause(self) -> None:
        self.only_agent()
        self._assert_not_paused()
        self.token_paused.value = UInt64(1)
        arc4.emit("Paused(address)", arc4.Address(Txn.sender))

    @arc4.abimethod
    def unpause(self) -> None:
        self.only_agent()
        assert self.token_paused.value == 1, err.NOT_PAUSED
        self.token_paused.value = UInt64(0)
        arc4.emit("Unpaused(address)", arc4.Address(Txn.sender))

    @arc4.abimethod
    def mint(self, to: arc4.Address, amount: UInt64) -> None:
        self.only_agent()
        self._mint(to.native, amount)

    @arc4.abimethod
    def burn(self, user_address: arc4.Address, amount: UInt64) -> None:
        self.only_agent()
        self._burn(user_address.native, amount)

    @arc4.abimethod
    def forced_transfer(self, from_: arc4.Address, to: arc4.Address, amount: UInt64) -> bool:
        self.only_agent()
        self._forced_transfer(from_.native, to.native, amount)
        return True

    @arc4.abimethod
    def set_address_frozen(self, user_address: arc4.Address, freeze: bool) -> None:
        self.only_agent()
        self._set_frozen(user_address.native, freeze)

    @arc4.abimethod
    def freeze_partial_tokens(self, user_address: arc4.Address, amount: UInt64) -> None:
        self.only_agent()
        self._freeze_partial(user_address.native, amount)

    @arc4.abimethod
    def unfreeze_partial_tokens(self, user_address: arc4.Address, amount: UInt64) -> None:
        self.only_agent()
        self._unfreeze_partial(user_address.native, amount)

    @arc4.abimethod
    def recovery_address(self, lost_wallet: arc4.Address, new_wallet: arc4.Address, investor_onchain_id: UInt64) -> bool:
        self.only_agent()
        lost = lost_wallet.native
        new = new_wallet.native
        amount = self._balance(lost)
        assert amount != 0, err.NO_TOKENS_TO_RECOVER
        has_key, _t = arc4.abi_call(IIdentity.key_has_purpose, Bytes32.from_bytes(address_key(new.bytes)), arc4.UInt64(1),
                                    app_id=investor_onchain_id, fee=0)
        assert has_key.native, err.RECOVERY_NOT_POSSIBLE
        frozen_tokens = self._frozen_of(lost)
        ir = self.identity_registry_app.value
        country, _t2 = arc4.abi_call(IIdentityRegistry.investor_country, lost_wallet, app_id=ir, fee=0)
        arc4.abi_call(IIdentityRegistry.register_identity, new_wallet, arc4.UInt64(investor_onchain_id), country, app_id=ir, fee=0)
        self._forced_transfer(lost, new, amount)
        if frozen_tokens > 0:
            self._freeze_partial(new, frozen_tokens)
        if self._is_frozen(lost):
            self._set_frozen(new, True)
        arc4.abi_call(IIdentityRegistry.delete_identity, lost_wallet, app_id=ir, fee=0)
        arc4.emit("RecoverySuccess(address,address,uint64)", lost_wallet, new_wallet, arc4.UInt64(investor_onchain_id))
        return True

    # ------------------------------------------------------------------ batch

    @arc4.abimethod
    def batch_transfer(self, to_list: Addresses, amounts: Amounts) -> None:
        assert to_list.length == amounts.length, err.LENGTH_MISMATCH
        for i in urange(to_list.length):
            self._transfer_checked(Txn.sender, to_list[i].native, amounts[i].native)

    @arc4.abimethod
    def batch_forced_transfer(self, from_list: Addresses, to_list: Addresses, amounts: Amounts) -> None:
        self.only_agent()
        assert to_list.length == from_list.length and amounts.length == from_list.length, err.LENGTH_MISMATCH
        for i in urange(from_list.length):
            self._forced_transfer(from_list[i].native, to_list[i].native, amounts[i].native)

    @arc4.abimethod
    def batch_mint(self, to_list: Addresses, amounts: Amounts) -> None:
        self.only_agent()
        assert to_list.length == amounts.length, err.LENGTH_MISMATCH
        for i in urange(to_list.length):
            self._mint(to_list[i].native, amounts[i].native)

    @arc4.abimethod
    def batch_burn(self, user_addresses: Addresses, amounts: Amounts) -> None:
        self.only_agent()
        assert user_addresses.length == amounts.length, err.LENGTH_MISMATCH
        for i in urange(user_addresses.length):
            self._burn(user_addresses[i].native, amounts[i].native)

    @arc4.abimethod
    def batch_set_address_frozen(self, user_addresses: Addresses, freeze: arc4.DynamicArray[arc4.Bool]) -> None:
        self.only_agent()
        assert user_addresses.length == freeze.length, err.LENGTH_MISMATCH
        for i in urange(user_addresses.length):
            self._set_frozen(user_addresses[i].native, freeze[i].native)

    @arc4.abimethod
    def batch_freeze_partial_tokens(self, user_addresses: Addresses, amounts: Amounts) -> None:
        self.only_agent()
        assert user_addresses.length == amounts.length, err.LENGTH_MISMATCH
        for i in urange(user_addresses.length):
            self._freeze_partial(user_addresses[i].native, amounts[i].native)

    @arc4.abimethod
    def batch_unfreeze_partial_tokens(self, user_addresses: Addresses, amounts: Amounts) -> None:
        self.only_agent()
        assert user_addresses.length == amounts.length, err.LENGTH_MISMATCH
        for i in urange(user_addresses.length):
            self._unfreeze_partial(user_addresses[i].native, amounts[i].native)

    # ------------------------------------------------------------------ ARC-20 (Smart ASA) entry points

    @arc4.abimethod
    def asset_transfer(self, xfer_asset: Asset, asset_amount: UInt64, asset_sender: Account, asset_receiver: Account) -> None:
        """ARC-20 transfer: holder transfer, or (agents) mint from / burn to the reserve, or forced transfer."""
        assert xfer_asset.id == self.asset.value, err.NOT_BOOTSTRAPPED
        me = Global.current_application_address
        if asset_sender == Txn.sender:
            self._transfer_checked(asset_sender, asset_receiver, asset_amount)
        else:
            self.only_agent()
            if asset_sender == me:
                self._mint(asset_receiver, asset_amount)
            elif asset_receiver == me:
                self._burn(asset_sender, asset_amount)
            else:
                self._forced_transfer(asset_sender, asset_receiver, asset_amount)

    @arc4.abimethod
    def asset_freeze(self, freeze_asset: Asset, asset_frozen: bool) -> None:
        """ARC-20 asset freeze = T-REX pause / unpause (agents)."""
        assert freeze_asset.id == self.asset.value, err.NOT_BOOTSTRAPPED
        self.only_agent()
        if asset_frozen:
            self._assert_not_paused()
            self.token_paused.value = UInt64(1)
            arc4.emit("Paused(address)", arc4.Address(Txn.sender))
        else:
            assert self.token_paused.value == 1, err.NOT_PAUSED
            self.token_paused.value = UInt64(0)
            arc4.emit("Unpaused(address)", arc4.Address(Txn.sender))

    @arc4.abimethod
    def account_freeze(self, freeze_asset: Asset, freeze_account: Account, asset_frozen: bool) -> None:
        """ARC-20 account freeze = T-REX wallet freeze (agents)."""
        assert freeze_asset.id == self.asset.value, err.NOT_BOOTSTRAPPED
        self.only_agent()
        self._set_frozen(freeze_account, asset_frozen)

    @arc4.abimethod(readonly=True)
    def get_asset_is_frozen(self, freeze_asset: Asset) -> bool:
        return self.token_paused.value == 1

    @arc4.abimethod(readonly=True)
    def get_account_is_frozen(self, freeze_asset: Asset, freeze_account: Account) -> bool:
        return self._is_frozen(freeze_account)

    @arc4.abimethod(readonly=True)
    def get_circulating_supply(self, asset: Asset) -> UInt64:
        return self.total_supply()

    @arc4.abimethod(readonly=True)
    def get_optin_min_balance(self, asset: Asset) -> UInt64:
        return Global.asset_opt_in_min_balance

    @arc4.abimethod(readonly=True)
    def get_asset_config(self, asset: Asset) -> AssetConfig:
        me = arc4.Address(Global.current_application_address)
        return AssetConfig((
            arc4.UInt64(MAX_SUPPLY), arc4.UInt32(self.token_decimals.value), arc4.Bool(True), arc4.String(String.from_bytes(self.token_symbol.value)),
            arc4.String(String.from_bytes(self.token_name.value)), arc4.String(""), arc4.DynamicBytes(), me, me, me, me,
        ))
