# 10. Recovery and administration

## Lost-wallet recovery

```mermaid
sequenceDiagram
    participant A as Alice (old wallet)
    participant ID as Alice Identity
    participant Ag as agent
    participant T as Token
    participant IR as IdentityRegistry
    A->>ID: addKey(newWallet, MANAGEMENT)
    Ag->>T: recoveryAddress(oldWallet, newWallet, identity)
    T->>ID: keyHasPurpose(newWallet, MANAGEMENT)?
    ID-->>T: true
    T->>IR: registerIdentity(newWallet, identity, same country)
    T->>T: forced transfer of the full balance
    T->>T: re-apply frozen tokens and frozen flag
    T->>IR: deleteIdentity(oldWallet)
    T-->>Ag: RecoverySuccess
```

```mermaid
flowchart TD
    S["recoveryAddress"] --> A{"caller is agent?"}
    A -->|no| R1["revert: AgentRole"]
    A -->|yes| B{"old wallet balance > 0?"}
    B -->|no| R2["revert: no tokens to recover"]
    B -->|yes| K{"new wallet is a MANAGEMENT key of the identity?"}
    K -->|no| R3["revert: Recovery not possible"]
    K -->|yes| OK["recovered"]
```

## Forced transfer

```mermaid
flowchart TD
    F["forcedTransfer(from, to, v) - agent"] --> B{"balance >= v?"}
    B -->|no| R1["revert: sender balance too low"]
    B -->|yes| U["unfreeze shortfall if v > free balance"]
    U --> V{"to is verified?"}
    V -->|no| R2["revert: Transfer not possible"]
    V -->|yes| OK["move tokens - ignores pause, frozen sender and compliance check"]
```

## Identity replacement and investor removal

```mermaid
flowchart LR
    U["updateIdentity(wallet, newIdentity)"] --> E1(["eligibility now follows newIdentity's claims"])
    D["deleteIdentity(wallet)"] --> E2(["cannot receive, balance kept"])
    E2 --> FT["agent may forcedTransfer the position away"]
```

## Role matrix

```mermaid
flowchart LR
    subgraph Owner["owner (admin)"]
        o1["set registries / compliance"]
        o2["add / remove agents"]
        o3["trusted issuers, claim topics, modules"]
        o4["name, symbol, ONCHAINID"]
    end
    subgraph Agent["agent"]
        a1["mint / burn"]
        a2["freeze / partial freeze"]
        a3["pause / unpause"]
        a4["forced transfer / recovery"]
        a5["register / update / delete identities"]
    end
    subgraph Investor["investor"]
        i1["transfer / approve / transferFrom"]
        i2["manage own identity keys and claims"]
    end
```
