# 11. Guide: local network, build, test, deploy, demo

```mermaid
flowchart LR
    N(("local algod<br/>:4001 / kmd :4002"))
    B["scripts/build.py<br/>(Python → TEAL)"] --> A[("artifacts/")]
    T["pytest"] --> N
    D["scripts/deploy.py --network localnet"] --> N
    X["scripts/demo_local.py"] --> N
```

## Step 1: a local network

**Option A: AlgoKit LocalNet (Docker)**

```bash
pipx install algokit        # or: brew install algorandfoundation/tap/algokit
algokit localnet start
```

**Option B: algod in DevMode (no Docker).** This is how this project was verified. Download `node_stable_darwin-<arch>_5.1.1.tar.gz`
(or Linux) from the go-algorand releases, then:

```bash
cat > template.json <<'JSON'
{ "Genesis": { "NetworkName": "dockernet", "DevMode": true, "FirstPartKeyRound": 0, "LastPartKeyRound": 30000,
               "Wallets": [{ "Name": "Wallet1", "Stake": 100, "Online": true }] },
  "Nodes": [{ "Name": "data", "IsRelay": false, "Wallets": [{ "Name": "Wallet1", "ParticipationOnly": false }] }] }
JSON
goal network create -r net -t template.json
# net/data/config.json: {"EndpointAddress":"127.0.0.1:4001","EnableDeveloperAPI":true}
# net/data/algod.token and kmd token = 64 x "a"; net/data/kmd-v0.5/kmd_config.json: {"address":"127.0.0.1:4002"}
goal network start -r net && goal kmd start -d net/data
```

The network name `dockernet` and the ports/tokens make it identical to LocalNet for algokit-utils (`default_localnet()`,
dispenser). DevMode makes a block per transaction and lets tests move time (`/v2/devmode/blocks/offset`).

## Step 2: build and test

```bash
python3.12 -m venv .venv && source .venv/bin/activate && pip install -e '.[dev]'
python3 scripts/build.py
python -m pytest
```

## Step 3: deploy and run the demo

```bash
python3 scripts/deploy.py --network localnet --config deploy-config/localnet.json
python3 scripts/demo_local.py
```

```
1. KYC provider: ClaimIssuer + secp256k1 signing key
2. token suite through the TREXGateway
   token app 80188, ASA 80207, identity registry 80187, token ONCHAINID 80196
3. investors: ONCHAINID + signed KYC claim + opt-in + registration
   alice: ONCHAINID 80221, verified = True
   bob: ONCHAINID 80233, verified = True
4. issuance and transfer
   balances: alice 750, bob 250, supply 1000
5. negative checks
   direct ASA transfer refused by the network: True
   transfer to an unregistered wallet: Transfer not possible
   Bob's claim revoked, transfer to Bob: Transfer not possible
demo OK
```

Re-running `deploy.py` reports every step `(already done)`. Delete `deployments/` after resetting the network.
