# 13. Production deployment (Sepolia / mainnet)

`npm run deploy:sepolia` / `npm run deploy:mainnet` run `scripts/deploy-production.ts`. It uses the **official
TREXFactory** and deploys no test contracts, dummy investors or signing keys.

## Path to mainnet

```mermaid
flowchart LR
    A["local tests + rehearsal<br/>npm test"] --> B["Sepolia with the exact production settings"]
    B --> C["review / audit of config and modules"]
    C --> D["mainnet with a multisig owner"]
    D --> E["Etherscan verification"]
    E --> F["onboard investors, then unpause"]
```

## Safety gates (nothing is broadcast unless all pass)

```mermaid
flowchart TD
    S["npm run deploy:network"] --> E1{"RPC URL and DEPLOYER_PRIVATE_KEY set?"}
    E1 -->|no| X["stop"]
    E1 -->|yes| E2{"connected chain id = network = config?"}
    E2 -->|no| X
    E2 -->|yes| E3{"built with solc 0.8.17 / london?"}
    E3 -->|no| X
    E3 -->|yes| E4{"no zero addresses, no default Hardhat accounts?"}
    E4 -->|no| X
    E4 -->|yes| E5{"issuers are real ClaimIssuers without test or public keys?"}
    E5 -->|no| X
    E5 -->|yes| E6{"every required topic has an issuer, no test modules?"}
    E6 -->|no| X
    E6 -->|yes| E7{"mainnet: owner is a multisig contract?"}
    E7 -->|no| X
    E7 -->|yes| E8{"CONFIRM_DEPLOYMENT = network-chainId?"}
    E8 -->|no| P["print summary and exit, nothing sent"]
    E8 -->|yes| D["deploy"]
```

## What gets deployed

```mermaid
sequenceDiagram
    participant D as deployer key
    participant F as TREXFactory
    participant IA as TREXImplementationAuthority
    participant IDF as IdFactory
    D->>D: deploy ONCHAINID Identity impl, ImplementationAuthority, IdFactory
    D->>D: deploy 6 T-REX implementations
    D->>IA: deploy + addAndUseTREXVersion(4.1.3)
    D->>F: deploy TREXFactory(IA, IdFactory)
    D->>IA: setTREXFactory(F)
    D->>IDF: addTokenFactory(F)
    D->>F: deployTREXSuite(salt, tokenDetails, claimDetails)
    F->>F: CREATE2 proxies: TIR, CTR, MC, IRS, IR, Token
    F->>IDF: createTokenIdentity(token, owner)
    F->>F: topics, issuers, agents, modules
    F-->>D: TREXSuiteDeployed
    Note over F: Token, IR, TIR, CTR, MC owned by owner. IRS stays with the factory.
    D->>D: transfer IA, factory, IdFactory, ONCHAINID IA ownership to owner
```

## Ownership after deployment

```mermaid
flowchart LR
    MS(["owner multisig"]) --> T["Token"] & IR["IdentityRegistry"] & TIR["TrustedIssuersRegistry"] & CTR["ClaimTopicsRegistry"] & MC["ModularCompliance"]
    MS --> F["TREXFactory"] & IA["TREXImplementationAuthority"] & IDF["IdFactory"]
    F --> IRS["IdentityRegistryStorage"]
    DK(["deployer key"]) -.->|"no role left"| T
```
