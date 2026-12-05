"""ARC-4 method stubs for app-to-app calls (`arc4.abi_call(IFoo.method, ..., app_id=...)`).

Conventions shared by every contract:
  * wallets are `address` (32-byte Algorand accounts), contracts are referenced by application id (`uint64`)
  * token amounts are `uint64` (ASA amounts), claim topics are `uint256` (ONCHAINID), countries are `uint16`
"""
import typing

from algopy import arc4

Bytes32: typing.TypeAlias = arc4.StaticArray[arc4.Byte, typing.Literal[32]]
ClaimTuple: typing.TypeAlias = arc4.Tuple[arc4.UInt256, arc4.UInt64, arc4.UInt64, arc4.DynamicBytes, arc4.DynamicBytes, arc4.String]


class IIdentity(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod(readonly=True)
    def get_claim(self, claim_id: Bytes32) -> ClaimTuple: ...

    @arc4.abimethod(readonly=True)
    def key_has_purpose(self, key: Bytes32, purpose: arc4.UInt64) -> arc4.Bool: ...

    @arc4.abimethod(readonly=True)
    def is_claim_valid(self, identity: arc4.UInt64, claim_topic: arc4.UInt256, sig: arc4.DynamicBytes, data: arc4.DynamicBytes) -> arc4.Bool: ...

    @arc4.abimethod
    def initialize(self) -> None: ...

    @arc4.abimethod
    def add_key(self, key: Bytes32, purpose: arc4.UInt64, key_type: arc4.UInt64) -> arc4.Bool: ...

    @arc4.abimethod
    def remove_key(self, key: Bytes32, purpose: arc4.UInt64) -> arc4.Bool: ...


class IIdentityRegistryStorage(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def add_identity_to_storage(self, user_address: arc4.Address, identity: arc4.UInt64, country: arc4.UInt16) -> None: ...

    @arc4.abimethod
    def modify_stored_identity(self, user_address: arc4.Address, identity: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def modify_stored_investor_country(self, user_address: arc4.Address, country: arc4.UInt16) -> None: ...

    @arc4.abimethod
    def remove_identity_from_storage(self, user_address: arc4.Address) -> None: ...

    @arc4.abimethod(readonly=True)
    def stored_identity(self, user_address: arc4.Address) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def stored_investor_country(self, user_address: arc4.Address) -> arc4.UInt16: ...

    @arc4.abimethod
    def bind_identity_registry(self, identity_registry: arc4.UInt64) -> None: ...


class IClaimTopicsRegistry(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod(readonly=True)
    def get_claim_topics(self) -> arc4.DynamicArray[arc4.UInt256]: ...

    @arc4.abimethod
    def add_claim_topic(self, claim_topic: arc4.UInt256) -> None: ...


class ITrustedIssuersRegistry(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod(readonly=True)
    def get_trusted_issuers_for_claim_topic(self, claim_topic: arc4.UInt256) -> arc4.DynamicArray[arc4.UInt64]: ...

    @arc4.abimethod
    def add_trusted_issuer(self, trusted_issuer: arc4.UInt64, claim_topics: arc4.DynamicArray[arc4.UInt256]) -> None: ...


class IIdentityRegistry(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod(readonly=True)
    def is_verified(self, user_address: arc4.Address) -> arc4.Bool: ...

    @arc4.abimethod(readonly=True)
    def identity(self, user_address: arc4.Address) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def investor_country(self, user_address: arc4.Address) -> arc4.UInt16: ...

    @arc4.abimethod
    def register_identity(self, user_address: arc4.Address, identity: arc4.UInt64, country: arc4.UInt16) -> None: ...

    @arc4.abimethod
    def delete_identity(self, user_address: arc4.Address) -> None: ...

    @arc4.abimethod
    def add_agent(self, agent: arc4.Address) -> None: ...


class ICompliance(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def bind_token(self, token: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def unbind_token(self, token: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def transferred(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def created(self, to: arc4.Address, amount: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def destroyed(self, from_: arc4.Address, amount: arc4.UInt64) -> None: ...

    @arc4.abimethod(readonly=True)
    def can_transfer(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> arc4.Bool: ...


class IModularCompliance(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def add_module(self, module: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def call_module_function(self, module: arc4.UInt64, app_args: arc4.DynamicArray[arc4.DynamicBytes]) -> None: ...

    @arc4.abimethod(readonly=True)
    def get_token_bound(self) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def is_module_bound(self, module: arc4.UInt64) -> arc4.Bool: ...


class IModule(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def bind_compliance(self, compliance: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def unbind_compliance(self, compliance: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def module_transfer_action(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def module_mint_action(self, to: arc4.Address, value: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def module_burn_action(self, from_: arc4.Address, value: arc4.UInt64) -> None: ...

    @arc4.abimethod(readonly=True)
    def module_check(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64, compliance: arc4.UInt64) -> arc4.Bool: ...

    @arc4.abimethod(readonly=True)
    def can_compliance_bind(self, compliance: arc4.UInt64) -> arc4.Bool: ...

    @arc4.abimethod(readonly=True)
    def is_plug_and_play(self) -> arc4.Bool: ...


class IToken(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod(readonly=True)
    def balance_of(self, account: arc4.Address) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def total_supply(self) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def identity_registry(self) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def compliance(self) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def is_agent(self, agent: arc4.Address) -> arc4.Bool: ...

    @arc4.abimethod
    def set_onchain_id(self, onchain_id: arc4.UInt64) -> None: ...

    @arc4.abimethod
    def add_agent(self, agent: arc4.Address) -> None: ...

    @arc4.abimethod
    def transfer_from(self, from_: arc4.Address, to: arc4.Address, amount: arc4.UInt64) -> arc4.Bool: ...


class IOwnable(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def transfer_ownership(self, new_owner: arc4.Address) -> None: ...


class IProxy(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def set_implementation_authority(self, new_implementation_authority: arc4.UInt64) -> None: ...

    @arc4.abimethod(readonly=True)
    def get_implementation_authority(self) -> arc4.UInt64: ...


class IIdFactory(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def create_identity(self, wallet: arc4.Address, salt: arc4.String) -> arc4.UInt64: ...

    @arc4.abimethod
    def create_identity_with_management_keys(self, wallet: arc4.Address, salt: arc4.String, management_keys: arc4.DynamicArray[Bytes32]) -> arc4.UInt64: ...

    @arc4.abimethod
    def create_token_identity(self, token: arc4.UInt64, token_owner: arc4.Address, salt: arc4.String) -> arc4.UInt64: ...


class Version(arc4.Struct):
    major: arc4.UInt8
    minor: arc4.UInt8
    patch: arc4.UInt8


class TREXContracts(arc4.Struct):
    """Program digests (see common/authority.py) of the six suite contract kinds for one T-REX version."""
    token_implementation: Bytes32
    ctr_implementation: Bytes32
    ir_implementation: Bytes32
    irs_implementation: Bytes32
    tir_implementation: Bytes32
    mc_implementation: Bytes32


class ITREXImplementationAuthority(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod(readonly=True)
    def get_contracts(self, version: Version) -> TREXContracts: ...

    @arc4.abimethod(readonly=True)
    def get_current_version(self) -> Version: ...

    @arc4.abimethod(readonly=True)
    def is_reference_contract(self) -> arc4.Bool: ...

    @arc4.abimethod
    def fetch_version(self, version: Version) -> None: ...

    @arc4.abimethod
    def use_trex_version(self, version: Version) -> None: ...

    @arc4.abimethod
    def init_from_factory(self, version: Version, trex: TREXContracts) -> None: ...


class IIAFactory(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def deploy_ia(self, token: arc4.UInt64, version: Version, trex: TREXContracts) -> arc4.UInt64: ...

    @arc4.abimethod(readonly=True)
    def deployed_by_factory(self, ia: arc4.UInt64) -> arc4.Bool: ...


class ITREXFactory(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod(readonly=True)
    def get_implementation_authority(self) -> arc4.UInt64: ...


class TokenDetails(arc4.Struct):
    """`ITREXFactory.TokenDetails`. `compliance_settings[i]` = raw app args of a call made through
    `call_module_function` on `compliance_modules[i]`."""
    owner: arc4.Address
    name: arc4.String
    symbol: arc4.String
    decimals: arc4.UInt8
    irs: arc4.UInt64
    onchain_id: arc4.UInt64
    ir_agents: arc4.DynamicArray[arc4.Address]
    token_agents: arc4.DynamicArray[arc4.Address]
    compliance_modules: arc4.DynamicArray[arc4.UInt64]
    compliance_settings: arc4.DynamicArray[arc4.DynamicArray[arc4.DynamicBytes]]


class ClaimDetails(arc4.Struct):
    claim_topics: arc4.DynamicArray[arc4.UInt256]
    issuers: arc4.DynamicArray[arc4.UInt64]
    issuer_claims: arc4.DynamicArray[arc4.DynamicArray[arc4.UInt256]]


class ITREXFactoryDeploy(arc4.ARC4Client, typing.Protocol):
    @arc4.abimethod
    def deploy_trex_suite(self, salt: arc4.String, token_details: TokenDetails, claim_details: ClaimDetails) -> arc4.UInt64: ...
