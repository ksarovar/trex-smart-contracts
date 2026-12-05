# 12. Tokenizing a real-world asset on Algorand: blockchain readiness

Blockchain side only. Legend: ✅ have · 🟡 partial · ❌ missing

```mermaid
flowchart TB
    classDef have fill:#d4edda,stroke:#2e7d32,color:#000
    classDef partial fill:#fff3cd,stroke:#b8860b,color:#000
    classDef missing fill:#f8d7da,stroke:#c62828,color:#000
    TOK["Permissioned Smart ASA + agent ops"]
    ID["ONCHAINID + secp256k1 claims (EVM-compatible)"]
    REG["Registries"]
    MC["Modular + legacy compliance"]
    FAC["Factory + gateways + deploy.py"]
    UPG["Digest-gated upgrades"]
    MODS["Audited production modules"]
    ONB["Onboarding tooling"]
    MS["Multisig operations"]
    SNAP["Snapshots"]
    DOCS["On-chain documents"]
    DVP["Subscription DvP"]
    DIST["Distributions"]
    RED["Redemption"]
    ORA["NAV oracles"]
    IDX["Indexer / cap table"]
    AUD["Audit"]
    class TOK,ID,REG,MC,FAC,UPG have
    class MODS,ONB,MS partial
    class SNAP,DOCS,DVP,DIST,RED,ORA,IDX,AUD missing
```

| Have ✅ | Where |
|---|---|
| Permissioned token that wallets/explorers see as an ASA; every movement checked | `token/token.py` |
| Identities, claims, revocation, execute/approve, factories, gateway | `onchainid/*` |
| Registries, modular + 8 legacy compliance rules | `registry/*`, `compliance/*` |
| One-call suite deployment, gateway with ASA/ALGO fees | `factory/*` |
| Versioned upgrades bound to published program digests | `proxy/*`, `common/authority.py` |
| Deployment with safety gates, local demo | `scripts/` |
| 92 tests, 85.4 % line coverage from AVM traces | `tests/` |

| Partial 🟡 | Still needed |
|---|---|
| Modules | audit; lock-up, investor-type, claim-expiry modules |
| Onboarding | service creating identities (IdFactory/Gateway), collecting claims, opting investors in, registering in batches |
| Multisig | Algorand native multisig as owner (deploy.py refuses owner = deployer on MainNet) |

| Missing ❌ | Algorand approach |
|---|---|
| Snapshots | module fed by the compliance hooks, or indexer-based record date |
| On-chain documents | ARC-3/ARC-19-style metadata or a document-registry app (name, URI, hash) |
| Subscription DvP | atomic group: stablecoin (USDC ASA) payment + agent `mint`, or an escrow app |
| Distributions | atomic groups paying verified holders from a snapshot |
| Redemption | agent `burn` + payout in the same atomic group |
| NAV oracles | oracle apps (e.g. Gora) read by modules or the issuance app |
| Indexer / cap table | Algorand indexer / Conduit on ARC-28 events (`Transfer`, `IdentityRegistered`, `ClaimAdded`) |
| Audit | independent audit of the Algorand Python sources and the compiled TEAL |
