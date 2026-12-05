# 6. Solidity → Move: concepts and deliberate differences

## Concept mapping

| Solidity / EVM | Aptos Move (this package) |
|----------------|---------------------------|
| contract instance | object (address with resources) |
| proxy + implementation authority | package upgrade in place (`upgrade_policy = "compatible"`) |
| `msg.sender` | `&signer` argument |
| contract calling another as itself | object signer from a stored `ExtendRef` |
| ERC-20 balances | Fungible Asset primary stores |
| `onlyOwner` / `onlyAgent` | `roles::assert_owner` / `roles::assert_agent` |
| `onlyComplianceCall` | `ComplianceCall` witness (package-only constructor) |
| module address in compliance | `ModuleDescriptor` of function values |
| `callModuleFunction(bytes)` | module config entry functions + `assert_module_admin` |
| CREATE2 | named objects (`object::create_named_object`), with `predict_*` / `named_address` views |
| `keccak256(abi.encode(...))` | `sha3_256(bcs(...))` |
| ECDSA `ecrecover` | ed25519 with the public key attached to the signature |
| `revert("message")` | `abort E_CODE` (codes documented next to each revert string) |
| `uint256` amounts | `u64` (FA amounts); claim topics stay `u256` |
| events with indexed fields | `#[event]` structs (each includes the object address) |

## Behaviour differences (all deliberate, all tested)

| Area | Solidity | Move | Why |
|------|----------|------|-----|
| Wallet transfers | only `token.transfer` exists | `primary_fungible_store::transfer` also works, with the same checks | Aptos wallets use the FA standard |
| Direct deposits | n/a | rejected unless completing a hooked withdraw | prevents bypassing compliance |
| `ExchangeMonthlyLimits` | 30-day counter never accumulates (swapped arguments) | counter works | bug fix, documented |
| `isVerified` on a non-ONCHAINID address | reverts | returns false | Move views never abort here |
| batch functions with arrays of different length | panics, or ignores extra items | always aborts `E_LENGTH_MISMATCH` | stricter |
| mint / burn of 0 | rejected by the compliance hook | rejected by the token (`E_ZERO_AMOUNT`) | same outcome, earlier |
| `transferFrom` above allowance | arithmetic panic | `E_INSUFFICIENT_ALLOWANCE` | explicit error |
| failed `execute` call | `ExecutionFailed` event, returns false | aborts the transaction | Move cannot catch aborts |
| `getRecoveredAddress` | ECDSA recovery | not applicable | ed25519 |
| token name / symbol | unlimited | max 32 characters | Aptos FA limit |
| addresses as hex strings (gateway salt) | 40 hex chars | 64 hex chars | Aptos addresses are 32 bytes |
| total supply above `u64::MAX` | `uint256` | aborts (arithmetic) | FA balances are `u64` |
| implementation contracts can be initialised by anyone (informational) | yes | n/a: no implementation contracts | no proxies |
