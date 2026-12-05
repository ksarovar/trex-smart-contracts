# 4. ONCHAINID on Aptos

## Keys

| Purpose | Value | Key bytes |
|---------|-------|-----------|
| MANAGEMENT | 1 | `bcs(address)` of an Aptos account (satisfies every purpose, as in ONCHAINID) |
| ACTION | 2 | `bcs(address)` |
| CLAIM | 3 | an **ed25519 public key** (32 bytes) of the claim issuer's signer |

## Claims

```mermaid
sequenceDiagram
    participant K as KYC provider (off-chain)
    participant I as investor wallet
    participant ID as investor Identity object
    participant CI as ClaimIssuer object
    K->>K: digest = identity::claim_digest(identity, topic, data)
    K->>K: sig = ed25519_sign(claim key, digest)
    K-->>I: signature = pubkey (32) || sig (64)
    I->>ID: add_claim(topic, scheme, issuer, signature, data, uri)
    ID->>CI: is_claim_valid: pubkey is a CLAIM key, not revoked, signature verifies
```

* `claim_id = sha3_256(bcs(issuer) || bcs(topic))`. One claim per issuer and topic; re-adding replaces it.
* A claim is invalidated by `remove_claim` (holder), `claim_issuer::revoke_claim` / `revoke_claim_by_signature`
  (issuer), removing the CLAIM key (expired credential), or removing the issuer from the TrustedIssuersRegistry.

## Verification (IdentityRegistry)

```mermaid
flowchart TD
    S["is_verified(wallet)"] --> R{"registered?"}
    R -->|no| F(["false"])
    R -->|yes| T{"required topics?"}
    T -->|none| TR(["true (official behaviour)"])
    T -->|some| L["for each topic: trusted issuers from TIR"]
    L --> V{"identity holds a currently valid claim from one of them?"}
    V -->|no| F
    V -->|yes, for all| TR
```

## execute / approve (ERC-734)

```mermaid
flowchart LR
    E["execute(action)"] --> K{"caller key"}
    K -->|MANAGEMENT| AUTO["auto-approved"]
    K -->|"ACTION and external call"| AUTO
    K -->|other| WAIT["pending"] --> AP["approve(id): MANAGEMENT for self actions, ACTION for external calls"]
    AUTO & AP --> RUN["AddKey / RemoveKey / AddClaim / RemoveClaim, or Call(closure) with the identity's signer"]
```

The `Call` closure is the Move equivalent of the identity contract calling `to.call(data)`. It may not call back
into the `identity` module. A failing action aborts the transaction (no `ExecutionFailed` event).
