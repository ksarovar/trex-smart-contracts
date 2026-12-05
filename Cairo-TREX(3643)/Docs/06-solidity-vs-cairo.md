# 6. Solidity vs Cairo

| Solidity / EVM | Cairo / Starknet in this port |
|---|---|
| `msg.sender` | `get_caller_address()` (accounts are contracts: native account abstraction) |
| `uint256` amounts | `u256` |
| `string` | `ByteArray` |
| `bytes` call data | `(selector, calldata: Array<felt252>)` |
| inheritance | components (`component!`, embeddable impls) |
| `Ownable` | OpenZeppelin Cairo `OwnableComponent` (revert `Caller is not the owner`) |
| proxies + `delegatecall` | `AuthorityComponent` + `replace_class_syscall` (see [13-upgrades.md](13-upgrades.md)) |
| `CREATE2` | `deploy_syscall(class_hash, salt, calldata)` |
| `require(cond, "long text")` | `assert(cond, 'short text')`, ≤ 31 chars, `src/errors.cairo` |
| `ecrecover` | `recover_public_key::<Secp256k1Point>` + `public_key_point_to_eth_address` |
| `keccak256` | `compute_keccak_byte_array` + byte reversal (`utils::keccak_be`) |
| `abi.encode` | `utils::abi_encode` (words, bytes, word arrays) |
| try/catch on external call | `call_contract_syscall` returns `Result` (used by `execute`/`approve` and `call_factory`) |
| events | same names and fields, Cairo events with `#[key]` for indexed fields |

## Deliberate differences

| Area | Difference | Reason |
|---|---|---|
| Upgrades | each contract upgrades itself when `upgrade_to_authority_implementation()` is called (anyone may call it). Identities need a management key | Starknet has no `delegatecall` proxies. Class replacement keeps storage |
| Initialisation | constructors instead of `init()` | no proxy, so no separate initialiser transaction or front-running window |
| Module proxies | modules deployed directly | upgrade a module by deploying a new class and swapping it in the compliance |
| ExchangeMonthlyLimits | counter keyed `[exchange][investor]` on write and read | upstream bug (write/read keys differ) |
| Execution value | `execute` has no ETH value | not applicable |
| Hex salts | 64 hex chars | 251-bit addresses |
| Revert texts | shortened where > 31 chars (original in comments) | short-string limit |
| Gateway fees | any token with `transfer_from` | Starknet ERC-20s use snake_case |

Everything else (checks, order of checks, limits such as 25 modules, 15 topics, 50 issuers, 300 IRs per IRS, 101 wallets, events) follows the Solidity code. The full function list is in [PARITY.md](PARITY.md).
