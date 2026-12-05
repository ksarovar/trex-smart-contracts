# 14. Transactions: references, budget, fees

These AVM rules shape every client of these contracts.

| Rule | Value | Effect here |
|---|---|---|
| Resource references per transaction | 8 (accounts ≤ 4) | a transfer touches ~20 (apps, ASA, holdings, boxes) |
| Resource sharing | across the whole group (AVM 9+) | add **pad calls** (bare NoOp, accepted by every contract) to carry references |
| Asset holding / local state | account and asset/app in the same transaction | placed together |
| Box reference | its app must be in the same transaction | placed together |
| Opcode budget | 700 per app call (top-level and inner), pooled | signature recovery (~2,200) needs pads |
| Inner transactions | fee paid by the caller (fee pooling) | caller's fee = (1 + inner count) × 1,000 µALGO |
| Group size | 16 transactions | max 15 pads |
| No re-entrancy | an app on the call stack cannot be called | see [03](03-compliance-modules.md) |

## The client algorithm (`scripts/trex.py: Chain.send`, `integration/`)

```mermaid
flowchart TB
    A["build [call, pad × n]"] --> B["simulate: allow unnamed resources<br/>→ inner-txn count + resources touched"]
    B -->|budget / reference room exceeded| A2["n = 3, 6, 10, 15"] --> A
    B --> C["distribute references over the group<br/>(≤ 8 per txn, pairs together)"]
    C --> D["exact fees: call = (1 + inner) × min fee, pads = min fee"]
    D --> E["sign + send atomically"]
```

Measured: a transfer or mint runs 11 inner transactions → 0.012 ALGO on the call plus 0.001 per pad; `is_verified` runs 5 (free when simulated). Reads (`is_verified`, `balance_of`, …) are
free through simulate.

## Minimum balances

Apps pay for their boxes (2,500 + 400 × (key + value) µALGO each), so the factories fund what they create. Keep the IRS,
the identities and the token app funded as investors grow. Investors need 0.1 ALGO for the ASA opt-in.
