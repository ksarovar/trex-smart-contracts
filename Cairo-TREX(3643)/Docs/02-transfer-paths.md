# 2. Transfer paths

On Starknet the token balance lives only in the Token contract, so **every** movement goes through one of the entry points below. There is no side door (unlike Aptos' fungible-asset store transfers).

| Path | Caller | Checks | Compliance hook |
|---|---|---|---|
| `transfer(to, amount)` | holder | not paused · sender and receiver not frozen · `amount ≤ free balance` · `IR.is_verified(to)` · `MC.can_transfer` | `transferred` |
| `transfer_from(from, to, amount)` (+ `transferFrom`) | spender | same as transfer + allowance | `transferred` |
| `batch_transfer` | holder | each transfer | each |
| `forced_transfer(from, to, amount)` | agent | `balance ≥ amount` (unfreezes the shortfall) · `IR.is_verified(to)` (compliance and pause are **not** checked) | `transferred` |
| `mint(to, amount)` | agent | `IR.is_verified(to)` · `MC.can_transfer(0, to, amount)` | `created` |
| `burn(from, amount)` | agent | `balance ≥ amount` (unfreezes the shortfall) | `destroyed` |
| `recovery_address(lost, new, id)` | agent | lost wallet has tokens · `new` is a management key of `id` | via forced transfer |

```mermaid
sequenceDiagram
    autonumber
    participant A as Alice (account)
    participant T as Token
    participant IR as IdentityRegistry
    participant ID as Bob's Identity
    participant CI as ClaimIssuer
    participant MC as ModularCompliance
    participant M as Modules
    A->>T: transfer(bob, 100)
    T->>T: not paused, not frozen, free balance ≥ 100
    T->>IR: is_verified(bob)
    loop every required claim topic
        IR->>ID: get_claim(claim_id(issuer, topic))
        IR->>CI: is_claim_valid(identity, topic, sig, data)
        CI-->>IR: signer key has CLAIM purpose and not revoked
    end
    IR-->>T: true
    T->>MC: can_transfer(alice, bob, 100)
    MC->>M: module_check(...) for each module
    M-->>MC: true
    T->>T: move balances
    T->>MC: transferred(alice, bob, 100)
    MC->>M: module_transfer_action(...)
```

## Wallet states

```mermaid
stateDiagram-v2
    [*] --> Unregistered
    Unregistered --> Registered: IR.register_identity (agent)
    Registered --> Verified: valid claim for every required topic
    Verified --> Registered: claim revoked / removed / issuer untrusted / key retired
    Verified --> Frozen: set_address_frozen(true)
    Frozen --> Verified: set_address_frozen(false)
    Registered --> Unregistered: IR.delete_identity
```

- **Receiving** needs *Verified* and not frozen. **Sending** needs only not frozen (an unverified holder can still send to verified wallets).
- Partially frozen tokens (`freeze_partial_tokens`) reduce the free balance. Forced transfers and burns unfreeze only the shortfall.
