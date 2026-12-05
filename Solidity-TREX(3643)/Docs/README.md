# Docs: diagrams per module

Simple [Mermaid](https://mermaid.js.org/) diagrams, one page per module. They render directly in VS Code's Markdown
preview (with a Mermaid extension) and on most Git hosting sites.

| # | Page | What it shows |
|---|------|---------------|
| 0 | [00-overview.md](00-overview.md) | How all contracts fit together, who owns what |
| 1 | [01-implementation-authority.md](01-implementation-authority.md) | Proxies and the TREXImplementationAuthority |
| 2 | [02-onchainid-identity.md](02-onchainid-identity.md) | ONCHAINID identity, keys and claims |
| 3 | [03-claim-issuer-kyc.md](03-claim-issuer-kyc.md) | KYC simulation: issuing, revoking and expiring claims |
| 4 | [04-claim-topics-registry.md](04-claim-topics-registry.md) | Required claim topics |
| 5 | [05-trusted-issuers-registry.md](05-trusted-issuers-registry.md) | Trusted claim issuers |
| 6 | [06-identity-registry.md](06-identity-registry.md) | Identity Registry + Storage, `isVerified` |
| 7 | [07-token.md](07-token.md) | Token: transfer, mint, burn, freeze, pause |
| 8 | [08-modular-compliance.md](08-modular-compliance.md) | ModularCompliance and module hooks |
| 9 | [09-compliance-modules.md](09-compliance-modules.md) | Each compliance rule shipped in the package |
| 10 | [10-recovery-and-admin.md](10-recovery-and-admin.md) | Lost-wallet recovery, forced transfer, roles |
| 11 | [11-deployment.md](11-deployment.md) | Deployment sequence of `npm run deploy:local` |
| 12 | [12-tests.md](12-tests.md) | Test suites and the end-to-end scenario |
| 13 | [13-production-deployment.md](13-production-deployment.md) | Sepolia / mainnet deployment, safety gates, ownership |
| 14 | [14-local-node-guide.md](14-local-node-guide.md) | **Guide:** run a Hardhat node, deploy, demo, console, tests |
| 15 | [15-rwa-tokenization-blockchain-readiness.md](15-rwa-tokenization-blockchain-readiness.md) | Tokenizing a real-world asset: what we have, what is partial, what is missing (blockchain side) |
