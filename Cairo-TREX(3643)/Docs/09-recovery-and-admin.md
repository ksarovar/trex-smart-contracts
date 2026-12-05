# 9. Recovery and administration

## Lost wallet recovery

```mermaid
sequenceDiagram
    autonumber
    participant INV as Investor (new account)
    participant ID as Investor Identity
    participant AG as Token agent
    participant T as Token
    participant IR as IdentityRegistry
    INV->>ID: (via an existing management key) add_key(key(newWallet), 1 MANAGEMENT, 1)
    AG->>T: recovery_address(lost, newWallet, identity)
    T->>ID: key_has_purpose(key(newWallet), MANAGEMENT)?
    T->>IR: register_identity(newWallet, identity, country(lost))
    T->>T: forced transfer of the full balance
    T->>T: re-apply frozen tokens and wallet freeze
    T->>IR: delete_identity(lost)
```

The new wallet must be a management key of the investor's own identity, so an agent cannot move tokens to an arbitrary wallet with recovery. (Agents can still `forced_transfer` to any verified wallet: that is the regulatory power ERC-3643 gives agents.)

## Role matrix

| Action | Token owner | Token agent | IR agent | Holder | Anyone |
|---|---|---|---|---|---|
| mint / burn / forced transfer / freeze / pause / recovery | | ✓ | | | |
| set name, symbol, registry, compliance, ONCHAINID, agents | ✓ | | | | |
| register / update / delete investors | | | ✓ | | |
| configure topics, issuers, modules | ✓ (of CTR/TIR/MC) | | | | |
| transfer / approve | | | | ✓ | |
| `upgrade_to_authority_implementation` | | | | | ✓ |

Every row is covered by `tests/test_security.cairo` (access matrix) with the exact revert reason.

## Operational playbook

| Situation | Action |
|---|---|
| Court order / sanctions | `set_address_frozen(wallet, true)`, then `forced_transfer` if ordered |
| Partial lien | `freeze_partial_tokens(wallet, amount)` |
| KYC expired | ClaimIssuer `revoke_claim`: wallet can no longer receive. Re-issue a claim after renewal |
| Compromised signing key | ClaimIssuer `remove_key(eth_key, 3)`: all claims signed by it become invalid at once |
| Investor leaves | `forced_transfer` or `burn`, then `IR.delete_identity` |
| Incident | agent `pause`, owner fixes configuration, agent `unpause` |
| Change compliance rules | owner `add_module` / `remove_module` / `call_module_function` on the MC |
| Agent key compromised | owner `remove_agent` on Token / IR |
