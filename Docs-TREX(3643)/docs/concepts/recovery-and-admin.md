---
title: Recovery and administration
sidebar_position: 6
custom_edit_url: null
---

# Recovery and administration

## Wallet recovery

An investor who loses access to a wallet does not lose the tokens. An agent moves them to a new wallet the investor
controls. The safeguard is that the **new wallet must already be a MANAGEMENT key of the investor's own identity**. An
agent therefore cannot use recovery to send tokens to an arbitrary wallet. (Agents can still `forcedTransfer` to any
verified wallet: that is the regulatory power T-REX gives them, and it is logged.)

```mermaid
sequenceDiagram
    autonumber
    participant Inv as Investor (new wallet)
    participant ID as Investor's Identity
    participant Ag as Agent
    participant T as Token
    participant IR as IdentityRegistry
    Inv->>ID: addKey(key(new wallet), MANAGEMENT) via an existing management key
    Ag->>T: recoveryAddress(lost, new, identity)
    T->>ID: keyHasPurpose(key(new wallet), MANAGEMENT)?
    T->>IR: registerIdentity(new, identity, country of lost)
    T->>T: forced transfer of the balance, re-freeze the frozen amount, copy the frozen-wallet flag
    T->>IR: deleteIdentity(lost)
    Note over T: emits RecoverySuccess(lost, new, identity)
```

| Failure | Message |
|---|---|
| the lost wallet holds no tokens | `no tokens to recover` |
| the new wallet is not a MANAGEMENT key of the identity | `Recovery not possible` |
| the caller is not an agent | `AgentRole: caller does not have the Agent role` |

How the new wallet's key is written on each chain:

| Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|
| `keccak256(abi.encode(newWallet))` | the BCS bytes of the new address | `keccak256(abi.encode(uint256(newWallet)))` | `keccak256(32-byte public key of the new wallet)`; the new wallet must also **opt in** to the ASA first |

The [Recover a wallet](../cookbook/recover-a-wallet.mdx) recipe has the calls for each chain.

## Other administration

| Need | What to call | Who |
|---|---|---|
| stop all investor transfers | `pause()` (and `unpause()` to resume) | agent |
| block one wallet completely | `setAddressFrozen(wallet, true)` | agent |
| lock part of a balance (a dispute, a court order) | `freezePartialTokens(wallet, amount)` | agent |
| move tokens without the holder's signature | `forcedTransfer(from, to, amount)` | agent |
| change an investor's country or identity | `updateCountry` / `updateIdentity` on the identity registry | agent of the IR |
| remove an investor | `deleteIdentity(wallet)` on the identity registry | agent of the IR |
| replace the compliance or the identity registry | `setCompliance` / `setIdentityRegistry` on the token | owner |
| change who is in charge | `addAgent` / `removeAgent`, `transferOwnership` | owner |

Per-chain detail: [Solidity](../solidity/guides/10-recovery-and-admin.md) · [Move](../move/guides/09-recovery-and-admin.md) ·
[Cairo](../cairo/guides/09-recovery-and-admin.md) · [Python](../python/guides/09-recovery-and-admin.md).
