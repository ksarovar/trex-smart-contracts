# 12. Tests

```mermaid
flowchart LR
    F["fixtures - loadFixture snapshots"]
    subgraph U["test/unit"]
        u1["token"]
        u2["identity-kyc"]
        u3["compliance"]
        u4["compliance-modules"]
        u5["admin-recovery"]
    end
    subgraph S["test/security"]
        s1["access-control"]
        s2["adversarial"]
    end
    subgraph I["test/integration"]
        i1["kyc-lifecycle e2e"]
        i2["deployment"]
    end
    F --> U & S & I
```

## Fixtures

```mermaid
flowchart LR
    INF["infrastructureFixture: no investors"] --> E2E["used by the e2e test"]
    SUITE["suiteFixture: Alice, Bob verified / Charlie, David not"] --> FUND["fundedSuiteFixture: Alice 1000, Bob 500"]
```

## End-to-end scenario

```mermaid
sequenceDiagram
    participant Ag as agent
    participant A as Alice
    participant B as Bob
    participant CI as KYC issuer
    participant T as Token
    Note over Ag,T: ecosystem deployed, Alice & Bob identities + KYC claims + registered
    Ag->>T: mint(Alice, 1000)
    A->>T: transfer(Bob, 300)
    Note over T: Alice 700, Bob 300
    CI->>CI: revokeClaim(Bob)
    A->>T: transfer(Bob, 100)
    T-->>A: revert: Transfer not possible
    CI-->>B: new KYC claim
    B->>B: addClaim
    A->>T: transfer(Bob, 100)
    Note over T: Alice 600, Bob 400
```

## Security approach

```mermaid
flowchart TD
    AC["every privileged function"] -->|"called by attacker"| R1(["exact revert reason asserted"])
    RE["hostile compliance module"] -->|"re-enters mint / burn / forcedTransfer / transfer"| R2(["all fail, state unchanged"])
    ZB["zero address, 0 value, max uint, size limits"] --> R3(["revert or panic asserted"])
    RB["partially valid batch"] --> R4(["full rollback, snapshot compared"])
```
