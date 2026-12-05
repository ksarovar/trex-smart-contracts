# 5. Deployment

`scripts/deploy.py` deploys everything with `sncast`. Each finished step is recorded in `deployments/<network>.json`, so a re-run resumes.

```mermaid
flowchart TB
    S0["1. safety checks<br/>chain id · config placeholders · owner ≠ deployer on mainnet · --confirm · typed confirmation"]
    S1["2. declare 15 core classes (+ extraClasses)"]
    S2["3. ONCHAINID IA → IdFactory → TREX IA + version 4.1.3 → TREXFactory → IAFactory<br/>wiring: set_trex_factory, set_ia_factory, add_token_factory"]
    S3["4. optional suite: TREXFactory.deploy_trex_suite(config)"]
    S4["5. optional TREXGateway / ONCHAINID Gateway (ownership moves to them)"]
    S5["6. transfer ownership of infrastructure to config.owner"]
    S6["7. post-deployment checks"]
    S0 --> S1 --> S2 --> S3 --> S4 --> S5 --> S6
```

## Networks and gates

| Network | Chain id checked | Extra gates |
|---|---|---|
| `devnet` | — (URL must be localhost) | imports the node's predeployed accounts if needed |
| `sepolia` | `SN_SEPOLIA` | `--confirm` or `CONFIRM_DEPLOYMENT=sepolia-SN_SEPOLIA` |
| `mainnet` | `SN_MAIN` | config required · `owner` must be set and differ from the deployer · `--confirm` · typed `mainnet-SN_MAIN` · test-only classes refused |

## Accounts

`sncast` signs. Private keys never pass through the script.

```bash
# Sepolia: create + fund + deploy an account (or import an existing one)
sncast account create --network sepolia --name deployer
#   fund the printed address with STRK, then:
sncast account deploy --network sepolia --name deployer

# Mainnet: prefer an encrypted keystore / hardware wallet
python3 scripts/deploy.py --network mainnet --url $STARKNET_RPC_MAINNET \
  --keystore ~/.starkli-wallets/deployer/keystore.json --account ~/.starkli-wallets/deployer/account.json \
  --config deploy-config/mainnet.json --confirm
```

## Sepolia step by step

1. `cp deploy-config/sepolia.example.json deploy-config/sepolia.json`, delete the `suite` block for the first run, set `owner`.
2. `python3 scripts/deploy.py --network sepolia --url $STARKNET_RPC_SEPOLIA --accounts-file ~/.starknet_accounts/starknet_open_zeppelin_accounts.json --account deployer --config deploy-config/sepolia.json --confirm`
3. The KYC provider deploys its `ClaimIssuer` (`sncast deploy --class-hash <ClaimIssuer> --constructor-calldata <manager>`) and adds its signing key (`add_key(eth_key, 3, 1)`).
4. Add the `suite` block (token owner, agents, topics, issuer address) and run step 2 again. The infrastructure steps are skipped.
5. Onboard investors: `IdFactory.create_identity`, signed claims (`add_claim` from the investor's account), `IdentityRegistry.register_identity` by an IR agent, then `Token.unpause` and `mint` by a token agent.

## Mainnet checklist

- [ ] Same config ran on Sepolia and was reviewed independently.
- [ ] `owner` is a multisig account (for example Argent or Braavos multisig); token owner is the issuer's multisig.
- [ ] Agents are operational accounts with limited funds, no ownership.
- [ ] Claim signing keys live in an HSM / KMS; you have a revocation procedure.
- [ ] Classes were built from a tagged commit with Scarb 2.18.0 (class hashes in `deployments/*.json` reproduce).
- [ ] Security audit of the Cairo code is complete.

## Config reference (`suite`)

| Field | Meaning |
|---|---|
| `salt` | unique per suite. Contract addresses are derived from it |
| `name`, `symbol`, `decimals` | token metadata (decimals 0..18) |
| `tokenOwner` | owner of Token, IR, CTR, TIR, MC |
| `tokenAgents`, `irAgents` | ≤ 5 each |
| `identityStorage` | `0x0` = new IRS, or an existing IRS to share investors across tokens |
| `tokenOnchainId` | `0x0` = the factory creates a token identity |
| `claimTopics`, `trustedIssuers` | ≤ 5 each |
| `complianceModules`, `complianceSettings` | module addresses, and `{"selector": "0x…", "calldata": ["0x…"]}` calls made through `call_module_function` (selector as hex: `sncast utils selector --name set_holder_limit`; `u256` arguments are two felts, low then high). Setting *i* applies to module *i* |
