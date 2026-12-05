# ERC-3643 (T-REX) Hardhat Project

A development, testing and deployment environment for the official **ERC-3643 / T-REX v4.1.3** permissioned-token
contracts and the **ONCHAINID v2.2.1** identity contracts they depend on.

* **Local test-bed:** the default. Everything runs on the in-process Hardhat Network with dummy accounts and dummy
  data.
* **Production deployment** to Sepolia / mainnet: a separate, guarded path through the official `TREXFactory`
  (section 10).

All commands below are run from this `Solidity-TREX(3643)/` folder.

---

## 1. Requirements

| Tool    | Version                                                                    |
|---------|----------------------------------------------------------------------------|
| Node.js | 18.18 – 22.x (tested on 20.19). Hardhat 3 requires Node ≥ 22, so this project uses Hardhat 2 |
| npm     | 10.x                                                                       |

The Solidity compiler is downloaded automatically by Hardhat on first compile.

## 2. Installation

```bash
npm install
cp .env.example .env   # optional: a ready-made .env is included
npm run compile        # also generates typechain-types/
npm test               # 199 tests
```

### Environment (`.env`)

`hardhat.config.ts` loads `.env` with Node's built-in `process.loadEnvFile`, so no `dotenv` dependency is needed.
Variables set in the shell take precedence. Local development and tests need **no** secrets. The public-network
variables are only needed for the production scripts.

| Variable            | Default                 | Purpose                                             |
|---------------------|-------------------------|-----------------------------------------------------|
| `SOLC_VERSION`      | `0.8.39`                | Compiler version (`0.8.17` = official audited build) |
| `EVM_VERSION`       | `osaka`                 | Compiler EVM target (`london` for the audited build) |
| `HARDHAT_HARDFORK`  | `osaka`                 | Hardfork of the in-process Hardhat Network           |
| `LOCALHOST_RPC_URL` | `http://127.0.0.1:8545` | RPC of `npm run node`, used by `deploy:node`         |
| `SEPOLIA_RPC_URL` / `MAINNET_RPC_URL` | empty | Node-provider endpoints (often contain an API key: secret) |
| `DEPLOYER_PRIVATE_KEY` | empty | Fresh key funded only with deployment gas. Ignored unless `0x` + 64 hex |
| `ETHERSCAN_API_KEY` | empty | Etherscan API v2 key for `verify:<network>`         |

`.env` is git-ignored. `.env.example` is the committed template.

### Local node guide

Step by step: start a node, deploy, run the demo, explore in the console, test against the node.
See [Docs/14-local-node-guide.md](Docs/14-local-node-guide.md).

### Real-world asset readiness

What this project already covers on the blockchain side for tokenizing a real-world asset, and which contracts and
tools are still missing: [Docs/15-rwa-tokenization-blockchain-readiness.md](Docs/15-rwa-tokenization-blockchain-readiness.md).

### Diagrams

[`Docs/`](Docs/README.md) contains simple Mermaid diagrams for every module: architecture, implementation
authority and proxies, ONCHAINID, KYC claims, each registry, token flows, modular compliance, every compliance
rule, recovery and admin, deployment sequence, and tests.

### npm scripts

| Script                     | What it does                                                                 |
|----------------------------|------------------------------------------------------------------------------|
| `npm run compile`          | Compile all contracts and generate TypeChain bindings                        |
| `npm run test`             | Run every test                                                               |
| `npm run test:unit`        | `test/unit/**`                                                               |
| `npm run test:integration` | `test/integration/**`                                                        |
| `npm run test:security`    | `test/security/**`                                                           |
| `npm run deploy:local`     | Deploy the whole suite on the in-process Hardhat Network → `deployments/hardhat.json` |
| `npm run node`             | Start a persistent local node (127.0.0.1:8545)                               |
| `npm run deploy:node`      | Deploy the suite to that node → `deployments/localhost.json`                 |
| `npm run demo:node`        | Short demo on the node: mint, transfer, KYC rejection, freeze                |
| `npm run test:node`        | Run the whole test suite against the node                                    |
| `npm run coverage`         | solidity-coverage report in `coverage/`                                      |
| `npm run clean`            | Remove artifacts, cache, typechain output and coverage                       |
| `npm run typecheck`        | `tsc --noEmit` over scripts, utils and tests                                 |
| `npm run verify:vendored`  | Prove the vendored official contracts match the pinned npm releases          |
| `npm run compile:production` | Compile with the audited build settings (solc 0.8.17 / london)             |
| `npm run deploy:sepolia` / `deploy:mainnet` | Guarded production deployment (section 10)                  |
| `npm run verify:sepolia` / `verify:mainnet` | Etherscan verification of a production deployment           |

## 3. Pinned versions

| Package                                   | Version | Why                                                          |
|-------------------------------------------|---------|--------------------------------------------------------------|
| `@erc3643org/erc-3643`                    | 4.1.3   | Latest stable ERC-3643 release (reference for `verify:vendored`) |
| `@onchain-id/solidity`                    | 2.2.1   | ONCHAINID version ERC-3643 4.1.3 is built against            |
| `@openzeppelin/contracts(-upgradeable)`   | 4.9.6   | Exact OZ version locked by the ERC-3643 4.1.3 release        |
| `hardhat`                                 | 2.29.0  | Newest Hardhat 2 whose EDR runtime still supports Node 20    |
| `ethers`                                  | 6.17.0  | via `@nomicfoundation/hardhat-ethers` 3.1.4                  |
| `@typechain/hardhat` / `@typechain/ethers-v6` | 9.1.0 / 0.5.1 | Typed contract bindings                             |
| `chai` / `@nomicfoundation/hardhat-chai-matchers` | 4.5.0 / 2.1.2 | Assertions, `revertedWith`, `emit`, panics     |
| `solidity-coverage`                       | 0.8.17  | `npm run coverage`                                           |
| `@nomicfoundation/hardhat-verify`         | 2.1.4   | Etherscan verification (production only)                     |
| `solc`                                    | 0.8.39  | Latest 0.8.x (see "Compiler" below)                          |

### Compiler

The official releases pin `pragma solidity 0.8.17` (their audited build). The vendored copies use `^0.8.17`, so
the latest compiler, and IDE extensions that bundle it, can build them. `hardhat.config.ts` compiles with **solc
0.8.39 / EVM `osaka`** by default (configurable in `.env`). To reproduce the original audited build:

```bash
SOLC_VERSION=0.8.17 EVM_VERSION=london npx hardhat compile --force && npx hardhat test --no-compile
```

The full suite passes with both compilers. Hardhat 2.29 prints "Solidity 0.8.39 is not fully supported yet": it
only affects Hardhat's own stack-trace decoding, not compilation or test results.

## 4. Project architecture

```
.env / .env.example   Local settings (compiler, hardfork, localhost RPC). No secrets.
.gitignore
Docs/                 Mermaid diagrams, one page per module
contracts/
  erc3643/        Official ERC-3643 v4.1.3 source (complete package tree, vendored from npm) + LICENSE.md
  onchainid/      Official ONCHAINID v2.2.1 source (complete package tree, vendored from npm) + LICENSE.md
  modules/        ExampleMaxHoldersModule.sol – PROJECT EXAMPLE compliance module (not official)
  test/           ReentrantAttackModule.sol – adversarial contract used by the security suite only
scripts/
  deploy.ts                       Local-only test-bed deployment (refuses any chainId other than 31337)
  deploy-production.ts            Guarded Sepolia / mainnet deployment via TREXFactory
  verify-etherscan.ts             Etherscan verification from deployments/<network>-production.json
  verify-vendored-contracts.ts    Integrity check of contracts/erc3643 + contracts/onchainid
deploy-config/
  sepolia.example.json            Production config templates (all-zero addresses: blocked until filled in)
  mainnet.example.json
utils/
  constants.ts        Claim topics, key purposes, dummy countries, dummy claim payloads, test-only keys
  identity.ts         ONCHAINID helpers: deploy identity proxy, sign / add claims, key hashing
  deploy-suite.ts     deployInfrastructure() + onboardTestInvestors() + verifySuite()
  deployment-record.ts  Writes deployments/<network>.json
  production/           config.ts, safety.ts (pre-deployment gates), deploy.ts (TREXFactory flow)
test/
  helpers/fixtures.ts   loadFixture-based fixtures (snapshots, no redeploy per test)
  unit/                 token, identity-kyc, compliance, compliance-modules, admin-recovery
  integration/          kyc-lifecycle.e2e, deployment, production-deploy (rehearsal + safety gates)
  security/             access-control, adversarial
deployments/            JSON deployment records
typechain-types/        Generated (npm run compile)
```

Hardhat Ignition is not used. Deployment is a plain TypeScript function (`utils/deploy-suite.ts`), shared by the
deploy script and the test fixtures, so tests always exercise the same sequence that `deploy:local` runs.

### Vendored official contracts

`contracts/erc3643` and `contracts/onchainid` are full copies of the `contracts/` folders of the pinned npm packages.
Exactly two mechanical changes were applied, and `npm run verify:vendored` checks every line of every file against
the npm release:

1. In `contracts/erc3643`, `import "@onchain-id/solidity/contracts/…"` points to the local `contracts/onchainid`
   copy. Otherwise two copies of every ONCHAINID contract would be compiled.
2. `pragma solidity 0.8.17;` → `pragma solidity ^0.8.17;` (see "Compiler").

No contract logic is modified. OpenZeppelin remains an npm dependency at the exact version ERC-3643 requires.

## 5. Contract architecture

```
                         ┌──────────────────────────────┐
                         │ TREXImplementationAuthority  │  version 4.1.3 → implementation addresses
                         └──────────────┬───────────────┘
           (every T-REX proxy asks the IA for its logic contract and delegatecalls it)
                                        │
┌───────────────┐  isVerified(to)  ┌────▼──────────────┐       ┌─────────────────────────┐
│ Token (proxy) ├─────────────────►│ IdentityRegistry  ├──────►│ IdentityRegistryStorage │ wallet → (ONCHAINID, country)
│  ERC-20 +     │                  │      (proxy)      │       └─────────────────────────┘
│  agent ops    │                  │                   ├──────►┌─────────────────────────┐
│               │                  │                   │       │ ClaimTopicsRegistry     │ required topics (KYC)
│               │                  │                   ├──────►┌─────────────────────────┐
│               │                  └─────────┬─────────┘       │ TrustedIssuersRegistry  │ issuer → topics
│               │                            │ getClaim / isClaimValid
│               │                  ┌─────────▼─────────┐       ┌─────────────────────────┐
│               │                  │ Investor ONCHAINID│◄──────┤ ClaimIssuer (KYC prov.) │ signs claims off-chain
│               │                  │ (IdentityProxy)   │ claim └─────────────────────────┘
│               │ canTransfer /    └───────────────────┘
│               │ transferred …    ┌───────────────────┐       ┌─────────────────────────┐
│               ├─────────────────►│ ModularCompliance ├──────►│ modules (TestModule, …) │
└───────────────┘                  │      (proxy)      │       └─────────────────────────┘
                                   └───────────────────┘
```

| Component                 | Contract(s)                                                            | Owner / roles in this suite                                   |
|---------------------------|------------------------------------------------------------------------|---------------------------------------------------------------|
| Token                     | `Token` behind `TokenProxy`                                            | owner = admin; agent = agent                                  |
| Identity Registry         | `IdentityRegistry` behind `IdentityRegistryProxy`                      | owner = admin; agents = agent, Token (needed for recovery)    |
| Identity Registry Storage | `IdentityRegistryStorage` behind its proxy                             | owner = admin; agent = IdentityRegistry (`bindIdentityRegistry`) |
| Trusted Issuers Registry  | `TrustedIssuersRegistry` behind its proxy                              | owner = admin                                                 |
| Claim Topics Registry     | `ClaimTopicsRegistry` behind its proxy                                 | owner = admin                                                 |
| Implementation Authority  | `TREXImplementationAuthority` (reference IA, version 4.1.3)            | owner = admin                                                 |
| Compliance                | `ModularCompliance` behind `ModularComplianceProxy` + official `TestModule` | owner = admin                                            |
| Identity (ONCHAINID)      | `Identity` (library) + `ImplementationAuthority` + one `IdentityProxy` per investor | each investor wallet is its MANAGEMENT key       |
| Claim issuer              | `ClaimIssuer`                                                          | management key = kycProvider; CLAIM key = test-only signing key |

### Test actors (default Hardhat accounts, dummy data only)

| Actor          | Signer index | Role / state after deployment                                                 |
|----------------|--------------|-------------------------------------------------------------------------------|
| admin          | 0            | Owner of every contract                                                       |
| agent          | 1            | Token + IdentityRegistry agent                                                |
| kycProvider    | 2            | Manages the trusted `ClaimIssuer`                                             |
| Alice          | 3            | Registered (country 840), valid KYC claim → **verified**                      |
| Bob            | 4            | Registered (country 826), valid KYC claim → **verified**                      |
| Charlie        | 5            | Registered (country 276), **no claim** → not verified                         |
| David          | 6            | Registered (country 250), claim signed by a key the issuer **retired** → not verified ("expired") |
| attacker       | 7            | No role                                                                       |
| aliceNewWallet | 8            | Used for lost-wallet recovery                                                 |
| outsider       | 9            | No identity at all                                                            |

ONCHAINID claims have no expiry field. An "expired" credential is simulated the way an issuer actually invalidates
old credentials: by removing the CLAIM key that signed them (`ClaimIssuer.removeKey`).

## 6. Deployment sequence (`utils/deploy-suite.ts`)

| # | Step | Official API used |
|---|------|-------------------|
| 0 | ONCHAINID `Identity` implementation (library mode) + `ImplementationAuthority` | constructors |
| 1 | T-REX implementations + `TREXImplementationAuthority(true, 0x0, 0x0)` | `addAndUseTREXVersion({4,1,3}, …)` |
| 2 | `ClaimTopicsRegistryProxy(ia)` | proxy constructor calls `init()` |
| 3 | `TrustedIssuersRegistryProxy(ia)` | 〃 |
| 4 | `IdentityRegistryStorageProxy(ia)` | 〃 |
| 5 | `IdentityRegistryProxy(ia, tir, ctr, irs)` and bind it to the storage | `bindIdentityRegistry` |
| 6 | `ModularComplianceProxy(ia)` + official `TestModule` | — |
| 7 | Token's own ONCHAINID | `IdentityProxy` |
| 8 | `ClaimIssuer(kycProvider)` + CLAIM signing keys, trusted for KYC | `addKey`, `addTrustedIssuer` |
| 9 | Required claim topic `KYC` | `addClaimTopic` |
| 10–11 | `TokenProxy(ia, ir, compliance, name, symbol, 0, tokenOID)`: binds the IR and compliance during `init` | — |
| 12 | Add module, token agent, IR agents (agent + Token), unpause | `addModule`, `addAgent`, `unpause` |
| 13 | Investor ONCHAINIDs, KYC claims, retire David's signing key, register identities | `addClaim`, `removeKey`, `batchRegisterIdentity` |
| 14 | 21 read-only connection checks (fails the deployment if any fails) | `verifySuite()` |

The steps follow the official `deploy-full-suite` fixture. Investor onboarding (13) runs after the token exists,
because the end-to-end test reuses steps 0–12 and onboards Alice and Bob itself.

`npm run deploy:local` writes `deployments/hardhat.json` with every address, the role accounts, the token metadata
and each investor's verification status.

## 7. How identity verification works

`IdentityRegistry.isVerified(wallet)` (official logic):

1. The wallet must be registered (wallet → ONCHAINID in the storage). Otherwise it returns `false`.
2. If **no** claim topics are required, every registered wallet is verified. (A test documents this behaviour.)
3. For **each** required topic, the registry asks the `TrustedIssuersRegistry` which issuers are trusted for it.
   It then looks up the claim with id `keccak256(abi.encode(issuer, topic))` on the investor's ONCHAINID and calls
   `issuer.isClaimValid(identity, topic, signature, data)`.
4. `ClaimIssuer.isClaimValid` recovers the signer of
   `toEthSignedMessageHash(keccak256(abi.encode(identity, topic, data)))`. The claim is valid when the signer is
   still a CLAIM (or MANAGEMENT) key of the issuer and the signature has not been revoked.

Simulating KYC (`utils/identity.ts`):

```ts
const claim = await signClaim(kycSigningKey, investorIdentity, claimIssuer, ClaimTopic.KYC, "KYC=PASSED;ref=TEST-…");
await identity.connect(investorWallet).addClaim(claim.topic, claim.scheme, claim.issuer, claim.signature, claim.data, "");
await identityRegistry.connect(agent).registerIdentity(investorWallet, identity, 840);
```

A claim is invalidated by `Identity.removeClaim` (holder), `ClaimIssuer.revokeClaim` / `revokeClaimBySignature`
(issuer), retiring the signing key, or removing the issuer from the `TrustedIssuersRegistry`.

## 8. How compliance validation works

`Token.transfer` / `transferFrom` (official v4.1.3 logic):

1. revert `"Pausable: paused"` if the token is paused;
2. revert `"wallet is frozen"` if sender or receiver is frozen;
3. revert `"Insufficient Balance"` if amount > balance − frozen tokens;
4. if `identityRegistry.isVerified(to)` **and** `compliance.canTransfer(from, to, amount)`, move the tokens and
   call `compliance.transferred(...)`; otherwise revert `"Transfer not possible"`.

`mint` requires `isVerified(to)` (`"Identity is not verified."`) and `canTransfer(0x0, to, amount)`
(`"Compliance not followed"`), then calls `compliance.created`. `burn` and `forcedTransfer` are agent-only and skip
`canTransfer`. `forcedTransfer` still requires a verified receiver.

`ModularCompliance.canTransfer` returns `true` only if every bound module's `moduleCheck` returns `true`. Its
`transferred` / `created` / `destroyed` hooks forward to every module's `moduleTransferAction` /
`moduleMintAction` / `moduleBurnAction`, and reject zero-value operations.

**Behaviours the tests pin down** (official implementation, not changes):

* Only the **receiver** is identity-checked on transfer. A sender who lost KYC can still send to a verified wallet.
  Freezing or a compliance module is how an issuer stops that.
* With zero required claim topics, every registered identity counts as verified.
* `mint`, `burn` and `forcedTransfer` are not blocked by `pause`.
* `setIdentityRegistry` accepts the zero address (owner footgun: transfers halt until it is reset).
* Implementation contracts are not initializer-locked. Initializing one does not affect any proxy (tested).
* **Defect in the legacy `ExchangeMonthlyLimits` feature:** `_increaseExchangeCounters` is called with its two
  identity arguments swapped, so the 30-day cumulative counter never accumulates. Only the per-transfer cap works.

### Compliance modules available in the official 4.1.3 package

| Rule                     | Official contract                    | Tested |
|--------------------------|--------------------------------------|--------|
| Country restrictions     | legacy `CountryRestrictions` (`CountryRestrictionsTest`) | ✔ |
| Country allow-list       | legacy `CountryWhitelisting`         | ✔ |
| Maximum token ownership  | legacy `MaxBalance` (per ONCHAINID)  | ✔ |
| Supply cap               | legacy `SupplyLimit`                 | ✔ |
| Transfer approval        | legacy `ApproveTransfer`             | ✔ |
| Time-based limits        | legacy `DayMonthLimits`, `ExchangeMonthlyLimits` | ✔ |
| Switchable block         | modular `TestModule`                 | ✔ |
| Maximum token holders    | **none in the package**. Project example `ExampleMaxHoldersModule` | ✔ |

Legacy compliance contracts are ABI-compatible with the v4 Token. The tests swap them in with `Token.setCompliance`.

## 9. Adding a new compliance module

1. Create `contracts/modules/MyModule.sol` extending the official
   `contracts/erc3643/compliance/modular/modules/AbstractModule.sol` (see `ExampleMaxHoldersModule.sol`).
2. Implement `moduleCheck` (view, return `false` to block), the three action hooks (called **after** balances
   change, `onlyComplianceCall`), `canComplianceBind`, `isPlugAndPlay` and `name`.
3. Keep per-compliance state keyed by `msg.sender` (the compliance), and make setters `onlyComplianceCall`.
4. Bind it as the compliance owner, and configure it through the compliance:

   ```ts
   await compliance.connect(admin).addModule(await myModule.getAddress());
   await compliance.connect(admin).callModuleFunction(
     myModule.interface.encodeFunctionData("setLimit", [100]), await myModule.getAddress());
   ```
5. Add tests in `test/unit/compliance-modules.test.ts` covering both the allowed and the blocked path.

A compliance can hold at most 25 modules.

## 10. Production deployment (Sepolia → mainnet)

The test-bed deployment (`deploy:local`) uses dummy investors, a test module and **public, test-only signing keys**.
It must never reach a public network, and `scripts/deploy.ts` refuses to. Production uses a separate path:

* **Route:** the official `TREXFactory`. It deploys TIR, CTR, compliance, IRS, IR and Token proxies with CREATE2 in
  one transaction, creates the token ONCHAINID, wires everything and hands ownership to your owner.
* **Compiler:** solc **0.8.17 / london**, the official audited build. The npm scripts force it, and the script checks
  the build info.
* **Nothing test-related:** no TestModule, no dummy investors, no signing keys. Your real KYC provider's
  `ClaimIssuer` must already exist.
* **Token starts paused:** agents onboard investors first, then unpause.

### Steps

1. **Rehearse locally:** `npm test` includes `test/integration/production-deploy.test.ts`. It runs the exact
   production code on the local chain, onboards an investor and transfers tokens, and proves every safety gate
   blocks.
2. **Fill in `.env`:** `SEPOLIA_RPC_URL`, `DEPLOYER_PRIVATE_KEY` (a fresh key with a little Sepolia ETH),
   `ETHERSCAN_API_KEY`.
3. **Create the config:** `cp deploy-config/sepolia.example.json deploy-config/sepolia.json` and fill in owner
   (multisig), agents, your KYC provider's ClaimIssuer and any audited compliance modules.
4. **Dry run:** `npm run deploy:sepolia`. It prints the full summary, runs every check and **sends nothing**,
   because no confirmation was given.
5. **Broadcast:** `CONFIRM_DEPLOYMENT=sepolia-11155111 npm run deploy:sepolia`. The record is written to
   `deployments/sepolia-production.json`.
6. **Verify the source:** `npm run verify:sepolia`.
7. **Test on Sepolia:** onboard test investors, unpause, transfer, freeze, recover.
8. **Mainnet:** repeat with `deploy-config/mainnet.json`, `MAINNET_RPC_URL` and
   `CONFIRM_DEPLOYMENT=mainnet-1 npm run deploy:mainnet`, after review.

### Safety gates (any failure stops the script before broadcasting)

| Gate | Blocks |
|------|--------|
| Network | chain id ≠ `--network` ≠ config (Hardhat itself also refuses a mismatched RPC) |
| Compiler | artifacts not built with solc 0.8.17 / london |
| Template | any zero address (unedited template) |
| Public keys | owner, agents, deployer or issuer manager that is a default Hardhat account |
| KYC keys | a trusted issuer holding the test-bed's test-only signing keys |
| Issuers | issuer without contract code, not an ONCHAINID ClaimIssuer, or a required topic with no issuer |
| Modules | `TestModule`, `ReentrantAttackModule`, `ExampleMaxHoldersModule`, or modules without code |
| Ownership | mainnet owner that is an EOA, or owner = deployer (mainnet: error, Sepolia: warning) |
| Limits | TREXFactory limits: at most 5 agents of each kind, 5 topics, 5 issuers |
| Confirmation | `CONFIRM_DEPLOYMENT` must equal `<network>-<chainId>` for that run |

### Cost

The local rehearsal used **about 26.5 M gas over 19 transactions**. The biggest is `deployTREXSuite` at about
3.7 M gas, well below the 16.7 M per-transaction cap. Mainnet cost = gas × the gas price at the time: about
0.03 ETH at 1 gwei, about 0.27 ETH at 10 gwei.

### After deployment

| Contract | Owner |
|----------|-------|
| Token, IdentityRegistry, TrustedIssuersRegistry, ClaimTopicsRegistry, ModularCompliance | `owner` |
| TREXFactory, TREXImplementationAuthority, IdFactory, ONCHAINID ImplementationAuthority | `owner` (if `transferInfrastructureOwnership`, the default) |
| IdentityRegistryStorage | TREXFactory (official design, so other tokens can share it). The owner can take it with `TREXFactory.recoverContractOwnership` |
| Deployer key | no role left |

### Not covered by this project

Legal and regulatory approval of the token, choosing and contracting a KYC provider, multisig setup, and an
independent audit of your configuration and any custom modules. Hardware-wallet signing is not built in: the
deployer key in `.env` should be a fresh, minimally funded key used only for deployment.

## 11. Test suites

| Suite | File | Focus |
|-------|------|-------|
| unit | `token.test.ts` | metadata, mint, burn, transfer, approvals, transferFrom, supply invariants, owner/agent roles |
| unit | `identity-kyc.test.ts` | identities, keys, claim issue / verify / remove / revoke, trusted issuers, topics, registration, eligibility matrix |
| unit | `compliance.test.ts` | the 12 ERC-3643 transfer-validation scenarios |
| unit | `compliance-modules.test.ts` | every compliance rule shipped in the package + the max-holders example |
| unit | `admin-recovery.test.ts` | agents, pause, freeze, partial freeze, forced transfer, recovery, identity replacement, removal |
| security | `access-control.test.ts` | 55 privileged entry points attacked by an unprivileged account, privilege separation, re-initialisation |
| security | `adversarial.test.ts` | reentrancy via a hostile module, zero addresses, overflow / boundaries, size limits, claim forgery, rollback after revert |
| integration | `kyc-lifecycle.e2e.test.ts` | deploy → onboard → mint 1000 → transfer 300 → revoke → reject → re-issue → succeed |
| integration | `deployment.test.ts` | connection checks, IA ↔ proxies, deployment JSON |
| integration | `production-deploy.test.ts` | TREXFactory rehearsal, gas cap, verification data, and every production safety gate |

Fixtures use `loadFixture`, so the suite is deployed once per fixture and every test starts from a clean snapshot.

## TypeScript integration

[`integration/`](integration/README.md) is a standalone ethers v6 package for apps and back-ends. It provides a typed `TrexClient`, ONCHAINID claim helpers, a read-only status report and an end-to-end demo against the local node (`cd integration && npm install && npm run demo`).
