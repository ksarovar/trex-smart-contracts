# 12. Tokenizing a real-world asset on Aptos: blockchain readiness

Blockchain side only. Legend: ✅ have · 🟡 partial · ❌ missing

```mermaid
flowchart TB
    classDef have fill:#d4edda,stroke:#2e7d32,color:#000
    classDef partial fill:#fff3cd,stroke:#b8860b,color:#000
    classDef missing fill:#f8d7da,stroke:#c62828,color:#000

    TOK["Permissioned FA token + agent ops"]
    HOOK["Wallet transfers checked (FA hooks)"]
    ID["ONCHAINID + ed25519 claims"]
    REG["Registries"]
    MC["Pluggable compliance engine"]
    FAC["Factory + gateway + deploy.py"]
    MODS["Audited production modules"]
    ONB["Onboarding tooling"]
    MS["Multisig operations"]
    SNAP["Balance snapshots"]
    DOCS["On-chain documents"]
    SUB["Subscription DvP"]
    DIST["Distributions"]
    RED["Redemption"]
    ORA["NAV / reserve oracles"]
    IDX["Indexer: cap table"]
    AUD["Audit, fuzzing, formal verification"]

    class TOK,HOOK,ID,REG,MC,FAC have
    class MODS,ONB,MS partial
    class SNAP,DOCS,SUB,DIST,RED,ORA,IDX,AUD missing
```

## Have ✅

| Area | Where |
|------|-------|
| Permissioned token, mint / burn / freeze / pause / forced transfer / recovery | `token` |
| Every wallet transfer checked | dispatchable FA hooks |
| Identities, signed claims, revocation, execute/approve | `identity`, `claim_issuer` |
| Registries, shared identity storage | `registry/*` |
| Pluggable compliance with 8 rule modules | `modular_compliance`, `modules/*` |
| Deterministic factory deployment, gateway with fees | `trex_factory`, `trex_gateway` |
| Deployment tool with safety gates, localnet demo with signed KYC | `scripts/` |
| 301 tests, 88.8% coverage | `tests/` |

## Partial 🟡

| Area | Still needed |
|------|--------------|
| Compliance modules | audit of the 8 modules; lock-up, investor-type and claim-expiry modules |
| Onboarding | a service that creates identities (`id_factory` / `id_gateway`), collects signed claims and registers investors in batches |
| Multisig | owner actions proposed through an Aptos multisig account (the deploy script requires one on mainnet) |

## Missing ❌ (Aptos-specific notes)

| Missing | Aptos approach |
|---------|----------------|
| Balance snapshots | snapshot module fed by the compliance hooks (they already see every balance change) |
| On-chain documents | document registry object (name, URI, hash) |
| Subscription DvP | contract that takes a stablecoin FA (e.g. USDC on Aptos) and calls `mint` atomically as an agent object |
| Distributions | pull-based payout contract in a stablecoin FA, using snapshots |
| Redemption | contract that burns (agent) and pays out in one transaction |
| NAV / proof of reserve | oracle feed (e.g. Pyth or Switchboard on Aptos) read by a supply-cap module |
| Unique assets | Aptos Digital Asset (token v2) for the title, plus this FA token for fractions |
| Cap table | indexer over the `Transfer` events (Aptos indexer / transaction stream) |
| Assurance | external audit; Move Prover specs for key invariants (supply = Σ balances, frozen ≤ balance) |
