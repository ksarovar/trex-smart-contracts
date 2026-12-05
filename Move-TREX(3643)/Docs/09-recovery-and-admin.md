# 9. Recovery and administration

## Lost-wallet recovery

```mermaid
sequenceDiagram
    participant A as Alice (old wallet)
    participant ID as Alice Identity
    participant Ag as agent
    participant T as token
    participant IR as identity_registry
    A->>ID: add_key(bcs(new wallet), MANAGEMENT)
    Ag->>T: recovery_address(lost, new, identity)
    T->>ID: key_has_purpose(new wallet, MANAGEMENT)?
    T->>IR: register_identity(new, identity, same country)  [token object signs as IR agent]
    T->>T: forced transfer of the full balance (TransferRef)
    T->>T: re-apply frozen tokens and frozen flag
    T->>IR: delete_identity(lost)
    T-->>Ag: RecoverySuccess event
```

Aborts: 15 `no tokens to recover`, 16 `Recovery not possible` (new wallet not a MANAGEMENT key), roles 3 (not an agent).

## Forced transfer

```mermaid
flowchart TD
    F["forced_transfer(agent, token, from, to, amount)"] --> B{"balance >= amount?"}
    B -->|no| X1["abort 9"]
    B -->|yes| U["unfreeze shortfall if amount > free balance"]
    U --> V{"to verified?"}
    V -->|no| X2["abort 8"]
    V -->|yes| OK["TransferRef move - ignores pause, frozen wallets and compliance checks"]
```

## Identity replacement and investor removal

```mermaid
flowchart LR
    U["identity_registry::update_identity(wallet, new identity)"] --> E1(["eligibility follows the new identity's claims"])
    D["identity_registry::delete_identity(wallet)"] --> E2(["cannot receive, balance kept"])
    E2 --> FT["agent may forced_transfer the position away"]
```

## Role matrix

```mermaid
flowchart LR
    subgraph Owner["owner"]
        o1["set compliance / identity registry"]
        o2["add / remove agents (roles)"]
        o3["trusted issuers, topics, modules"]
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
        i1["transfer / approve / transfer_from / wallet FA transfer"]
        i2["manage own identity keys and claims"]
    end
```

Ownership moves with `roles::transfer_ownership` (or `renounce_ownership`). On mainnet the owner should be an
Aptos multisig account, and `deploy.py` enforces it.
