# 8. Token (ARC-20 Smart ASA)

| Group | Methods | Who |
|---|---|---|
| ERC-20 style | `name`, `symbol`, `decimals`, `total_supply`, `balance_of`, `allowance`, `transfer`, `transfer_from`, `approve`, `increase_allowance`, `decrease_allowance` | anyone / holder |
| ARC-20 | `asset_transfer`, `asset_freeze` (= pause), `account_freeze` (= wallet freeze), `get_asset_is_frozen`, `get_account_is_frozen`, `get_circulating_supply`, `get_optin_min_balance`, `get_asset_config` | holder / agents / anyone |
| Info | `onchain_id`, `version`, `identity_registry`, `compliance`, `paused`, `is_frozen`, `get_frozen_tokens`, `asset_id` | anyone |
| Owner | `bootstrap` (creates the ASA, once), `set_name`, `set_symbol`, `set_onchain_id`, `set_identity_registry`, `set_compliance`, `add_agent`, `remove_agent`, `transfer_ownership`, `renounce_ownership` | owner |
| Agent | `pause`, `unpause`, `mint`, `burn`, `forced_transfer`, `set_address_frozen`, `freeze_partial_tokens`, `unfreeze_partial_tokens`, `recovery_address` + `batch_*` | agents |
| Upgrade | `get_implementation_authority`, `set_implementation_authority` (current IA only), `upgrade_to_authority_implementation` (UpdateApplication) | — |

The token starts **paused** (as upstream). The ASA: total 2⁶⁴−1, decimals = token decimals, default frozen, manager /
reserve / freeze / clawback = the token app, unit name = symbol (≤ 8 bytes), name = token name (≤ 32 bytes).

## Revert reasons (`smart_contracts/common/errors.py`)

| Reason | When |
|---|---|
| `Pausable: paused` / `Pausable: not paused` | transfer while paused / unpause when not paused |
| `wallet is frozen` | sender or receiver frozen |
| `Insufficient Balance` | amount > free balance |
| `Transfer not possible` | receiver not verified or compliance refuses |
| `Identity is not verified.` · `Compliance not followed` | mint checks |
| `receiver has not opted in to the asset` | receiver never opted in to the ASA |
| `cannot burn more than balance` · `sender balance too low` | burn / forced transfer above balance |
| `Amount exceeds available balance` · `Amount should be less than or equal to frozen tokens` | partial freeze |
| `no tokens to recover` · `Recovery not possible` | recovery |
| `ERC20: insufficient allowance` · `ERC20: decreased allowance below zero` | allowances |
| `AgentRole: caller does not have the Agent role` · `Ownable: caller is not the owner` | access |
