# 3. Compliance

## Modular compliance

`ModularCompliance` is bound to one token and holds up to 25 module applications. `can_transfer` asks every module
`module_check`. After the balances move, the token calls `transferred` / `created` / `destroyed` and each module's action
hook runs.

```mermaid
flowchart LR
    T["Token"] -- "can_transfer, hooks<br/>(caller must be the bound token)" --> MC["ModularCompliance"]
    MC -- "module_check / module_*_action" --> M1["Module"]
    O["Owner"] -- "add_module / remove_module" --> MC
    O -- "call_module_function(module, app_args)" --> MC
    MC -- "inner app call (caller = compliance)" --> M1
```

| Rule | |
|---|---|
| `add_module` | owner · not bound · < 25 · a non plug-and-play module must accept (`can_compliance_bind`) · calls `bind_compliance` |
| `call_module_function(module, app_args)` | owner · module bound · raw app args (selector first) sent with the compliance as caller |
| hooks | only the bound token (`Global.caller_application_id`); zero amounts rejected |

## The no-re-entrancy rule

Algorand never lets an application be called while it is already on the call stack. Modules and compliance contracts
run *inside* a token transfer (Token → MC → module), so they **cannot call the token back**. Instead they read the token's
global state (`ir`, `asset`) with `app_global_get_ex` and balances directly from the ASA (`common/token_state.py`).
`ExampleMaxHoldersModule` and `SupplyLimitCompliance` work this way.

Consequences, each documented where it applies:
- Legacy compliance contracts: inside a transfer, only the agents registered on the compliance (`add_token_agent`)
  count as token agents. Outside a transfer, the token's own agents count as well.
- `ApproveTransfer.approveAndTransfer` cannot exist, because the compliance would call the token and the token would
  call the compliance back. The equivalent is one atomic group `[compliance.approve_transfer, token.transfer_from]`.

## Writing a module

```python
class MyModule(AbstractModule):
    def _concrete(self) -> None:
        pass

    @arc4.abimethod(readonly=True)
    def module_check(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64, compliance: arc4.UInt64) -> bool:
        token = ...  # app_global_get_ex(compliance, b"token") - never call the token or the compliance
        return True

    @arc4.abimethod
    def module_transfer_action(self, from_: arc4.Address, to: arc4.Address, value: arc4.UInt64) -> None:
        c = self.only_compliance_call()  # state keyed by the calling compliance
```

## Legacy compliance contracts

| Contract | Rule |
|---|---|
| `DefaultCompliance` | allows everything (hooks without `onlyToken`, as upstream) |
| `CountryRestrictionsCompliance` / `CountryWhitelistingCompliance` | receiver's country restricted / whitelisted |
| `MaxBalanceCompliance` | per-identity balance ≤ max |
| `SupplyLimitCompliance` | supply ≤ limit after mint |
| `ApproveTransferCompliance` | single-use approvals per (from, to, amount); token agents exempt |
| `DayMonthLimitsCompliance` | per-identity daily/monthly outflow (block timestamps) |
| `ExchangeMonthlyLimitsCompliance` | per-investor monthly limit into exchange identities; counter keyed `[exchange][investor]` (upstream key-order bug fixed) |

Each exposes `compliance_check_on_*` as in Solidity. `can_transfer` delegates to it.
