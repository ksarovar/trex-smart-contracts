# 0. Overview

## How the contracts fit together

```mermaid
flowchart LR
    subgraph TREX["ERC-3643 / T-REX suite"]
        T["Token"]
        IR["IdentityRegistry"]
        IRS["IdentityRegistryStorage"]
        CTR["ClaimTopicsRegistry"]
        TIR["TrustedIssuersRegistry"]
        MC["ModularCompliance"]
        MOD["Compliance modules"]
    end
    subgraph OID["ONCHAINID"]
        ID["Investor Identity"]
        CI["ClaimIssuer - KYC provider"]
    end
    IA["TREXImplementationAuthority"]

    T -->|"isVerified(receiver)?"| IR
    T -->|"canTransfer? / hooks"| MC
    MC --> MOD
    IR -->|"wallet to identity + country"| IRS
    IR -->|"which topics are required?"| CTR
    IR -->|"who is trusted per topic?"| TIR
    IR -->|"read claim"| ID
    IR -->|"isClaimValid?"| CI
    CI -.->|"signs claims stored on"| ID
    IA -.->|"logic address for every proxy"| T & IR & IRS & CTR & TIR & MC
```

## Who controls what

```mermaid
flowchart TB
    admin(["admin - owner"])
    agent(["agent"])
    kyc(["kycProvider"])
    inv(["investor wallet"])

    admin -->|"owner of"| Owned["Token, IR, IRS, CTR, TIR, Compliance, IA"]
    admin -->|"adds / removes"| agent
    agent -->|"mint, burn, freeze, pause, forced transfer, recovery"| Token["Token"]
    agent -->|"register, update, delete identities"| IR["IdentityRegistry"]
    kyc -->|"manages keys, revokes claims"| CI["ClaimIssuer"]
    inv -->|"management key of"| ID["own ONCHAINID"]
    inv -->|"transfer, approve"| Token
```

## Test actors

```mermaid
flowchart LR
    A["Alice: registered + valid KYC"] --> V(["verified"])
    B["Bob: registered + valid KYC"] --> V
    C["Charlie: registered, no claim"] --> N(["NOT verified"])
    D["David: claim signed by a retired key"] --> N
    O["outsider: not registered"] --> N
```
