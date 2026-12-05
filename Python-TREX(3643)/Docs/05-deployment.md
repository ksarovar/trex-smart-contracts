# 5. Deployment

`scripts/deploy.py` deploys everything with algokit-utils. Each finished step is recorded in `deployments/<network>.json`,
so a re-run resumes where it stopped.

```mermaid
flowchart TB
    S0["1. checks: genesis id · config (addresses, limits) · owner ≠ deployer on MainNet · --confirm · typed confirmation"]
    S1["2. ONCHAINID ImplementationAuthority → IdFactory → upload + seal the Identity program"]
    S2["3. TREX IA + version 4.1.3 (6 digests) → TREXFactory → upload + seal 6 programs → IAFactory → wiring"]
    S3["4. optional suite: TREXFactory.deploy_trex_suite(config)"]
    S4["5. optional TREXGateway / ONCHAINID Gateway (ownership moves to them)"]
    S5["6. ownership → config.owner"]
    S6["7. post-deployment checks"]
    S0 --> S1 --> S2 --> S3 --> S4 --> S5 --> S6
```

## Networks and gates

| Network | Genesis id checked | Deployer | Extra gates |
|---|---|---|---|
| `localnet` | anything but testnet / mainnet | LocalNet dispenser or `DEPLOYER_MNEMONIC` | — |
| `testnet` | `testnet-v1.0` | `DEPLOYER_MNEMONIC` | `--confirm` or `CONFIRM_DEPLOYMENT=testnet-v1.0` · ≥ 30 ALGO |
| `mainnet` | `mainnet-v1.0` | `DEPLOYER_MNEMONIC` | config required · `owner` set and ≠ deployer · `--confirm` · typed `mainnet-v1.0` · ≥ 30 ALGO |

Every application the script creates is funded by the deployer. Node: AlgoNode public endpoints by default, or your own
via `ALGOD_SERVER` / `ALGOD_PORT` / `ALGOD_TOKEN`.

## Costs (measured on the local network, same protocol as MainNet)

| Item | ALGO |
|---|---|
| Infrastructure + one suite, total paid by the deployer | ~21.8 |
| of which: TREXFactory balance (sealed programs ~5, funding of future suites) | 15 (configurable `factoryFunding`) |
| of which: IdFactory balance (0.5 per identity it creates) | 5 (`idFactoryFunding`) |
| Each additional suite (minimum balances of 6 apps + token identity) | ~2.7 from the factory / IdFactory balances |
| Transaction fees for the whole deployment | < 0.1 |
| Investor: ASA opt-in (refundable) + own identity (if self-deployed) | 0.1 + ~0.5 |

Minimum balances are locked, not burnt: they return when boxes/apps are deleted.

## TestNet step by step

1. Create a deployer account (`algokit task new-account` or Pera/Defly), fund it from the TestNet dispenser.
2. `cp deploy-config/testnet.example.json deploy-config/testnet.json`; set `owner`; remove `suite` for the first run.
3. `DEPLOYER_MNEMONIC="…" python3 scripts/deploy.py --network testnet --config deploy-config/testnet.json --confirm`
4. The KYC provider creates its ClaimIssuer (create → fund 1 ALGO → `initialize` → `add_key(eth_key, 3, 1)`) and gives you the app id.
5. Fill in `suite` (token owner, agents, topics, `trustedIssuers[].appId`) and run step 3 again. Completed steps are skipped.
6. Onboard investors: `IdFactory.create_identity`, signed claims via `add_claim` from the investor, ASA opt-in,
   `register_identity` by an IR agent, then `unpause` and `mint` by a token agent.

## MainNet checklist

- [ ] Same config ran on TestNet and was reviewed independently.
- [ ] `owner` is a multisig account (Algorand native multisig) and the token owner is the issuer's multisig.
- [ ] Agents are operational accounts with limited funds.
- [ ] Claim-signing keys are in an HSM / KMS, and there is a revocation procedure.
- [ ] Artifacts were built from a tagged commit with puyapy 5.10.1. The program digests in `deployments/*.json` reproduce.
- [ ] Security audit complete.

## Config reference (`suite`)

| Field | Meaning |
|---|---|
| `salt` | unique per suite (uniqueness key; app ids are assigned by the network) |
| `name`, `symbol`, `decimals` | token metadata (the ASA unit name uses the first 8 bytes of the symbol, the ASA name the first 32 of the name) |
| `tokenOwner`, `tokenAgents`, `irAgents` | addresses, ≤ 5 agents each |
| `identityStorage`, `tokenOnchainId` | 0 = new IRS / new token identity, or existing app ids |
| `claimTopics`, `trustedIssuers[{appId, claimTopics}]` | ≤ 5 each |
| `complianceModules`, `complianceSettings` | module app ids, and per module a list of hex app args (selector first) for `call_module_function` |

Troubleshooting: `CERTIFICATE_VERIFY_FAILED` from python.org's Python on macOS means you need to run
`Install Certificates.command` once. `asset … frozen` on a plain transfer is expected (see [02](02-transfer-paths.md)).
