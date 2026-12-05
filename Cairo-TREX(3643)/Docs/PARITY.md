# Solidity → Cairo parity

Every public/external function of every non-interface, non-test-helper Solidity contract in `Solidity-TREX(3643)/contracts` (ERC-3643 / T-REX v4.1.3, ONCHAINID v2.2.1, the project's example module), and where it lives in `Cairo-TREX(3643)/src`. Generated from the sources by matching names, then reviewed by hand.

Legend: ✅ ported under the same name (snake_case) · 🔁 ported under another name / adapted (see note) · ⛔ not applicable on Starknet

**Totals:** 287 Solidity functions · 269 ✅ same name and signature · 17 🔁 adapted · 1 ⛔ not applicable · **0 missing**.

Inherited OpenZeppelin `Ownable` functions (`owner`, `transferOwnership`, `renounceOwnership`) come from `openzeppelin_access::ownable::OwnableComponent` (single-step, same semantics as T-REX's `OwnableUpgradeable`) and are not listed per contract.

## `erc3643/token/Token.sol` → `token::token::Token` (+ AgentRole, Authority components)

| Solidity | Cairo | | Note |
|---|---|---|---|
| `init` | `constructor` | 🔁 | Solidity proxies call `init` once; Cairo contracts initialise in their constructor (owner and implementation authority are explicit arguments) |
| `approve` | `approve` | ✅ |  |
| `increaseAllowance` | `increase_allowance` | ✅ |  |
| `decreaseAllowance` | `decrease_allowance` | ✅ |  |
| `setName` | `set_name` | ✅ |  |
| `setSymbol` | `set_symbol` | ✅ |  |
| `setOnchainID` | `set_onchain_id` | ✅ |  |
| `pause` | `pause` | ✅ |  |
| `unpause` | `unpause` | ✅ |  |
| `batchTransfer` | `batch_transfer` | ✅ |  |
| `transferFrom` | `transfer_from` | ✅ |  |
| `batchForcedTransfer` | `batch_forced_transfer` | ✅ |  |
| `batchMint` | `batch_mint` | ✅ |  |
| `batchBurn` | `batch_burn` | ✅ |  |
| `batchSetAddressFrozen` | `batch_set_address_frozen` | ✅ |  |
| `batchFreezePartialTokens` | `batch_freeze_partial_tokens` | ✅ |  |
| `batchUnfreezePartialTokens` | `batch_unfreeze_partial_tokens` | ✅ |  |
| `recoveryAddress` | `recovery_address` | ✅ |  |
| `totalSupply` | `total_supply` | ✅ |  |
| `allowance` | `allowance` | ✅ |  |
| `identityRegistry` | `identity_registry` | ✅ |  |
| `compliance` | `compliance` | ✅ |  |
| `paused` | `paused` | ✅ |  |
| `isFrozen` | `is_frozen` | ✅ |  |
| `getFrozenTokens` | `get_frozen_tokens` | ✅ |  |
| `decimals` | `decimals` | ✅ |  |
| `name` | `name` | ✅ |  |
| `onchainID` | `onchain_id` | ✅ |  |
| `symbol` | `symbol` | ✅ |  |
| `version` | `version` | ✅ |  |
| `transfer` | `transfer` | ✅ |  |
| `forcedTransfer` | `forced_transfer` | ✅ |  |
| `mint` | `mint` | ✅ |  |
| `burn` | `burn` | ✅ |  |
| `setAddressFrozen` | `set_address_frozen` | ✅ |  |
| `freezePartialTokens` | `freeze_partial_tokens` | ✅ |  |
| `unfreezePartialTokens` | `unfreeze_partial_tokens` | ✅ |  |
| `setIdentityRegistry` | `set_identity_registry` | ✅ |  |
| `setCompliance` | `set_compliance` | ✅ |  |
| `balanceOf` | `balance_of` | ✅ |  |

## `erc3643/roles/AgentRole.sol` → `components::agent_role::AgentRoleComponent`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `addAgent` | `add_agent` | ✅ |  |
| `removeAgent` | `remove_agent` | ✅ |  |
| `isAgent` | `is_agent` | ✅ |  |

## `erc3643/roles/AgentRoleUpgradeable.sol` → `components::agent_role::AgentRoleComponent`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `addAgent` | `add_agent` | ✅ |  |
| `removeAgent` | `remove_agent` | ✅ |  |
| `isAgent` | `is_agent` | ✅ |  |

## `erc3643/registry/implementation/IdentityRegistry.sol` → `registry::identity_registry::IdentityRegistry`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `init` | `constructor` | 🔁 | Solidity proxies call `init` once; Cairo contracts initialise in their constructor (owner and implementation authority are explicit arguments) |
| `batchRegisterIdentity` | `batch_register_identity` | ✅ |  |
| `updateIdentity` | `update_identity` | ✅ |  |
| `updateCountry` | `update_country` | ✅ |  |
| `deleteIdentity` | `delete_identity` | ✅ |  |
| `setIdentityRegistryStorage` | `set_identity_registry_storage` | ✅ |  |
| `setClaimTopicsRegistry` | `set_claim_topics_registry` | ✅ |  |
| `setTrustedIssuersRegistry` | `set_trusted_issuers_registry` | ✅ |  |
| `isVerified` | `is_verified` | ✅ |  |
| `investorCountry` | `investor_country` | ✅ |  |
| `issuersRegistry` | `issuers_registry` | ✅ |  |
| `topicsRegistry` | `topics_registry` | ✅ |  |
| `identityStorage` | `identity_storage` | ✅ |  |
| `contains` | `contains` | ✅ |  |
| `registerIdentity` | `register_identity` | ✅ |  |
| `identity` | `identity` | ✅ |  |

## `erc3643/registry/implementation/IdentityRegistryStorage.sol` → `registry::identity_registry_storage::IdentityRegistryStorage`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `init` | `constructor` | 🔁 | Solidity proxies call `init` once; Cairo contracts initialise in their constructor (owner and implementation authority are explicit arguments) |
| `addIdentityToStorage` | `add_identity_to_storage` | ✅ |  |
| `modifyStoredIdentity` | `modify_stored_identity` | ✅ |  |
| `modifyStoredInvestorCountry` | `modify_stored_investor_country` | ✅ |  |
| `removeIdentityFromStorage` | `remove_identity_from_storage` | ✅ |  |
| `bindIdentityRegistry` | `bind_identity_registry` | ✅ |  |
| `unbindIdentityRegistry` | `unbind_identity_registry` | ✅ |  |
| `linkedIdentityRegistries` | `linked_identity_registries` | ✅ |  |
| `storedIdentity` | `stored_identity` | ✅ |  |
| `storedInvestorCountry` | `stored_investor_country` | ✅ |  |

## `erc3643/registry/implementation/ClaimTopicsRegistry.sol` → `registry::claim_topics_registry::ClaimTopicsRegistry`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `init` | `constructor` | 🔁 | Solidity proxies call `init` once; Cairo contracts initialise in their constructor (owner and implementation authority are explicit arguments) |
| `addClaimTopic` | `add_claim_topic` | ✅ |  |
| `removeClaimTopic` | `remove_claim_topic` | ✅ |  |
| `getClaimTopics` | `get_claim_topics` | ✅ |  |

## `erc3643/registry/implementation/TrustedIssuersRegistry.sol` → `registry::trusted_issuers_registry::TrustedIssuersRegistry`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `init` | `constructor` | 🔁 | Solidity proxies call `init` once; Cairo contracts initialise in their constructor (owner and implementation authority are explicit arguments) |
| `addTrustedIssuer` | `add_trusted_issuer` | ✅ |  |
| `removeTrustedIssuer` | `remove_trusted_issuer` | ✅ |  |
| `updateIssuerClaimTopics` | `update_issuer_claim_topics` | ✅ |  |
| `getTrustedIssuers` | `get_trusted_issuers` | ✅ |  |
| `getTrustedIssuersForClaimTopic` | `get_trusted_issuers_for_claim_topic` | ✅ |  |
| `isTrustedIssuer` | `is_trusted_issuer` | ✅ |  |
| `getTrustedIssuerClaimTopics` | `get_trusted_issuer_claim_topics` | ✅ |  |
| `hasClaimTopic` | `has_claim_topic` | ✅ |  |

## `erc3643/compliance/modular/ModularCompliance.sol` → `compliance::modular::modular_compliance::ModularCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `init` | `constructor` | 🔁 | Solidity proxies call `init` once; Cairo contracts initialise in their constructor (owner and implementation authority are explicit arguments) |
| `bindToken` | `bind_token` | ✅ |  |
| `unbindToken` | `unbind_token` | ✅ |  |
| `addModule` | `add_module` | ✅ |  |
| `removeModule` | `remove_module` | ✅ |  |
| `transferred` | `transferred` | ✅ |  |
| `created` | `created` | ✅ |  |
| `destroyed` | `destroyed` | ✅ |  |
| `callModuleFunction` | `call_module_function` | 🔁 | ABI `bytes` callData → `(selector, calldata: Span<felt252>)` |
| `isModuleBound` | `is_module_bound` | ✅ |  |
| `getModules` | `get_modules` | ✅ |  |
| `getTokenBound` | `get_token_bound` | ✅ |  |
| `canTransfer` | `can_transfer` | ✅ |  |

## `erc3643/compliance/modular/modules/AbstractModule.sol` → `compliance::modular::abstract_module::AbstractModuleComponent`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `bindCompliance` | `bind_compliance` | ✅ |  |
| `unbindCompliance` | `unbind_compliance` | ✅ |  |
| `isComplianceBound` | `is_compliance_bound` | ✅ |  |

## `erc3643/compliance/modular/modules/AbstractModuleUpgradeable.sol` → `AbstractModuleComponent` (no proxy needed)

| Solidity | Cairo | | Note |
|---|---|---|---|
| `bindCompliance` | `bind_compliance` | ✅ |  |
| `unbindCompliance` | `unbind_compliance` | ✅ |  |
| `isComplianceBound` | `is_compliance_bound` | ✅ |  |

## `erc3643/compliance/modular/modules/ModuleProxy.sol` → — (modules are deployed directly)

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | — | ⛔ | not applicable: modules are plain contracts; upgrade by deploying a new module class |

## `erc3643/compliance/modular/modules/TestModule.sol` → `compliance::modular::test_module::TestModule`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `initialize` | `initialize` | ✅ |  |
| `doSomething` | `do_something` | ✅ |  |
| `blockModule` | `block_module` | ✅ |  |
| `moduleTransferAction` | `module_transfer_action` | ✅ |  |
| `moduleMintAction` | `module_mint_action` | ✅ |  |
| `moduleBurnAction` | `module_burn_action` | ✅ |  |
| `moduleCheck` | `module_check` | ✅ |  |
| `canComplianceBind` | `can_compliance_bind` | ✅ |  |
| `isPlugAndPlay` | `is_plug_and_play` | ✅ |  |
| `name` | `name` | ✅ |  |

## `modules/ExampleMaxHoldersModule.sol` → `compliance::modular::max_holders_module::ExampleMaxHoldersModule`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `setHolderLimit` | `set_holder_limit` | ✅ |  |
| `getHolderLimit` | `get_holder_limit` | ✅ |  |
| `getHolderCount` | `get_holder_count` | ✅ |  |
| `moduleTransferAction` | `module_transfer_action` | ✅ |  |
| `moduleMintAction` | `module_mint_action` | ✅ |  |
| `moduleBurnAction` | `module_burn_action` | ✅ |  |
| `moduleCheck` | `module_check` | ✅ |  |
| `canComplianceBind` | `can_compliance_bind` | ✅ |  |
| `isPlugAndPlay` | `is_plug_and_play` | ✅ |  |
| `name` | `name` | ✅ |  |

## `erc3643/compliance/legacy/BasicCompliance.sol` → `compliance::legacy::basic_compliance::BasicComplianceComponent`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `addTokenAgent` | `add_token_agent` | ✅ |  |
| `removeTokenAgent` | `remove_token_agent` | ✅ |  |
| `bindToken` | `bind_token` | ✅ |  |
| `unbindToken` | `unbind_token` | ✅ |  |
| `isTokenAgent` | `is_token_agent` | ✅ |  |
| `isTokenBound` | `is_token_bound` | ✅ |  |

## `erc3643/compliance/legacy/DefaultCompliance.sol` → `DefaultCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `transferred` | `transferred` | ✅ |  |
| `created` | `created` | ✅ |  |
| `destroyed` | `destroyed` | ✅ |  |
| `canTransfer` | `can_transfer` | ✅ |  |

## `erc3643/compliance/legacy/features/ApproveTransfer.sol` → `ApproveTransferCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `removeApproval` | `remove_approval` | ✅ |  |
| `approveAndTransfer` | `approve_and_transfer` | ✅ |  |
| `approveTransfer` | `approve_transfer` | ✅ |  |
| `complianceCheckOnApproveTransfer` | `compliance_check_on_approve_transfer` | ✅ |  |

## `erc3643/compliance/legacy/features/CountryRestrictions.sol` → `CountryRestrictionsCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `batchRestrictCountries` | `batch_restrict_countries` | ✅ |  |
| `batchUnrestrictCountries` | `batch_unrestrict_countries` | ✅ |  |
| `addCountryRestriction` | `add_country_restriction` | ✅ |  |
| `removeCountryRestriction` | `remove_country_restriction` | ✅ |  |
| `isCountryRestricted` | `is_country_restricted` | ✅ |  |
| `complianceCheckOnCountryRestrictions` | `compliance_check_on_country_restrictions` | ✅ |  |

## `erc3643/compliance/legacy/features/CountryWhitelisting.sol` → `CountryWhitelistingCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `batchWhitelistCountries` | `batch_whitelist_countries` | ✅ |  |
| `batchUnWhitelistCountries` | `batch_un_whitelist_countries` | ✅ |  |
| `whitelistCountry` | `whitelist_country` | ✅ |  |
| `unWhitelistCountry` | `un_whitelist_country` | ✅ |  |
| `isCountryWhitelisted` | `is_country_whitelisted` | ✅ |  |
| `complianceCheckOnCountryWhitelisting` | `compliance_check_on_country_whitelisting` | ✅ |  |

## `erc3643/compliance/legacy/features/DayMonthLimits.sol` → `DayMonthLimitsCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `setDailyLimit` | `set_daily_limit` | ✅ |  |
| `setMonthlyLimit` | `set_monthly_limit` | ✅ |  |
| `complianceCheckOnDayMonthLimits` | `compliance_check_on_day_month_limits` | ✅ |  |

## `erc3643/compliance/legacy/features/ExchangeMonthlyLimits.sol` → `ExchangeMonthlyLimitsCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `setExchangeMonthlyLimit` | `set_exchange_monthly_limit` | ✅ |  |
| `addExchangeID` | `add_exchange_id` | ✅ |  |
| `removeExchangeID` | `remove_exchange_id` | ✅ |  |
| `isExchangeID` | `is_exchange_id` | ✅ |  |
| `getMonthlyCounter` | `get_monthly_counter` | ✅ |  |
| `getMonthlyTimer` | `get_monthly_timer` | ✅ |  |
| `getExchangeMonthlyLimit` | `get_exchange_monthly_limit` | ✅ |  |
| `complianceCheckOnExchangeMonthlyLimits` | `compliance_check_on_exchange_monthly_limits` | ✅ |  |

## `erc3643/compliance/legacy/features/MaxBalance.sol` → `MaxBalanceCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `setMaxBalance` | `set_max_balance` | ✅ |  |
| `complianceCheckOnMaxBalance` | `compliance_check_on_max_balance` | ✅ |  |

## `erc3643/compliance/legacy/features/SupplyLimit.sol` → `SupplyLimitCompliance`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `setSupplyLimit` | `set_supply_limit` | ✅ |  |
| `complianceCheckOnSupplyLimit` | `compliance_check_on_supply_limit` | ✅ |  |

## `erc3643/factory/TREXFactory.sol` → `factory::trex_factory::TREXFactory`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `deployTREXSuite` | `deploy_trex_suite` | ✅ |  |
| `recoverContractOwnership` | `recover_contract_ownership` | ✅ |  |
| `getImplementationAuthority` | `get_implementation_authority` | ✅ |  |
| `getIdFactory` | `get_id_factory` | ✅ |  |
| `getToken` | `get_token` | ✅ |  |
| `setImplementationAuthority` | `set_implementation_authority` | ✅ |  |
| `setIdFactory` | `set_id_factory` | ✅ |  |

## `erc3643/factory/TREXGateway.sol` → `factory::trex_gateway::TREXGateway`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `setFactory` | `set_factory` | ✅ |  |
| `setPublicDeploymentStatus` | `set_public_deployment_status` | ✅ |  |
| `transferFactoryOwnership` | `transfer_factory_ownership` | ✅ |  |
| `enableDeploymentFee` | `enable_deployment_fee` | ✅ |  |
| `setDeploymentFee` | `set_deployment_fee` | ✅ |  |
| `batchAddDeployer` | `batch_add_deployer` | ✅ |  |
| `addDeployer` | `add_deployer` | ✅ |  |
| `batchRemoveDeployer` | `batch_remove_deployer` | ✅ |  |
| `removeDeployer` | `remove_deployer` | ✅ |  |
| `batchApplyFeeDiscount` | `batch_apply_fee_discount` | ✅ |  |
| `applyFeeDiscount` | `apply_fee_discount` | ✅ |  |
| `batchDeployTREXSuite` | `batch_deploy_trex_suite` | ✅ |  |
| `getPublicDeploymentStatus` | `get_public_deployment_status` | ✅ |  |
| `getFactory` | `get_factory` | ✅ |  |
| `getDeploymentFee` | `get_deployment_fee` | ✅ |  |
| `isDeploymentFeeEnabled` | `is_deployment_fee_enabled` | ✅ |  |
| `deployTREXSuite` | `deploy_trex_suite` | 🔁 | fee via any token exposing `transfer_from` |
| `isDeployer` | `is_deployer` | ✅ |  |
| `calculateFee` | `calculate_fee` | ✅ |  |

## `erc3643/proxy/AbstractProxy.sol` → `components::authority::AuthorityComponent`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `setImplementationAuthority` | `set_implementation_authority` | ✅ |  |
| `getImplementationAuthority` | `get_implementation_authority` | ✅ |  |

## `erc3643/proxy/TokenProxy.sol` → 

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | 🔁 |  |

## `erc3643/proxy/IdentityRegistryProxy.sol` → 

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | 🔁 |  |

## `erc3643/proxy/IdentityRegistryStorageProxy.sol` → 

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | 🔁 |  |

## `erc3643/proxy/ClaimTopicsRegistryProxy.sol` → 

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | 🔁 |  |

## `erc3643/proxy/TrustedIssuersRegistryProxy.sol` → 

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | 🔁 |  |

## `erc3643/proxy/ModularComplianceProxy.sol` → 

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | 🔁 |  |

## `erc3643/proxy/authority/TREXImplementationAuthority.sol` → `proxy::trex_implementation_authority::TREXImplementationAuthority`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `setTREXFactory` | `set_trex_factory` | ✅ |  |
| `setIAFactory` | `set_ia_factory` | ✅ |  |
| `addAndUseTREXVersion` | `add_and_use_trex_version` | ✅ |  |
| `fetchVersion` | `fetch_version` | ✅ |  |
| `changeImplementationAuthority` | `change_implementation_authority` | ✅ |  |
| `getCurrentVersion` | `get_current_version` | ✅ |  |
| `getContracts` | `get_contracts` | ✅ |  |
| `getTREXFactory` | `get_trex_factory` | ✅ |  |
| `getTokenImplementation` | `get_token_implementation` | ✅ |  |
| `getCTRImplementation` | `get_ctr_implementation` | ✅ |  |
| `getIRImplementation` | `get_ir_implementation` | ✅ |  |
| `getIRSImplementation` | `get_irs_implementation` | ✅ |  |
| `getTIRImplementation` | `get_tir_implementation` | ✅ |  |
| `getMCImplementation` | `get_mc_implementation` | ✅ |  |
| `addTREXVersion` | `add_trex_version` | ✅ |  |
| `useTREXVersion` | `use_trex_version` | ✅ |  |
| `isReferenceContract` | `is_reference_contract` | ✅ |  |
| `getReferenceContract` | `get_reference_contract` | ✅ |  |

## `erc3643/proxy/authority/IAFactory.sol` → `proxy::ia_factory::IAFactory`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `deployIA` | `deploy_ia` | ✅ |  |
| `deployedByFactory` | `deployed_by_factory` | ✅ |  |

## `onchainid/Identity.sol` → `onchainid::identity::Identity` + `IdentityComponent`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `initialize` | `constructor` → `IdentityComponent::initializer` | 🔁 | no separate initialiser transaction is needed |
| `execute` | `execute` | 🔁 | `(to, value, data)` → `(to, selector, calldata)`; no ETH value on Starknet |
| `getKey` | `get_key` | ✅ |  |
| `getKeyPurposes` | `get_key_purposes` | ✅ |  |
| `getKeysByPurpose` | `get_keys_by_purpose` | ✅ |  |
| `getClaimIdsByTopic` | `get_claim_ids_by_topic` | ✅ |  |
| `addKey` | `add_key` | ✅ |  |
| `approve` | `approve` | ✅ |  |
| `removeKey` | `remove_key` | ✅ |  |
| `addClaim` | `add_claim` | ✅ |  |
| `removeClaim` | `remove_claim` | ✅ |  |
| `getClaim` | `get_claim` | ✅ |  |
| `keyHasPurpose` | `key_has_purpose` | ✅ |  |
| `isClaimValid` | `is_claim_valid` | ✅ |  |
| `getRecoveredAddress` | `get_recovered_address` | 🔁 | returns an `EthAddress` (secp256k1 signer) |

## `onchainid/ClaimIssuer.sol` → `onchainid::claim_issuer::ClaimIssuer`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `revokeClaimBySignature` | `revoke_claim_by_signature` | ✅ |  |
| `revokeClaim` | `revoke_claim` | ✅ |  |
| `isClaimValid` | `is_claim_valid` | ✅ |  |
| `isClaimRevoked` | `is_claim_revoked` | ✅ |  |

## `onchainid/proxy/ImplementationAuthority.sol` → `onchainid::implementation_authority::ImplementationAuthority`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `updateImplementation` | `update_implementation` | ✅ |  |
| `getImplementation` | `get_implementation` | ✅ |  |

## `onchainid/proxy/IdentityProxy.sol` → `onchainid::identity::Identity` (IA stored in the contract)

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `implementationAuthority` | `implementation_authority` | ✅ |  |

## `onchainid/factory/IdFactory.sol` → `onchainid::id_factory::IdFactory`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `addTokenFactory` | `add_token_factory` | ✅ |  |
| `removeTokenFactory` | `remove_token_factory` | ✅ |  |
| `createIdentity` | `create_identity` | ✅ |  |
| `createIdentityWithManagementKeys` | `create_identity_with_management_keys` | ✅ |  |
| `createTokenIdentity` | `create_token_identity` | ✅ |  |
| `linkWallet` | `link_wallet` | ✅ |  |
| `unlinkWallet` | `unlink_wallet` | ✅ |  |
| `getIdentity` | `get_identity` | ✅ |  |
| `isSaltTaken` | `is_salt_taken` | ✅ |  |
| `getWallets` | `get_wallets` | ✅ |  |
| `getToken` | `get_token` | ✅ |  |
| `isTokenFactory` | `is_token_factory` | ✅ |  |
| `implementationAuthority` | `implementation_authority` | ✅ |  |

## `onchainid/gateway/Gateway.sol` → `onchainid::gateway::Gateway`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `constructor` | `constructor` | ✅ |  |
| `approveSigner` | `approve_signer` | ✅ |  |
| `revokeSigner` | `revoke_signer` | ✅ |  |
| `deployIdentityWithSalt` | `deploy_identity_with_salt` | ✅ |  |
| `deployIdentityWithSaltAndManagementKeys` | `deploy_identity_with_salt_and_management_keys` | ✅ |  |
| `deployIdentityForWallet` | `deploy_identity_for_wallet` | ✅ |  |
| `revokeSignature` | `revoke_signature` | ✅ |  |
| `approveSignature` | `approve_signature` | ✅ |  |
| `transferFactoryOwnership` | `transfer_factory_ownership` | ✅ |  |
| `callFactory` | `call_factory` | ✅ |  |

## `onchainid/verifiers/Verifier.sol` → `onchainid::verifier::Verifier` + `VerifierComponent`

| Solidity | Cairo | | Note |
|---|---|---|---|
| `addClaimTopic` | `add_claim_topic` | ✅ |  |
| `removeClaimTopic` | `remove_claim_topic` | ✅ |  |
| `addTrustedIssuer` | `add_trusted_issuer` | ✅ |  |
| `removeTrustedIssuer` | `remove_trusted_issuer` | ✅ |  |
| `updateIssuerClaimTopics` | `update_issuer_claim_topics` | ✅ |  |
| `getTrustedIssuers` | `get_trusted_issuers` | ✅ |  |
| `getTrustedIssuersForClaimTopic` | `get_trusted_issuers_for_claim_topic` | ✅ |  |
| `isTrustedIssuer` | `is_trusted_issuer` | ✅ |  |
| `getTrustedIssuerClaimTopics` | `get_trusted_issuer_claim_topics` | ✅ |  |
| `hasClaimTopic` | `has_claim_topic` | ✅ |  |
| `isClaimTopicRequired` | `is_claim_topic_required` | ✅ |  |
| `verify` | `verify` | ✅ |  |

## `onchainid/version/Version.sol` → `version()` on each contract

| Solidity | Cairo | | Note |
|---|---|---|---|
| `version` | `version` | ✅ |  |

## Behaviour that differs on purpose

| Area | Solidity | Cairo | Why |
|---|---|---|---|
| Upgrades | proxy `delegatecall` to the implementation in the IA | contract stores its IA and calls `upgrade_to_authority_implementation()` → `replace_class_syscall` | Starknet has native class replacement; storage stays in the contract |
| `ExchangeMonthlyLimits` | counter written as `[investor][exchange]`, read as `[exchange][investor]` (upstream bug) | written and read as `[exchange][investor]` | fixes the upstream inconsistency (same fix as in the Hardhat and Aptos ports) |
| Revert strings | `require(..., "long message")` | short strings (≤ 31 chars) in `src/errors.cairo`, original text in comments | Cairo short-string limit |
| Salts / CREATE2 | `CREATE2` with keccak salt | `deploy_syscall` with a Poseidon salt | Starknet address derivation |
| Hex salts | `Strings.toHexString(address)` (40 hex chars) | `felt_to_hex(address)` (64 hex chars) | Starknet addresses are 251-bit |
| Claim revocation key | `revokedClaims[signature]` | `revoked_claims[poseidon(signature)]` | fixed-size storage key |
