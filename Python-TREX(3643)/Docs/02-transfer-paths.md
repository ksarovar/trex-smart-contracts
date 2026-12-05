# 2. Transfer paths

The token is an ASA created with `default_frozen = true`. Every holding is frozen at the protocol level, and the token
application is the asset's clawback, so **the only way units move is a clawback issued by the token app** after its
checks. A direct `axfer` between wallets is refused by the network (`asset … frozen`), and holders cannot unfreeze
themselves (the freeze address is the app).

| Path | Caller | Checks | Compliance hook |
|---|---|---|---|
| `transfer(to, amount)` / ARC-20 `asset_transfer` by the holder | holder | not paused · sender and receiver not frozen · amount ≤ free balance · `IR.is_verified(to)` · `MC.can_transfer` · receiver opted in | `transferred` |
| `transfer_from(from, to, amount)` | spender | same + allowance | `transferred` |
| `batch_transfer` | holder | each | each |
| `forced_transfer` / ARC-20 `asset_transfer` by an agent | agent | balance ≥ amount (unfreezes the shortfall) · `IR.is_verified(to)` | `transferred` |
| `mint` / ARC-20 `asset_transfer` from the reserve | agent | `IR.is_verified(to)` · `MC.can_transfer(zero, to, amount)` | `created` |
| `burn` / ARC-20 `asset_transfer` to the reserve | agent | balance ≥ amount (unfreezes the shortfall) | `destroyed` |
| `recovery_address` | agent | lost wallet has tokens · new wallet is a management key of the identity | via forced transfer |

```mermaid
sequenceDiagram
    autonumber
    participant A as Alice (wallet)
    participant T as Token app
    participant IR as IdentityRegistry
    participant ID as Bob's Identity
    participant CI as ClaimIssuer
    participant MC as ModularCompliance
    participant ASA as Smart ASA
    A->>T: transfer(bob, 100)  [group: call + pad calls]
    T->>IR: is_verified(bob)
    IR->>ID: get_claim(keccak(issuer, KYC))
    IR->>CI: is_claim_valid(identity, KYC, sig, data)
    CI-->>IR: secp256k1 signer is a CLAIM key, not revoked
    T->>MC: can_transfer(alice, bob, 100)
    T->>ASA: clawback 100 from Alice to Bob (inner axfer)
    T->>MC: transferred(alice, bob, 100)
```

## Opt-in

Algorand accounts must opt in to an ASA before they can hold it. Investors opt in once (0.1 ALGO minimum balance,
returned when they opt out). Mints and transfers to a wallet that has not opted in fail with
`receiver has not opted in to the asset`.

## Supply

Unissued units sit in the token app account (the ASA reserve). `total_supply()` = ASA total − reserve balance (the
circulating supply, ARC-20 `get_circulating_supply`). Mint moves units out of the reserve and burn moves them back in.
