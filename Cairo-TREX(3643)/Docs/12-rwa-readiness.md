# 12. Tokenizing a real-world asset on Starknet: blockchain readiness

Blockchain side only. Legend: ✅ have · 🟡 partial · ❌ missing

```mermaid
flowchart TB
    classDef have fill:#d4edda,stroke:#2e7d32,color:#000
    classDef partial fill:#fff3cd,stroke:#b8860b,color:#000
    classDef missing fill:#f8d7da,stroke:#c62828,color:#000

    TOK["Permissioned token + agent ops"]
    ID["ONCHAINID + secp256k1 claims (EVM-compatible)"]
    REG["Registries, shared identity storage"]
    MC["Pluggable compliance engine + legacy rules"]
    FAC["Factory + gateway + deploy.py"]
    UPG["Versioned upgrades (replace_class)"]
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
    AUD["Audit, formal verification"]

    class TOK,ID,REG,MC,FAC,UPG have
    class MODS,ONB,MS partial
    class SNAP,DOCS,SUB,DIST,RED,ORA,IDX,AUD missing
```

## Have ✅

| Area | Where |
|------|-------|
| Permissioned token: mint / burn / freeze / pause / forced transfer / recovery | `token/token.cairo` |
| Every transfer checked (balances exist only in the token) | `Token.transfer*` |
| Identities, secp256k1 claims (same signer as EVM ONCHAINID), revocation, execute/approve | `onchainid/*` |
| Registries, shared identity storage | `registry/*` |
| Modular compliance + 8 legacy rule contracts + example module | `compliance/*` |
| One-transaction suite deployment, gateway with fees and discounts | `factory/*` |
| Versioned upgrades with private IAs | `proxy/*`, `components/authority.cairo` |
| Deployment tool with safety gates, devnet demo with signed KYC | `scripts/` |
| 90 tests incl. fuzz and adversarial, 94.9 % line coverage | `tests/` |

## Partial 🟡

| Area | Still needed |
|------|--------------|
| Compliance modules | audit; production modules (lock-up periods, investor type / accreditation, claim expiry, per-country caps as modules) |
| Onboarding | a service that creates identities (`IdFactory` / `Gateway`), collects signed claims and registers investors in batches |
| Multisig | owner actions proposed through a Starknet multisig account (`deploy.py` refuses a mainnet owner equal to the deployer) |

## Missing ❌ (Starknet-specific notes)

| Missing | Starknet approach |
|---------|-------------------|
| Balance snapshots | snapshot module fed by compliance hooks (they see every balance change), or checkpoints in a token v2 class via the IA |
| On-chain documents | ERC-1643-style document registry contract (name, URI, hash) owned by the issuer |
| Subscription / DvP | escrow contract swapping a stablecoin (e.g. USDC on Starknet) for tokens atomically. The escrow must be a verified wallet or an agent |
| Distributions | pull-based dividend contract using a snapshot; pays only verified holders |
| Redemption | agent `burn` + off-chain payout, or an on-chain redemption queue contract |
| NAV / reserve oracles | Pragma (native Starknet oracle) feeds read by modules or the issuance contract |
| Indexer / cap table | index `Transfer`, `IdentityRegistered`, `ClaimAdded` events (Apibara, Starknet indexers) |
| Audit | independent Cairo audit; consider formal checks of the token invariants (supply = Σ balances, frozen ≤ balance) |

Non-blockchain items (legal structure, transfer agent, custody, KYC vendor contracts, investor portal) are outside this repository.
