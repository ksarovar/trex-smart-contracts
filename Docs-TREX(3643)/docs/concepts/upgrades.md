---
title: Upgrades
sidebar_position: 7
custom_edit_url: null
---

# Upgrades

Securities live for years, so T-REX contracts must be upgradable without moving balances. The Solidity design uses
proxies that follow a **TREXImplementationAuthority** (IA). Each port reproduces that control with its own chain's
mechanism. The **IA owner decides the version**, and storage (balances, roles, registrations) is kept.

## The four mechanisms

| | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| what the IA publishes | implementation addresses (`TREXContracts`) | no IA: not needed | class hashes (6 per version) | approval-program digests (6 per version) |
| how a contract changes code | its proxy `delegatecall`s the IA's current implementation on every call | the package is upgraded in place (`upgrade_policy = "compatible"`) by its publisher | `upgrade_to_authority_implementation()`: `replace_class` to the IA's current class hash | `UpdateApplication` + `upgrade_to_authority_implementation()`: accepted only if the new program's digest equals the IA's digest for that kind |
| who triggers it | nobody: switching the IA version switches every proxy at once | the package owner (one publish upgrades every suite) | anyone (permissionless; does nothing if already current) | anyone (the program is public; only the published one is accepted) |
| roll back | `useTREXVersion(old)` | publish a compatible package again | `use_trex_version(old)`, then upgrade each contract | `use_trex_version(old)`, then update each contract |
| leave the shared path | `changeImplementationAuthority(token, 0)` deploys a private IA through the IAFactory | n/a | same as Solidity | same as Solidity |

```mermaid
sequenceDiagram
    autonumber
    participant O as IA owner
    participant IA as TREXImplementationAuthority
    participant X as anyone (EVM: nobody needed)
    participant T as Token (any suite contract)
    O->>IA: addAndUseTREXVersion(version, contracts)
    alt Solidity
        Note over T: next call to the proxy runs the new implementation
    else Cairo
        X->>T: upgrade_to_authority_implementation()
        T->>T: replace_class(IA.get_token_implementation())
    else Python (Algorand)
        X->>T: UpdateApplication(new program) + upgrade_to_authority_implementation()
        T->>IA: read d_TOKEN
        T->>T: accept only if digest(new program) == d_TOKEN
    end
```

**Algorand digest:** `sha512_256( sha512_256(page₀) ‖ sha512_256(page₁) ‖ … )` over the 4096-byte pages of the approval
program. It is computed by `scripts/trex.py: program_digest` off chain and by `common/authority.py` on chain.

**Move compatibility:** a compatible upgrade may add functions and modules but cannot change existing public function
signatures or struct layouts. Plan storage changes as new resources.

Per-chain detail: [Solidity: implementation authority](../solidity/guides/01-implementation-authority.md) ·
[Cairo: upgrades](../cairo/guides/13-upgrades.md) · [Python: upgrades](../python/guides/13-upgrades.md) ·
[Move: Solidity vs Move](../move/guides/06-solidity-vs-move.md).
