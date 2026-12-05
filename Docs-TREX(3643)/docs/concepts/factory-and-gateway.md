---
title: Factory and gateway
sidebar_position: 8
custom_edit_url: null
---

# Factory and gateway

Deploying a suite by hand means six contracts and a dozen wiring calls. The **TREXFactory** does it in one
transaction, and the **TREXGateway** decides who may use the factory.

## Deployment order on every chain

```mermaid
flowchart LR
    A["1. infrastructure<br/>(once per network)"] --> B["2. KYC provider's<br/>ClaimIssuer"] --> C["3. one factory call<br/>per token suite"] --> D["4. onboard investors,<br/>unpause, mint"]
```

1. **Infrastructure:** implementation authority (EVM, Starknet, Algorand), IdFactory (+ Gateway), TREXFactory,
   TREXGateway, IAFactory. On Aptos: publish the package and create the factories.
2. **ClaimIssuer:** your KYC provider deploys its own and adds its claim-signing key.
3. **Suite:** `deployTREXSuite(salt, tokenDetails, claimDetails)` on the factory (owner only), or
   `deployTREXSuite(tokenDetails, claimDetails)` on the gateway (approved deployers, or anyone when public
   deployments are on, optionally for a fee).
4. **Operations:** register investors, unpause, mint.

## What the factory does

- deploys the Token, IdentityRegistry, IdentityRegistryStorage (or reuses `tokenDetails.irs`), ClaimTopicsRegistry,
  TrustedIssuersRegistry and ModularCompliance;
- creates the token's own ONCHAINID through the IdFactory unless `tokenDetails.ONCHAINID` is given;
- adds the claim topics and trusted issuers, binds the compliance and adds the modules (then runs
  `complianceSettings` calls on them);
- appoints the IR and token agents and transfers ownership of everything to `tokenDetails.owner`;
- records the token under its salt (`getToken(salt)`), so the same salt cannot be used twice.

## The input

| `TokenDetails` field | Meaning |
|---|---|
| `owner` | final owner of every suite contract |
| `name`, `symbol`, `decimals` | token metadata |
| `irs` | existing IdentityRegistryStorage to share (zero = deploy a new one) |
| `ONCHAINID` | existing token identity (zero = create one) |
| `irAgents`, `tokenAgents` | agents of the identity registry and of the token (max 5 each) |
| `complianceModules`, `complianceSettings` | modules to add and configuration calls to run on them (max 30 together) |

| `ClaimDetails` field | Meaning |
|---|---|
| `claimTopics` | topics every investor must hold (max 5) |
| `issuers` | trusted claim issuers (max 5) |
| `issuerClaims` | for each issuer, the topics it is trusted for |

## Per chain

| | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| factory call | `deployTREXSuite(string salt, TokenDetails, ClaimDetails)` | `trex_factory::deploy_trex_suite(caller, factory, salt, owner, name, …, issuer_claims)` (flattened arguments) or `deploy_suite` from Move code | `deploy_trex_suite(salt: ByteArray, TokenDetails, ClaimDetails)` | `deploy_trex_suite(salt, TokenDetails, ClaimDetails) → token app id` |
| gateway call | `deployTREXSuite(TokenDetails, ClaimDetails)` | `trex_gateway::deploy_trex_suite(caller, gateway, owner, …)` | `deploy_trex_suite(TokenDetails, ClaimDetails)` | `deploy_trex_suite(TokenDetails, ClaimDetails) → token app id` |
| deterministic addresses | CREATE2 proxies | named objects from the salt | `deploy_syscall` with the salt | apps get the next ids; the factory maps salt → token |
| funding | gas only | gas only | fees only | the factory and IdFactory pay the minimum balances of what they create: keep them funded |

The [Deploy a suite](../cookbook/deploy-a-suite.mdx) recipe shows the commands. Each project's deployment guide covers
the safety gates for public networks: [Solidity](../solidity/guides/13-production-deployment.md) ·
[Move](../move/guides/05-deployment.md) · [Cairo](../cairo/guides/05-deployment.md) · [Python](../python/guides/05-deployment.md).
