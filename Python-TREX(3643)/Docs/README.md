# Docs: Python-TREX(3643), T-REX / ERC-3643 on Algorand (Algorand Python, compiled to TEAL)

| Page | What it shows |
|------|---------------|
| [PARITY.md](PARITY.md) | Every public Solidity function (287) and its ABI method: 249 same name, 36 adapted, 2 not applicable, 0 missing |
| [01-architecture.md](01-architecture.md) | Applications, base classes, who owns and calls what |
| [02-transfer-paths.md](02-transfer-paths.md) | How tokens move (clawback by the token app) and the checks on each path |
| [03-compliance-modules.md](03-compliance-modules.md) | ModularCompliance, modules, legacy compliance contracts, the no-re-entrancy rule |
| [04-identity-claims.md](04-identity-claims.md) | ONCHAINID on Algorand: keys, secp256k1 claims, revocation, execute/approve, IdFactory, Gateway, Verifier |
| [05-deployment.md](05-deployment.md) | `scripts/deploy.py`: steps, safety gates, TestNet and MainNet, costs |
| [06-solidity-vs-algorand.md](06-solidity-vs-algorand.md) | Concept mapping and every deliberate difference |
| [07-registries.md](07-registries.md) | Claim topics, trusted issuers, identity storage and registry |
| [08-token.md](08-token.md) | Token functions, the ARC-20 Smart ASA, opt-in, revert reasons |
| [09-recovery-and-admin.md](09-recovery-and-admin.md) | Lost-wallet recovery, freezing, forced transfer, role matrix |
| [10-tests.md](10-tests.md) | Test files, fixture, coverage measured from AVM traces |
| [11-localnet-guide.md](11-localnet-guide.md) | **Guide:** local network, build, test, deploy, demo |
| [12-rwa-readiness.md](12-rwa-readiness.md) | Real-world asset readiness on Algorand (have / partial / missing) |
| [13-upgrades.md](13-upgrades.md) | Implementation authorities, program digests, `UpdateApplication`, private IAs |
| [14-transactions.md](14-transactions.md) | Resource references, pad calls, opcode budget, inner-transaction fees, minimum balances |
