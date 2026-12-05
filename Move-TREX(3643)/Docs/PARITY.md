# Solidity → Move parity
Every public/external function of every non-interface, non-test-helper Solidity contract in `Solidity-TREX(3643)/contracts` (ERC-3643 v4.1.3, ONCHAINID v2.2.1, project example module), and where it lives in this package. Generated from the sources, then reviewed.
Legend: ✅ ported (same name in snake_case) · 🔁 ported under another name / adapted · ⛔ not applicable on Aptos (reason given)

**Totals:** 298 Solidity functions · 269 ported · 29 not applicable on Aptos (proxy / implementation-authority / ECDSA recovery) · 0 missing.

## `erc3643/token/Token.sol` → `token, roles`  
_FA (fungible asset) token_

| Solidity | Move | |
|---|---|---|
| `init` | `create` / `create_token` / `init_token` (factory) | 🔁 |
| `approve` | `approve` | 🔁 |
| `increaseAllowance` | `increase_allowance` | ✅ |
| `decreaseAllowance` | `decrease_allowance` | ✅ |
| `setName` | `set_name` | ✅ |
| `setSymbol` | `set_symbol` | ✅ |
| `setOnchainID` | `set_onchain_id` | 🔁 |
| `pause` | `pause` | ✅ |
| `unpause` | `unpause` | ✅ |
| `batchTransfer` | `batch_transfer` | ✅ |
| `transferFrom` | `transfer_from` | ✅ |
| `batchForcedTransfer` | `batch_forced_transfer` | ✅ |
| `batchMint` | `batch_mint` | ✅ |
| `batchBurn` | `batch_burn` | ✅ |
| `batchSetAddressFrozen` | `batch_set_address_frozen` | ✅ |
| `batchFreezePartialTokens` | `batch_freeze_partial_tokens` | ✅ |
| `batchUnfreezePartialTokens` | `batch_unfreeze_partial_tokens` | ✅ |
| `recoveryAddress` | `recovery_address` | ✅ |
| `totalSupply` | `total_supply` | 🔁 |
| `allowance` | `allowance` | ✅ |
| `identityRegistry` | `identity_registry` | ✅ |
| `compliance` | `compliance` | ✅ |
| `paused` | `paused` | ✅ |
| `isFrozen` | `is_frozen` | ✅ |
| `getFrozenTokens` | `get_frozen_tokens` | ✅ |
| `decimals` | `decimals` | ✅ |
| `name` | `name` | ✅ |
| `onchainID` | `onchain_id` | 🔁 |
| `symbol` | `symbol` | ✅ |
| `version` | `version` | ✅ |
| `transfer` | `transfer` + FA dispatch hooks (`withdraw_hook`/`deposit_hook`) for wallet transfers | 🔁 |
| `forcedTransfer` | `forced_transfer` | ✅ |
| `mint` | `mint` | ✅ |
| `burn` | `burn` | ✅ |
| `setAddressFrozen` | `set_address_frozen` | ✅ |
| `freezePartialTokens` | `freeze_partial_tokens` | ✅ |
| `unfreezePartialTokens` | `unfreeze_partial_tokens` | ✅ |
| `setIdentityRegistry` | `set_identity_registry` | ✅ |
| `setCompliance` | `set_compliance` | ✅ |
| `balanceOf` | `balance_of` | 🔁 |

## `erc3643/roles/AgentRoleUpgradeable.sol` → `roles`

| Solidity | Move | |
|---|---|---|
| `addAgent` | `add_agent` | ✅ |
| `removeAgent` | `remove_agent` | ✅ |
| `isAgent` | `is_agent` | ✅ |

## `erc3643/roles/AgentRole.sol` → `roles`  
_same module as the upgradeable variant_

| Solidity | Move | |
|---|---|---|
| `addAgent` | `add_agent` | ✅ |
| `removeAgent` | `remove_agent` | ✅ |
| `isAgent` | `is_agent` | ✅ |

## `erc3643/registry/implementation/ClaimTopicsRegistry.sol` → `claim_topics_registry`

| Solidity | Move | |
|---|---|---|
| `init` | `create` / `create_registry` | 🔁 |
| `addClaimTopic` | `add_claim_topic` | ✅ |
| `removeClaimTopic` | `remove_claim_topic` | ✅ |
| `getClaimTopics` | `get_claim_topics` | ✅ |

## `erc3643/registry/implementation/TrustedIssuersRegistry.sol` → `trusted_issuers_registry`

| Solidity | Move | |
|---|---|---|
| `init` | `create` / `create_registry` | 🔁 |
| `addTrustedIssuer` | `add_trusted_issuer` | ✅ |
| `removeTrustedIssuer` | `remove_trusted_issuer` | ✅ |
| `updateIssuerClaimTopics` | `update_issuer_claim_topics` | ✅ |
| `getTrustedIssuers` | `get_trusted_issuers` | ✅ |
| `getTrustedIssuersForClaimTopic` | `get_trusted_issuers_for_claim_topic` | ✅ |
| `isTrustedIssuer` | `is_trusted_issuer` | ✅ |
| `getTrustedIssuerClaimTopics` | `get_trusted_issuer_claim_topics` | ✅ |
| `hasClaimTopic` | `has_claim_topic` | ✅ |

## `erc3643/registry/implementation/IdentityRegistryStorage.sol` → `identity_registry_storage`

| Solidity | Move | |
|---|---|---|
| `init` | `create` / `create_storage` | 🔁 |
| `addIdentityToStorage` | `add_identity_to_storage` | ✅ |
| `modifyStoredIdentity` | `modify_stored_identity` | ✅ |
| `modifyStoredInvestorCountry` | `modify_stored_investor_country` | ✅ |
| `removeIdentityFromStorage` | `remove_identity_from_storage` | ✅ |
| `bindIdentityRegistry` | `bind_identity_registry` | ✅ |
| `unbindIdentityRegistry` | `unbind_identity_registry` | ✅ |
| `linkedIdentityRegistries` | `linked_identity_registries` | ✅ |
| `storedIdentity` | `stored_identity` | ✅ |
| `storedInvestorCountry` | `stored_investor_country` | ✅ |

## `erc3643/registry/implementation/IdentityRegistry.sol` → `identity_registry`

| Solidity | Move | |
|---|---|---|
| `init` | `create` / `create_registry` | 🔁 |
| `batchRegisterIdentity` | `batch_register_identity` | ✅ |
| `updateIdentity` | `update_identity` | ✅ |
| `updateCountry` | `update_country` | ✅ |
| `deleteIdentity` | `delete_identity` | ✅ |
| `setIdentityRegistryStorage` | `set_identity_registry_storage` | ✅ |
| `setClaimTopicsRegistry` | `set_claim_topics_registry` | ✅ |
| `setTrustedIssuersRegistry` | `set_trusted_issuers_registry` | ✅ |
| `isVerified` | `is_verified` | ✅ |
| `investorCountry` | `investor_country` | ✅ |
| `issuersRegistry` | `issuers_registry` | ✅ |
| `topicsRegistry` | `topics_registry` | ✅ |
| `identityStorage` | `identity_storage` | ✅ |
| `contains` | `contains` | ✅ |
| `registerIdentity` | `register_identity` | ✅ |
| `identity` | `identity` | ✅ |

## `erc3643/compliance/modular/ModularCompliance.sol` → `modular_compliance`

| Solidity | Move | |
|---|---|---|
| `init` | `create` / `create_compliance` | 🔁 |
| `bindToken` | `bind_token` | ✅ |
| `unbindToken` | `unbind_token` | ✅ |
| `addModule` | `add_module(descriptor)` (function values); built-ins via `compliance_modules::add_*` | 🔁 |
| `removeModule` | `remove_module` | ✅ |
| `transferred` | `transferred(token_signer, ctx)` | 🔁 |
| `created` | `created(token_signer, ctx)` | 🔁 |
| `destroyed` | `destroyed(token_signer, ctx)` | 🔁 |
| `callModuleFunction` | each module's own config entry functions guarded by `assert_module_admin` (emits `ModuleInteraction`) | 🔁 |
| `isModuleBound` | `is_module_bound` | ✅ |
| `getModules` | `get_modules` | ✅ |
| `getTokenBound` | `get_token_bound` | ✅ |
| `canTransfer` | `can_transfer(ctx)` | 🔁 |

## `erc3643/compliance/modular/modules/AbstractModule.sol` → `country_restrict_module`  
_per-module, via ModuleDescriptor_

| Solidity | Move | |
|---|---|---|
| `bindCompliance` | descriptor `on_bind` (every module) | 🔁 |
| `unbindCompliance` | descriptor `on_unbind` (every module) | 🔁 |
| `isComplianceBound` | `is_compliance_bound` (built-in modules) | 🔁 |

## `erc3643/compliance/modular/modules/AbstractModuleUpgradeable.sol` → `country_restrict_module`

| Solidity | Move | |
|---|---|---|
| `bindCompliance` | descriptor `on_bind` | 🔁 |
| `unbindCompliance` | descriptor `on_unbind` | 🔁 |
| `isComplianceBound` | `is_compliance_bound` | 🔁 |

## `erc3643/compliance/modular/modules/TestModule.sol` → `test_module`  
_tests/test_module.move (test-only, like Solidity)_

| Solidity | Move | |
|---|---|---|
| `initialize` | `init_for_test` | 🔁 |
| `doSomething` | `do_something` | 🔁 |
| `blockModule` | `block_module` | 🔁 |
| `moduleTransferAction` | `on_transfer` | 🔁 |
| `moduleMintAction` | `on_mint` | 🔁 |
| `moduleBurnAction` | `on_burn` | 🔁 |
| `moduleCheck` | `check` | 🔁 |
| `canComplianceBind` | `can_bind` | 🔁 |
| `isPlugAndPlay` | descriptor flag | 🔁 |
| `name` | `id` | 🔁 |

## `erc3643/compliance/legacy/BasicCompliance.sol` → `modular_compliance`  
_legacy agent list ported into ModularCompliance_

| Solidity | Move | |
|---|---|---|
| `addTokenAgent` | `add_token_agent` | ✅ |
| `removeTokenAgent` | `remove_token_agent` | ✅ |
| `bindToken` | `modular_compliance::bind_token` | 🔁 |
| `unbindToken` | `modular_compliance::unbind_token` | 🔁 |
| `isTokenAgent` | `is_token_agent` | ✅ |
| `isTokenBound` | `is_token_bound` | ✅ |

## `erc3643/compliance/legacy/DefaultCompliance.sol` → `modular_compliance`

| Solidity | Move | |
|---|---|---|
| `transferred` | ModularCompliance with no modules | 🔁 |
| `created` | ModularCompliance with no modules | 🔁 |
| `destroyed` | ModularCompliance with no modules | 🔁 |
| `canTransfer` | ModularCompliance with no modules (always true) | 🔁 |

## `erc3643/compliance/legacy/features/CountryRestrictions.sol` → `country_restrict_module`

| Solidity | Move | |
|---|---|---|
| `batchRestrictCountries` | `batch_restrict_countries` | ✅ |
| `batchUnrestrictCountries` | `batch_unrestrict_countries` | ✅ |
| `addCountryRestriction` | `add_country_restriction` | ✅ |
| `removeCountryRestriction` | `remove_country_restriction` | ✅ |
| `isCountryRestricted` | `is_country_restricted` | ✅ |
| `complianceCheckOnCountryRestrictions` | `check` | 🔁 |

## `erc3643/compliance/legacy/features/CountryWhitelisting.sol` → `country_allow_module`

| Solidity | Move | |
|---|---|---|
| `batchWhitelistCountries` | `batch_whitelist_countries` | ✅ |
| `batchUnWhitelistCountries` | `batch_un_whitelist_countries` | 🔁 |
| `whitelistCountry` | `whitelist_country` | ✅ |
| `unWhitelistCountry` | `un_whitelist_country` | 🔁 |
| `isCountryWhitelisted` | `is_country_whitelisted` | ✅ |
| `complianceCheckOnCountryWhitelisting` | `check` | 🔁 |

## `erc3643/compliance/legacy/features/MaxBalance.sol` → `max_balance_module`  
_+ preset_module_state_

| Solidity | Move | |
|---|---|---|
| `setMaxBalance` | `set_max_balance` | ✅ |
| `complianceCheckOnMaxBalance` | `check` | 🔁 |

## `erc3643/compliance/legacy/features/SupplyLimit.sol` → `supply_limit_module`

| Solidity | Move | |
|---|---|---|
| `setSupplyLimit` | `set_supply_limit` | ✅ |
| `complianceCheckOnSupplyLimit` | `check` | 🔁 |

## `erc3643/compliance/legacy/features/ApproveTransfer.sol` → `transfer_approval_module, transfer_approval_router`

| Solidity | Move | |
|---|---|---|
| `removeApproval` | `remove_approval` | ✅ |
| `approveAndTransfer` | `transfer_approval_router::approve_and_transfer` | 🔁 |
| `approveTransfer` | `approve_transfer` | ✅ |
| `complianceCheckOnApproveTransfer` | `check` | 🔁 |

## `erc3643/compliance/legacy/features/DayMonthLimits.sol` → `time_transfer_limits_module`

| Solidity | Move | |
|---|---|---|
| `setDailyLimit` | `set_daily_limit` | ✅ |
| `setMonthlyLimit` | `set_monthly_limit` | ✅ |
| `complianceCheckOnDayMonthLimits` | `check` | 🔁 |

## `erc3643/compliance/legacy/features/ExchangeMonthlyLimits.sol` → `exchange_monthly_limits_module`

| Solidity | Move | |
|---|---|---|
| `setExchangeMonthlyLimit` | `set_exchange_monthly_limit` | ✅ |
| `addExchangeID` | `add_exchange_id` | 🔁 |
| `removeExchangeID` | `remove_exchange_id` | 🔁 |
| `isExchangeID` | `is_exchange_id` | 🔁 |
| `getMonthlyCounter` | `get_monthly_counter` | ✅ |
| `getMonthlyTimer` | `get_monthly_timer` | ✅ |
| `getExchangeMonthlyLimit` | `get_exchange_monthly_limit` | ✅ |
| `complianceCheckOnExchangeMonthlyLimits` | `check` (30-day counter bug FIXED) | 🔁 |

## `erc3643/compliance/legacy/test/ApproveTransferTest.sol` → `transfer_approval_module`  
_wrapper -> module hooks_

| Solidity | Move | |
|---|---|---|
| `transferred` | `on_transfer` | 🔁 |
| `created` | `on_mint` | 🔁 |
| `destroyed` | `on_burn` | 🔁 |
| `canTransfer` | `check` | 🔁 |

## `erc3643/compliance/legacy/test/CountryRestrictionsTest.sol` → `country_restrict_module`

| Solidity | Move | |
|---|---|---|
| `transferred` | `on_transfer` | 🔁 |
| `created` | `on_mint` | 🔁 |
| `destroyed` | `on_burn` | 🔁 |
| `canTransfer` | `check` | 🔁 |

## `erc3643/compliance/legacy/test/CountryWhitelistingTest.sol` → `country_allow_module`

| Solidity | Move | |
|---|---|---|
| `transferred` | `on_transfer` | 🔁 |
| `created` | `on_mint` | 🔁 |
| `destroyed` | `on_burn` | 🔁 |
| `canTransfer` | `check` | 🔁 |

## `erc3643/compliance/legacy/test/DayMonthLimitsTest.sol` → `time_transfer_limits_module`

| Solidity | Move | |
|---|---|---|
| `transferred` | `on_transfer` | 🔁 |
| `created` | `on_mint` | 🔁 |
| `destroyed` | `on_burn` | 🔁 |
| `canTransfer` | `check` | 🔁 |

## `erc3643/compliance/legacy/test/ExchangeMonthlyLimitsTest.sol` → `exchange_monthly_limits_module`

| Solidity | Move | |
|---|---|---|
| `transferred` | `on_transfer` | 🔁 |
| `created` | `on_mint` | 🔁 |
| `destroyed` | `on_burn` | 🔁 |
| `canTransfer` | `check` | 🔁 |

## `erc3643/compliance/legacy/test/MaxBalanceTest.sol` → `max_balance_module`

| Solidity | Move | |
|---|---|---|
| `transferred` | `on_transfer` | 🔁 |
| `created` | `on_mint` | 🔁 |
| `destroyed` | `on_burn` | 🔁 |
| `canTransfer` | `check` | 🔁 |

## `erc3643/compliance/legacy/test/SupplyLimitTest.sol` → `supply_limit_module`

| Solidity | Move | |
|---|---|---|
| `transferred` | `on_transfer` | 🔁 |
| `created` | `on_mint` | 🔁 |
| `destroyed` | `on_burn` | 🔁 |
| `canTransfer` | `check` | 🔁 |

## `modules/ExampleMaxHoldersModule.sol` → `max_holders_module`  
_project example_

| Solidity | Move | |
|---|---|---|
| `setHolderLimit` | `set_holder_limit` | ✅ |
| `getHolderLimit` | `get_holder_limit` | ✅ |
| `getHolderCount` | `get_holder_count` | ✅ |
| `moduleTransferAction` | `on_transfer` | 🔁 |
| `moduleMintAction` | `on_mint` | 🔁 |
| `moduleBurnAction` | `on_burn` | 🔁 |
| `moduleCheck` | `check` | 🔁 |
| `canComplianceBind` | `can_bind` | 🔁 |
| `isPlugAndPlay` | descriptor flag (false) | 🔁 |
| `name` | `id` | 🔁 |

## `erc3643/factory/TREXFactory.sol` → `trex_factory`

| Solidity | Move | |
|---|---|---|
| `deployTREXSuite` | `deploy_trex_suite` (entry) / `deploy_suite` (with modules + settings closures) | 🔁 |
| `recoverContractOwnership` | `recover_contract_ownership` | ✅ |
| `getImplementationAuthority` | N/A (no implementation authority on Aptos) | ⛔ |
| `getIdFactory` | `get_id_factory` | ✅ |
| `getToken` | `get_token` | ✅ |
| `setImplementationAuthority` | N/A (no implementation authority on Aptos) | ⛔ |
| `setIdFactory` | `set_id_factory` | ✅ |

## `erc3643/factory/TREXGateway.sol` → `trex_gateway`

| Solidity | Move | |
|---|---|---|
| `setFactory` | `set_factory` | ✅ |
| `setPublicDeploymentStatus` | `set_public_deployment_status` | ✅ |
| `transferFactoryOwnership` | `transfer_factory_ownership` | ✅ |
| `enableDeploymentFee` | `enable_deployment_fee` | ✅ |
| `setDeploymentFee` | `set_deployment_fee` | ✅ |
| `batchAddDeployer` | `batch_add_deployer` | ✅ |
| `addDeployer` | `add_deployer` | ✅ |
| `batchRemoveDeployer` | `batch_remove_deployer` | ✅ |
| `removeDeployer` | `remove_deployer` | ✅ |
| `batchApplyFeeDiscount` | `batch_apply_fee_discount` | ✅ |
| `applyFeeDiscount` | `apply_fee_discount` | ✅ |
| `batchDeployTREXSuite` | `batch_deploy_suite` | 🔁 |
| `getPublicDeploymentStatus` | `get_public_deployment_status` | ✅ |
| `getFactory` | `get_factory` | ✅ |
| `getDeploymentFee` | `get_deployment_fee` | ✅ |
| `isDeploymentFeeEnabled` | `is_deployment_fee_enabled` | ✅ |
| `deployTREXSuite` | `deploy_trex_suite` / `deploy_suite` | 🔁 |
| `isDeployer` | `is_deployer` | ✅ |
| `calculateFee` | `calculate_fee` | ✅ |

## `erc3643/proxy/AbstractProxy.sol`  
_N/A: Aptos packages are upgraded in place (`upgrade_policy = "compatible"`); no proxy needed_

| Solidity | Move | |
|---|---|---|
| `setImplementationAuthority` | — | ⛔ |
| `getImplementationAuthority` | — | ⛔ |

## `erc3643/proxy/authority/TREXImplementationAuthority.sol`  
_N/A: Aptos packages are upgraded in place (`upgrade_policy = "compatible"`); no proxy needed_

| Solidity | Move | |
|---|---|---|
| `setTREXFactory` | — | ⛔ |
| `setIAFactory` | — | ⛔ |
| `addAndUseTREXVersion` | — | ⛔ |
| `fetchVersion` | — | ⛔ |
| `changeImplementationAuthority` | — | ⛔ |
| `getCurrentVersion` | — | ⛔ |
| `getContracts` | — | ⛔ |
| `getTREXFactory` | — | ⛔ |
| `getTokenImplementation` | — | ⛔ |
| `getCTRImplementation` | — | ⛔ |
| `getIRImplementation` | — | ⛔ |
| `getIRSImplementation` | — | ⛔ |
| `getTIRImplementation` | — | ⛔ |
| `getMCImplementation` | — | ⛔ |
| `addTREXVersion` | — | ⛔ |
| `useTREXVersion` | — | ⛔ |
| `isReferenceContract` | — | ⛔ |
| `getReferenceContract` | — | ⛔ |

## `erc3643/proxy/authority/IAFactory.sol`  
_N/A: Aptos packages are upgraded in place (`upgrade_policy = "compatible"`); no proxy needed_

| Solidity | Move | |
|---|---|---|
| `deployIA` | — | ⛔ |
| `deployedByFactory` | — | ⛔ |

## `onchainid/Identity.sol` → `identity`

| Solidity | Move | |
|---|---|---|
| `initialize` | `create` / `create_identity` | 🔁 |
| `execute` | `execute(action)` + `execute_add_key/remove_key/add_claim/remove_claim` entries; external calls via `action_call(closure)` | 🔁 |
| `getKey` | `get_key` | ✅ |
| `getKeyPurposes` | `get_key_purposes` | ✅ |
| `getKeysByPurpose` | `get_keys_by_purpose` | ✅ |
| `getClaimIdsByTopic` | `get_claim_ids_by_topic` | ✅ |
| `addKey` | `add_key` | ✅ |
| `approve` | `approve` | ✅ |
| `removeKey` | `remove_key` | ✅ |
| `addClaim` | `add_claim` | ✅ |
| `removeClaim` | `remove_claim` | ✅ |
| `getClaim` | `get_claim` | ✅ |
| `keyHasPurpose` | `key_has_purpose` | ✅ |
| `isClaimValid` | `is_claim_valid` | ✅ |
| `getRecoveredAddress` | N/A: ed25519 cannot recover a signer; the public key travels with the signature | ⛔ |

## `onchainid/ClaimIssuer.sol` → `claim_issuer, identity`

| Solidity | Move | |
|---|---|---|
| `revokeClaimBySignature` | `revoke_claim_by_signature` | ✅ |
| `revokeClaim` | `revoke_claim` | ✅ |
| `isClaimValid` | `is_claim_valid` | ✅ |
| `isClaimRevoked` | `is_claim_revoked` | ✅ |

## `onchainid/factory/IdFactory.sol` → `id_factory`

| Solidity | Move | |
|---|---|---|
| `addTokenFactory` | `add_token_factory` | ✅ |
| `removeTokenFactory` | `remove_token_factory` | ✅ |
| `createIdentity` | `create_identity` / `create_identity_for` | 🔁 |
| `createIdentityWithManagementKeys` | `create_identity_with_management_keys` / `..._for` | 🔁 |
| `createTokenIdentity` | `create_token_identity` / `create_token_identity_for` | 🔁 |
| `linkWallet` | `link_wallet` | ✅ |
| `unlinkWallet` | `unlink_wallet` | ✅ |
| `getIdentity` | `get_identity` | ✅ |
| `isSaltTaken` | `is_salt_taken` | ✅ |
| `getWallets` | `get_wallets` | ✅ |
| `getToken` | `get_token` | ✅ |
| `isTokenFactory` | `is_token_factory` | ✅ |
| `implementationAuthority` | N/A (no proxy) | ⛔ |

## `onchainid/gateway/Gateway.sol` → `id_gateway`

| Solidity | Move | |
|---|---|---|
| `approveSigner` | `approve_signer` | ✅ |
| `revokeSigner` | `revoke_signer` | ✅ |
| `deployIdentityWithSalt` | `deploy_identity_with_salt` | ✅ |
| `deployIdentityWithSaltAndManagementKeys` | `deploy_identity_with_salt_and_management_keys` | ✅ |
| `deployIdentityForWallet` | `deploy_identity_for_wallet` | ✅ |
| `revokeSignature` | `revoke_signature` | ✅ |
| `approveSignature` | `approve_signature` | ✅ |
| `transferFactoryOwnership` | `transfer_factory_ownership` | ✅ |
| `callFactory` | `call_factory(closure)` (Move script) | 🔁 |

## `onchainid/verifiers/Verifier.sol` → `verifier`  
_onlyVerifiedSender -> `assert_verified_sender`_

| Solidity | Move | |
|---|---|---|
| `addClaimTopic` | `add_claim_topic` | ✅ |
| `removeClaimTopic` | `remove_claim_topic` | ✅ |
| `addTrustedIssuer` | `add_trusted_issuer` | ✅ |
| `removeTrustedIssuer` | `remove_trusted_issuer` | ✅ |
| `updateIssuerClaimTopics` | `update_issuer_claim_topics` | ✅ |
| `getTrustedIssuers` | `get_trusted_issuers` | ✅ |
| `getTrustedIssuersForClaimTopic` | `get_trusted_issuers_for_claim_topic` | ✅ |
| `isTrustedIssuer` | `is_trusted_issuer` | ✅ |
| `getTrustedIssuerClaimTopics` | `get_trusted_issuer_claim_topics` | ✅ |
| `hasClaimTopic` | `has_claim_topic` | ✅ |
| `isClaimTopicRequired` | `is_claim_topic_required` | ✅ |
| `verify` | `verify` | ✅ |

## `onchainid/proxy/IdentityProxy.sol`  
_N/A: Aptos packages are upgraded in place (`upgrade_policy = "compatible"`); no proxy needed_

| Solidity | Move | |
|---|---|---|
| `implementationAuthority` | — | ⛔ |

## `onchainid/proxy/ImplementationAuthority.sol`  
_N/A: Aptos packages are upgraded in place (`upgrade_policy = "compatible"`); no proxy needed_

| Solidity | Move | |
|---|---|---|
| `updateImplementation` | — | ⛔ |
| `getImplementation` | — | ⛔ |

## `onchainid/version/Version.sol` → `identity`

| Solidity | Move | |
|---|---|---|
| `version` | `version` | ✅ |
