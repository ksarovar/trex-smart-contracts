# 11. Deployment sequence

What `npm run deploy:local` (and every test fixture) does, in order. Source: `utils/deploy-suite.ts`.

```mermaid
flowchart TD
    S0["0. ONCHAINID Identity library + ImplementationAuthority"] --> S1
    S1["1. T-REX implementations + TREXImplementationAuthority v4.1.3"] --> S2
    S2["2. ClaimTopicsRegistry proxy"] --> S3
    S3["3. TrustedIssuersRegistry proxy"] --> S4
    S4["4. IdentityRegistryStorage proxy"] --> S5
    S5["5. IdentityRegistry proxy + bind to storage"] --> S6
    S6["6. ModularCompliance proxy + TestModule"] --> S7
    S7["7. Token ONCHAINID"] --> S8
    S8["8. KYC ClaimIssuer + signing keys, trusted for KYC"] --> S9
    S9["9. Required claim topic: KYC"] --> S10
    S10["10-11. Token proxy, bound to IR + compliance"] --> S12
    S12["12. Add module, agents, unpause"] --> S13
    S13["13. Investor identities, KYC claims, registration"] --> S14
    S14["14. Verify 21 connections"] --> OUT[("deployments/hardhat.json")]
```

## Wiring created

```mermaid
flowchart LR
    T["Token"] -->|identityRegistry| IR["IdentityRegistry"]
    T -->|compliance| MC["ModularCompliance"]
    MC -->|tokenBound| T
    IR -->|identityStorage| IRS["IdentityRegistryStorage"]
    IR -->|topicsRegistry| CTR["ClaimTopicsRegistry"]
    IR -->|issuersRegistry| TIR["TrustedIssuersRegistry"]
    IRS -->|"agent"| IR
    IR -->|"agents"| AG(["agent + Token"])
    T -->|"agent"| AG2(["agent"])
```
