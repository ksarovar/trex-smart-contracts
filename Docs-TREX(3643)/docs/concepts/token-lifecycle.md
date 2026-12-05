---
title: Token lifecycle and transfer rules
sidebar_label: Token lifecycle
sidebar_position: 5
custom_edit_url: null
---

# Token lifecycle and transfer rules

## Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Paused: suite deployed (token starts paused)
    Paused --> Live: agent unpause()
    Live --> Paused: agent pause()
    Live --> Live: mint / transfer / burn / freeze / forced transfer / recovery
    Paused --> Paused: agent mint / burn / forced transfer / recovery, owner configuration
```

A new token is **paused**. The usual order is: configure claim topics and trusted issuers, onboard investors
(identity + claim + registration), unpause, mint.

## When does a transfer pass?

`transfer(to, amount)` and `transferFrom(from, to, amount)` succeed only if **all** of these hold. The revert message is
the same on every chain (Cairo shortens strings longer than 31 characters):

| # | Check | Revert message |
|---|---|---|
| 1 | the token is not paused | `Pausable: paused` |
| 2 | neither the sender nor the receiver wallet is frozen | `wallet is frozen` |
| 3 | `amount` ≤ balance − frozen amount of the sender | `Insufficient Balance` |
| 4 | the receiver is verified (`IdentityRegistry.isVerified(to)`) | `Transfer not possible` |
| 5 | compliance agrees (`ModularCompliance.canTransfer(from, to, amount)`) | `Transfer not possible` |
| 6 | for `transferFrom`: enough allowance | ERC-20 allowance error |

Only the **receiver** must be verified. A holder whose claim was revoked keeps the tokens and can still send them to a
verified wallet, but cannot receive more.

## Agent operations

| Operation | Rule |
|---|---|
| `mint(to, amount)` | receiver verified (`Identity is not verified.`) and compliance agrees for a transfer from the zero address (`Compliance not followed`); then `created` is reported to compliance |
| `burn(from, amount)` | `amount` ≤ balance (`cannot burn more than balance`); frozen tokens are unfrozen for the shortfall; then `destroyed` is reported |
| `forcedTransfer(from, to, amount)` | ignores pause and frozen wallets; `amount` ≤ balance (`sender balance too low`); frozen tokens are unfrozen for the shortfall; the receiver must be verified; compliance is notified with `transferred` but not asked |
| `setAddressFrozen(wallet, bool)` | freezes or unfreezes a whole wallet (sending and receiving) |
| `freezePartialTokens(wallet, amount)` / `unfreezePartialTokens` | locks part of a balance; only `balance − frozen` can be sent |
| `pause()` / `unpause()` | stops or restarts investor transfers |
| `recoveryAddress(lost, new, identity)` | see [Recovery and administration](./recovery-and-admin.md) |

Every operation has a batch version (`batchTransfer`, `batchMint`, `batchForcedTransfer`, `batchSetAddressFrozen`, …)
that applies the same rule to each element.

## Chain-specific behaviour

| | Notes |
|---|---|
| **Solidity · EVM** | the reference behaviour above. `decimals` is chosen at deployment (0 to 18). |
| **Move · Aptos** | balances are Fungible Asset primary stores. The token's withdraw and deposit hooks run checks 1 to 5 on **plain** wallet transfers (`primary_fungible_store::transfer`), so wallets need no special support. Amounts are `u64`. |
| **Cairo · Starknet** | amounts are `u256`; both snake_case (`balance_of`) and camelCase (`balanceOf`) ERC-20 entry points exist. Multicall lets an agent register an investor and mint in one transaction. |
| **Python · Algorand** | balances are holdings of the token's ASA. A wallet must **opt in** to the ASA before it can receive. Holdings are frozen by default, so a direct ASA transfer is rejected by the network. Transfers are application calls, and the app moves the asset with clawback. The token app must be funded (about 0.2 ALGO) and `bootstrap()` creates the ASA. Amounts are `uint64`. |

Per-chain detail: *Token* guides ([Solidity](../solidity/guides/07-token.md), [Move](../move/guides/08-token.md),
[Cairo](../cairo/guides/08-token.md), [Python](../python/guides/08-token.md)) and *Transfer paths*
([Move](../move/guides/02-transfer-paths.md), [Cairo](../cairo/guides/02-transfer-paths.md),
[Python](../python/guides/02-transfer-paths.md)).
