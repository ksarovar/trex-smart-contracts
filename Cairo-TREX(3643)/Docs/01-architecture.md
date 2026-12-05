# 1. Architecture

One **token suite** is six contracts: Token, IdentityRegistry (IR), IdentityRegistryStorage (IRS), ClaimTopicsRegistry (CTR), TrustedIssuersRegistry (TIR) and ModularCompliance (MC). Investors are represented by **ONCHAINID** contracts that hold signed claims from trusted **ClaimIssuer** contracts. Shared infrastructure (implementation authority, factories) deploys and upgrades suites.

```mermaid
flowchart TB
    subgraph Suite["Token suite (one per security)"]
        T["Token<br/>balances, freeze, pause, agents"]
        IR["IdentityRegistry<br/>is_verified(wallet)"]
        IRS["IdentityRegistryStorage<br/>wallet → identity, country"]
        CTR["ClaimTopicsRegistry<br/>required topics"]
        TIR["TrustedIssuersRegistry<br/>issuer → topics"]
        MC["ModularCompliance<br/>can_transfer + hooks"]
    end
    subgraph Modules["Compliance modules"]
        M1["TestModule"]
        M2["ExampleMaxHoldersModule"]
    end
    subgraph OID["ONCHAINID"]
        ID["Identity (per investor)<br/>keys + claims"]
        CI["ClaimIssuer (KYC provider)<br/>signing keys, revocations"]
    end
    T -- "is_verified(to)" --> IR
    T -- "can_transfer / transferred / created / destroyed" --> MC
    MC --> M1
    MC --> M2
    IR --> IRS
    IR --> CTR
    IR --> TIR
    IR -- "has_valid_claim(topic, issuers)" --> ID
    ID -- "is_claim_valid(sig, data)" --> CI
```

## Infrastructure

```mermaid
flowchart LR
    IA["TREXImplementationAuthority<br/>(reference)<br/>versions of 6 class hashes"]
    F["TREXFactory<br/>deploy_trex_suite"]
    G["TREXGateway<br/>deployers, fees"]
    IAF["IAFactory<br/>private IAs"]
    IDF["IdFactory<br/>identities, token identities"]
    OIA["ImplementationAuthority (ONCHAINID)<br/>Identity class hash"]
    GW["Gateway (ONCHAINID)<br/>signed identity deployment"]
    G -- owns --> F
    F -- "reads class hashes" --> IA
    F -- "create_token_identity" --> IDF
    IA -- "deploy_ia" --> IAF
    IDF -- "reads class hash" --> OIA
    GW -- owns --> IDF
```

## Components (shared code)

| Component | Used by | Port of |
|---|---|---|
| `OwnableComponent` (OpenZeppelin Cairo) | every owned contract | `OwnableUpgradeable` |
| `AgentRoleComponent` | Token, IR, IRS, TREXGateway | `AgentRole` / `AgentRoleUpgradeable` / `Roles` |
| `AuthorityComponent` | Token, IR, IRS, CTR, TIR, MC (+ test probe) | `AbstractProxy` + the six proxies |
| `IdentityComponent` | Identity, ClaimIssuer | `Identity` (ERC-734 + ERC-735) |
| `AbstractModuleComponent` | TestModule, ExampleMaxHoldersModule | `AbstractModule(Upgradeable)` |
| `BasicComplianceComponent` | 8 legacy compliance contracts | `BasicCompliance` |
| `VerifierComponent` | Verifier (embeddable in any contract) | `Verifier` |

## Ownership after a factory deployment

| Contract | Owner | Agents |
|---|---|---|
| Token, IR, CTR, TIR, MC | `TokenDetails.owner` | Token: `token_agents`; IR: `ir_agents` + the Token |
| IRS | the TREXFactory (as upstream); recover with `recover_contract_ownership` | the IR (bound) |
| TREXFactory | deployer, or the TREXGateway if one is used | — |
| IA, IdFactory, ONCHAINID IA | deployer → configured owner (multisig) | — |
