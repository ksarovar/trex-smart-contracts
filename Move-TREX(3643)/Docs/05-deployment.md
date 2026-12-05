# 5. Deployment

```mermaid
flowchart TD
    A["1. publish package<br/>aptos move publish --chunked-publish (3 txs, ~137 KB)"] --> B["2. infrastructure (deterministic)<br/>id_factory::create_named, trex_factory::create_named,<br/>id_factory::add_token_factory"]
    B --> C["3. KYC provider<br/>claim_issuer::create + add its ed25519 CLAIM key"]
    C --> D["4. suite<br/>trex_factory::deploy_trex_suite (one transaction)"]
    D --> E["5. checks + deployments/NETWORK.json"]
    E --> F["6. operators: register investors, attach modules, unpause"]
```

## Safety gates in `scripts/deploy.py`

```mermaid
flowchart TD
    S["deploy.py"] --> N{"profile chain id = --network?"}
    N -->|no| X["stop"]
    N -->|yes| C{"config valid: no 0x0, limits, topics covered?"}
    C -->|no| X
    C -->|yes| I{"each trusted issuer is a ClaimIssuer on this chain?"}
    I -->|no| X
    I -->|yes| M{"mainnet: owner is an Aptos multisig and not the deployer?"}
    M -->|no| X
    M -->|yes| K{"--confirm (testnet/devnet) or CONFIRM_DEPLOYMENT=network-chainId (mainnet)?"}
    K -->|no| DRY["print plan, send nothing"]
    K -->|yes| GO["deploy"]
```

## Localnet rehearsal (performed)

| Step | Result |
|------|--------|
| chunked publish | 3 transactions, success |
| IdFactory, TREXFactory, factory registration | success |
| ClaimIssuer by the KYC profile | success |
| `deploy_trex_suite` | success, 167,677 gas units, all post-checks OK |
| investor mint attempt | rejected (agent role) |
| transfer while paused | rejected |
| `token::transfer` Alice → Bob 300 | success |
| `0x1::primary_fungible_store::transfer` Bob → Alice 50 | success through the hooks |
| wallet transfer to an unregistered account | rejected by the deposit hook |
| frozen Bob sends | rejected (`ESTORE_IS_FROZEN`) |
| agent forced transfer | success; final balances Alice 760, Bob 240, supply 1000 |
