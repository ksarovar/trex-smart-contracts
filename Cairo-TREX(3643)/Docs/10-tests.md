# 10. Tests

`scarb test` runs 90 snforge tests. Fixture: `tests/helpers.cairo` deploys the full suite with the same actors as the Hardhat test-bed and **real secp256k1 claim keys**:

| Actor | State |
|---|---|
| Alice (US), Bob (GB) | registered + valid KYC claim → verified (funded fixture: 1000 / 500) |
| Charlie (DE) | registered, no claim → not verified (`verify_charlie` adds one) |
| David (FR) | claim signed by a key the issuer later retired → not verified |
| admin / agent / kyc_provider / attacker / alice_new / outsider | owner, agent, ClaimIssuer manager, adversary, recovery wallet, unregistered |

| File | Tests | Hardhat counterpart | Covers |
|---|---|---|---|
| `test_smoke` | 1 | — | fixture deploys, transfer works |
| `test_token` | 12 | `unit/token.test.ts` | metadata, mint/burn/batch, transfers, allowances, camelCase, supply invariant, owner/agents |
| `test_admin_recovery` | 7 | `unit/admin`, `recovery` | pause, freeze, partial freeze, forced transfer, batch checks, recovery (+ negative cases) |
| `test_identity` | 11 | `unit/identity`, registries | KYC states, IR/IRS/CTR/TIR management and limits, revocation, untrusted issuers |
| `test_compliance` | 9 | `unit/compliance`, `modules` | module management, 25-module limit, hooks only from the token, module call gating, rebinding, max-holders module |
| `test_legacy_compliance` | 9 | `unit/legacy-compliance` | all 8 legacy contracts incl. time-based limits (block-timestamp cheats) |
| `test_onchainid` | 15 | `unit/onchainid` | keys, library mode, execute/approve/failure, claims, ClaimIssuer revocation, OID IA upgrade, IdFactory, Gateway signatures/expiry/revocation, Verifier |
| `test_factory` | 11 | `unit/factory`, `proxy` | one-tx suite deployment and wiring, validation, IA versions, in-place upgrade + rollback, private IA via IAFactory, TREXGateway deployers/public mode/fees/discounts |
| `test_security` | 4 | `security/access-control` | every privileged entry point rejects unprivileged callers |
| `test_adversarial` | 10 | `security/adversarial` | KYC bypass attempts, claim replay across identities, spoofed hooks, frozen-token spending, recovery hijack, **3 fuzz properties** |
| `test_e2e` | 1 | `e2e/lifecycle` | onboarding → issuance → trading → compliance change → revocation → freeze → recovery → redemption |

Reverts are asserted with safe dispatchers and the **exact** reason (`assert_err(result, errors::X)`).

## Coverage

```bash
snforge test --coverage -P coverage     # needs cairo-coverage on PATH; writes coverage/coverage.lcov
```

Line coverage: **94.9 %** (1,895 / 1,997 lines in `src/`; fuzz tests are excluded by snforge). Uncovered lines are mostly unreachable defensive branches and legacy-compliance views that the token never calls.

## Notes for writing tests

- `cheat_caller_address(target, who, CheatSpan::TargetCalls(1))` (`prank`) counts **every** call into `target`, including calls the contract under test makes back into it (for example compliance → token). Use one `prank` per top-level call rather than `prank_n`.
- Evaluate arguments that call the pranked contract (such as `token.balance_of(...)`) **before** `prank`.
- `getRecoveredAddress(sig, hash)` expects the already EIP-191-prefixed hash, as in Solidity.
