# Docs: T-REX / ERC-3643 on Starknet (Cairo)

| Page | What it shows |
|------|---------------|
| [PARITY.md](PARITY.md) | Every public Solidity function (287) and its Cairo equivalent: 269 same name and signature, 17 adapted, 1 not applicable, 0 missing |
| [01-architecture.md](01-architecture.md) | Contracts, components, who owns and calls what |
| [02-transfer-paths.md](02-transfer-paths.md) | Every way tokens move and the checks on each path |
| [03-compliance-modules.md](03-compliance-modules.md) | ModularCompliance, module binding, module calls, legacy compliance contracts |
| [04-identity-claims.md](04-identity-claims.md) | ONCHAINID on Starknet: keys, secp256k1 claims, revocation, execute/approve, IdFactory, Gateway |
| [05-deployment.md](05-deployment.md) | `scripts/deploy.py`: steps, safety gates, Sepolia and mainnet |
| [06-solidity-vs-cairo.md](06-solidity-vs-cairo.md) | Concept mapping and every deliberate behaviour difference |
| [07-registries.md](07-registries.md) | Claim topics, trusted issuers, identity storage and registry |
| [08-token.md](08-token.md) | Token functions, wallet states, mint/burn, revert reasons |
| [09-recovery-and-admin.md](09-recovery-and-admin.md) | Lost-wallet recovery, freezing, forced transfer, role matrix |
| [10-tests.md](10-tests.md) | Test files, fixture, coverage, Hardhat-to-Cairo mapping |
| [11-devnet-guide.md](11-devnet-guide.md) | **Guide:** run starknet-devnet, deploy, demo with signed KYC claims |
| [12-rwa-readiness.md](12-rwa-readiness.md) | Real-world asset readiness on Starknet (have / partial / missing) |
| [13-upgrades.md](13-upgrades.md) | Implementation authorities, versions, private IAs and in-place class upgrades |
