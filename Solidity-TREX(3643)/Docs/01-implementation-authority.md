# 1. Implementation Authority and proxies

Every T-REX contract is deployed as a **proxy**. The proxy keeps the storage. The logic lives in an implementation
contract, whose address the proxy asks the `TREXImplementationAuthority` (IA) for on every call.

```mermaid
flowchart LR
    U(["caller"]) -->|"call"| P["TokenProxy - storage"]
    P -->|"getTokenImplementation()"| IA["TREXImplementationAuthority"]
    IA -->|"address for version 4.1.3"| P
    P -->|"delegatecall"| L["Token implementation - logic"]
```

## Versions

```mermaid
classDiagram
    class TREXImplementationAuthority {
        +addAndUseTREXVersion(version, contracts) onlyOwner
        +useTREXVersion(version) onlyOwner
        +getCurrentVersion()
        +getContracts(version)
        +getTokenImplementation()
        +getIRImplementation()
        +getIRSImplementation()
        +getCTRImplementation()
        +getTIRImplementation()
        +getMCImplementation()
    }
    class TREXContracts {
        tokenImplementation
        irImplementation
        irsImplementation
        ctrImplementation
        tirImplementation
        mcImplementation
    }
    TREXImplementationAuthority --> TREXContracts : version 4.1.3
```

## Proxy construction

```mermaid
sequenceDiagram
    participant D as admin
    participant P as XxxProxy
    participant IA as ImplementationAuthority
    participant L as Implementation
    D->>P: deploy(ia, init args)
    P->>IA: getXxxImplementation()
    IA-->>P: logic address
    P->>L: delegatecall init(...)
    Note over P: owner = admin, stored in the proxy
```

ONCHAINID uses the same idea: `IdentityProxy` → ONCHAINID `ImplementationAuthority` → `Identity` library.
