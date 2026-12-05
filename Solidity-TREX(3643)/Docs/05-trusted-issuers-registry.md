# 5. Trusted Issuers Registry

Says **which ClaimIssuer contracts are trusted for which topics**. Owner-only. At most 50 issuers, each with 1 to
15 topics.

```mermaid
classDiagram
    class TrustedIssuersRegistry {
        +addTrustedIssuer(issuer, topics) onlyOwner
        +removeTrustedIssuer(issuer) onlyOwner
        +updateIssuerClaimTopics(issuer, topics) onlyOwner
        +getTrustedIssuers()
        +getTrustedIssuersForClaimTopic(topic)
        +isTrustedIssuer(issuer)
        +hasClaimTopic(issuer, topic)
    }
```

```mermaid
flowchart LR
    TIR["TrustedIssuersRegistry"]
    TIR --> CI1["KYC ClaimIssuer: topics KYC"]
    TIR -. "not listed" .-> CI2["attacker ClaimIssuer"]
    CI1 -->|"claims count"| OK(["verification possible"])
    CI2 -->|"claims ignored"| NO(["never verified"])
```

## Admin changes

```mermaid
sequenceDiagram
    participant Ad as admin
    participant TIR as TrustedIssuersRegistry
    participant IR as IdentityRegistry
    Ad->>TIR: addTrustedIssuer(newIssuer, [KYC])
    Note over IR: holders of newIssuer claims become verified
    Ad->>TIR: removeTrustedIssuer(oldIssuer)
    Note over IR: holders of oldIssuer claims lose verification
    Ad->>TIR: updateIssuerClaimTopics(issuer, [KYC, ACCREDITED])
```
