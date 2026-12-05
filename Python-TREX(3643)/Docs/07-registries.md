# 7. Registries

```mermaid
flowchart LR
    IR["IdentityRegistry (agents)"] -- "IR is an agent of" --> IRS["IdentityRegistryStorage<br/>box per wallet: (identity app, country)"]
    IR -- "get_claim_topics" --> CTR["ClaimTopicsRegistry (≤ 15 topics)"]
    IR -- "get_trusted_issuers_for_claim_topic" --> TIR["TrustedIssuersRegistry (≤ 50 issuers)"]
    IR2["IR of token B"] -- "shared storage" --> IRS
```

`is_verified(wallet)`:
1. The identity is read from the IRS, and 0 means unverified.
2. With no required topics, the wallet is verified.
3. Otherwise each topic needs a trusted issuer (TIR) whose claim exists on the identity (claim id = keccak(issuer, topic)) and that the issuer validates.

| Contract | Owner | Agent |
|---|---|---|
| IdentityRegistry | `set_identity_registry_storage`, `set_claim_topics_registry`, `set_trusted_issuers_registry`, agents | `register_identity`, `batch_register_identity`, `update_identity`, `update_country`, `delete_identity` |
| IdentityRegistryStorage | `bind_identity_registry` (IR becomes agent), `unbind_identity_registry` | `add_identity_to_storage`, `modify_stored_identity`, `modify_stored_investor_country`, `remove_identity_from_storage` |
| ClaimTopicsRegistry | `add_claim_topic`, `remove_claim_topic` | — |
| TrustedIssuersRegistry | `add_trusted_issuer`, `remove_trusted_issuer`, `update_issuer_claim_topics` | — |

Each registered wallet occupies one IRS box (~0.02 ALGO of minimum balance), so keep the IRS app account funded as the
investor base grows.
