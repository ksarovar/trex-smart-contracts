# 9. Recovery and administration

```mermaid
sequenceDiagram
    autonumber
    participant INV as Investor
    participant ID as Investor Identity app
    participant AG as Token agent
    participant T as Token app
    participant IR as IdentityRegistry
    INV->>INV: new wallet opts in to the ASA
    INV->>ID: add_key(key(newWallet), MANAGEMENT, 1)
    AG->>T: recovery_address(lost, newWallet, identityApp)
    T->>ID: key_has_purpose(key(newWallet), MANAGEMENT)?
    T->>IR: register_identity(newWallet, identity, country(lost))
    T->>T: clawback full balance lost → new, re-apply partial / wallet freeze
    T->>IR: delete_identity(lost)
```

## Role matrix

| Action | Token owner | Token agent | IR agent | Holder | Anyone |
|---|---|---|---|---|---|
| mint / burn / forced transfer / freeze / pause / recovery | | ✓ | | | |
| metadata, registry, compliance, ONCHAINID, agents, `bootstrap` | ✓ | | | | |
| register / update / delete investors | | | ✓ | | |
| configure topics, issuers, modules | ✓ (of CTR/TIR/MC) | | | | |
| transfer / approve | | | | ✓ | |
| install the IA's program (`UpdateApplication`) | | | | | ✓ |

All rows are covered by `tests/test_security.py`.

## Operational playbook

| Situation | Action |
|---|---|
| Court order / sanctions | `set_address_frozen(wallet, true)` (ARC-20 `account_freeze`), then `forced_transfer` |
| Lien on part of a balance | `freeze_partial_tokens` |
| KYC expired | ClaimIssuer `revoke_claim` |
| Signing key compromised | ClaimIssuer `remove_key(eth_key, 3)`: every claim signed by it becomes invalid |
| Incident | agent `pause` (ARC-20 `asset_freeze(true)`), fix, `unpause` |
| Agent key compromised | owner `remove_agent` on Token / IR |
