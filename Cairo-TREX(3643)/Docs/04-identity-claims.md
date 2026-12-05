# 4. ONCHAINID on Starknet: identities and claims

Each investor has an **Identity** contract (ERC-734 keys + ERC-735 claims). A KYC provider runs a **ClaimIssuer** (an Identity with revocation). The port keeps ONCHAINID's cryptography byte-for-byte, so an EVM claim-signing service can sign Starknet claims unchanged.

```mermaid
sequenceDiagram
    autonumber
    participant KYC as KYC provider (off-chain signer, secp256k1)
    participant CI as ClaimIssuer
    participant ID as Investor Identity
    participant INV as Investor account
    participant IR as IdentityRegistry
    KYC->>CI: add_key(keccak(abi.encode(signerEthAddress)), 3 CLAIM, 1 ECDSA)
    KYC->>KYC: sig = sign(EIP-191(keccak(abi.encode(identity, topic, data))))
    KYC-->>INV: (topic, data, sig)
    INV->>ID: add_claim(topic, 1, issuer, sig, data, uri)
    ID->>CI: is_claim_valid(identity, topic, sig, data)
    CI-->>ID: recovered signer has CLAIM key and sig not revoked
    IR->>ID: get_claim(...) during is_verified
```

## Keys (ERC-734)

| Purpose | Value | Can |
|---|---|---|
| MANAGEMENT | 1 | add/remove keys, approve executions on the identity itself, everything below |
| ACTION | 2 | approve executions to other contracts |
| CLAIM | 3 | add/remove claims; on a ClaimIssuer: signing key for claims |
| ENCRYPTION | 4 | stored only |

- Key of a Starknet account = `keccak256(abi.encode(address))` with the address as a 32-byte word (`utils::contract_key`).
- Key of an Ethereum signer = `keccak256(abi.encode(ethAddress))` (`utils::eth_key`).
- A MANAGEMENT key satisfies every purpose check, as upstream.

## Claims (ERC-735)

| Item | Value |
|---|---|
| claim id | `keccak256(abi.encode(issuer, topic))`, one claim per (issuer, topic). Adding again updates it (`ClaimChanged`) |
| signed hash | `keccak256(abi.encode(identity, topic, data))` |
| signature | 65 bytes `r ‖ s ‖ v` over `keccak256("\x19Ethereum Signed Message:\n32" ‖ hash)`, `v ∈ {27, 28, 0, 1}` |
| valid when | issuer's `is_claim_valid`: recovered signer is a CLAIM key of the issuer **and** (ClaimIssuer) the signature is not revoked |
| self-issued | `issuer == identity`: stored without a signature check (never trusted by registries unless the identity is a trusted issuer) |

A claim becomes invalid when the issuer revokes it (`revoke_claim` / `revoke_claim_by_signature`), removes the signing key, the holder removes it, or the TIR stops trusting the issuer for that topic.

`scripts/eth_ref.py` contains a standard-library reference signer (`sign_claim`) used by the devnet demo.

## Execute / approve

`execute(to, selector, calldata)` records a request. It runs immediately if the caller holds MANAGEMENT, or ACTION when `to` is another contract. Otherwise a key holder calls `approve(id, true)`. A failing inner call is caught: the request emits `ExecutionFailed`, stays unexecuted and can be retried. Solidity's ETH `value` has no equivalent and is dropped.

## IdFactory and Gateway

| Function | Who | Effect |
|---|---|---|
| `create_identity(wallet, salt)` | owner (or the Gateway) | deploys an Identity (class from the ONCHAINID IA, salt `"OID"+salt`) with `wallet` as management key, links the wallet |
| `create_identity_with_management_keys` | owner | deploys with the factory as temporary manager, adds the keys, removes itself |
| `create_token_identity(token, owner, salt)` | owner or a registered token factory | identity for a token (`"Token"+salt`) |
| `link_wallet` / `unlink_wallet` | a linked wallet | up to 101 wallets per identity; token addresses can never be linked |
| `Gateway.deploy_identity_with_salt(...)` | anyone with an approved signer's signature | digest `keccak256(abi.encode("Authorize ONCHAINID deployment", owner, salt, expiry))`, signer is an Ethereum address, signatures revocable |
| `Gateway.deploy_identity_for_wallet(wallet)` | anyone | salt = hex(wallet) |

## Verifier

`VerifierComponent` (and the stand-alone `Verifier` contract) checks an identity against its own required topics and trusted issuers. Embed it in any contract and call `assert_verified_sender()` for ONCHAINID-gated functions (`onlyVerifiedSender`).
