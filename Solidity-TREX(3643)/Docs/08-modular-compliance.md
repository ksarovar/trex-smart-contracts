# 8. Modular Compliance

`ModularCompliance` is bound to one Token and holds up to 25 **modules**. A transfer is allowed only if **every**
module says yes.

```mermaid
flowchart LR
    T["Token"] -->|"canTransfer(from, to, amount)"| MC["ModularCompliance"]
    MC -->|"moduleCheck"| M1["Module A"]
    MC -->|"moduleCheck"| M2["Module B"]
    MC -->|"moduleCheck"| M3["Module C"]
    M1 & M2 & M3 -->|"all true?"| R(["allowed / refused"])
```

## Hooks after a successful operation

```mermaid
sequenceDiagram
    participant T as Token
    participant MC as ModularCompliance
    participant M as each module
    T->>MC: canTransfer(from, to, amount)
    MC->>M: moduleCheck(...)
    M-->>MC: true / false
    MC-->>T: true only if all true
    T->>T: update balances
    T->>MC: transferred / created / destroyed
    MC->>M: moduleTransferAction / moduleMintAction / moduleBurnAction
    Note over M: modules update their own state here
```

## Managing modules (owner)

```mermaid
flowchart TD
    A["addModule(module)"] --> P{"module is plug-and-play?"}
    P -->|no| C{"module.canComplianceBind?"}
    C -->|no| R["revert: compliance is not suitable for binding to the module"]
    C -->|yes| B
    P -->|yes| B["module.bindCompliance(this), emit ModuleAdded"]
    B --> CFG["configure via callModuleFunction(calldata, module)"]
```

Zero-value transfer, mint or burn is rejected by the hooks (`invalid argument - no value ...`).
