# 3. Compliance

## Modular compliance (T-REX v4)

`ModularCompliance` is bound to one token and holds up to 25 modules. Every transfer asks every module `module_check`. After the balance change it calls the module's action hook.

```mermaid
flowchart LR
    T["Token"] -- "can_transfer" --> MC["ModularCompliance"]
    T -- "transferred / created / destroyed<br/>(only the bound token)" --> MC
    MC -- "module_check (view)" --> M1["Module A"]
    MC -- "module_transfer_action / mint / burn" --> M1
    MC -- "..." --> M2["Module B"]
    O["Owner"] -- "add_module / remove_module" --> MC
    O -- "call_module_function(selector, calldata, module)" --> MC
    MC -- "forwards as msg.sender = compliance" --> M1
```

| Step | Rule |
|---|---|
| `add_module(m)` | owner · not bound yet · < 25 modules · if `!m.is_plug_and_play()` then `m.can_compliance_bind(mc)` must be true · calls `m.bind_compliance(mc)` |
| `remove_module(m)` | owner · calls `m.unbind_compliance(mc)` |
| `call_module_function(selector, calldata, m)` | owner · module bound · the call reaches the module with the compliance as caller (`assert_only_compliance_call`) |
| hooks | only the bound token; zero amounts are rejected (`no value transfer/mint/burn`) |
| `bind_token` | owner, or the token itself while unbound (the Token binds in its constructor and in `set_compliance`) |

Solidity's `callModuleFunction(bytes callData, address module)` becomes `(selector, calldata)` because Starknet calls are not ABI-encoded byte strings.

### Writing a module

Embed `AbstractModuleComponent` and implement `IModule` (see `src/compliance/modular/test_module.cairo`, 60 lines):

```cairo
component!(path: AbstractModuleComponent, storage: module, event: ModuleEvent);
impl ModuleInternalImpl = AbstractModuleComponent::InternalImpl<ContractState>;

fn module_check(self: @ContractState, from: ContractAddress, to: ContractAddress, value: u256, compliance: ContractAddress) -> bool {
    // read-only rule, keyed by `compliance`
}
fn module_transfer_action(ref self: ContractState, from: ContractAddress, to: ContractAddress, value: u256) {
    self.module.assert_only_compliance_call();   // state keyed by get_caller_address() = the compliance
}
```

`ExampleMaxHoldersModule` shows a stateful, non plug-and-play module: it reads balances via `compliance.get_token_bound()` and refuses to bind once tokens exist.

## Legacy compliance (T-REX v3 style)

Eight stand-alone compliance contracts with the same `ICompliance` interface, bound directly with `token.set_compliance(...)`:

| Contract | Rule | Admin |
|---|---|---|
| `DefaultCompliance` | allows everything (hooks are no-ops, as upstream) | — |
| `CountryRestrictionsCompliance` | receiver country not restricted | owner |
| `CountryWhitelistingCompliance` | receiver country whitelisted | owner |
| `MaxBalanceCompliance` | per-identity balance ≤ max | owner |
| `SupplyLimitCompliance` | total supply ≤ limit after mint | owner |
| `ApproveTransferCompliance` | each (from, to, amount) pre-approved, single use; token agents exempt | owner or token agent |
| `DayMonthLimitsCompliance` | per-identity daily / monthly outflow; token agents exempt | owner |
| `ExchangeMonthlyLimitsCompliance` | per-investor monthly limit into tagged exchange identities | owner |

`ExchangeMonthlyLimits`: upstream writes the counter as `[investor][exchange]` and reads it as `[exchange][investor]`. This port uses `[exchange][investor]` for both, as the Hardhat and Aptos ports do.
