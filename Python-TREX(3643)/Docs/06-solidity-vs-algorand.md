# 6. Solidity vs Algorand

| Solidity / EVM | Algorand in this port |
|---|---|
| contract | application (Algorand Python class → TEAL approval/clear programs + ARC-56 spec) |
| address of a contract | application id; its account address is used where an address is hashed (claims) |
| `msg.sender` | `Txn.sender`; for app-to-app calls `Global.caller_application_id` |
| ERC-20 balances | ARC-20 Smart ASA holdings, moved by clawback |
| `uint256` amounts | `uint64` (ASA amounts); claim topics stay `uint256` |
| mappings | boxes (`BoxMap`); scalars in global state |
| inheritance | Python class inheritance of contracts |
| proxies + `delegatecall` | `UpdateApplication` gated by the implementation authority's program digest ([13](13-upgrades.md)) |
| `CREATE2` | inner `ApplicationCall` creation from sealed programs; salts are uniqueness keys |
| `ecrecover` | `ecdsa_pk_recover` (secp256k1) + keccak256 |
| re-entrancy | impossible on Algorand: an app on the call stack cannot be called again |
| try/catch | none: a failing inner transaction aborts the whole group |
| `require(cond, "msg")` | `assert cond, "msg"`; messages are in the ARC-56 `sourceInfo` (pc → message) |
| gas | opcode budget (700 per app call, pooled across the group) + fees per (inner) transaction |

## Deliberate differences

| Area | Difference | Reason |
|---|---|---|
| Token | ASA name/unit immutable; `set_name`/`set_symbol` update the T-REX metadata only | ASA parameters other than roles cannot change |
| Opt-in | receivers must opt in to the ASA | Algorand asset model |
| Upgrades | each contract installs the IA's program with `UpdateApplication` (anyone may submit it; storage kept); identities need a management key | no delegatecall proxies |
| Initialisation | `create(...)` instead of `init(...)`; identities also `initialize()` after funding | boxes need a funded account |
| `ApproveTransfer.approveAndTransfer` | not available; use one atomic group `[approve_transfer, transfer_from]` | no re-entrancy |
| Legacy compliance agent exemptions | inside transfers only agents registered on the compliance count | the token cannot be re-entered |
| Private IAs | the reference passes its version to the IAFactory (`deploy_ia(token, version, contracts)`, `init_from_factory`) | no re-entrancy |
| `execute` | targets app ids with raw app args; failure reverts the approval (no `ExecutionFailed`) | no try/catch |
| Gateway fees | paid by the preceding group transaction (ASA or ALGO) | no allowances |
| ONCHAINID Gateway | signers approved after deployment | box storage needs funding |
| ExchangeMonthlyLimits | counter keyed `[exchange][investor]` on write and read | upstream bug |

Everything else follows the Solidity code: checks and their order, limits (25 modules, 15 topics, 50 issuers, 300 IRs per
IRS, 101 wallets, 5 agents/issuers/topics at deployment), events (ARC-28 `arc4.emit`) and revert messages.
