# 15. Tokenizing a real-world asset: blockchain readiness

This page covers **only the blockchain side**: smart contracts, on-chain identity, deployment and on-chain
operations tooling. It shows what this project already provides, what is partly there, and what still has to be
built to tokenize a real-world asset (RWA) such as real estate, fund shares, bonds, invoices, commodities or
private equity.

Legend: ✅ **have** · 🟡 **partial** · ❌ **missing**

> Legal structure, licences and the KYC company itself are off-chain and out of scope here. The blockchain items
> below assume they exist.

---

## 1. Big picture

```mermaid
flowchart TB
    classDef have fill:#d4edda,stroke:#2e7d32,color:#000
    classDef partial fill:#fff3cd,stroke:#b8860b,color:#000
    classDef missing fill:#f8d7da,stroke:#c62828,color:#000

    subgraph L1["Token layer"]
        TOK["ERC-3643 Token<br/>mint, burn, transfer, freeze, pause, recovery"]
        FAC["TREXFactory deployment"]
        UPG["Upgrade process via ImplementationAuthority"]
        SNAP["Balance snapshots / checkpoints"]
        DOCS["On-chain asset documents and metadata"]
    end
    subgraph L2["Identity layer"]
        OID["ONCHAINID identities + claims"]
        REG["Identity / Trusted Issuers / Claim Topics registries"]
        IDF["Investor identity creation via IdFactory"]
        EXP["Claim expiry"]
    end
    subgraph L3["Compliance layer"]
        MC["ModularCompliance engine"]
        MODS["Audited production modules"]
    end
    subgraph L4["Asset lifecycle contracts"]
        SUB["Primary issuance / subscription DvP"]
        DIST["Dividends / coupons / rent distribution"]
        RED["Redemption / maturity"]
        SEC["Secondary trading DvP / escrow"]
        VOTE["Holder voting"]
    end
    subgraph L5["Asset data layer"]
        NAV["NAV / price oracle"]
        POR["Proof of reserve / supply cap from reserves"]
        NFT["Unique asset title NFT + fractions"]
    end
    subgraph L6["On-chain operations"]
        TEST["Tests 199 + security suite"]
        SAFE["Multisig owner integration"]
        TASKS["Agent operation scripts"]
        IDX["Event indexer: cap table, holders"]
        SECA["Fuzz / invariant tests, static analysis, audit"]
    end

    class TOK,FAC,OID,REG,MC,TEST have
    class UPG,IDF,MODS,SAFE,TASKS partial
    class SNAP,DOCS,EXP,SUB,DIST,RED,SEC,VOTE,NAV,POR,NFT,IDX,SECA missing
```

---

## 2. What we have ✅

| Area | What exists in this project | Where |
|------|-----------------------------|-------|
| Permissioned token | Official ERC-3643 v4.1.3 Token: only verified wallets can receive tokens. Mint, burn, transfer, approve, batch operations | `contracts/erc3643/token` |
| Admin controls | Pause, wallet freeze, partial freeze, forced transfer, lost-wallet recovery, agent roles | Token + `AgentRoleUpgradeable` |
| On-chain identity | ONCHAINID identities, keys, signed claims, claim revocation, ClaimIssuer contracts | `contracts/onchainid` |
| Eligibility registries | IdentityRegistry, IdentityRegistryStorage (shareable between tokens), TrustedIssuersRegistry, ClaimTopicsRegistry | `contracts/erc3643/registry` |
| Compliance engine | ModularCompliance: plug up to 25 modules, each must approve a transfer | `contracts/erc3643/compliance/modular` |
| Upgradeable architecture | Every contract behind a proxy, logic versions in TREXImplementationAuthority | `contracts/erc3643/proxy` |
| Production deployment | Guarded TREXFactory deployment for Sepolia / mainnet, Etherscan verification, safety gates | `scripts/deploy-production.ts` |
| Local environment | Hardhat node, local deploy, demo, console guide | `Docs/14-local-node-guide.md` |
| Tests | 199 tests: unit, integration, e2e, access control, reentrancy, boundaries | `test/` |
| Integrity | Proof that vendored contracts equal the official releases | `npm run verify:vendored` |

## 3. What is partial 🟡

| Area | What exists | What is still needed |
|------|-------------|----------------------|
| Compliance modules | Engine works. Legacy rules exist (country, max balance, supply cap, approval, day/month limits). Example max-holders module | **Audited modular versions** of the rules your asset needs. One legacy rule (`ExchangeMonthlyLimits`) has a bug, and the example module is not audited |
| Investor identities | Test scripts deploy identities directly. Production deploys an `IdFactory` | Onboarding script / service: `IdFactory.createIdentity`, collect the KYC claim, `registerIdentity`, in batches |
| Upgrades | Proxy + ImplementationAuthority deployed | Upgrade script (`addAndUseTREXVersion` with new logic), storage-layout compatibility checks, upgrade tests |
| Multisig ownership | Safety gate requires a contract owner on mainnet | Integration with a multisig (e.g. Safe): proposing owner / agent transactions instead of signing with a single key |
| Agent operations | Possible through tests and the Hardhat console | Hardhat tasks / scripts: register investor, batch mint, freeze, forced transfer, recovery, pause, with logs |

## 4. What is missing ❌

### 4.1 Token-level features not in ERC-3643 v4.1.3

| Missing | Why an RWA needs it | Typical solution |
|---------|---------------------|------------------|
| Balance snapshots | Pay dividends or count votes at a record date, even if tokens move afterwards | Checkpoint contract, or an indexer-based record date |
| Asset documents on-chain | Link the token to its prospectus, title deed or audit report by hash | Document registry (ERC-1643-style: name, URI, hash) |
| Holder enumeration | The Token cannot list its holders (no cap table on-chain) | Event indexer (subgraph) or a holder-tracking module |
| Claim expiry | ONCHAINID claims never expire. KYC must be renewed periodically | Expiry date encoded in claim data, plus a compliance module or issuer process that revokes expired claims |

### 4.2 Asset lifecycle contracts

| Missing | What it does |
|---------|--------------|
| Subscription / primary issuance (DvP) | Investor pays a stablecoin and receives tokens in one atomic transaction |
| Distributions | Pays rent, dividends or coupons in a stablecoin pro-rata to holders at a snapshot |
| Redemption / maturity | Investor returns tokens (burned) and receives the payout. Needed for bonds and funds |
| Secondary trading | Escrow / DvP swap or an order book that only matches verified investors |
| Voting | Snapshot-based votes for holders (e.g. selling the property) |

### 4.3 Asset data on-chain

| Missing | What it does |
|---------|--------------|
| NAV / price oracle | Publishes the asset value on-chain, for funds, subscriptions and redemptions |
| Proof of reserve | Proves on-chain that the off-chain asset backs the supply, and can block minting above reserves |
| Unique asset representation | For a single building or artwork: an NFT (ERC-721) for the title, plus ERC-3643 tokens for the fractions |

### 4.4 Security and operations

| Missing | What it does |
|---------|--------------|
| Fuzz / invariant tests | Random-input testing (e.g. Foundry, Echidna) of balance, supply and compliance invariants |
| Static analysis | Slither or similar over custom contracts and modules |
| External audit | Required before mainnet, especially for custom modules and lifecycle contracts |
| Monitoring and alerts | Watch on-chain events: mints, forced transfers, ownership changes, paused state |

---

## 5. The asset lifecycle on-chain

```mermaid
flowchart LR
    classDef have fill:#d4edda,stroke:#2e7d32,color:#000
    classDef partial fill:#fff3cd,stroke:#b8860b,color:#000
    classDef missing fill:#f8d7da,stroke:#c62828,color:#000

    A["1. Deploy token suite"] --> B["2. Onboard investors<br/>identity + KYC claim"]
    B --> C["3. Subscription<br/>pay stablecoin, receive tokens"]
    C --> D["4. Transfers between<br/>verified investors"]
    D --> E["5. Distributions<br/>rent / dividends / coupons"]
    E --> F["6. Voting / corporate actions"]
    F --> G["7. Redemption / maturity"]
    D --> H["Recovery, freeze, forced transfer"]

    class A,D,H have
    class B partial
    class C,E,F,G missing
```

| Step | Status | Contracts involved |
|------|--------|--------------------|
| 1. Deploy | ✅ | TREXFactory, ImplementationAuthority, proxies |
| 2. Onboard | 🟡 | IdFactory, ClaimIssuer, IdentityRegistry. Onboarding script missing |
| 3. Subscription | ❌ | Needs a DvP subscription contract + stablecoin |
| 4. Transfers | ✅ | Token, IdentityRegistry, ModularCompliance |
| 5. Distributions | ❌ | Needs snapshots + a distribution contract |
| 6. Voting | ❌ | Needs snapshots + a voting contract |
| 7. Redemption | ❌ | Needs a redemption contract (burn + payout) |
| Admin actions | ✅ | Token agent functions |

---

## 6. Which token model fits which asset

```mermaid
flowchart TD
    Q1{"Is the asset divided into<br/>many identical units?"}
    Q1 -->|"yes - fund shares, bonds, equity"| F1["ERC-3643 token<br/>(this project)"]
    Q1 -->|"no - one building, one artwork"| Q2{"Sell fractions of it?"}
    Q2 -->|yes| F2["NFT for the title<br/>+ ERC-3643 for the fractions"]
    Q2 -->|no| F3["Single permissioned NFT"]
    F1 --> R{"Income or maturity?"}
    F2 --> R
    R -->|"pays income"| D1["+ snapshots + distribution contract"]
    R -->|"has maturity"| D2["+ redemption contract"]
    R -->|"value changes"| D3["+ NAV oracle"]
```

| Asset type | Token model | Extra contracts needed on top of this project |
|------------|-------------|-----------------------------------------------|
| Real estate (fractional) | Title NFT + ERC-3643 fractions | Distributions (rent), voting, proof of title document, NAV oracle |
| Fund shares | ERC-3643 | Subscription / redemption DvP, NAV oracle, distributions |
| Bonds / notes | ERC-3643 | Coupon distributions, maturity redemption, snapshots |
| Private equity | ERC-3643 | Voting, lock-up module, distributions |
| Invoices / receivables | ERC-3643 per invoice pool | Redemption at payment date, proof of receivable |
| Commodities (gold, etc.) | ERC-3643 | Proof of reserve oracle, supply cap tied to reserves, redemption |
| Carbon credits | ERC-3643 or permissioned NFT | Retirement (burn) contract, registry link |

---

## 7. Compliance modules an RWA typically needs

```mermaid
flowchart LR
    classDef have fill:#d4edda,stroke:#2e7d32,color:#000
    classDef partial fill:#fff3cd,stroke:#b8860b,color:#000
    classDef missing fill:#f8d7da,stroke:#c62828,color:#000

    MC["ModularCompliance"] --> M1["Country allow / block"]
    MC --> M2["Max balance per investor"]
    MC --> M3["Max number of holders"]
    MC --> M4["Supply cap"]
    MC --> M5["Lock-up period"]
    MC --> M6["Investor type / accreditation"]
    MC --> M7["Transfer approval"]
    MC --> M8["Time-based volume limits"]
    MC --> M9["Claim expiry check"]

    class MC have
    class M1,M2,M3,M4,M7,M8 partial
    class M5,M6,M9 missing
```

* 🟡 = a legacy official contract or a project example exists. It still needs an **audited modular version**.
* ❌ = nothing in the package. Write it as a module (see README section 9), test it, and have it audited.

---

## 8. Suggested build order (blockchain work only)

```mermaid
flowchart TD
    P1["Phase 1 - Compliance<br/>audited modules for your rules"] --> P2["Phase 2 - Onboarding<br/>IdFactory identities, claim flow, batch registration, agent scripts"]
    P2 --> P3["Phase 3 - Lifecycle<br/>subscription DvP, snapshots, distributions, redemption"]
    P3 --> P4["Phase 4 - Asset data<br/>documents, NAV oracle, proof of reserve, title NFT if unique"]
    P4 --> P5["Phase 5 - Operations<br/>multisig integration, upgrade scripts, indexer, monitoring"]
    P5 --> P6["Phase 6 - Assurance<br/>fuzz / invariant tests, static analysis, external audit"]
    P6 --> P7["Phase 7 - Sepolia rehearsal of the full lifecycle, then mainnet"]
```

## 9. Summary

| Layer | Status |
|-------|--------|
| Token, identity, registries, compliance engine | ✅ ready (official, tested) |
| Deployment (local, Sepolia, mainnet) | ✅ ready |
| Compliance modules for a real asset | 🟡 engine ready, audited modules needed |
| Investor onboarding and agent tooling | 🟡 possible, scripts needed |
| Upgrades and multisig | 🟡 architecture ready, procedures needed |
| Subscription, distributions, redemption, voting | ❌ to build |
| Asset data (documents, NAV, reserves, title NFT) | ❌ to build |
| Fuzzing, static analysis, audit, monitoring | ❌ to do |

**In one line:** this project is the regulated-token core that every RWA needs. The asset-specific lifecycle
contracts (how money comes in, how income is paid, how the asset is redeemed) and the production-grade compliance
modules are what is left to build on the blockchain side.
