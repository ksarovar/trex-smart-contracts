# 10. Tests

```bash
aptos move test --dev                     # all 301
aptos move test --dev --filter compliance # one suite
aptos move test --dev --coverage          # 88.8 % Move coverage
```

```mermaid
flowchart LR
    H["tests/helpers.move<br/>deploy_infrastructure / deploy_suite / deploy_funded"] --> U & S & I
    subgraph U["unit"]
        u1["token_tests 32"]
        u2["identity_tests 33"]
        u3["compliance_tests 26"]
        u4["modules_tests 23"]
        u5["admin_recovery_tests 25"]
    end
    subgraph S["security"]
        s1["security_access_tests 78"]
        s2["security_adversarial_tests 30"]
    end
    subgraph I["integration"]
        i1["e2e_tests 2"]
        i2["factory_tests 16"]
        i3["onchainid_tests 20"]
        i4["coverage_tests 15, smoke 1"]
    end
```

## Fixture (same actors as the Hardhat test-bed)

| Actor | State |
|-------|-------|
| Alice | registered (US), valid KYC claim → verified |
| Bob | registered (GB), valid KYC claim → verified |
| Charlie | registered (DE), no claim → not verified |
| David | registered (FR), claim signed by a key the issuer removed → not verified |

Signatures are real ed25519 (`aptos_std::ed25519::generate_keys` / `sign_arbitrary_bytes` in tests).

## How negative tests work

Each expected failure is a separate test with `#[expected_failure(abort_code = N, location = trex::module)]`, so
the exact error and the module that raised it are asserted. Move transactions are atomic: an aborted call leaves no
partial state, so the Solidity "no state change after revert" checks are guaranteed by the VM.

## Port of the Hardhat suites

| Hardhat | Move |
|---------|------|
| unit/token | token_tests |
| unit/identity-kyc | identity_tests |
| unit/compliance | compliance_tests (+ wallet-transfer hook tests) |
| unit/compliance-modules | modules_tests |
| unit/admin-recovery | admin_recovery_tests |
| security/access-control | security_access_tests (72 entry points) |
| security/adversarial | security_adversarial_tests (re-entrancy, zero addresses, limits, forgery) |
| integration/kyc-lifecycle.e2e | e2e_tests |
| integration/production-deploy | factory_tests + localnet rehearsal |
