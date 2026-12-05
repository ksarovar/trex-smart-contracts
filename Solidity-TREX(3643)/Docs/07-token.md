# 7. Token

An ERC-20 with identity and compliance checks, plus agent operations. It starts **paused**, and the agent unpauses it.

## transfer(to, amount)

```mermaid
flowchart TD
    S["transfer / transferFrom"] --> P{"paused?"}
    P -->|yes| R1["revert: Pausable: paused"]
    P -->|no| FZ{"sender or receiver frozen?"}
    FZ -->|yes| R2["revert: wallet is frozen"]
    FZ -->|no| B{"amount > balance - frozen tokens?"}
    B -->|yes| R3["revert: Insufficient Balance"]
    B -->|no| V{"IR.isVerified(to) AND compliance.canTransfer?"}
    V -->|no| R4["revert: Transfer not possible"]
    V -->|yes| OK["move tokens, compliance.transferred, emit Transfer"]
```

Only the **receiver** is identity-checked. A sender who lost KYC can still send to a verified wallet.

## mint / burn (agent only)

```mermaid
flowchart LR
    subgraph Mint
        M1["mint(to, amount)"] --> M2{"isVerified(to)?"}
        M2 -->|no| MR1["revert: Identity is not verified."]
        M2 -->|yes| M3{"canTransfer(0x0, to, amount)?"}
        M3 -->|no| MR2["revert: Compliance not followed"]
        M3 -->|yes| M4["mint, compliance.created"]
    end
    subgraph Burn
        B1["burn(from, amount)"] --> B2{"amount within balance?"}
        B2 -->|no| BR["revert: cannot burn more than balance"]
        B2 -->|yes| B3["unfreeze shortfall if needed, burn, compliance.destroyed"]
    end
```

## Wallet states

```mermaid
stateDiagram-v2
    [*] --> Active
    Active --> Frozen : setAddressFrozen(true)
    Frozen --> Active : setAddressFrozen(false)
    Active --> PartiallyFrozen : freezePartialTokens(n)
    PartiallyFrozen --> Active : unfreezePartialTokens(all)
    note right of Frozen : cannot send or receive
    note right of PartiallyFrozen : only balance minus frozen is transferable
```

## Token-wide pause

```mermaid
stateDiagram-v2
    [*] --> Paused : init
    Paused --> Live : unpause (agent)
    Live --> Paused : pause (agent)
    note right of Paused : investor transfers blocked, mint / burn / forcedTransfer still work
```
