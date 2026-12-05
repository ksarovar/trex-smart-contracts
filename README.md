# ERC-3643 (T-REX): Solidity, Move, Cairo and Python

Four projects built on the official **ERC-3643 / T-REX v4.1.3** permissioned-token standard and **ONCHAINID v2.2.1**.

| Folder | Chain / language | What it is | Start here |
|--------|------------------|------------|------------|
| [Solidity-TREX(3643)/](Solidity-TREX(3643)/README.md) | EVM / Solidity | official contracts (vendored, verified unchanged), 199 tests, Sepolia / mainnet deployment through TREXFactory | [README](Solidity-TREX(3643)/README.md) · [Docs](Solidity-TREX(3643)/Docs/README.md) |
| [Move-TREX(3643)/](Move-TREX(3643)/README.md) | Aptos / Move 2 | complete Move port (298 Solidity functions: 269 ported, 29 not applicable, 0 missing), 301 tests, localnet-verified deployment | [README](Move-TREX(3643)/README.md) · [Docs](Move-TREX(3643)/Docs/README.md) |
| [Python-TREX(3643)/](<Python-TREX(3643)/README.md>) | Algorand / Algorand Python (compiled to TEAL) | complete Algorand port (287 public Solidity functions mapped, 0 missing), token as an ARC-20 Smart ASA, 92 tests on a real AVM (85.4 % line coverage from execution traces), local-network-verified deployment with secp256k1 KYC claims | [README](<Python-TREX(3643)/README.md>) · [Docs](<Python-TREX(3643)/Docs/README.md>) |
| [Cairo-TREX(3643)/](Cairo-TREX(3643)/README.md) | Starknet / Cairo 2 | complete Cairo port (287 public Solidity functions mapped, 0 missing, upgrades via `replace_class`), 90 tests (94.9 % line coverage), devnet-verified deployment with secp256k1 KYC claims | [README](Cairo-TREX(3643)/README.md) · [Docs](Cairo-TREX(3643)/Docs/README.md) |

**Developer documentation for all four:** [Docs-TREX(3643)/](<Docs-TREX(3643)/README.md>) is a local Docusaurus site that
combines them: concepts explained once, a cookbook with one tab per chain, each project's guides, an API reference
generated from the compiled contracts, and a parity matrix of every Solidity function across the ports
(`cd "Docs-TREX(3643)" && npm install && npm start`).

```mermaid
flowchart LR
    SPEC["ERC-3643 v4.1.3 + ONCHAINID v2.2.1<br/>(official Solidity)"] --> HH["Solidity-TREX(3643)<br/>test-bed + deployment"]
    SPEC --> MV["Move-TREX(3643)<br/>Move port"]
    SPEC --> CA["Cairo-TREX(3643)<br/>Starknet port"]
    SPEC --> AL["Python-TREX(3643)<br/>Algorand port"]
    HH -->|"behaviour reference: same scenarios, same actors"| MV
    HH -->|"behaviour reference: same scenarios, same actors"| CA
    HH -->|"behaviour reference: same scenarios, same actors"| AL
```

## Guides

| Topic | Hardhat | Aptos | Starknet | Algorand |
|-------|---------|-------|----------|----------|
| Run locally | [Docs/14-local-node-guide.md](Solidity-TREX(3643)/Docs/14-local-node-guide.md) | [Docs/11-localnet-guide.md](Move-TREX(3643)/Docs/11-localnet-guide.md) | [Docs/11-devnet-guide.md](Cairo-TREX(3643)/Docs/11-devnet-guide.md) | [Docs/11-localnet-guide.md](<Python-TREX(3643)/Docs/11-localnet-guide.md>) |
| Deploy to public networks | [README §10](Solidity-TREX(3643)/README.md) · [Docs/13](Solidity-TREX(3643)/Docs/13-production-deployment.md) | [README §6](Move-TREX(3643)/README.md) · [Docs/05](Move-TREX(3643)/Docs/05-deployment.md) | [Docs/05](Cairo-TREX(3643)/Docs/05-deployment.md) | [Docs/05](<Python-TREX(3643)/Docs/05-deployment.md>) |
| Real-world asset readiness | [Docs/15](Solidity-TREX(3643)/Docs/15-rwa-tokenization-blockchain-readiness.md) | [Docs/12](Move-TREX(3643)/Docs/12-rwa-readiness.md) | [Docs/12](Cairo-TREX(3643)/Docs/12-rwa-readiness.md) | [Docs/12](<Python-TREX(3643)/Docs/12-rwa-readiness.md>) |
| Solidity ↔ port | — | [Docs/PARITY.md](Move-TREX(3643)/Docs/PARITY.md) · [Docs/06](Move-TREX(3643)/Docs/06-solidity-vs-move.md) | [Docs/PARITY.md](Cairo-TREX(3643)/Docs/PARITY.md) · [Docs/06](Cairo-TREX(3643)/Docs/06-solidity-vs-cairo.md) | [Docs/PARITY.md](<Python-TREX(3643)/Docs/PARITY.md>) · [Docs/06](<Python-TREX(3643)/Docs/06-solidity-vs-algorand.md>) |
| Upgrades | proxies + IA | — | [Docs/13](Cairo-TREX(3643)/Docs/13-upgrades.md) | [Docs/13](<Python-TREX(3643)/Docs/13-upgrades.md>) |
| TypeScript integration | [integration/](Solidity-TREX(3643)/integration/README.md) (ethers v6) | [integration/](Move-TREX(3643)/integration/README.md) (@aptos-labs/ts-sdk) | [integration/](Cairo-TREX(3643)/integration/README.md) (starknet.js v10) | [integration/](<Python-TREX(3643)/integration/README.md>) (algokit-utils v9) |

## Editor

Recommended VS Code extensions are listed in [.vscode/extensions.json](.vscode/extensions.json): Hardhat Solidity
for `Solidity-TREX(3643)/`, the **Aptos** Move extension for `Move-TREX(3643)/`, and StarkWare's **Cairo** extension for
`Cairo-TREX(3643)/`. The Sui "Move" extension reports false errors on Aptos code. The Cairo extension uses the language
server of the Scarb on your PATH: it must be Scarb 2.18.0 (`Cairo-TREX(3643)/.tool-versions` pins it for asdf:
`asdf install scarb 2.18.0`), otherwise older Scarb versions report false errors on valid code. For `Python-TREX(3643)/`
(Algorand Python) use the **Python** extension with the project's virtualenv, and the AlgoKit **AVM Debugger** to step
through TEAL with the source maps in `artifacts/`.

None of the projects has been audited. Get an independent audit before deploying anything that holds real value.
