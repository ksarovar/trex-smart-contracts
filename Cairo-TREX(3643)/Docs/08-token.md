# 8. Token

| Group | Functions | Who |
|---|---|---|
| ERC-20 | `name`, `symbol`, `decimals`, `total_supply`, `balance_of`, `allowance`, `transfer`, `transfer_from`, `approve`, `increase_allowance`, `decrease_allowance` (+ camelCase `totalSupply`, `balanceOf`, `transferFrom`) | anyone / holder |
| Info | `onchain_id`, `version` ("4.1.3"), `identity_registry`, `compliance`, `paused`, `is_frozen`, `get_frozen_tokens` | anyone |
| Owner | `set_name`, `set_symbol`, `set_onchain_id`, `set_identity_registry`, `set_compliance`, `add_agent`, `remove_agent`, `transfer_ownership`, `renounce_ownership` | owner |
| Agent | `pause`, `unpause`, `mint`, `burn`, `forced_transfer`, `set_address_frozen`, `freeze_partial_tokens`, `unfreeze_partial_tokens`, `recovery_address` + `batch_*` versions | agents |
| Batch (holder) | `batch_transfer` | holder |
| Proxy | `get_implementation_authority`, `set_implementation_authority` (current IA only), `upgrade_to_authority_implementation` | — |

The token is **paused after deployment** (as upstream). An agent calls `unpause` once the suite is configured.

```mermaid
flowchart LR
    B["balance"] --> F["frozen part<br/>freeze_partial_tokens"]
    B --> FR["free balance = balance − frozen<br/>(spendable by transfer / transfer_from)"]
    W["wallet frozen flag<br/>set_address_frozen"] -.blocks sending and receiving.-> FR
```

## Revert reasons (`src/errors.cairo`)

| Reason | When |
|---|---|
| `Pausable: paused` / `Pausable: not paused` | transfer while paused / unpause when not paused |
| `wallet is frozen` | sender or receiver frozen |
| `Insufficient Balance` | amount > free balance |
| `Transfer not possible` | receiver not verified or compliance refuses |
| `Identity is not verified.` | mint to an unverified wallet |
| `Compliance not followed` | mint refused by compliance |
| `cannot burn more than balance` · `sender balance too low` | burn / forced transfer above balance |
| `Amount exceeds available bal` · `Amount > frozen tokens` | freeze above free balance / unfreeze above frozen |
| `no tokens to recover` · `Recovery not possible` | recovery checks |
| `ERC20: insufficient allowance` · `ERC20: allowance below zero` · `ERC20: approve to 0 address` | allowances |
| `AgentRole: caller not Agent` · `Caller is not the owner` | access |
| `array lengths differ` · `invalid argument - empty string` · `decimals between 0 and 18` | input checks |
