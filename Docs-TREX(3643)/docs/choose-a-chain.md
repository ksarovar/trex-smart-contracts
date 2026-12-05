---
title: Choose a chain
sidebar_position: 2
custom_edit_url: null
---

# Choose a chain

All four implementations enforce the same T-REX rules. They differ in how the chain stores assets, upgrades code,
verifies signatures and limits a transaction. Those differences matter when you integrate, operate or audit one.

## At a glance

| | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| Folder | `Solidity-TREX(3643)` | `Move-TREX(3643)` | `Cairo-TREX(3643)` | `Python-TREX(3643)` |
| Language | Solidity 0.8.39 (0.8.17 audited build reproducible) | Move 2 | Cairo 2.18, OpenZeppelin Cairo 4.0.1 | Algorand Python (Puya 5.10.1), compiled to TEAL (AVM v11) |
| Code status | official T-REX 4.1.3 / ONCHAINID 2.2.1, vendored and verified unchanged | port: 298 functions, 269 ported, 29 not applicable | port: 287 / 287 mapped | port: 287 / 287 mapped |
| Token asset | ERC-20 contract behind `TokenProxy` | Fungible Asset object; balances in primary stores | Cairo contract with snake_case and camelCase ERC-20 interfaces | ARC-20 Smart ASA: a real ASA, default-frozen, moved only by the token app (clawback) |
| Plain wallet transfers | the token contract is the asset, so every transfer is checked | `primary_fungible_store::transfer` goes through dispatchable hooks with the same checks | every transfer goes through the contract | refused by the network (holdings are frozen); transfers are app calls |
| A suite is | 6 proxies + implementations | objects created by one published package; functions take the object address | 6 contracts deployed from class hashes | 6 applications (app ids) |
| Upgrades | proxies follow the TREXImplementationAuthority | package upgraded in place (`upgrade_policy = "compatible"`) | IA publishes class hashes; `upgrade_to_authority_implementation()` runs `replace_class` | IA publishes program digests; `UpdateApplication` accepted only for the published digest |
| Claim signatures | secp256k1 ECDSA, EIP-191 | ed25519 | secp256k1 ECDSA, EIP-191 (same signer as the EVM) | secp256k1 ECDSA, EIP-191 (same signer as the EVM) |
| Batching | `batch*` functions | `batch*` entry functions | account multicall + `batch*` functions | atomic groups + `batch*` methods |
| Chain limits to know | gas | gas, object model | Cairo steps, felt252 short strings (31 chars) | 8 resource references per transaction, 700 opcode budget per app call, fee pooling for inner transactions |
| Tests | 199 (Hardhat, mocha / chai) | 301 Move unit tests, 88.8 % coverage | 90 snforge tests, 94.9 % line coverage | 92 pytest tests on a real AVM node, 85.4 % line coverage |
| Local network | Hardhat node (chain 31337) | Aptos localnet | starknet-devnet 0.12 | algod DevMode / AlgoKit LocalNet |
| TypeScript client | ethers v6 | @aptos-labs/ts-sdk | starknet.js v10 | @algorandfoundation/algokit-utils v9 |
| Public networks | Sepolia, Ethereum mainnet (through `TREXFactory`) | Aptos testnet, mainnet (multisig owner required) | Starknet Sepolia, mainnet (multisig owner required) | Algorand TestNet, MainNet (multisig owner required) |

## When each one fits

**Solidity · EVM.** Choose it when you need the reference implementation itself: the contracts Tokeny audited, the
broadest tooling, and compatibility with existing ERC-3643 infrastructure (explorers, custodians, transfer agents) on
Ethereum and other EVM chains. The other three ports are measured against it.

**Move · Aptos.** Choose it when wallets must be able to send the token with the standard Aptos transfer function and
still have every T-REX check applied. Dispatchable Fungible Asset hooks make that possible. There are no proxies:
upgrades are package upgrades, and every suite shares the package's code. KYC claim keys are ed25519 keys.

**Cairo · Starknet.** Choose it for a ZK rollup with account abstraction (multicall: register and mint in one
transaction) where the KYC provider wants to reuse its Ethereum signing key: claims use the same keccak256 / EIP-191 /
secp256k1 format as on the EVM.

**Python · Algorand.** Choose it when the token must be a native Algorand Standard Asset that wallets and explorers
display normally, while transfers stay controlled by the token application. Plan for the AVM's per-transaction limits.
The Python toolkit (`scripts/trex.py`) and the TypeScript client handle them for you: they simulate each call, place the
references and send exact fees. Claims use the EVM signature format.

## What is identical everywhere

- The contract set: Token, Identity Registry (+ Storage), Claim Topics Registry, Trusted Issuers Registry, Modular
  Compliance with modules, TREXFactory, TREXGateway, ONCHAINID Identity, ClaimIssuer, IdFactory, Gateway, Verifier.
- The rules: who may call what ([roles](./concepts/roles-and-permissions.md)), when a transfer passes
  ([token lifecycle](./concepts/token-lifecycle.md)), how recovery works ([recovery](./concepts/recovery-and-admin.md)).
- The revert messages: the ports reuse the Solidity strings ([revert messages](./reference/errors.md)).
- The deployment flow: infrastructure first, then one factory call per token suite
  ([factory and gateway](./concepts/factory-and-gateway.md)).
