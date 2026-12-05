# 3. Compliance modules on Aptos

Solidity `ModularCompliance` stores module **addresses** and calls them. Move has no dynamic calls by address, but
it has **function values**: a module is plugged in as a `ModuleDescriptor`, a set of closures pointing at
`#[persistent]` functions of any published module.

```mermaid
classDiagram
    class ModuleDescriptor {
        id: String
        plug_and_play: bool
        can_bind(BindCtx) bool
        check(TransferCtx) bool
        on_transfer(ComplianceCall, TransferCtx)
        on_mint(ComplianceCall, TransferCtx)
        on_burn(ComplianceCall, TransferCtx)
        on_bind(ComplianceCall)
        on_unbind(ComplianceCall)
    }
    class ModularCompliance {
        token_bound
        modules: vector of ModuleDescriptor
        token_agents (legacy)
        add_module() remove_module()
        can_transfer() transferred() created() destroyed()
    }
    ModularCompliance --> ModuleDescriptor
```

## Why a context struct and a witness

```mermaid
flowchart LR
    T["token"] -->|"builds TransferCtx<br/>(balances, countries, identities, supply, agent flag)"| MC["modular_compliance"]
    MC -->|"closure call"| M["module.check / on_*"]
    M -.->|"cannot call back into token or modular_compliance"| X(("VM re-entrancy rule"))
    MC -->|"ComplianceCall witness"| M
```

* **Re-entrancy:** while a module runs, the token and the compliance engine are on the call stack, and the VM
  forbids re-entering them. Everything a module needs is passed in `TransferCtx`. For `check` the balances are
  before the operation, for actions after it, like Solidity's hooks.
* **`compliance_ctx` module:** after a wallet transfer's native hook dispatch, the VM forbids re-entering any module
  on the stack, even pure getters. The context types therefore live in `compliance_ctx`, which is never on the
  stack while a module runs.
* **Witness:** action hooks require a `ComplianceCall`, which only this package can create. That replaces
  `onlyComplianceCall`: nobody else can call a module's state-changing hooks.
* **Adding a module:** `compliance_modules::add_*` entries for the built-ins, or `modular_compliance::add_module`
  from a Move script for third-party modules. A module can't add itself (it would re-enter itself through `on_bind`).

## Built-in modules

| Module | Solidity source | Rule |
|--------|-----------------|------|
| `country_restrict_module` | legacy CountryRestrictions | receiver country not blocked |
| `country_allow_module` | legacy CountryWhitelisting | receiver country allow-listed |
| `max_balance_module` | legacy MaxBalance (+ preset) | balance per ONCHAINID capped |
| `max_holders_module` | project ExampleMaxHoldersModule | number of holders capped |
| `supply_limit_module` | legacy SupplyLimit | supply cap after mint |
| `transfer_approval_module` (+ router) | legacy ApproveTransfer | single-use admin approval per transfer |
| `time_transfer_limits_module` | legacy DayMonthLimits | daily / 30-day limits per sender |
| `exchange_monthly_limits_module` | legacy ExchangeMonthlyLimits | per-transfer + 30-day caps to exchanges (**bug fixed**) |

## Writing a new module

```mermaid
flowchart TD
    A["new module in your package"] --> B["#[persistent] public fun check(ctx: TransferCtx): bool"]
    A --> C["#[persistent] public fun on_transfer / on_mint / on_burn(call: ComplianceCall, ctx: TransferCtx)"]
    A --> D["config entry functions: modular_compliance::assert_module_admin(...)"]
    A --> E["public fun descriptor(): ModuleDescriptor"]
    E --> F["owner adds it from a Move script: modular_compliance::add_module"]
```

The hooks must not call `token`, `modular_compliance`, `primary_fungible_store` or `dispatchable_fungible_asset`;
read everything from the context.
