# 4. Claim Topics Registry

Lists the claim topics an investor **must** hold (here: `KYC`). Owner-only, at most 15 topics.

```mermaid
classDiagram
    class ClaimTopicsRegistry {
        claimTopics : uint256[]
        +addClaimTopic(topic) onlyOwner
        +removeClaimTopic(topic) onlyOwner
        +getClaimTopics()
    }
```

```mermaid
flowchart TD
    A["addClaimTopic(topic)"] --> O{"caller is owner?"}
    O -->|no| R1["revert: Ownable: caller is not the owner"]
    O -->|yes| L{"already 15 topics?"}
    L -->|yes| R2["revert: cannot require more than 15 topics"]
    L -->|no| D{"topic already listed?"}
    D -->|yes| R3["revert: claimTopic already exists"]
    D -->|no| OK["add, emit ClaimTopicAdded"]
```

## Effect on verification

```mermaid
flowchart LR
    Z["0 required topics"] --> E1(["every REGISTERED wallet is verified"])
    One["KYC required"] --> E2(["needs a valid KYC claim from a trusted issuer"])
    Two["KYC + ACCREDITED required"] --> E3(["needs BOTH claims"])
```
