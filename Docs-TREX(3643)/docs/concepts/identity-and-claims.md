---
title: Identity and claims
sidebar_position: 2
custom_edit_url: null
---

# Identity and claims

T-REX never stores personal data on chain. An investor proves eligibility through an **ONCHAINID**: an identity
contract that holds **keys** (ERC-734) and **claims** (ERC-735). A claim is a statement such as "KYC passed", signed
off chain by a **claim issuer** the token trusts.

## The pieces

| Piece | What it is |
|---|---|
| **Identity** | one per investor (or per issuer, for the token's own ONCHAINID). Holds keys with purposes and the claims about its owner |
| **Key** | a hashed public key or wallet with a purpose: `1` MANAGEMENT (administers the identity), `2` ACTION, `3` CLAIM (signs claims), `4` ENCRYPTION |
| **Claim** | `(topic, scheme, issuer, signature, data, uri)`. `topic` is a number the token requires (for example KYC); `data` is opaque (a hash or reference, never personal data) |
| **ClaimIssuer** | an Identity owned by a KYC provider. Its CLAIM keys sign claims, and it can revoke a claim it issued |
| **Claim id** | `keccak256(abi.encode(issuer, topic))`: one claim per issuer and topic on an identity |

## How a wallet becomes verified

```mermaid
sequenceDiagram
    autonumber
    participant KYC as KYC provider
    participant CI as ClaimIssuer
    participant Inv as Investor
    participant ID as Investor's Identity
    participant Ag as Agent
    participant IR as IdentityRegistry
    KYC->>CI: addKey(signing key, CLAIM)
    Inv->>ID: identity deployed (IdFactory), wallet = MANAGEMENT key
    KYC-->>Inv: signed claim (off chain): sign(identity, topic, data)
    Inv->>ID: addClaim(topic, scheme, issuer, signature, data, uri)
    ID->>CI: isClaimValid(identity, topic, signature, data)?
    Ag->>IR: registerIdentity(wallet, identity, country)
    Note over IR: isVerified(wallet) is now true if every required topic<br/>has a valid claim from a trusted issuer for that topic
```

`isVerified(wallet)` runs on every transfer and mint to the receiver:

1. the wallet is registered in the Identity Registry Storage (it has an identity);
2. for **each** topic in the ClaimTopicsRegistry, the identity holds a claim on that topic from an issuer listed in the
   TrustedIssuersRegistry for that topic;
3. that issuer confirms the claim is valid: the signing key is still a CLAIM key of the issuer, and the claim is not
   revoked.

Revoking a claim (or removing the issuer's signing key, or untrusting the issuer) makes the wallet unverified at once.
The demos of every project show a transfer failing right after a revocation.

## Signatures on each chain

| | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| signing key | secp256k1 (an Ethereum key) | ed25519 | secp256k1 (an Ethereum key) | secp256k1 (an Ethereum key) |
| what is signed | `keccak256(abi.encode(identity, topic, data))`, EIP-191 prefixed | the digest returned by the view `identity::claim_digest(identity, topic, data)`; the claim signature is `public key ‖ ed25519 signature` | same digest as the EVM, with the identity address as a 256-bit integer | same digest as the EVM, with the identity's 32-byte app address |
| key stored as | `keccak256(abi.encode(address))` | the ed25519 public key (key type `2`) | `keccak256(abi.encode(uint256 address))` | `keccak256(abi.encode(address))` of the Ethereum signer |
| the same signer works on | EVM, Starknet, Algorand | Aptos only | EVM, Starknet, Algorand | EVM, Starknet, Algorand |

A KYC provider can therefore use **one** Ethereum signing key for the Solidity, Cairo and Algorand tokens. Aptos needs
a separate ed25519 key.

:::note Topics in the examples
Topics are plain numbers chosen by the token owner. The Solidity test-bed uses `keccak256("KYC")`. The Move, Cairo and
Algorand demos use small integers (`1` = KYC). What matters is that the ClaimTopicsRegistry, the
TrustedIssuersRegistry and the signed claims use the same value.
:::

Per-chain detail: [Solidity: ONCHAINID identity](../solidity/guides/02-onchainid-identity.md) ·
[Solidity: claim issuer and KYC](../solidity/guides/03-claim-issuer-kyc.md) ·
[Move](../move/guides/04-identity-claims.md) · [Cairo](../cairo/guides/04-identity-claims.md) ·
[Python](../python/guides/04-identity-claims.md).
