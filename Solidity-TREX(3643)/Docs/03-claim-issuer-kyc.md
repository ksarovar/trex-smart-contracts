# 3. Claim issuer and KYC simulation

The KYC provider runs a `ClaimIssuer` contract (itself an ONCHAINID identity). A claim is valid while it was signed
by one of the issuer's **CLAIM keys** and has **not been revoked**.

## Issuing a KYC claim

```mermaid
sequenceDiagram
    participant K as KYC provider (off-chain)
    participant A as Alice wallet
    participant ID as Alice Identity
    participant CI as ClaimIssuer
    Note over K: dummy data only, e.g. KYC=PASSED ref=TEST-ALICE-0001
    K->>K: hash = keccak256(abi.encode(identity, topic, data))
    K->>K: signature = sign(hash) with CLAIM key
    K-->>A: claim (topic, data, signature)
    A->>ID: addClaim(topic, 1, issuer, signature, data, "")
    ID->>CI: isClaimValid(identity, topic, signature, data)
    CI-->>ID: true
    ID-->>A: ClaimAdded
```

## isClaimValid

```mermaid
flowchart TD
    S["isClaimValid(identity, topic, sig, data)"] --> R["recover signer of eth-signed keccak256(identity, topic, data)"]
    R --> K{"signer is a CLAIM key of the issuer?"}
    K -->|no| F(["false"])
    K -->|yes| RV{"signature revoked?"}
    RV -->|yes| F
    RV -->|no| T(["true"])
```

## Ways a credential stops being valid

```mermaid
flowchart LR
    V(["valid claim"]) -->|"holder: removeClaim"| X1["claim gone"]
    V -->|"issuer: revokeClaim / revokeClaimBySignature"| X2["revoked"]
    V -->|"issuer: removeKey of the signing key"| X3["expired - David"]
    V -->|"admin: removeTrustedIssuer"| X4["issuer no longer trusted"]
    X1 & X2 & X3 & X4 --> NV(["investor NOT verified"])
    NV -->|"new claim signed by a current key"| V
```
