# Docs: T-REX / ERC-3643 on Aptos Move

| Page | What it shows |
|------|---------------|
| [PARITY.md](PARITY.md) | Every Solidity function (298) and its Move equivalent: 269 ported, 29 not applicable, 0 missing |
| [01-architecture.md](01-architecture.md) | Objects, modules and who owns what |
| [02-transfer-paths.md](02-transfer-paths.md) | `token::transfer` vs ordinary wallet transfers (dispatchable FA hooks) |
| [03-compliance-modules.md](03-compliance-modules.md) | Pluggable modules with function values, the witness, and the re-entrancy rule |
| [04-identity-claims.md](04-identity-claims.md) | ONCHAINID on Aptos: keys, ed25519 claims, revocation, execute/approve |
| [05-deployment.md](05-deployment.md) | `scripts/deploy.py`: steps, safety gates, localnet rehearsal |
| [06-solidity-vs-move.md](06-solidity-vs-move.md) | Concept mapping and every deliberate behaviour difference |
| [07-registries.md](07-registries.md) | Claim topics, trusted issuers, identity storage and registry |
| [08-token.md](08-token.md) | Token functions, wallet states, mint/burn, abort codes |
| [09-recovery-and-admin.md](09-recovery-and-admin.md) | Lost-wallet recovery, forced transfer, removal, role matrix |
| [10-tests.md](10-tests.md) | Test suites, fixture, Hardhat-to-Move mapping |
| [11-localnet-guide.md](11-localnet-guide.md) | **Guide:** run a localnet, deploy, demo with signed KYC claims |
| [12-rwa-readiness.md](12-rwa-readiness.md) | Real-world asset readiness on Aptos (have / partial / missing) |
