# 2. ONCHAINID identity

Each investor has an on-chain identity contract. It holds **keys** (ERC-734) and **claims** (ERC-735).

```mermaid
classDiagram
    class Identity {
        keys : key hash to purposes
        claims : claimId to Claim
        +addKey(key, purpose, type) onlyManager
        +removeKey(key, purpose) onlyManager
        +keyHasPurpose(key, purpose)
        +addClaim(topic, scheme, issuer, signature, data, uri) onlyClaimKey
        +removeClaim(claimId) onlyClaimKey
        +getClaim(claimId)
        +getClaimIdsByTopic(topic)
    }
    class Claim {
        topic
        scheme
        issuer
        signature
        data
        uri
    }
    Identity "1" --> "*" Claim
```

## Key purposes

```mermaid
flowchart LR
    K1["1 MANAGEMENT"] -->|"can do everything, counts as any purpose"| ALL(["all actions"])
    K2["2 ACTION"] --> EX(["execute calls"])
    K3["3 CLAIM"] --> CL(["add / remove claims, sign claims if on a ClaimIssuer"])
```

Key = `keccak256(abi.encode(walletAddress))`. The investor wallet is the MANAGEMENT key of its own identity.

## Claim id

```mermaid
flowchart LR
    I["issuer address"] --> H["keccak256(abi.encode(issuer, topic))"]
    T["topic"] --> H
    H --> CID(["claimId"])
```

One claim per (issuer, topic). Adding again replaces it and emits `ClaimChanged`.

## Adding a claim

```mermaid
flowchart TD
    S["investor calls addClaim"] --> K{"sender has CLAIM or MANAGEMENT key?"}
    K -->|no| R1["revert: Sender does not have claim signer key"]
    K -->|yes| SELF{"issuer == this identity?"}
    SELF -->|yes| STORE["store claim - self-asserted, never trusted"]
    SELF -->|no| V{"issuer.isClaimValid?"}
    V -->|no| R2["revert: invalid claim"]
    V -->|yes| STORE2["store claim, emit ClaimAdded / ClaimChanged"]
```
