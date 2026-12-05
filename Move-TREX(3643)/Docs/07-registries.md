# 7. Registries

Four objects decide who may hold the token. Same limits and behaviour as the Solidity registries.

```mermaid
flowchart LR
    CTR["ClaimTopicsRegistry<br/>required topics, max 15"] --> IR
    TIR["TrustedIssuersRegistry<br/>issuer to topics, max 50 issuers, 1-15 topics each"] --> IR
    IRS["IdentityRegistryStorage<br/>wallet to (ONCHAINID, country)<br/>max 300 bound registries"] --> IR
    IR["IdentityRegistry<br/>is_verified, register / update / delete"] --> T["Token"]
```

## Claim topics registry (`claim_topics_registry`)

| Function | Who | Notes |
|----------|-----|-------|
| `create` / `create_registry` | anyone | creator / given owner becomes owner |
| `add_claim_topic(registry, topic)` | owner | abort 1 at 15 topics, 2 if duplicate |
| `remove_claim_topic(registry, topic)` | owner | no-op if absent (as in Solidity) |
| `get_claim_topics(registry)` | view | `vector<u256>` |

## Trusted issuers registry (`trusted_issuers_registry`)

| Function | Who | Notes |
|----------|-----|-------|
| `add_trusted_issuer(registry, issuer, topics)` | owner | aborts: 1 zero, 2 exists, 3 empty topics, 4 >15 topics, 5 >50 issuers |
| `remove_trusted_issuer` | owner | 6 if not trusted |
| `update_issuer_claim_topics` | owner | replaces the topic list |
| `get_trusted_issuers`, `get_trusted_issuers_for_claim_topic`, `is_trusted_issuer`, `get_trusted_issuer_claim_topics`, `has_claim_topic` | view | |

## Identity registry storage (`identity_registry_storage`)

```mermaid
stateDiagram-v2
    [*] --> Unstored
    Unstored --> Stored : add_identity_to_storage (agent = bound IR)
    Stored --> Stored : modify_stored_identity / modify_stored_investor_country
    Stored --> Unstored : remove_identity_from_storage
```

`bind_identity_registry` (owner) makes an IR an agent of the storage. Several tokens can share one storage, so an
investor is onboarded once for all of them.

## Identity registry (`identity_registry`)

| Function | Who |
|----------|-----|
| `register_identity`, `batch_register_identity`, `update_identity`, `update_country`, `delete_identity` | agent (the token object is also an agent, for recovery) |
| `set_identity_registry_storage`, `set_claim_topics_registry`, `set_trusted_issuers_registry` | owner |
| `is_verified`, `identity`, `investor_country`, `contains`, `issuers_registry`, `topics_registry`, `identity_storage` | view |

```mermaid
flowchart TD
    V["is_verified(registry, wallet)"] --> A{"stored identity?"}
    A -->|no| F(["false"])
    A -->|yes| B{"required topics?"}
    B -->|none| T(["true"])
    B -->|some| C{"for every topic: a trusted issuer exists and the identity holds a currently valid claim from one?"}
    C -->|yes| T
    C -->|no| F
```

A registered address that isn't an ONCHAINID simply returns `false`; the Solidity version reverts instead.
