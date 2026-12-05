---
title: Toolchain versions
sidebar_position: 4
custom_edit_url: null
---

# Toolchain versions

The exact versions each project was built and tested with. Newer patch versions usually work. Newer major versions of
the compilers have not been tested.

## Standard versions

| Component | Version | Used by |
|---|---|---|
| ERC-3643 / T-REX | 4.1.3 (`@erc3643org/erc-3643`) | all four |
| ONCHAINID | 2.2.1 (`@onchain-id/solidity`) | all four |
| OpenZeppelin Contracts (+ upgradeable) | 4.9.6, the version T-REX 4.1.3 locks | Solidity |

## Solidity · EVM (`Solidity-TREX(3643)`)

| Tool | Version |
|---|---|
| Node.js | 18.18 – 22.x (tested on 20.19). Hardhat 3 needs Node ≥ 22, so the project uses Hardhat 2 |
| Hardhat | 2.29.0 |
| solc | 0.8.39, EVM `osaka` (default); 0.8.17 / `london` reproduces the audited build and is forced for production |
| ethers | 6.17.0 |
| TypeChain | `@typechain/hardhat` 9.1.0, `@typechain/ethers-v6` 0.5.1 |
| solidity-coverage | 0.8.17 |
| Integration | ethers ^6.17.0, tsx, TypeScript |

## Move · Aptos (`Move-TREX(3643)`)

| Tool | Version |
|---|---|
| Aptos CLI | 9.6.0 |
| Move | Move 2 (`AptosFramework`, `rev = "mainnet"`, downloaded on first build) |
| Python | 3.9+ (deployment and demo scripts, standard library only) |
| Integration | @aptos-labs/ts-sdk ^6.3.1 |

## Cairo · Starknet (`Cairo-TREX(3643)`)

| Tool | Version |
|---|---|
| Scarb | 2.18.0 (Cairo 2.18), pinned in `.tool-versions` |
| Starknet Foundry (`snforge`, `sncast`) | 0.64.0 |
| universal-sierra-compiler | 2.11.0 |
| OpenZeppelin Cairo | 4.0.1 (`Ownable`) |
| starknet-devnet | 0.12.0 |
| Python | 3.9+ (scripts, standard library only) |
| Integration | starknet ^10.8.0, ethers ^6.17.0 (claim signing) |

## Python · Algorand (`Python-TREX(3643)`)

| Tool | Version |
|---|---|
| Python | 3.12+ |
| algorand-python | 4.0.0 |
| PuyaPy (compiler) | 5.10.1, AVM v11 programs |
| algokit-utils (Python) | 4.2.3 |
| py-algorand-sdk | 2.12.0 |
| pytest | 9.2.0 |
| Local node | algod 5.1.1 in DevMode, or AlgoKit LocalNet |
| Integration | @algorandfoundation/algokit-utils ^9.2.0, algosdk ^3.8.0, ethers ^6.17.0 (claim signing) |

## This documentation site (`Docs-TREX(3643)`)

| Tool | Version |
|---|---|
| Node.js | ≥ 20 (built with 20.19.5) |
| Docusaurus | 3.10.2 (classic preset, `@docusaurus/theme-mermaid`) |
| Mermaid | 11.17.2 (through the theme) |
| Search | `@easyops-cn/docusaurus-search-local` 0.55.3 (offline index, no external service) |
| React | 19.3.1 |
| TypeScript | 5.9 (config and landing page type-check) |

## Editor extensions

The repository's `.vscode/extensions.json` recommends: Hardhat Solidity (`NomicFoundation.hardhat-solidity`), Aptos
Move (`aptoslabs.move-on-aptos`, **not** the Sui "Move" extension, which reports false errors on Aptos code), Cairo
(`starkware.cairo1`, backed by Scarb 2.18.0), Python (`ms-python.python`) and the AlgoKit AVM debugger
(`algorandfoundation.algokit-avm-vscode-debugger`) for stepping through TEAL with the source maps in `artifacts/`.
