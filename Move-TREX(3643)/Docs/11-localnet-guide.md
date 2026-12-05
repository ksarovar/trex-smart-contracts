# 11. Guide: run an Aptos localnet and test locally

Starts a local Aptos chain, publishes the package, deploys a token suite through the factory, then runs a demo with
**real signed KYC claims**, transfers, freezing and revocation. Everything stays on your machine (chain id 4, free
test APT). Every step and output below was run as shown.

```mermaid
flowchart LR
    A["Terminal 1<br/>aptos node run-localnet"] --> N(("localnet<br/>127.0.0.1:8080"))
    B["profiles + faucet"] --> N
    C["deploy.py (package + infra)"] --> N
    D["KYC provider: claim_issuer::create"] --> N
    E["deploy.py --config (suite)"] --> N
    F["demo_local.py"] --> N
```

## Step 0: requirements

Aptos CLI (tested 9.6.0) and Python 3.9+. Run every command from `Move-TREX(3643)/`.

## Step 1: start the localnet (terminal 1)

```bash
aptos node run-localnet --force-restart --assume-yes
```

Wait for `Setup is complete, you can now use the localnet!`. Keep it running.

## Step 2: create and fund profiles (terminal 2)

```bash
for p in local owner agent kyc alice bob; do
  aptos init --profile $p --network local --assume-yes
  aptos account fund-with-faucet --profile $p --amount 5000000000
done
```

| Profile | Role |
|---------|------|
| local | deployer (package address) |
| owner | token owner |
| agent | token + identity-registry agent |
| kyc | KYC provider (manages the ClaimIssuer) |
| alice, bob | investors |

`aptos init` writes `.aptos/config.yaml` with the profiles' private keys. It is git-ignored; use these keys only on
the localnet.

## Step 3: publish the package and infrastructure

```bash
python3 scripts/deploy.py --profile local --network local
```

```
2. Infrastructure
   create_id_factory: ok  gas 14649
   create_trex_factory: ok  gas 14153
   register_token_factory: ok  gas 4318
Deployment record: deployments/local.json
```

## Step 4: the KYC provider creates its ClaimIssuer

```bash
aptos move run --profile kyc --function-id <package>::claim_issuer::create --args address:<kyc account>
```

The issuer address is the `identity` field of the `KeyAdded` event of that transaction (explorer or
`GET /v1/transactions/by_hash/<hash>`).

## Step 5: deploy a token suite

Create `deploy-config/local.json` (`network: "local"`, owner = owner profile, `tokenAgents` / `irAgents` = agent
profile, `claimTopics: [1]`, `trustedIssuers: [{address: <issuer>, claimTopics: [1]}]`), then:

```bash
python3 scripts/deploy.py --profile local --network local --config deploy-config/local.json --skip-publish
```

```
   deploy_trex_suite: ok  gas 167677
   OK   token owner = configured owner
   OK   token paused (agents unpause after onboarding)
   OK   total supply 0
   OK   token is an IR agent (recovery)
   OK   deployer has no token role
   OK   version 4.1.3
```

## Step 6: run the demo

```bash
python3 scripts/demo_local.py --issuer <issuer address>
```

```
1. KYC provider registers a fresh ed25519 CLAIM key on its ClaimIssuer
   OK        add CLAIM key (purpose 3, ed25519)
2. Alice and Bob create ONCHAINIDs and store signed KYC claims
   OK        alice: add signed KYC claim (verified on-chain)
   OK        bob: add signed KYC claim (verified on-chain)
3. Agent registers both investors; they are now verified
   is_verified(alice) = True
   is_verified(bob) = True
4. Supply and transfers
   REJECTED  investor tries to mint  ->  ...::roles: E_NOT_AGENT
   OK        agent mints 1000 to Alice
   OK        agent unpauses
   OK        Alice -> Bob 300 (token::transfer)
   OK        Bob -> Alice 50 (wallet transfer through FA hooks)
   REJECTED  Alice -> unregistered wallet  ->  ...::token: E_TRANSFER_NOT_POSSIBLE
5. Freeze, forced transfer, revocation
   OK        agent freezes Bob
   REJECTED  frozen Bob sends  ->  0x1::fungible_asset: ESTORE_IS_FROZEN
   OK        agent forced transfer Bob -> Alice 10
   OK        KYC provider revokes Bob's claim
   REJECTED  Alice -> Bob after revocation  ->  ...::token: E_TRANSFER_NOT_POSSIBLE

Balances: Alice 760, Bob 240, supply 1000
```

```mermaid
sequenceDiagram
    participant K as KYC provider
    participant A as Alice
    participant B as Bob
    participant Ag as agent
    participant T as token
    K->>K: ed25519 CLAIM key added to ClaimIssuer
    A->>A: identity + signed claim
    B->>B: identity + signed claim
    Ag->>T: register both, mint 1000 to Alice, unpause
    A->>T: transfer 300 to Bob
    B->>T: wallet transfer 50 to Alice (hooks)
    Ag->>T: freeze Bob, forced transfer 10, unfreeze
    K->>K: revoke Bob's claim
    A--xT: transfer to Bob rejected
```

The demo signs claims with `scripts/ed25519_ref.py`, a reference RFC 8032 implementation (checked against the RFC
test vector). It is fine for demos; production KYC signing should use a vetted library or an HSM.

## Run the Move tests

```bash
aptos move test --dev      # 301 tests; unit tests need no localnet
```

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `operation timed out` on `.../transactions/simulate` | gas estimation is slow on localnet; `deploy.py` and `demo_local.py` already pass `--max-gas` |
| `INSUFFICIENT_BALANCE_FOR_TRANSACTION_FEE` | `aptos account fund-with-faucet --profile <p> --amount 5000000000` |
| `StagingArea` error after a failed publish | `aptos move clear-staging-area --profile local` |
| everything gone after restarting the localnet | `--force-restart` resets the chain; repeat steps 2-6 |
| editor shows "edition 'legacy'" errors | Sui Move extension; use the Aptos Move extension (see README) |
