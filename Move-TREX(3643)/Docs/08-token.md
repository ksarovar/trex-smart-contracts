# 8. Token reference (`token`)

The token is an Aptos **fungible asset**: the token address is its `Metadata` object, and balances live in each
holder's primary fungible store. It starts **paused**.

## Functions

| Group | Entry functions | Who |
|-------|-----------------|-----|
| ERC-20 | `transfer`, `batch_transfer`, `transfer_from`, `approve`, `increase_allowance`, `decrease_allowance` | investor |
| supply | `mint`, `batch_mint`, `burn`, `batch_burn` | agent |
| control | `pause`, `unpause`, `set_address_frozen`, `batch_set_address_frozen`, `freeze_partial_tokens`, `unfreeze_partial_tokens` (+ batch) | agent |
| enforcement | `forced_transfer`, `batch_forced_transfer`, `recovery_address` | agent |
| configuration | `set_name`, `set_symbol`, `set_onchain_id`, `set_identity_registry`, `set_compliance` | owner |
| views | `balance_of`, `total_supply`, `allowance`, `name`, `symbol`, `decimals`, `onchain_id`, `version`, `identity_registry`, `compliance`, `paused`, `is_frozen`, `get_frozen_tokens`, `can_transfer` | anyone |

## Wallet states

```mermaid
stateDiagram-v2
    [*] --> Active
    Active --> Frozen : set_address_frozen(true)
    Frozen --> Active : set_address_frozen(false)
    Active --> PartiallyFrozen : freeze_partial_tokens(n)
    PartiallyFrozen --> Active : unfreeze_partial_tokens(all)
    note right of Frozen : native FA store flag, blocks wallet transfers too
    note right of PartiallyFrozen : only balance minus frozen is transferable
```

## Mint and burn

```mermaid
flowchart LR
    M["mint(agent, token, to, amount)"] --> M1{"amount > 0?"} -->|yes| M2{"to verified?"} -->|yes| M3{"compliance allows (kind mint)?"} -->|yes| M4["MintRef mint + deposit, compliance.created"]
    B["burn(agent, token, user, amount)"] --> B1{"amount within balance?"} -->|yes| B2["unfreeze shortfall, BurnRef burn, compliance.destroyed"]
```

## Abort codes

| Code | Meaning (Solidity revert string) |
|-----:|-----------------------------------|
| 1 / 2 | Pausable: paused / not paused |
| 3 | invalid argument - zero address |
| 4 | invalid argument - empty string |
| 5 | decimals between 0 and 18 |
| 6 | wallet is frozen |
| 7 | Insufficient Balance |
| 8 | Transfer not possible |
| 9 | sender balance too low |
| 10 | Identity is not verified. |
| 11 | Compliance not followed |
| 12 | cannot burn more than balance |
| 13 | Amount exceeds available balance |
| 14 | Amount should be less than or equal to frozen tokens |
| 15 | no tokens to recover |
| 16 | Recovery not possible |
| 17 / 18 | allowance exceeded / below zero (Solidity: arithmetic panic) |
| 19 | ERC20: approve to the zero address |
| 20 | batch arrays of different length (Solidity: panic) |
| 21 | not a T-REX token |
| 22 / 23 | direct deposit / transfer already in progress (wallet hooks) |
| 24 | zero amount |
