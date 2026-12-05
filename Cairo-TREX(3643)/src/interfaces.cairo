//! Interfaces of every T-REX (ERC-3643 v4.1.3) and ONCHAINID (v2.2.1) contract, ported from Solidity.
//! Names are the Solidity names in snake_case.

use starknet::{ClassHash, ContractAddress, EthAddress};

// ====================================================================== shared types

#[derive(Copy, Drop, Serde, PartialEq, Debug, starknet::Store)]
pub struct Version {
    pub major: u8,
    pub minor: u8,
    pub patch: u8,
}

/// `ITREXImplementationAuthority.TREXContracts`: class hashes instead of implementation addresses.
#[derive(Copy, Drop, Serde, PartialEq, Debug, starknet::Store)]
pub struct TREXContracts {
    pub token_implementation: ClassHash,
    pub ctr_implementation: ClassHash,
    pub ir_implementation: ClassHash,
    pub irs_implementation: ClassHash,
    pub tir_implementation: ClassHash,
    pub mc_implementation: ClassHash,
}

/// `callModuleFunction` payload: (selector, calldata) instead of ABI-encoded bytes.
#[derive(Drop, Serde, Clone, Debug)]
pub struct ModuleCall {
    pub selector: felt252,
    pub calldata: Array<felt252>,
}

/// `ITREXFactory.TokenDetails`
#[derive(Drop, Serde, Clone, Debug)]
pub struct TokenDetails {
    pub owner: ContractAddress,
    pub name: ByteArray,
    pub symbol: ByteArray,
    pub decimals: u8,
    pub irs: ContractAddress,
    pub onchain_id: ContractAddress,
    pub ir_agents: Array<ContractAddress>,
    pub token_agents: Array<ContractAddress>,
    pub compliance_modules: Array<ContractAddress>,
    pub compliance_settings: Array<ModuleCall>,
}

/// `ITREXFactory.ClaimDetails`
#[derive(Drop, Serde, Clone, Debug)]
pub struct ClaimDetails {
    pub claim_topics: Array<u256>,
    pub issuers: Array<ContractAddress>,
    pub issuer_claims: Array<Array<u256>>,
}

/// `ITREXGateway.Fee`
#[derive(Copy, Drop, Serde, PartialEq, Debug, starknet::Store)]
pub struct Fee {
    pub fee: u256,
    pub fee_token: ContractAddress,
    pub fee_collector: ContractAddress,
}

// ====================================================================== roles & proxy

#[starknet::interface]
pub trait IAgentRole<TState> {
    fn add_agent(ref self: TState, agent: ContractAddress);
    fn remove_agent(ref self: TState, agent: ContractAddress);
    fn is_agent(self: @TState, agent: ContractAddress) -> bool;
}

#[starknet::interface]
pub trait IOwnable<TState> {
    fn owner(self: @TState) -> ContractAddress;
    fn transfer_ownership(ref self: TState, new_owner: ContractAddress);
    fn renounce_ownership(ref self: TState);
}

/// `IProxy` (AbstractProxy). On Starknet the contract keeps its own storage and upgrades its class in place.
#[starknet::interface]
pub trait IProxy<TState> {
    fn set_implementation_authority(ref self: TState, new_implementation_authority: ContractAddress);
    fn get_implementation_authority(self: @TState) -> ContractAddress;
    /// Replace this contract's class with the authority's current implementation (what a Solidity proxy
    /// does implicitly on every call). Permissionless: the authority owner controls the version.
    fn upgrade_to_authority_implementation(ref self: TState);
}

#[starknet::interface]
pub trait ITREXImplementationAuthority<TState> {
    fn set_trex_factory(ref self: TState, trex_factory: ContractAddress);
    fn set_ia_factory(ref self: TState, ia_factory: ContractAddress);
    fn add_trex_version(ref self: TState, version: Version, trex: TREXContracts);
    fn add_and_use_trex_version(ref self: TState, version: Version, trex: TREXContracts);
    fn use_trex_version(ref self: TState, version: Version);
    fn fetch_version(ref self: TState, version: Version);
    fn change_implementation_authority(ref self: TState, token: ContractAddress, new_implementation_authority: ContractAddress);
    fn get_current_version(self: @TState) -> Version;
    fn get_contracts(self: @TState, version: Version) -> TREXContracts;
    fn get_trex_factory(self: @TState) -> ContractAddress;
    fn get_token_implementation(self: @TState) -> ClassHash;
    fn get_ctr_implementation(self: @TState) -> ClassHash;
    fn get_ir_implementation(self: @TState) -> ClassHash;
    fn get_irs_implementation(self: @TState) -> ClassHash;
    fn get_tir_implementation(self: @TState) -> ClassHash;
    fn get_mc_implementation(self: @TState) -> ClassHash;
    fn is_reference_contract(self: @TState) -> bool;
    fn get_reference_contract(self: @TState) -> ContractAddress;
}

#[starknet::interface]
pub trait IIAFactory<TState> {
    fn deploy_ia(ref self: TState, token: ContractAddress) -> ContractAddress;
    fn deployed_by_factory(self: @TState, ia: ContractAddress) -> bool;
}

// ====================================================================== token

#[starknet::interface]
pub trait IToken<TState> {
    // ERC-20
    fn name(self: @TState) -> ByteArray;
    fn symbol(self: @TState) -> ByteArray;
    fn decimals(self: @TState) -> u8;
    fn total_supply(self: @TState) -> u256;
    fn balance_of(self: @TState, account: ContractAddress) -> u256;
    fn allowance(self: @TState, owner: ContractAddress, spender: ContractAddress) -> u256;
    fn transfer(ref self: TState, to: ContractAddress, amount: u256) -> bool;
    fn transfer_from(ref self: TState, from: ContractAddress, to: ContractAddress, amount: u256) -> bool;
    fn approve(ref self: TState, spender: ContractAddress, amount: u256) -> bool;
    fn increase_allowance(ref self: TState, spender: ContractAddress, added_value: u256) -> bool;
    fn decrease_allowance(ref self: TState, spender: ContractAddress, subtracted_value: u256) -> bool;
    // ERC-3643 views
    fn onchain_id(self: @TState) -> ContractAddress;
    fn version(self: @TState) -> ByteArray;
    fn identity_registry(self: @TState) -> ContractAddress;
    fn compliance(self: @TState) -> ContractAddress;
    fn paused(self: @TState) -> bool;
    fn is_frozen(self: @TState, user_address: ContractAddress) -> bool;
    fn get_frozen_tokens(self: @TState, user_address: ContractAddress) -> u256;
    // owner
    fn set_name(ref self: TState, name: ByteArray);
    fn set_symbol(ref self: TState, symbol: ByteArray);
    fn set_onchain_id(ref self: TState, onchain_id: ContractAddress);
    fn set_identity_registry(ref self: TState, identity_registry: ContractAddress);
    fn set_compliance(ref self: TState, compliance: ContractAddress);
    // agent
    fn pause(ref self: TState);
    fn unpause(ref self: TState);
    fn set_address_frozen(ref self: TState, user_address: ContractAddress, freeze: bool);
    fn freeze_partial_tokens(ref self: TState, user_address: ContractAddress, amount: u256);
    fn unfreeze_partial_tokens(ref self: TState, user_address: ContractAddress, amount: u256);
    fn forced_transfer(ref self: TState, from: ContractAddress, to: ContractAddress, amount: u256) -> bool;
    fn mint(ref self: TState, to: ContractAddress, amount: u256);
    fn burn(ref self: TState, user_address: ContractAddress, amount: u256);
    fn recovery_address(ref self: TState, lost_wallet: ContractAddress, new_wallet: ContractAddress, investor_onchain_id: ContractAddress) -> bool;
    // batch
    fn batch_transfer(ref self: TState, to_list: Array<ContractAddress>, amounts: Array<u256>);
    fn batch_forced_transfer(ref self: TState, from_list: Array<ContractAddress>, to_list: Array<ContractAddress>, amounts: Array<u256>);
    fn batch_mint(ref self: TState, to_list: Array<ContractAddress>, amounts: Array<u256>);
    fn batch_burn(ref self: TState, user_addresses: Array<ContractAddress>, amounts: Array<u256>);
    fn batch_set_address_frozen(ref self: TState, user_addresses: Array<ContractAddress>, freeze: Array<bool>);
    fn batch_freeze_partial_tokens(ref self: TState, user_addresses: Array<ContractAddress>, amounts: Array<u256>);
    fn batch_unfreeze_partial_tokens(ref self: TState, user_addresses: Array<ContractAddress>, amounts: Array<u256>);
}

/// camelCase ERC-20 entry points expected by Starknet wallets.
#[starknet::interface]
pub trait ITokenCamel<TState> {
    fn totalSupply(self: @TState) -> u256;
    fn balanceOf(self: @TState, account: ContractAddress) -> u256;
    fn transferFrom(ref self: TState, sender: ContractAddress, recipient: ContractAddress, amount: u256) -> bool;
}

// ====================================================================== registries

#[starknet::interface]
pub trait IClaimTopicsRegistry<TState> {
    fn add_claim_topic(ref self: TState, claim_topic: u256);
    fn remove_claim_topic(ref self: TState, claim_topic: u256);
    fn get_claim_topics(self: @TState) -> Array<u256>;
}

#[starknet::interface]
pub trait ITrustedIssuersRegistry<TState> {
    fn add_trusted_issuer(ref self: TState, trusted_issuer: ContractAddress, claim_topics: Array<u256>);
    fn remove_trusted_issuer(ref self: TState, trusted_issuer: ContractAddress);
    fn update_issuer_claim_topics(ref self: TState, trusted_issuer: ContractAddress, claim_topics: Array<u256>);
    fn get_trusted_issuers(self: @TState) -> Array<ContractAddress>;
    fn get_trusted_issuers_for_claim_topic(self: @TState, claim_topic: u256) -> Array<ContractAddress>;
    fn is_trusted_issuer(self: @TState, issuer: ContractAddress) -> bool;
    fn get_trusted_issuer_claim_topics(self: @TState, trusted_issuer: ContractAddress) -> Array<u256>;
    fn has_claim_topic(self: @TState, issuer: ContractAddress, claim_topic: u256) -> bool;
}

#[starknet::interface]
pub trait IIdentityRegistryStorage<TState> {
    fn add_identity_to_storage(ref self: TState, user_address: ContractAddress, identity: ContractAddress, country: u16);
    fn modify_stored_identity(ref self: TState, user_address: ContractAddress, identity: ContractAddress);
    fn modify_stored_investor_country(ref self: TState, user_address: ContractAddress, country: u16);
    fn remove_identity_from_storage(ref self: TState, user_address: ContractAddress);
    fn bind_identity_registry(ref self: TState, identity_registry: ContractAddress);
    fn unbind_identity_registry(ref self: TState, identity_registry: ContractAddress);
    fn linked_identity_registries(self: @TState) -> Array<ContractAddress>;
    fn stored_identity(self: @TState, user_address: ContractAddress) -> ContractAddress;
    fn stored_investor_country(self: @TState, user_address: ContractAddress) -> u16;
}

#[starknet::interface]
pub trait IIdentityRegistry<TState> {
    fn register_identity(ref self: TState, user_address: ContractAddress, identity: ContractAddress, country: u16);
    fn batch_register_identity(ref self: TState, user_addresses: Array<ContractAddress>, identities: Array<ContractAddress>, countries: Array<u16>);
    fn update_identity(ref self: TState, user_address: ContractAddress, identity: ContractAddress);
    fn update_country(ref self: TState, user_address: ContractAddress, country: u16);
    fn delete_identity(ref self: TState, user_address: ContractAddress);
    fn set_identity_registry_storage(ref self: TState, identity_registry_storage: ContractAddress);
    fn set_claim_topics_registry(ref self: TState, claim_topics_registry: ContractAddress);
    fn set_trusted_issuers_registry(ref self: TState, trusted_issuers_registry: ContractAddress);
    fn is_verified(self: @TState, user_address: ContractAddress) -> bool;
    fn investor_country(self: @TState, user_address: ContractAddress) -> u16;
    fn identity(self: @TState, user_address: ContractAddress) -> ContractAddress;
    fn contains(self: @TState, user_address: ContractAddress) -> bool;
    fn issuers_registry(self: @TState) -> ContractAddress;
    fn topics_registry(self: @TState) -> ContractAddress;
    fn identity_storage(self: @TState) -> ContractAddress;
}

// ====================================================================== compliance

/// The part of the compliance interface the token uses (shared by ModularCompliance and the legacy
/// compliance contracts, exactly like in Solidity).
#[starknet::interface]
pub trait ICompliance<TState> {
    fn bind_token(ref self: TState, token: ContractAddress);
    fn unbind_token(ref self: TState, token: ContractAddress);
    fn transferred(ref self: TState, from: ContractAddress, to: ContractAddress, amount: u256);
    fn created(ref self: TState, to: ContractAddress, amount: u256);
    fn destroyed(ref self: TState, from: ContractAddress, amount: u256);
    fn can_transfer(self: @TState, from: ContractAddress, to: ContractAddress, amount: u256) -> bool;
}

#[starknet::interface]
pub trait IModularCompliance<TState> {
    fn add_module(ref self: TState, module: ContractAddress);
    fn remove_module(ref self: TState, module: ContractAddress);
    fn call_module_function(ref self: TState, selector: felt252, calldata: Span<felt252>, module: ContractAddress);
    fn is_module_bound(self: @TState, module: ContractAddress) -> bool;
    fn get_modules(self: @TState) -> Array<ContractAddress>;
    fn get_token_bound(self: @TState) -> ContractAddress;
}

#[starknet::interface]
pub trait IModule<TState> {
    fn bind_compliance(ref self: TState, compliance: ContractAddress);
    fn unbind_compliance(ref self: TState, compliance: ContractAddress);
    fn module_transfer_action(ref self: TState, from: ContractAddress, to: ContractAddress, value: u256);
    fn module_mint_action(ref self: TState, to: ContractAddress, value: u256);
    fn module_burn_action(ref self: TState, from: ContractAddress, value: u256);
    fn module_check(self: @TState, from: ContractAddress, to: ContractAddress, value: u256, compliance: ContractAddress) -> bool;
    fn is_compliance_bound(self: @TState, compliance: ContractAddress) -> bool;
    fn can_compliance_bind(self: @TState, compliance: ContractAddress) -> bool;
    fn is_plug_and_play(self: @TState) -> bool;
    fn name(self: @TState) -> ByteArray;
}

#[starknet::interface]
pub trait ITestModule<TState> {
    fn initialize(ref self: TState);
    fn do_something(ref self: TState, value: u256);
    fn block_module(ref self: TState, blocked: bool);
}

#[starknet::interface]
pub trait IMaxHoldersModule<TState> {
    fn set_holder_limit(ref self: TState, limit: u256);
    fn get_holder_limit(self: @TState, compliance: ContractAddress) -> u256;
    fn get_holder_count(self: @TState, compliance: ContractAddress) -> u256;
}

/// Legacy `BasicCompliance`
#[starknet::interface]
pub trait IBasicCompliance<TState> {
    fn add_token_agent(ref self: TState, agent_address: ContractAddress);
    fn remove_token_agent(ref self: TState, agent_address: ContractAddress);
    fn is_token_agent(self: @TState, agent_address: ContractAddress) -> bool;
    fn is_token_bound(self: @TState, token: ContractAddress) -> bool;
    fn token_bound(self: @TState) -> ContractAddress;
}

#[starknet::interface]
pub trait ICountryRestrictions<TState> {
    fn batch_restrict_countries(ref self: TState, countries: Array<u16>);
    fn batch_unrestrict_countries(ref self: TState, countries: Array<u16>);
    fn add_country_restriction(ref self: TState, country: u16);
    fn remove_country_restriction(ref self: TState, country: u16);
    fn is_country_restricted(self: @TState, country: u16) -> bool;
    fn compliance_check_on_country_restrictions(self: @TState, from: ContractAddress, to: ContractAddress, value: u256) -> bool;
}

#[starknet::interface]
pub trait ICountryWhitelisting<TState> {
    fn batch_whitelist_countries(ref self: TState, countries: Array<u16>);
    fn batch_un_whitelist_countries(ref self: TState, countries: Array<u16>);
    fn whitelist_country(ref self: TState, country: u16);
    fn un_whitelist_country(ref self: TState, country: u16);
    fn is_country_whitelisted(self: @TState, country: u16) -> bool;
    fn compliance_check_on_country_whitelisting(self: @TState, from: ContractAddress, to: ContractAddress, value: u256) -> bool;
}

#[starknet::interface]
pub trait IMaxBalance<TState> {
    fn set_max_balance(ref self: TState, max: u256);
    fn max_balance(self: @TState) -> u256;
    fn id_balance(self: @TState, identity: ContractAddress) -> u256;
    fn compliance_check_on_max_balance(self: @TState, from: ContractAddress, to: ContractAddress, value: u256) -> bool;
}

#[starknet::interface]
pub trait ISupplyLimit<TState> {
    fn set_supply_limit(ref self: TState, limit: u256);
    fn supply_limit(self: @TState) -> u256;
    fn compliance_check_on_supply_limit(self: @TState, from: ContractAddress, to: ContractAddress, value: u256) -> bool;
}

#[starknet::interface]
pub trait IApproveTransfer<TState> {
    fn remove_approval(ref self: TState, from: ContractAddress, to: ContractAddress, amount: u256);
    fn approve_and_transfer(ref self: TState, from: ContractAddress, to: ContractAddress, amount: u256);
    fn approve_transfer(ref self: TState, from: ContractAddress, to: ContractAddress, amount: u256);
    fn compliance_check_on_approve_transfer(self: @TState, from: ContractAddress, to: ContractAddress, value: u256) -> bool;
}

#[starknet::interface]
pub trait IDayMonthLimits<TState> {
    fn set_daily_limit(ref self: TState, new_daily_limit: u256);
    fn set_monthly_limit(ref self: TState, new_monthly_limit: u256);
    fn daily_limit(self: @TState) -> u256;
    fn monthly_limit(self: @TState) -> u256;
    /// (daily_count, monthly_count, daily_timer, monthly_timer)
    fn users_counters(self: @TState, identity: ContractAddress) -> (u256, u256, u64, u64);
    fn compliance_check_on_day_month_limits(self: @TState, from: ContractAddress, to: ContractAddress, value: u256) -> bool;
}

#[starknet::interface]
pub trait IExchangeMonthlyLimits<TState> {
    fn set_exchange_monthly_limit(ref self: TState, exchange_id: ContractAddress, new_exchange_monthly_limit: u256);
    fn add_exchange_id(ref self: TState, exchange_id: ContractAddress);
    fn remove_exchange_id(ref self: TState, exchange_id: ContractAddress);
    fn is_exchange_id(self: @TState, exchange_id: ContractAddress) -> bool;
    fn get_monthly_counter(self: @TState, exchange_id: ContractAddress, investor_id: ContractAddress) -> u256;
    fn get_monthly_timer(self: @TState, exchange_id: ContractAddress, investor_id: ContractAddress) -> u64;
    fn get_exchange_monthly_limit(self: @TState, exchange_id: ContractAddress) -> u256;
    fn compliance_check_on_exchange_monthly_limits(self: @TState, from: ContractAddress, to: ContractAddress, value: u256) -> bool;
}

// ====================================================================== factory / gateway

#[starknet::interface]
pub trait ITREXFactory<TState> {
    fn set_implementation_authority(ref self: TState, implementation_authority: ContractAddress);
    fn set_id_factory(ref self: TState, id_factory: ContractAddress);
    fn deploy_trex_suite(ref self: TState, salt: ByteArray, token_details: TokenDetails, claim_details: ClaimDetails);
    fn recover_contract_ownership(ref self: TState, contract: ContractAddress, new_owner: ContractAddress);
    fn get_implementation_authority(self: @TState) -> ContractAddress;
    fn get_id_factory(self: @TState) -> ContractAddress;
    fn get_token(self: @TState, salt: ByteArray) -> ContractAddress;
}

#[starknet::interface]
pub trait ITREXGateway<TState> {
    fn set_factory(ref self: TState, factory: ContractAddress);
    fn set_public_deployment_status(ref self: TState, is_enabled: bool);
    fn transfer_factory_ownership(ref self: TState, new_owner: ContractAddress);
    fn enable_deployment_fee(ref self: TState, is_enabled: bool);
    fn set_deployment_fee(ref self: TState, fee: u256, fee_token: ContractAddress, fee_collector: ContractAddress);
    fn add_deployer(ref self: TState, deployer: ContractAddress);
    fn batch_add_deployer(ref self: TState, deployers: Array<ContractAddress>);
    fn remove_deployer(ref self: TState, deployer: ContractAddress);
    fn batch_remove_deployer(ref self: TState, deployers: Array<ContractAddress>);
    fn apply_fee_discount(ref self: TState, deployer: ContractAddress, discount: u16);
    fn batch_apply_fee_discount(ref self: TState, deployers: Array<ContractAddress>, discounts: Array<u16>);
    fn deploy_trex_suite(ref self: TState, token_details: TokenDetails, claim_details: ClaimDetails);
    fn batch_deploy_trex_suite(ref self: TState, token_details: Array<TokenDetails>, claim_details: Array<ClaimDetails>);
    fn get_public_deployment_status(self: @TState) -> bool;
    fn get_factory(self: @TState) -> ContractAddress;
    fn get_deployment_fee(self: @TState) -> Fee;
    fn is_deployment_fee_enabled(self: @TState) -> bool;
    fn is_deployer(self: @TState, deployer: ContractAddress) -> bool;
    fn calculate_fee(self: @TState, deployer: ContractAddress) -> u256;
}

#[starknet::interface]
pub trait IERC20Minimal<TState> {
    fn transfer_from(ref self: TState, sender: ContractAddress, recipient: ContractAddress, amount: u256) -> bool;
}

// ====================================================================== ONCHAINID

/// ERC-734 key holder
#[starknet::interface]
pub trait IERC734<TState> {
    fn add_key(ref self: TState, key: u256, purpose: u256, key_type: u256) -> bool;
    fn remove_key(ref self: TState, key: u256, purpose: u256) -> bool;
    /// `execute(to, value, data)`: (to, selector, calldata) on Starknet; native value transfer is not applicable.
    fn execute(ref self: TState, to: ContractAddress, selector: felt252, calldata: Array<felt252>) -> u256;
    fn approve(ref self: TState, id: u256, approve: bool) -> bool;
    fn get_key(self: @TState, key: u256) -> (Array<u256>, u256, u256);
    fn get_key_purposes(self: @TState, key: u256) -> Array<u256>;
    fn get_keys_by_purpose(self: @TState, purpose: u256) -> Array<u256>;
    fn key_has_purpose(self: @TState, key: u256, purpose: u256) -> bool;
}

/// ERC-735 claim holder
#[starknet::interface]
pub trait IERC735<TState> {
    fn add_claim(ref self: TState, topic: u256, scheme: u256, issuer: ContractAddress, signature: ByteArray, data: ByteArray, uri: ByteArray) -> u256;
    fn remove_claim(ref self: TState, claim_id: u256) -> bool;
    fn get_claim(self: @TState, claim_id: u256) -> (u256, u256, ContractAddress, ByteArray, ByteArray, ByteArray);
    fn get_claim_ids_by_topic(self: @TState, topic: u256) -> Array<u256>;
}

/// `IIdentity` additions (Identity.sol)
#[starknet::interface]
pub trait IIdentity<TState> {
    fn is_claim_valid(self: @TState, identity: ContractAddress, claim_topic: u256, sig: ByteArray, data: ByteArray) -> bool;
    fn get_recovered_address(self: @TState, sig: ByteArray, data_hash: u256) -> EthAddress;
    fn version(self: @TState) -> ByteArray;
    /// IdentityProxy: the ONCHAINID ImplementationAuthority this identity follows.
    fn implementation_authority(self: @TState) -> ContractAddress;
    /// Upgrade this identity to the authority's current implementation (management key).
    fn upgrade_to_authority_implementation(ref self: TState);
}

#[starknet::interface]
pub trait IClaimIssuer<TState> {
    fn revoke_claim_by_signature(ref self: TState, signature: ByteArray);
    fn revoke_claim(ref self: TState, claim_id: u256, identity: ContractAddress) -> bool;
    fn is_claim_revoked(self: @TState, sig: ByteArray) -> bool;
}

/// ONCHAINID `ImplementationAuthority` (class hash of the Identity implementation)
#[starknet::interface]
pub trait IOIDImplementationAuthority<TState> {
    fn update_implementation(ref self: TState, new_implementation: ClassHash);
    fn get_implementation(self: @TState) -> ClassHash;
}

#[starknet::interface]
pub trait IIdFactory<TState> {
    fn create_identity(ref self: TState, wallet: ContractAddress, salt: ByteArray) -> ContractAddress;
    fn create_identity_with_management_keys(ref self: TState, wallet: ContractAddress, salt: ByteArray, management_keys: Array<u256>) -> ContractAddress;
    fn create_token_identity(ref self: TState, token: ContractAddress, token_owner: ContractAddress, salt: ByteArray) -> ContractAddress;
    fn link_wallet(ref self: TState, new_wallet: ContractAddress);
    fn unlink_wallet(ref self: TState, old_wallet: ContractAddress);
    fn add_token_factory(ref self: TState, factory: ContractAddress);
    fn remove_token_factory(ref self: TState, factory: ContractAddress);
    fn get_identity(self: @TState, wallet: ContractAddress) -> ContractAddress;
    fn get_wallets(self: @TState, identity: ContractAddress) -> Array<ContractAddress>;
    fn get_token(self: @TState, identity: ContractAddress) -> ContractAddress;
    fn is_token_factory(self: @TState, factory: ContractAddress) -> bool;
    fn is_salt_taken(self: @TState, salt: ByteArray) -> bool;
    fn implementation_authority(self: @TState) -> ContractAddress;
}

#[starknet::interface]
pub trait IGateway<TState> {
    fn approve_signer(ref self: TState, signer: EthAddress);
    fn revoke_signer(ref self: TState, signer: EthAddress);
    fn deploy_identity_with_salt(ref self: TState, identity_owner: ContractAddress, salt: ByteArray, signature_expiry: u256, signature: ByteArray) -> ContractAddress;
    fn deploy_identity_with_salt_and_management_keys(ref self: TState, identity_owner: ContractAddress, salt: ByteArray, management_keys: Array<u256>, signature_expiry: u256, signature: ByteArray) -> ContractAddress;
    fn deploy_identity_for_wallet(ref self: TState, identity_owner: ContractAddress) -> ContractAddress;
    fn revoke_signature(ref self: TState, signature: ByteArray);
    fn approve_signature(ref self: TState, signature: ByteArray);
    fn transfer_factory_ownership(ref self: TState, new_owner: ContractAddress);
    fn call_factory(ref self: TState, selector: felt252, calldata: Span<felt252>);
    fn id_factory(self: @TState) -> ContractAddress;
    fn approved_signers(self: @TState, signer: EthAddress) -> bool;
    fn revoked_signatures(self: @TState, signature: ByteArray) -> bool;
}

#[starknet::interface]
pub trait IVerifier<TState> {
    fn add_claim_topic(ref self: TState, claim_topic: u256);
    fn remove_claim_topic(ref self: TState, claim_topic: u256);
    fn add_trusted_issuer(ref self: TState, trusted_issuer: ContractAddress, claim_topics: Array<u256>);
    fn remove_trusted_issuer(ref self: TState, trusted_issuer: ContractAddress);
    fn update_issuer_claim_topics(ref self: TState, trusted_issuer: ContractAddress, claim_topics: Array<u256>);
    fn get_trusted_issuers(self: @TState) -> Array<ContractAddress>;
    fn get_trusted_issuers_for_claim_topic(self: @TState, claim_topic: u256) -> Array<ContractAddress>;
    fn is_trusted_issuer(self: @TState, issuer: ContractAddress) -> bool;
    fn get_trusted_issuer_claim_topics(self: @TState, trusted_issuer: ContractAddress) -> Array<u256>;
    fn has_claim_topic(self: @TState, issuer: ContractAddress, claim_topic: u256) -> bool;
    fn is_claim_topic_required(self: @TState, claim_topic: u256) -> bool;
    fn required_claim_topics(self: @TState) -> Array<u256>;
    fn verify(self: @TState, identity: ContractAddress) -> bool;
}
