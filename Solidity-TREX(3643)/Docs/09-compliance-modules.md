# 9. Compliance modules

What the official 4.1.3 package ships, and the rule each one enforces. "Legacy" contracts implement the whole
compliance in one contract and are attached with `Token.setCompliance`.

```mermaid
flowchart TB
    subgraph Modular["Modular (v4)"]
        TM["TestModule - on/off switch"]
        MH["ExampleMaxHoldersModule - PROJECT EXAMPLE"]
    end
    subgraph Legacy["Legacy features"]
        CR["CountryRestrictions"]
        CW["CountryWhitelisting"]
        MB["MaxBalance"]
        SL["SupplyLimit"]
        AT["ApproveTransfer"]
        DM["DayMonthLimits"]
        EM["ExchangeMonthlyLimits"]
    end
```

## Country restrictions / whitelisting

```mermaid
flowchart LR
    T["transfer to receiver"] --> C["receiver country from IdentityRegistry"]
    C --> R{"Restrictions: country blocked?"}
    R -->|yes| N1(["refused"])
    R -->|no| Y1(["allowed"])
    C --> W{"Whitelisting: country allowed?"}
    W -->|yes| Y2(["allowed"])
    W -->|no| N2(["refused"])
```

## MaxBalance (maximum ownership per identity)

```mermaid
flowchart LR
    T["mint / transfer of v to receiver"] --> Q{"balance of receiver identity + v > maxBalance?"}
    Q -->|yes| N(["refused"])
    Q -->|no| Y(["allowed, identity balance updated"])
```

## ExampleMaxHoldersModule (project example: maximum number of holders)

```mermaid
flowchart LR
    T["mint / transfer to receiver"] --> H{"receiver already holds tokens?"}
    H -->|yes| Y(["allowed"])
    H -->|no| L{"holders below limit?"}
    L -->|yes| Y2(["allowed, holders + 1"])
    L -->|no| N(["refused"])
    X["a holder's balance reaches 0"] --> D(["holders - 1"])
```

## SupplyLimit

```mermaid
flowchart LR
    M["mint"] --> S{"totalSupply after mint > limit?"}
    S -->|yes| R(["revert: cannot mint more tokens"])
    S -->|no| OK(["minted"])
```

## ApproveTransfer

```mermaid
sequenceDiagram
    participant Ad as admin or agent
    participant C as ApproveTransfer compliance
    participant A as Alice
    participant T as Token
    A->>T: transfer(Bob, 100)
    T-->>A: Transfer not possible
    Ad->>C: approveTransfer(Alice, Bob, 100)
    A->>T: transfer(Bob, 100)
    T->>C: transferred, approval consumed
    A->>T: transfer(Bob, 100) again
    T-->>A: Transfer not possible
```

## DayMonthLimits (time-based)

```mermaid
flowchart TD
    T["sender transfers v"] --> AG{"sender is an agent?"}
    AG -->|yes| Y(["allowed"])
    AG -->|no| D{"v + today's total > daily limit?"}
    D -->|yes| N(["refused"])
    D -->|no| M{"v + 30-day total > monthly limit?"}
    M -->|yes| N
    M -->|no| Y2(["allowed, counters updated"])
```

## ExchangeMonthlyLimits (time-based)

```mermaid
flowchart LR
    T["investor sends v to a tagged exchange identity"] --> C{"v > exchange limit?"}
    C -->|yes| N(["refused"])
    C -->|no| Y(["allowed"])
```

**Known defect in the official legacy code:** the 30-day counter never accumulates because two arguments are passed
in the wrong order. Only the per-transfer cap works (see `test/unit/compliance-modules.test.ts`).
