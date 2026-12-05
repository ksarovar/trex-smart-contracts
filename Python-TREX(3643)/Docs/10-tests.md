# 10. Tests and coverage

`python -m pytest` runs 92 tests against a real AVM node (local network). Fixture (`tests/fixture.py`): a full suite with
the Hardhat test-bed's actors and **real secp256k1 claim keys** (Ethereum-style, `scripts/eth_ref.py`).

| Actor | State |
|---|---|
| Alice (US), Bob (GB) | registered + valid KYC claim (funded fixture: 1000 / 500) |
| Charlie (DE) | registered, no claim |
| David (FR) | claim signed by a key the issuer later retired |
| admin / agent / kyc / attacker / outsider | owner, agent, ClaimIssuer manager, adversary, unregistered |

| File | Tests | Covers |
|---|---|---|
| `test_smoke` | 1 | fixture, transfer |
| `test_token` | 11 | metadata, mint/burn/batch, opt-in, transfers, allowances, supply invariant, owner/agents |
| `test_smart_asa` | 3 | ASA parameters, direct ASA transfers refused by the network, ARC-20 entry points |
| `test_admin_recovery` | 7 | pause, freezes, forced transfer, recovery |
| `test_identity` | 11 | KYC states, IR/IRS/CTR/TIR, revocation, untrusted issuers |
| `test_compliance` | 9 | modules, limits, hook gating, rebinding, max holders |
| `test_legacy_compliance` | 8 | all 8 legacy contracts incl. time-based limits (DevMode block timestamps) |
| `test_onchainid` | 14 | keys, library mode, execute/approve, claims, revocation, ONCHAINID upgrade, IdFactory, Gateway, Verifier |
| `test_factory` | 12 | one-call suite deployment, sealed programs, IA versions, upgrade round-trip, private IA, gateway (deployers, public mode, batch, ASA/ALGO fees) |
| `test_security` | 4 | access matrix |
| `test_adversarial` | 11 | bypass attempts, claim replay, spoofed hooks, 3 randomised property tests (fixed seeds) |
| `test_e2e` | 1 | full lifecycle |

## Coverage from AVM execution traces

```bash
TREX_COVERAGE=1 python -m pytest -s
```

Every call is simulated before it is sent. With `TREX_COVERAGE=1` the simulation returns an execution trace: the program
counters each app executed, inner transactions included. `scripts/coverage.py` maps pc → TEAL line (algod compile
sourcemap) → Python line (`artifacts/*.approval.puya.map`) and reports covered lines of `smart_contracts/`.

Result: **85.4 %** (1,544 / 1,809 lines). Creation calls (`create`) are not simulated and count as uncovered.
