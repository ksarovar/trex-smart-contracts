# Cairo-TREX(3643): ERC-3643 (T-REX v4.1.3) + ONCHAINID (v2.2.1) for Starknet

A complete Cairo port of the ERC-3643 permissioned-token standard: every T-REX and ONCHAINID contract and function from
[`../Solidity-TREX(3643)`](../Solidity-TREX(3643)), rewritten for Starknet. It includes tests, a deployment tool with safety gates, and a
local devnet rehearsal with real secp256k1 KYC claims.

| | |
|---|---|
| Contracts | 26 production classes + 1 test-only class (`UpgradeProbe`) · Cairo 2.18 · OpenZeppelin Cairo 4.0.1 (`Ownable`) |
| Parity | 287 / 287 public Solidity functions mapped ([Docs/PARITY.md](Docs/PARITY.md)), 0 missing |
| Tests | 90 snforge tests (unit, access matrix, adversarial, fuzz, end-to-end, factory, upgrades), 94.9% line coverage |
| Devnet | full deployment + KYC demo verified on `starknet-devnet` 0.12 with `sncast` 0.64 |
| Claims | ONCHAINID-compatible: keccak256 / `abi.encode` / EIP-191 / secp256k1 signatures, so the same signer works on EVM and Starknet |

> Not audited. Use on mainnet only after an independent security review (see [Docs/12-rwa-readiness.md](Docs/12-rwa-readiness.md)).

## Quick start

Toolchain (exact versions used here): Scarb 2.18.0, Starknet Foundry 0.64.0 (`snforge`, `sncast`), universal-sierra-compiler 2.11.0, starknet-devnet 0.12.0, Python 3.9+ (standard library only).

```bash
# install (official installers)
curl --proto '=https' --tlsv1.2 -sSf https://docs.swmansion.com/scarb/install.sh | sh -s -- -v 2.18.0
curl -L https://raw.githubusercontent.com/foundry-rs/starknet-foundry/master/scripts/install.sh | sh && snfoundryup -v 0.64.0

# asdf users: versions are pinned in .tool-versions
#   asdf plugin add scarb && asdf install scarb 2.18.0
#   asdf plugin add starknet-foundry && asdf install starknet-foundry 0.64.0

scarb build                       # compile all contracts (Sierra + CASM)
scarb test                        # 90 tests
snforge test --coverage -P coverage   # optional, needs cairo-coverage on PATH
```

Local rehearsal (see [Docs/11-devnet-guide.md](Docs/11-devnet-guide.md)):

```bash
starknet-devnet --seed 0 --port 5050 &
python3 scripts/deploy.py --network devnet --url http://127.0.0.1:5050 \
  --accounts-file deployments/devnet-accounts.json --account devnet0 --config deploy-config/devnet.json
python3 scripts/demo_local.py --url http://127.0.0.1:5050
```

Public networks: [Docs/05-deployment.md](Docs/05-deployment.md). Nothing is sent to Sepolia or mainnet without `--confirm`. Mainnet also requires a
config naming a multisig owner (not the deployer) and a typed confirmation.

## Layout

```
Cairo-TREX(3643)/
├── Scarb.toml / snfoundry.toml
├── src/
│   ├── lib.cairo                 module tree
│   ├── errors.cairo              all revert reasons (original Solidity text in comments)
│   ├── interfaces.cairo          every interface + shared structs (TokenDetails, ClaimDetails, TREXContracts, ...)
│   ├── utils.cairo               keccak / abi.encode / secp256k1 recovery / ONCHAINID keys
│   ├── components/               AgentRoleComponent, AuthorityComponent (proxy → replace_class)
│   ├── token/token.cairo         Token
│   ├── registry/                 IdentityRegistry, IdentityRegistryStorage, ClaimTopicsRegistry, TrustedIssuersRegistry
│   ├── compliance/modular/       ModularCompliance, AbstractModuleComponent, TestModule, ExampleMaxHoldersModule
│   ├── compliance/legacy/        BasicComplianceComponent + 8 legacy compliance contracts
│   ├── proxy/                    TREXImplementationAuthority, IAFactory
│   ├── factory/                  TREXFactory, TREXGateway
│   ├── onchainid/                IdentityComponent, Identity, ClaimIssuer, ImplementationAuthority, IdFactory, Gateway, Verifier
│   └── mocks/upgrade_probe.cairo TEST-ONLY class for the upgrade tests (never declared outside devnet)
├── tests/                        snforge tests (helpers.cairo = shared fixture)
├── scripts/                      deploy.py, demo_local.py, eth_ref.py (keccak + secp256k1, stdlib only)
├── deploy-config/                devnet.json, sepolia.example.json, mainnet.example.json
└── Docs/                         guides, Mermaid diagrams, PARITY.md
```

## Contracts

| Area | Cairo contract | Solidity source |
|---|---|---|
| Token | `Token` | `token/Token.sol` (+ `TokenProxy`) |
| Identity registry | `IdentityRegistry`, `IdentityRegistryStorage` | `registry/implementation/*` |
| Claim config | `ClaimTopicsRegistry`, `TrustedIssuersRegistry` | `registry/implementation/*` |
| Compliance | `ModularCompliance`, `TestModule`, `ExampleMaxHoldersModule` | `compliance/modular/*`, `modules/*` |
| Legacy compliance | `DefaultCompliance`, `CountryRestrictionsCompliance`, `CountryWhitelistingCompliance`, `MaxBalanceCompliance`, `SupplyLimitCompliance`, `ApproveTransferCompliance`, `DayMonthLimitsCompliance`, `ExchangeMonthlyLimitsCompliance` | `compliance/legacy/*` |
| Upgrades | `TREXImplementationAuthority`, `IAFactory`, `AuthorityComponent` | `proxy/*` |
| Factory | `TREXFactory`, `TREXGateway` | `factory/*` |
| ONCHAINID | `Identity`, `ClaimIssuer`, `ImplementationAuthority`, `IdFactory`, `Gateway`, `Verifier` | `onchainid/*` |

## Documentation

[Docs/README.md](Docs/README.md) lists every page: architecture, transfer paths, compliance, identity and claims, registries, token,
recovery and admin, upgrades, deployment, Solidity-vs-Cairo differences, tests, devnet guide, RWA readiness and parity.

## Licence and provenance

Port of T-REX v4.1.3 (GPL-3.0, Tokeny) and ONCHAINID v2.2.1 (GPL-3.0). The Solidity originals are vendored in
`../Solidity-TREX(3643)/contracts`. All test data (names, references, keys) is dummy data.

## TypeScript integration

[`integration/`](integration/README.md) is a standalone starknet.js v10 package. It provides `StarknetTrexClient` (reads, multicall, fee-estimation preflight, events), claims signed with ethers in the EVM ONCHAINID format, a status report and an end-to-end devnet demo (`cd integration && npm install && npm run demo`).
