# T-REX / ERC-3643 in Move for Aptos

A complete port of the official **ERC-3643 (T-REX) v4.1.3** permissioned-token suite and its **ONCHAINID v2.2.1**
identity layer from Solidity to **Aptos Move**. Every contract and every public function of the Solidity sources in
`../Solidity-TREX(3643)/contracts` is accounted for: **298 functions, 269 ported, 29 not applicable, 0 missing**
(see [Docs/PARITY.md](Docs/PARITY.md)).

* **Language / chain:** Move 2 on Aptos (Fungible Asset standard, objects, dispatchable FA hooks, function values,
  enums).
* **Tests:** 301 Move unit tests, all passing; 88.8% Move coverage. They port the Hardhat suites (token, KYC,
  compliance, modules, admin and recovery, access control, adversarial, end-to-end, factory) plus Aptos-specific cases.
* **Deployment:** `scripts/deploy.py` with safety gates. The full flow (publish → factories → ClaimIssuer → suite →
  mint / transfer / freeze / forced transfer) was rehearsed on an Aptos localnet.

> **Sui:** this package targets Aptos. Sui Move uses a different object and ownership model (no admin transfer out of
> user-owned objects, no global storage), so a Sui version would need a separate design.

---

## 1. Requirements

| Tool | Version |
|------|---------|
| Aptos CLI | 9.6.0 tested (`brew install aptos`, or the binary from the official release page) |
| Python | 3.9+ (deployment script only, standard library) |

The Move framework dependency (`AptosFramework`, `rev = "mainnet"`) is downloaded by the CLI on first build.

## 2. Build and test

```bash
cd "Move-TREX(3643)"
aptos move compile --dev
aptos move test --dev                 # 301 tests
aptos move test --dev --coverage      # + coverage summary
aptos move test --dev --filter token  # one suite
```

`--dev` uses the dev address `trex = 0xC0FFEE` from `Move.toml`. For a real deployment the address is set with
`--named-addresses trex=<deployer>` (done by `deploy.py`).

## 3. Project layout

```
Move.toml                     package TREX 4.1.3, upgrade_policy = "compatible"
sources/
  roles.move                  Ownable + AgentRole + Roles
  utils.move
  onchainid/                  identity (Identity + ClaimIssuer logic, execute/approve), claim_issuer,
                              id_factory, id_gateway, verifier
  registry/                   claim_topics_registry, trusted_issuers_registry,
                              identity_registry_storage, identity_registry
  compliance/                 compliance_ctx, modular_compliance, compliance_modules,
                              transfer_approval_router, modules/ (8 rule modules)
  token/token.move            the ERC-3643 token on the Fungible Asset standard
  factory/                    trex_factory, trex_gateway
tests/                        helpers (fixture), token, identity, compliance, modules, admin_recovery,
                              security_access (72 entry points), security_adversarial, e2e,
                              factory, onchainid, coverage, test_module (official TestModule port)
scripts/deploy.py             deployment tool (localnet / devnet / testnet / mainnet)
scripts/demo_local.py         localnet demo: signed KYC claims, transfers, freeze, revocation
scripts/ed25519_ref.py        reference ed25519 signer for demos (RFC 8032, stdlib only)
deploy-config/*.example.json  suite config templates (all 0x0: blocked until filled in)
Docs/                         parity table + Mermaid diagrams
```

## 4. How the ERC-3643 model maps to Aptos

| ERC-3643 piece | Aptos implementation |
|----------------|----------------------|
| Token (ERC-20 + agent ops) | FA `Metadata` object + `TokenState`; `MintRef` / `BurnRef` / `TransferRef` for agent operations |
| Every transfer is checked | `token::transfer` **and** dispatchable withdraw/deposit hooks for ordinary wallet transfers |
| Wallet freeze | native FA store frozen flag; partial freeze in token state |
| Identity Registry + Storage | objects; the registry is an agent of the storage and signs with its own object signer |
| Trusted Issuers / Claim Topics | objects with the same limits (15 topics, 50 issuers) |
| ONCHAINID | `identity` objects: account keys = `bcs(address)`, claim keys = ed25519 public keys |
| Modular compliance | `ModuleDescriptor` of function values; 8 built-in modules; third-party modules pluggable |
| Proxies / Implementation Authority | not needed: packages upgrade in place |
| TREXFactory / CREATE2 | named objects; addresses predictable with `predict_address` |

Details and diagrams: [Docs/](Docs/README.md). Every deliberate behaviour difference is listed in
[Docs/06-solidity-vs-move.md](Docs/06-solidity-vs-move.md).

### Local testing guide

Run an Aptos localnet, deploy, and play a demo with real signed KYC claims:
[Docs/11-localnet-guide.md](Docs/11-localnet-guide.md).

### Editor

Use the **Aptos** Move extension in VS Code ("Move on Aptos" by Aptos Labs). Mysten's "Move" extension is for Sui
and shows false errors such as "'public(package)' is not supported by current edition 'legacy'". The workspace
`.vscode/extensions.json` recommends the right one.

## 5. Using the token (entry functions)

| Who | Call |
|-----|------|
| investor | `token::transfer`, `token::transfer_from`, `token::approve`, or any wallet's FA transfer |
| agent | `token::mint`, `burn`, `forced_transfer`, `set_address_frozen`, `freeze_partial_tokens`, `pause`, `unpause`, `recovery_address`, `identity_registry::register_identity` … |
| owner | `token::set_compliance`, `set_identity_registry`, `roles::add_agent`, `trusted_issuers_registry::*`, `claim_topics_registry::*`, `compliance_modules::add_*`, module config |
| KYC provider | `claim_issuer::create`, `identity::add_key` (ed25519 CLAIM key), `claim_issuer::revoke_claim` |
| investor identity | `identity::create`, `identity::add_claim` (claim signed off-chain over `identity::claim_digest`) |

## 6. Deployment

The deployer only pays for the deployment. Ownership ends with the configured owner, and on mainnet the script
requires an Aptos **multisig** account as owner.

```bash
# 0. a CLI profile per network (the CLI holds the key; the script never sees it)
aptos init --profile testnet --network testnet

# 1. publish the package + infrastructure (IdFactory, TREXFactory): dry run, then broadcast
python3 scripts/deploy.py --profile testnet --network testnet
python3 scripts/deploy.py --profile testnet --network testnet --confirm

# 2. your KYC provider creates its ClaimIssuer and adds its ed25519 CLAIM key
aptos move run --profile kyc --function-id <trex>::claim_issuer::create --args address:<kyc-manager>

# 3. deploy a token suite through the factory
cp deploy-config/testnet.example.json deploy-config/testnet.json   # fill in every 0x0
python3 scripts/deploy.py --profile testnet --network testnet --config deploy-config/testnet.json --skip-publish --confirm

# mainnet: same steps, after review; requires CONFIRM_DEPLOYMENT=mainnet-1 for that run
```

The package is about 137 KB, so it is published in 3 chunks (`--chunked-publish`). Safety gates (chain id, config,
issuers, multisig, typed confirmation) are described in [Docs/05-deployment.md](Docs/05-deployment.md).

## 7. Security notes

* Module re-entrancy is impossible on Aptos (VM-enforced). Tests show a hostile compliance module cannot call back
  into the token.
* Compliance hooks are gated by a witness only this package can create.
* Deposits that don't complete a hooked withdraw are rejected, so tokens cannot enter a store unchecked.
* Claim signatures are bound to the identity, topic and data, and verified with strict ed25519.
* The `ExchangeMonthlyLimits` bug in the Solidity legacy code is fixed here (and documented).
* This port has **not been audited**. Have it audited before any deployment that holds real value.

## 8. Test summary

| Suite | Tests |
|-------|------:|
| token | 32 |
| identity / KYC | 33 |
| compliance (incl. wallet-transfer hooks) | 26 |
| compliance modules | 23 |
| administration and recovery | 25 |
| security: access control | 78 |
| security: adversarial | 30 |
| end-to-end | 2 |
| factory / gateway | 16 |
| ONCHAINID factory / gateway / verifier / execute | 20 |
| coverage extras | 15 |
| smoke | 1 |
| **total** | **301** |

## TypeScript integration

[`integration/`](integration/README.md) is a standalone `@aptos-labs/ts-sdk` package. It provides a typed `AptosTrexClient` (views, entry functions, simulation), ed25519 claim signing, a status report and an end-to-end localnet demo (`cd integration && npm install && npm run demo`).
