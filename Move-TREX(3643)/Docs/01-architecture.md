# 1. Architecture on Aptos

Every Solidity "contract instance" is an **Aptos object**: an address holding Move resources. The code lives once in
the published package (`trex`); each token suite is a set of objects.

```mermaid
flowchart LR
    subgraph PKG["package trex (published once)"]
        TOKm["token"]
        IRm["identity_registry"]
        IRSm["identity_registry_storage"]
        CTRm["claim_topics_registry"]
        TIRm["trusted_issuers_registry"]
        MCm["modular_compliance"]
        MODS["compliance modules"]
        IDm["identity / claim_issuer"]
        FACm["trex_factory / trex_gateway / id_factory"]
    end
    subgraph SUITE["one token suite = objects"]
        T(("Token object<br/>FA Metadata + state"))
        IR(("IdentityRegistry"))
        IRS(("IdentityRegistryStorage"))
        CTR(("ClaimTopicsRegistry"))
        TIR(("TrustedIssuersRegistry"))
        MC(("ModularCompliance"))
    end
    T -->|"is_verified(to)"| IR
    T -->|"can_transfer / transferred"| MC
    IR --> IRS & CTR & TIR
    IR -->|"has_valid_claim"| ID(("investor ONCHAINID objects"))
    MC -->|"function values"| MODS
```

## Roles

```mermaid
flowchart TB
    O(["owner (multisig on mainnet)"]) -->|"Ownable resource"| ALL["Token, IR, IRS, TIR, CTR, Compliance, factories"]
    O -->|"add_agent / remove_agent"| AG(["agents"])
    AG -->|"mint, burn, freeze, pause, forced transfer, recovery"| T["Token"]
    AG -->|"register / update / delete identities"| IR["IdentityRegistry"]
    T -.->|"token object is itself an IR agent (recovery)"| IR
    IR -.->|"IR object is an agent of its storage"| IRS["IdentityRegistryStorage"]
```

Objects sign as themselves through an `ExtendRef` stored in the object, which replaces "the token contract calls
the registry".

## Module dependency order

```mermaid
flowchart BT
    roles --> identity
    identity --> claim_issuer & identity_registry & verifier & id_factory
    claim_topics_registry & trusted_issuers_registry & identity_registry_storage --> identity_registry
    compliance_ctx --> modular_compliance
    modular_compliance & identity_registry --> token
    token --> modules["compliance modules"]
    modules --> compliance_modules
    token --> trex_factory --> trex_gateway
    id_factory --> id_gateway & trex_factory
```
