---
title: Architecture
sidebar_position: 1
custom_edit_url: null
---

# Architecture

A T-REX token is not one contract but a **suite** of six, plus identity contracts shared by every token. The same
structure exists on all four chains. Only what "contract" means changes: a proxy on the EVM, an object on Aptos, a
contract instance on Starknet, an application on Algorand.

```mermaid
flowchart TB
    subgraph suite["Token suite (one per token, deployed by the TREXFactory)"]
        T["Token"]
        IR["IdentityRegistry"]
        IRS["IdentityRegistryStorage<br/>(can be shared by several tokens)"]
        CTR["ClaimTopicsRegistry"]
        TIR["TrustedIssuersRegistry"]
        MC["ModularCompliance"]
        MOD["compliance modules"]
    end
    subgraph oid["ONCHAINID (shared)"]
        ID["Identity<br/>(one per investor)"]
        CI["ClaimIssuer<br/>(one per KYC provider)"]
        IDF["IdFactory / Gateway"]
    end
    subgraph infra["Infrastructure (once per network)"]
        IA["TREXImplementationAuthority"]
        F["TREXFactory"]
        GW["TREXGateway"]
        IAF["IAFactory"]
    end
    T -->|"is the receiver verified?"| IR
    T -->|"can this transfer happen?"| MC
    MC --> MOD
    IR --> IRS
    IR --> CTR
    IR --> TIR
    IRS -->|"wallet → identity, country"| ID
    ID -->|"claims signed by"| CI
    TIR -->|"trusts"| CI
    GW --> F
    F -->|"deploys"| suite
    F --> IA
    IAF --> IA
    IDF -->|"deploys"| ID
```

## The suite

| Contract | Holds | Main callers |
|---|---|---|
| **Token** | balances, allowances, frozen wallets and frozen amounts, paused flag, name / symbol / ONCHAINID | investors (transfer), agents (mint, burn, freeze, pause, forced transfer, recovery), owner (configuration) |
| **IdentityRegistry** (IR) | links the token to its storage and claim registries; answers `isVerified(wallet)` | agents (register, update, delete investors), the token |
| **IdentityRegistryStorage** (IRS) | wallet → (identity, country). One IRS can serve several tokens of the same issuer, so an investor registers once | the IRs bound to it |
| **ClaimTopicsRegistry** (CTR) | the claim topics an investor must hold (for example KYC) | owner |
| **TrustedIssuersRegistry** (TIR) | the claim issuers the token trusts, and for which topics | owner |
| **ModularCompliance** (MC) | the list of compliance modules bound to the token | owner, the token (`transferred`, `created`, `destroyed` hooks) |

The ONCHAINID contracts are **not** part of a suite. An investor's identity, and the KYC provider's ClaimIssuer, are
reused by every token that trusts that provider.

## Infrastructure

| Contract | Role |
|---|---|
| **TREXImplementationAuthority** (IA) | versions of the suite contracts. Proxies (EVM), class hashes (Starknet) or program digests (Algorand) follow it. See [Upgrades](./upgrades.md) |
| **TREXFactory** | deploys a full suite in one transaction and wires it together. See [Factory and gateway](./factory-and-gateway.md) |
| **TREXGateway** | access control and fees in front of the factory: approved deployers, public deployments, fee discounts |
| **IAFactory** | deploys a private IA for a token that wants to leave the shared upgrade path |
| **IdFactory / Gateway** | deploy investor identities (ONCHAINID) deterministically; the Gateway lets signers authorise deployments |

## The same structure on each chain

| Concept | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| a suite contract | proxy (`TokenProxy`, …) delegating to an implementation | an object; module functions take its address (`token: address`) | contract instance with its own storage | application with global state and boxes |
| identifying it | address | object address | contract address | app id (its account is the app address) |
| the token's asset | the token contract | a Fungible Asset `Metadata` object | the token contract | an ASA whose manager, reserve, freeze and clawback are the token app |
| code location | implementation contracts | one published package (`trex`) | declared classes | approval / clear programs |
| shared code | one implementation per contract type | the package | one class per contract type | programs stored in the factory, sealed against their digests |

Per-chain detail: the *Architecture* guide of each project ([Solidity](../solidity/guides/00-overview.md),
[Move](../move/guides/01-architecture.md), [Cairo](../cairo/guides/01-architecture.md),
[Python](../python/guides/01-architecture.md)).
