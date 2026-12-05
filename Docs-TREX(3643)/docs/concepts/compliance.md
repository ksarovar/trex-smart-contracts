---
title: Compliance
sidebar_position: 3
custom_edit_url: null
---

# Compliance

Identity checks answer "may this wallet hold the token?". Compliance answers "may this **transfer** happen?": country
rules, holder counts, balance caps, supply limits, time-based limits, manual approval. T-REX v4 puts these rules in
**modules** attached to the token's **ModularCompliance**.

## Modular compliance

```mermaid
sequenceDiagram
    autonumber
    participant T as Token
    participant MC as ModularCompliance
    participant M as each bound module
    T->>MC: canTransfer(from, to, amount)
    loop every module
        MC->>M: moduleCheck(from, to, amount, compliance)
    end
    MC-->>T: true only if every module agrees
    Note over T: balances move
    T->>MC: transferred(from, to, amount)  (or created / destroyed for mint / burn)
    loop every module
        MC->>M: moduleTransferAction / moduleMintAction / moduleBurnAction
    end
```

- `canTransfer` is a **view**: modules read their state and answer yes or no.
- After the balances move, the token calls `transferred`, `created` (mint) or `destroyed` (burn) so modules can update
  their counters (holder counts, monthly volumes and so on).
- The compliance owner adds and removes modules and configures them. On the EVM, configuration is a call relayed by the
  compliance (`callModuleFunction`), so a module only accepts settings from the compliance it is bound to.
- A module with **no** modules bound means every transfer passes compliance (identity checks still apply).

## Module management on each chain

| | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| bind the token | `bindToken(token)` | `bind_token(caller, compliance, token)` | `bind_token(token)` | `bind_token(token)` |
| add a module | `addModule(module)` | `add_module(caller, compliance, descriptor)` (modules are code in the package; a descriptor names one) | `add_module(module)` | `add_module(module)` (module app id) |
| configure a module | `callModuleFunction(callData, module)` | call the module's entry function directly with the compliance address, e.g. `max_holders_module::set_holder_limit(caller, compliance, limit)` | `call_module_function(selector, calldata, module)` | `call_module_function(module, app_args)` |
| ask | `canTransfer(from, to, amount)` | `can_transfer(compliance, ctx)` | `can_transfer(from, to, amount)` | `can_transfer(from_, to, amount)` |

## Available rules

| Rule | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| maximum number of holders | `ExampleMaxHoldersModule` (project example) | `max_holders_module` | `ExampleMaxHoldersModule` | `ExampleMaxHoldersModule` |
| test / no-op module | `TestModule` | — | `TestModule` | `TestModule` |
| country allow-list | legacy `CountryWhitelisting` | `country_allow_module` | legacy `CountryWhitelistingCompliance` | legacy `CountryWhitelistingCompliance` |
| country block-list | legacy `CountryRestrictions` | `country_restrict_module` | legacy `CountryRestrictionsCompliance` | legacy `CountryRestrictionsCompliance` |
| maximum balance per investor | legacy `MaxBalance` | `max_balance_module` | legacy `MaxBalanceCompliance` | legacy `MaxBalanceCompliance` |
| supply limit | legacy `SupplyLimit` | `supply_limit_module` | legacy `SupplyLimitCompliance` | legacy `SupplyLimitCompliance` |
| daily / monthly limits | legacy `DayMonthLimits` | `time_transfer_limits_module` | legacy `DayMonthLimitsCompliance` | legacy `DayMonthLimitsCompliance` |
| monthly limits on exchanges | legacy `ExchangeMonthlyLimits` | `exchange_monthly_limits_module` | legacy `ExchangeMonthlyLimitsCompliance` | legacy `ExchangeMonthlyLimitsCompliance` |
| manual transfer approval | legacy `ApproveTransfer` | `transfer_approval_module` + `transfer_approval_router` | legacy `ApproveTransferCompliance` | legacy `ApproveTransferCompliance` |

**Legacy compliance** is the T-REX v3 design: one monolithic contract per rule set (`DefaultCompliance` plus
feature contracts) instead of modules. T-REX 4.1.3 still ships it, so the Solidity, Cairo and Algorand projects include
it. The Move port maps each legacy feature onto a module of the modular compliance instead.

## Writing a module

A module implements the module interface: `moduleCheck` plus the three action hooks, `bindCompliance` /
`unbindCompliance`, `canComplianceBind` and `isPlugAndPlay`, `name`. Start from the project's example module:

- Solidity: [Adding a new compliance module (README §9)](../solidity/overview.md) and
  [compliance modules guide](../solidity/guides/09-compliance-modules.md)
- Move: [compliance modules guide](../move/guides/03-compliance-modules.md)
- Cairo: [compliance modules guide](../cairo/guides/03-compliance-modules.md) (`AbstractModuleComponent`)
- Python: [compliance modules guide](../python/guides/03-compliance-modules.md) (`AbstractModule`)

:::caution Keep modules cheap and side-effect free in checks
`moduleCheck` runs on every transfer. On Algorand each module adds application calls and resource references to the
transfer's group. On every chain a module that can revert unexpectedly blocks all transfers of the token.
:::
