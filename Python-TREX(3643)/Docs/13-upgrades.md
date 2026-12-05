# 13. Upgrades

Solidity T-REX proxies `delegatecall` the implementation named by the TREXImplementationAuthority. Algorand applications
can replace their own program with `UpdateApplication`, keeping all state. Here, a suite contract accepts an update
**only if the new approval program's digest equals the digest the IA publishes for its kind** (`d_TOKEN`, `d_IR`, …).

```mermaid
sequenceDiagram
    autonumber
    participant O as IA owner
    participant IA as TREXImplementationAuthority
    participant X as anyone
    participant T as Token app
    O->>IA: add_and_use_trex_version(4.2.0, digests)
    X->>T: UpdateApplication(new program) → upgrade_to_authority_implementation()
    T->>IA: app_global_get_ex(IA, "d_TOKEN")
    T->>T: digest(new program) == d_TOKEN ? accept : reject
```

**Digest** = sha512_256( sha512_256(page₀) ‖ sha512_256(page₁) ‖ … ) over 4096-byte pages of the approval program.
It is computed by `scripts/trex.py: program_digest` and on-chain by `common/authority.py`.

| Concept | Solidity | Algorand |
|---|---|---|
| implementation | contract address | program digest (`TREXContracts` = 6 digests) |
| switch | instant for all proxies | IA `use_trex_version`, then `UpdateApplication` per contract (permissionless: the program is public, only the published one is accepted) |
| rollback | `use_trex_version(old)` | same + update back |
| factories | deploy proxies | deploy from sealed programs whose digests match the IA |
| private IA | `changeImplementationAuthority(token, 0)` | same; the IAFactory creates it with the reference's version passed down |

`tests/test_factory.py::test_upgrade_path_replaces_program_and_keeps_storage` upgrades a live token to
`TokenUpgradeProbe`, checks its balances and owner, and rolls back.

Rules for a new version: keep the global/local **schema** (fixed at creation) and every storage key; keep the
`Upgradable` base and its methods; respect the extra-pages limit the app was created with (Token: 2 extra pages).
Identities upgrade the same way against the ONCHAINID ImplementationAuthority, and only a management key may submit it.
