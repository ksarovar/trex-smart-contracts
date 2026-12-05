# 13. Upgrades: implementation authorities and class replacement

Solidity T-REX deploys each suite contract as a proxy that `delegatecall`s the implementation named by a **TREXImplementationAuthority (IA)**. Starknet has no `delegatecall` proxies, but a contract can **replace its own class** and keep its storage. This port keeps the IA model on top of that.

```mermaid
sequenceDiagram
    autonumber
    participant O as IA owner
    participant IA as TREXImplementationAuthority
    participant T as Token (any suite contract)
    participant X as anyone
    O->>IA: add_and_use_trex_version(4.2.0, {token: newClassHash, ...})
    X->>T: upgrade_to_authority_implementation()
    T->>IA: get_token_implementation()
    T->>T: replace_class_syscall(newClassHash) if it differs
    Note over T: storage (balances, roles, IA) kept, new code active
```

| Concept | Solidity | Cairo |
|---|---|---|
| implementation | contract address | class hash (`TREXContracts` holds 6 class hashes) |
| version switch | instant for all proxies | IA `use_trex_version`, then each contract (or a keeper) calls `upgrade_to_authority_implementation()`. It is permissionless and does nothing if already current |
| rollback | `use_trex_version(old)` | same, then upgrade again |
| IA of a contract | stored in the proxy | stored in `AuthorityComponent` (`get_implementation_authority`); only the current IA can change it |
| reference IA | owns versions, linked to TREXFactory | same (`is_reference_contract`, `get_reference_contract`) |
| private IA | `IAFactory.deployIA(token)` via `changeImplementationAuthority(token, 0)` | same: deploys a non-reference IA pinned to the current version, owned by the token owner |

## Moving a suite to a private IA

`change_implementation_authority(token, new_ia)` (called on the current IA by the owner of **all six** contracts):

- `new_ia = 0`: only the reference IA. The IAFactory deploys a private IA, which fetches and uses the current version.
- otherwise: `new_ia` must have the same current version, and be either the reference IA or deployed by the IAFactory.

The IRS keeps the factory as owner after `deploy_trex_suite` (as upstream). Call `TREXFactory.recover_contract_ownership(irs, owner)` first.

## Identities

`Identity.upgrade_to_authority_implementation()` replaces the identity's class with the class in the ONCHAINID `ImplementationAuthority`. A management key must call it, so an identity never changes code without its owner.

## Safety rules for a new class version

- Keep every existing storage variable name and type: storage addresses are derived from names. Add new variables only.
- Keep the `AuthorityComponent` embedded (or the contract can never upgrade again) and the `ProxyImpl` entry points.
- Rehearse on devnet / Sepolia: `tests/test_factory.cairo::upgrade_path_replaces_class_and_keeps_storage` upgrades a token to `UpgradeProbe`, checks balances and owner, and rolls back.
