# 6. Identity Registry and Identity Registry Storage

* **IdentityRegistryStorage (IRS)** stores `wallet → (ONCHAINID, country)`. Only bound Identity Registries
  (its agents) can write.
* **IdentityRegistry (IR)** is used by the Token. Its agents register identities, and `isVerified` decides eligibility.

```mermaid
flowchart LR
    agent(["agent"]) -->|"registerIdentity / updateIdentity / updateCountry / deleteIdentity"| IR["IdentityRegistry"]
    IR -->|"addIdentityToStorage / modify / remove"| IRS["IdentityRegistryStorage"]
    IR --- CTR["ClaimTopicsRegistry"]
    IR --- TIR["TrustedIssuersRegistry"]
    Token["Token"] -->|"isVerified(to)"| IR
```

## isVerified(wallet)

```mermaid
flowchart TD
    S["isVerified(wallet)"] --> R{"wallet registered?"}
    R -->|no| F(["false"])
    R -->|yes| T{"any required topics?"}
    T -->|no| TR(["true"])
    T -->|yes| L["for each required topic"]
    L --> I{"any trusted issuer for this topic?"}
    I -->|no| F
    I -->|yes| C{"identity holds a claim from one of them<br/>and issuer.isClaimValid is true?"}
    C -->|no| F
    C -->|yes| N{"more topics?"}
    N -->|yes| L
    N -->|no| TR
```

## Registration lifecycle

```mermaid
stateDiagram-v2
    [*] --> Unregistered
    Unregistered --> Registered : registerIdentity (agent)
    Registered --> Registered : updateIdentity / updateCountry (agent)
    Registered --> Unregistered : deleteIdentity (agent)
    Registered --> Verified : valid claims for all required topics
    Verified --> Registered : claim removed, revoked or issuer untrusted
    Verified --> Unregistered : deleteIdentity (agent)
```
