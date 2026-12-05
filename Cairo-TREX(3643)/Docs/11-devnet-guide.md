# 11. Guide: run starknet-devnet and test locally

Starts a local Starknet node, declares and deploys everything, deploys a token suite through the factory, then runs a demo with **real secp256k1-signed KYC claims**, issuance, transfers and revocation. Everything stays on your machine. The steps and outputs below were run exactly as shown.

```mermaid
flowchart LR
    A["Terminal 1<br/>starknet-devnet --seed 0"] --> N(("devnet<br/>127.0.0.1:5050"))
    B["deploy.py --network devnet<br/>(imports devnet accounts)"] --> N
    C["demo_local.py"] --> N
    D["sncast --profile devnet ..."] --> N
```

## Step 0: requirements

Scarb 2.18.0, Starknet Foundry 0.64.0, starknet-devnet 0.12.0 (`cargo install starknet-devnet --version 0.12.0` or the release binary), Python 3.9+. Run every command from `Cairo-TREX(3643)/`.

## Step 1: start devnet (terminal 1)

```bash
starknet-devnet --seed 0 --port 5050
```

Seed 0 gives the same predeployed accounts every time. Their keys are public test keys: never use them elsewhere.

## Step 2: deploy (terminal 2)

```bash
python3 scripts/deploy.py --network devnet --url http://127.0.0.1:5050 \
  --accounts-file deployments/devnet-accounts.json --account devnet0 --config deploy-config/devnet.json
```

Output (abridged):

```
imported 3 devnet predeployed accounts into deployments/devnet-accounts.json
network devnet (chain SN_SEPOLIA), deployer 0x64b48806902a367c8598f4f95c305e8c1a1acba5f082d294a43793113115691
 > declare:Token
   Token: declared 0x0102604...
 ...
 > deploy:ONCHAINID ImplementationAuthority
 > deploy:IdFactory
 > deploy:TREXImplementationAuthority
 > invoke:add_and_use_trex_version 4.1.3
 > deploy:TREXFactory
 > invoke:IA.set_trex_factory
 > deploy:IAFactory
 > invoke:IA.set_ia_factory
 > invoke:IdFactory.add_token_factory
 > suite:devnet-demo-token-1
   token 0x7c6b288c...
 > deploy:TREXGateway
 > post-deployment checks
   [ok] TREX IA current version 4.1.3
   [ok] TREXFactory -> TREX IA
   [ok] TREX IA -> TREXFactory
   [ok] IdFactory knows TREXFactory
   [ok] suite devnet-demo-token-1: token bound to compliance
   [ok] suite devnet-demo-token-1: token ONCHAINID set
done: deployments/devnet.json
```

All addresses and class hashes are in `deployments/devnet.json`. Run it again and every step reports `(already done)`.

## Step 3: demo with signed KYC claims

```bash
python3 scripts/demo_local.py --url http://127.0.0.1:5050
```

```
1. KYC provider ClaimIssuer + signing key
   issuer 0x0692684c..., signer 0x2e69809afe9a39e8c1863b367278299bc1d837f6
2. require KYC, trust the issuer
3. investor ONCHAINIDs + signed claims + registration
   alice: wallet 0x78662e73..., ONCHAINID 0x6402b5ec..., verified=True
   bob: wallet 0x49dfb8ce..., ONCHAINID 0x5731aeca..., verified=True
4. issuance and transfer
   balances: alice 750, bob 250, supply 1000
5. negative checks
   transfer to an unregistered wallet: rejected
   Bob's claim revoked: Bob no longer verified, transfer to Bob rejected
demo OK
```

| Devnet account | Role in the demo |
|---|---|
| devnet0 | deployer, token owner, token + IR agent, ClaimIssuer manager |
| devnet1 | Alice (investor) |
| devnet2 | Bob (investor) |

## Step 4: explore with sncast

```bash
TOKEN=$(python3 -c "import json;print(list(json.load(open('deployments/devnet.json'))['contracts']['suites'].values())[0]['token'])")
sncast --profile devnet call --contract-address $TOKEN --function total_supply
sncast --profile devnet call --contract-address $TOKEN --function balance_of --calldata 0x78662e7352d062084b0010068b99288486c2d8b914f6e2a55ce945f8792c8b1
sncast --profile devnet invoke --contract-address $TOKEN --function pause
sncast --profile devnet invoke --contract-address $TOKEN --function unpause
```

Arguments are felts: `u256` is two felts (low, high), `ByteArray` uses Cairo's serialisation (`scripts/eth_ref.py: byte_array`).

## Step 5: reset

Stop devnet (Ctrl-C) and delete `deployments/`. Devnet state is in memory, so a restart is a clean chain.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `deployer account ... is not deployed` | devnet was restarted with another seed: use `--seed 0` or delete `deployments/` |
| `Contract with class hash ... is already declared` | harmless. The script reuses the declared class |
| `RPC chain id is ..., expected ...` | wrong `--url` for the chosen `--network` |
| sncast version warnings about the RPC spec | use starknet-devnet 0.12.x with sncast 0.64.x |
