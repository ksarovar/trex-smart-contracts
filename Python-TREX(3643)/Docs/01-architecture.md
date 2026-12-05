# 1. Architecture

A **token suite** is six applications: Token (with its Smart ASA), IdentityRegistry (IR), IdentityRegistryStorage
(IRS), ClaimTopicsRegistry (CTR), TrustedIssuersRegistry (TIR) and ModularCompliance (MC). Investors are represented by
**ONCHAINID** applications holding claims signed by trusted **ClaimIssuer** applications. Contracts reference each other
by application id. Wallets are Algorand addresses.

```mermaid
flowchart TB
    subgraph Suite["Token suite (one per security)"]
        T["Token app<br/>T-REX rules, agents, freezes"]
        ASA[("Smart ASA<br/>default-frozen<br/>clawback = Token app")]
        IR["IdentityRegistry<br/>is_verified(wallet)"]
        IRS["IdentityRegistryStorage<br/>wallet → (identity app, country)"]
        CTR["ClaimTopicsRegistry"]
        TIR["TrustedIssuersRegistry"]
        MC["ModularCompliance"]
    end
    subgraph OID["ONCHAINID"]
        ID["Identity app (per investor)<br/>keys + claims (boxes)"]
        CI["ClaimIssuer app<br/>secp256k1 signing keys, revocations"]
    end
    M["Modules (apps)"]
    T -- "clawback transfers" --> ASA
    T -- "is_verified (inner call)" --> IR
    T -- "can_transfer / transferred / created / destroyed" --> MC
    MC --> M
    IR --> IRS
    IR --> CTR
    IR --> TIR
    IR -- "get_claim" --> ID
    IR -- "is_claim_valid" --> CI
```

## Infrastructure

```mermaid
flowchart LR
    IA["TREXImplementationAuthority<br/>(reference)<br/>versions = 6 program digests"]
    F["TREXFactory<br/>sealed programs in boxes<br/>deploy_trex_suite"]
    G["TREXGateway"]
    IAF["IAFactory<br/>(embeds the IA program)"]
    IDF["IdFactory<br/>sealed Identity program"]
    OIA["ImplementationAuthority (ONCHAINID)<br/>Identity program digest"]
    GW["Gateway (ONCHAINID)"]
    G -- owns --> F
    F -- "reads d_TOKEN…d_MC" --> IA
    F -- "create_token_identity" --> IDF
    IA -- "deploy_ia" --> IAF
    IDF -- "reads digest" --> OIA
    GW -- owns --> IDF
```

## Base classes (shared code)

| Base | Used by | Port of |
|---|---|---|
| `Ownable` (`common/roles.py`) | every owned contract (owner in global `owner`) | `OwnableUpgradeable` |
| `AgentRole` | Token, IR, IRS, TREXGateway | `AgentRole` / `Roles` |
| `Upgradable` (`common/authority.py`) | Token, IR, IRS, CTR, TIR, MC | `AbstractProxy` + the six proxies |
| `IdentityBase` | Identity, ClaimIssuer | `Identity` (ERC-734 + ERC-735) |
| `AbstractModule` | TestModule, ExampleMaxHoldersModule | `AbstractModule(Upgradeable)` |
| `BasicCompliance` | 8 legacy compliance contracts | `BasicCompliance` |
| `VerifierBase` | Verifier (or any contract) | `Verifier` |

## State layout

Small scalars live in global state, which other apps can read with `app_global_get_ex`: owner, linked app ids, the
token's asset id, paused, and the IA digests. Everything per-account or unbounded lives in **boxes**: agents, frozen flags,
partial freezes, allowances, registry entries, keys, claims, module bindings and programs. Box storage is paid by the
application account, so the deploy tooling funds every app it creates (see [14-transactions.md](14-transactions.md)).

## Ownership after a factory deployment

| Application | Owner | Agents |
|---|---|---|
| Token, IR, CTR, TIR, MC | `TokenDetails.owner` | Token: `token_agents`; IR: `ir_agents` + the Token app |
| IRS | the TREXFactory (as upstream); `recover_contract_ownership` | the IR (bound) |
| TREXFactory | deployer, or the TREXGateway | — |
| TREX IA, ONCHAINID IA, IdFactory | deployer → configured owner (multisig) | — |
