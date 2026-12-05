# Python-TREX(3643): ERC-3643 (T-REX v4.1.3) + ONCHAINID (v2.2.1) for Algorand

A complete Algorand port of the ERC-3643 permissioned-token standard. Every T-REX and ONCHAINID contract and function from
[`../Solidity-TREX(3643)`](<../Solidity-TREX(3643)/README.md>) is written in **Algorand Python** and compiled to **TEAL**
(AVM v11) by the Algorand Foundation's Puya compiler. The security token is an **ARC-20 Smart ASA**: a real Algorand
Standard Asset that only the token application can move.

| | |
|---|---|
| Contracts | 26 applications (TEAL in `artifacts/`, ARC-56 app specs) + 1 test-only class (`TokenUpgradeProbe`) |
| Parity | 287 / 287 public Solidity functions mapped ([Docs/PARITY.md](Docs/PARITY.md)): 249 same name, 36 adapted, 2 not applicable, 0 missing |
| Token | ARC-20 Smart ASA: default-frozen ASA, the app is manager / reserve / freeze / clawback, wallets and explorers see a normal asset |
| Tests | 92 pytest tests against a real AVM node (unit, access matrix, adversarial, property, end-to-end, factory, upgrades); 85.4 % line coverage of the contract sources, measured from AVM execution traces |
| Claims | ONCHAINID-compatible: keccak256 / `abi.encode` / EIP-191 / secp256k1, so the same claim signer works on EVM, Starknet and Algorand |
| Local network | full deployment + KYC demo verified on algod 5.1.1 (DevMode, LocalNet-compatible) |

> Not audited. Use on MainNet only after an independent security review (see [Docs/12-rwa-readiness.md](Docs/12-rwa-readiness.md)).

## Quick start

Requirements: Python 3.12+, and an Algorand local network (AlgoKit LocalNet via Docker: `algokit localnet start`, or
algod in DevMode, see [Docs/11-localnet-guide.md](Docs/11-localnet-guide.md)).

```bash
python3.12 -m venv .venv && source .venv/bin/activate
pip install -e '.[dev]'               # puyapy 5.10.1, algorand-python 4.0.0, algokit-utils 4.2.3, py-algorand-sdk, pytest

python3 scripts/build.py              # Algorand Python -> TEAL (+ ARC-56 specs, source maps); prints program sizes
python -m pytest                      # 92 tests (needs the local network)
TREX_COVERAGE=1 python -m pytest -s   # + line coverage report (coverage/coverage.json)

python3 scripts/deploy.py --network localnet --config deploy-config/localnet.json
python3 scripts/demo_local.py         # KYC with Ethereum-signed claims, mint, transfer, rejections
```

Public networks: [Docs/05-deployment.md](Docs/05-deployment.md). Nothing is sent to TestNet or MainNet without `--confirm`. MainNet also
requires a config naming a multisig owner (not the deployer) and a typed confirmation.

## Layout

```
Python-TREX(3643)/
├── pyproject.toml
├── smart_contracts/              Algorand Python sources
│   ├── common/                   errors, Ownable/AgentRole, Upgradable (IA-gated updates), crypto (keccak/secp256k1),
│   │                             interfaces (ARC-4 client stubs + shared structs), token_state, encoding
│   ├── token/token.py            Token (ARC-20 Smart ASA)
│   ├── registry/                 IdentityRegistry, IdentityRegistryStorage, ClaimTopicsRegistry, TrustedIssuersRegistry
│   ├── compliance/modular/       ModularCompliance, AbstractModule, TestModule, ExampleMaxHoldersModule
│   ├── compliance/legacy/        BasicCompliance + 8 legacy compliance contracts
│   ├── proxy/                    TREXImplementationAuthority, IAFactory
│   ├── factory/                  TREXFactory, TREXGateway
│   ├── onchainid/                IdentityBase, Identity, ClaimIssuer, ImplementationAuthority, IdFactory, Gateway, Verifier
│   └── mocks/                    TokenUpgradeProbe (TEST-ONLY, never deployed by the scripts)
├── artifacts/                    the TEAL: <Contract>.approval.teal / .clear.teal, .arc56.json, bytecode, source maps
├── tests/                        pytest suite (fixture.py = shared suite fixture)
├── scripts/                      build.py, deploy.py, demo_local.py, trex.py (client toolkit), coverage.py, eth_ref.py
├── deploy-config/                localnet.json, testnet.example.json, mainnet.example.json
├── integration/                  TypeScript client (algokit-utils-ts) - see integration/README.md
└── Docs/                         guides, Mermaid diagrams, PARITY.md
```

## Contracts

| Area | Application | Solidity source | Approval program |
|---|---|---|---|
| Token | `Token` | `token/Token.sol` (+ `TokenProxy`) | 4,830 B (3 pages) |
| Identity registry | `IdentityRegistry`, `IdentityRegistryStorage` | `registry/implementation/*` | 2,052 B / 1,346 B |
| Claim config | `ClaimTopicsRegistry`, `TrustedIssuersRegistry` | `registry/implementation/*` | 802 B / 1,341 B |
| Compliance | `ModularCompliance`, `TestModule`, `ExampleMaxHoldersModule` | `compliance/modular/*`, `modules/*` | 1,901 B / 590 B / 862 B |
| Legacy compliance | `DefaultCompliance`, `CountryRestrictionsCompliance`, `CountryWhitelistingCompliance`, `MaxBalanceCompliance`, `SupplyLimitCompliance`, `ApproveTransferCompliance`, `DayMonthLimitsCompliance`, `ExchangeMonthlyLimitsCompliance` | `compliance/legacy/*` | 0.7–1.5 KB each |
| Upgrades | `TREXImplementationAuthority`, `IAFactory`, `Upgradable` base | `proxy/*` | 2,423 B / 2,823 B |
| Factory | `TREXFactory`, `TREXGateway` | `factory/*` | 3,049 B / 3,086 B |
| ONCHAINID | `Identity`, `ClaimIssuer`, `ImplementationAuthority`, `IdFactory`, `Gateway`, `Verifier` | `onchainid/*` | 3,602 B / 3,726 B / 329 B / 1,847 B / 1,756 B / 1,684 B |

Every program fits in 4 pages (8 KB), so no network needs the extended page limit.

## Calling the contracts (read this before writing a client)

Algorand allows 8 resource references (accounts, apps, assets, boxes) per transaction, and a T-REX transfer touches more:
the token, the registries, the investor's identity, the claim issuer, the compliance and its modules, and their boxes.
Calls are therefore sent as an **atomic group**: the method call plus empty "pad" calls (bare NoOp, accepted by every
contract) that carry the extra references and add opcode budget. The caller pays the inner-transaction fees.
`scripts/trex.py` (Python) and `integration/` (TypeScript) do this automatically:
1. simulate (unnamed resources allowed);
2. place the references within the AVM rules;
3. send with exact fees.

See [Docs/14-transactions.md](Docs/14-transactions.md).

## Documentation

[Docs/README.md](Docs/README.md) lists every page: architecture, transfer paths, compliance, identity and claims, registries, the token
(ARC-20), recovery and admin, upgrades, transactions (references, budget, fees), deployment, Solidity-vs-Algorand
differences, tests and coverage, the local network guide, RWA readiness and parity.

## Licence and provenance

Port of T-REX v4.1.3 (GPL-3.0, Tokeny) and ONCHAINID v2.2.1 (GPL-3.0). The Solidity originals are vendored in
`../Solidity-TREX(3643)/contracts`. All test data (names, references, keys) is dummy data.
