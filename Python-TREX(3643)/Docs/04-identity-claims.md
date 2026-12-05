# 4. ONCHAINID on Algorand

Each investor has an **Identity** application (ERC-734 keys + ERC-735 claims in boxes). A KYC provider runs a
**ClaimIssuer** (an Identity with revocation). The claim cryptography is ONCHAINID's own, so EVM signing services work
unchanged.

```mermaid
sequenceDiagram
    autonumber
    participant KYC as KYC provider (secp256k1 signer)
    participant CI as ClaimIssuer app
    participant ID as Investor Identity app
    participant INV as Investor wallet
    KYC->>CI: add_key(keccak(abi.encode(ethAddress)), 3 CLAIM, 1 ECDSA)
    KYC->>KYC: sig = sign(EIP-191(keccak(abi.encode(identityAppAddress, topic, data))))
    KYC-->>INV: (topic, data, sig)
    INV->>ID: add_claim(topic, 1, issuerAppId, sig, data, uri)
    ID->>CI: is_claim_valid(identityAppId, topic, sig, data)  [ecdsa_pk_recover]
```

| Item | Value |
|---|---|
| key of an Algorand wallet / app | keccak256(abi.encode(32-byte public key)) |
| key of an Ethereum signer | keccak256(abi.encode(address)) |
| claim issuer | referenced by application id |
| claim id | keccak256(abi.encode(issuerAppAddress, topic)) |
| signed hash | keccak256(abi.encode(identityAppAddress, topic, data)), EIP-191 prefixed |
| signature | 65 bytes r ‖ s ‖ v, recovered with `ecdsa_pk_recover` (~2,200 opcodes: send with pad calls) |
| revocation key | sha256(signature) |

## Keys and execute/approve

MANAGEMENT (1) satisfies every purpose; ACTION (2) approves calls to other apps; CLAIM (3) manages claims.
`execute(to_app, app_args)` stores a request and runs it at once for a MANAGEMENT key, or for an ACTION key when the
target is another app. Requests targeting the identity itself (`add_key`, `remove_key`, `add_claim`, `remove_claim`) are
applied internally, because an app cannot call itself. A failing inner call aborts the approval: there is no
`ExecutionFailed`, and the request stays pending and can be retried.

## Deployment of identities

Box storage needs a funded app account. So an Identity is created with its initial management key in global state, then
funded, then `initialize()` writes the key box. `IdFactory` does all three atomically and pays the funding (0.5 ALGO per
identity, from its own balance). It deploys from an Identity program uploaded into a box and **sealed** against the
ONCHAINID ImplementationAuthority's digest. Salts are uniqueness keys only: application ids are sequential, so there is
no CREATE2-style address derivation.

## Gateway and Verifier

`Gateway.deploy_identity_with_salt(owner, salt, expiry, sig)` checks an approved Ethereum signer's EIP-191 signature over
`keccak256(abi.encode("Authorize ONCHAINID deployment", owner, salt, expiry))`. Expiry is compared with the block
timestamp, and 0 means it never expires. Signers are approved after deployment. `Verifier` / `VerifierBase` verify an
identity against their own topics and issuers. `assert_verified_sender()` checks the calling identity app.
