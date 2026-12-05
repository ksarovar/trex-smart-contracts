# 7. Registries

```mermaid
flowchart LR
    IR["IdentityRegistry<br/>agents: register / update / delete"]
    IRS["IdentityRegistryStorage<br/>wallet → (identity, country)<br/>≤ 300 bound IRs"]
    CTR["ClaimTopicsRegistry<br/>≤ 15 topics"]
    TIR["TrustedIssuersRegistry<br/>≤ 50 issuers, ≤ 15 topics each"]
    IR -- "write (IR is an IRS agent)" --> IRS
    IR -- "required topics" --> CTR
    IR -- "issuers for topic" --> TIR
    IR2["IdentityRegistry of token B"] -- "shared storage" --> IRS
```

## `is_verified(wallet)`

1. Wallet must have an identity in the IRS.
2. No required topics → verified.
3. For each required topic: at least one TIR issuer for that topic must have a valid claim on the identity (claim id `keccak(issuer, topic)` exists, issuer's `is_claim_valid` returns true; a reverting issuer counts as invalid).

## Functions and roles

| Contract | Owner | Agent |
|---|---|---|
| IdentityRegistry | `set_identity_registry_storage`, `set_claim_topics_registry`, `set_trusted_issuers_registry`, agents | `register_identity`, `batch_register_identity`, `update_identity`, `update_country`, `delete_identity` |
| IdentityRegistryStorage | `bind_identity_registry` (adds the IR as agent), `unbind_identity_registry` | (bound IRs) `add_identity_to_storage`, `modify_stored_identity`, `modify_stored_investor_country`, `remove_identity_from_storage` |
| ClaimTopicsRegistry | `add_claim_topic`, `remove_claim_topic` | — |
| TrustedIssuersRegistry | `add_trusted_issuer`, `remove_trusted_issuer`, `update_issuer_claim_topics` | — |

Views: `identity`, `investor_country`, `contains`, `is_verified`, `identity_storage`, `topics_registry`, `issuers_registry`, `linked_identity_registries`, `stored_identity`, `stored_investor_country`, `get_claim_topics`, `get_trusted_issuers`, `get_trusted_issuers_for_claim_topic`, `is_trusted_issuer`, `get_trusted_issuer_claim_topics`, `has_claim_topic`.

Sharing one IRS between several tokens means an investor is registered once for all of them (`TokenDetails.irs`).
