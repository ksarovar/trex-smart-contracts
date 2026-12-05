# 14. Guide: run a Hardhat node and test locally

This guide starts a persistent local blockchain, deploys the full ERC-3643 suite to it, plays a short demo, pokes
at the contracts by hand, and runs the test suite against the same node. Everything stays on your machine
(chain id 31337, free test ETH, dummy accounts).

```mermaid
flowchart LR
    A["Terminal 1<br/>npm run node"] --> N(("local node<br/>127.0.0.1:8545"))
    B["Terminal 2<br/>npm run deploy:node"] --> N
    C["npm run demo:node"] --> N
    D["npx hardhat console<br/>--network localhost"] --> N
    E["npm run test:node"] --> N
    B --> J[("deployments/localhost.json")]
    J --> C & D
```

> In-process vs node: `npm test` and `npm run deploy:local` use a throw-away in-memory chain that disappears when
> the command ends. The node below keeps running, so contracts and balances persist between commands until you
> stop it.

---

## Step 0: one-time setup

```bash
cd "Solidity-TREX(3643)"
npm install
npm run compile
```

## Step 1: start the node (terminal 1)

```bash
npm run node
```

Expected output:

```
Started HTTP and WebSocket JSON-RPC server at http://127.0.0.1:8545/

Accounts
========
WARNING: These accounts, and their private keys, are publicly known.
Any funds sent to them on Mainnet or any other live network WILL BE LOST.

Account #0: 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266 (10000 ETH)
...
```

Leave this terminal open. It logs every transaction (hash, sender, gas used, block).

The first accounts are the project's test actors:

| Account # | Actor | Role after deploy |
|-----------|-------|-------------------|
| 0 | admin | owner of every contract |
| 1 | agent | token + identity-registry agent |
| 2 | kycProvider | manages the KYC ClaimIssuer |
| 3 | Alice | verified investor |
| 4 | Bob | verified investor |
| 5 | Charlie | registered, no KYC claim |
| 6 | David | registered, expired claim |
| 7 | attacker | no role |
| 8 | aliceNewWallet | for recovery tests |
| 9 | outsider | no identity |

## Step 2: deploy the suite to the node (terminal 2)

```bash
npm run deploy:node
```

You will see steps `0` to `14`, then 21 `OK` connection checks, then:

```
Token Test Security Token (TST) at 0xc6e7DF5E7b4f2A278906862b61205850344D4e7d
Deployment record written to deployments/localhost.json
```

`deployments/localhost.json` holds every address, role and investor status. It is git-ignored, because it is only
valid for this running node.

## Step 3: run the demo

```bash
npm run demo:node
```

Output:

```
Verified: Alice true, Bob true, Charlie false
   start                              Alice 0  Bob 0  Charlie 0  (supply 0)

1. Agent mints 1000 to Alice
   after mint                         Alice 1000  Bob 0  Charlie 0  (supply 1000)

2. Alice transfers 300 to Bob (both KYC-verified)
   after transfer                     Alice 700  Bob 300  Charlie 0  (supply 1000)

3. Alice tries to transfer 50 to Charlie (no KYC claim)
   rejected as expected: "Transfer not possible"

4. Agent freezes Bob; Bob tries to send 10 back
   rejected as expected: "wallet is frozen"

5. Agent unfreezes Bob; Bob sends 10 back
   end                                Alice 710  Bob 290  Charlie 0  (supply 1000)
```

Run it again and the balances keep growing, because the state persists on the node.

```mermaid
sequenceDiagram
    participant Ag as agent
    participant A as Alice
    participant B as Bob
    participant C as Charlie
    participant T as Token
    Ag->>T: mint(Alice, 1000)
    A->>T: transfer(Bob, 300)
    A--xT: transfer(Charlie, 50) rejected, no KYC
    Ag->>T: setAddressFrozen(Bob, true)
    B--xT: transfer(Alice, 10) rejected, frozen
    Ag->>T: setAddressFrozen(Bob, false)
    B->>T: transfer(Alice, 10)
```

## Step 4: explore by hand in the console

```bash
npx hardhat console --network localhost
```

Then type, one line at a time:

```js
const t = await ethers.getContractAt("Token", require("./deployments/localhost.json").contracts.token)
const [admin, agent, kyc, alice, bob, charlie] = await ethers.getSigners()

await t.name()                                    // 'Test Security Token'
(await t.balanceOf(alice.address)).toString()     // e.g. '710'

const ir = await ethers.getContractAt("IdentityRegistry", await t.identityRegistry())
await ir.isVerified(alice.address)                // true
await ir.isVerified(charlie.address)              // false

await (await t.connect(agent).mint(bob.address, 5)).wait()   // agent mints 5 to Bob
(await t.balanceOf(bob.address)).toString()

await t.connect(alice).transfer(charlie.address, 1)
// -> reverted with reason string 'Transfer not possible'

await t.connect(alice).mint(alice.address, 1)
// -> reverted with reason string 'AgentRole: caller does not have the Agent role'

.exit
```

Useful extras:

```js
await t.paused()                                     // false
await (await t.connect(agent).pause()).wait()        // now transfers revert 'Pausable: paused'
await (await t.connect(agent).unpause()).wait()
await t.getFrozenTokens(bob.address)
await ethers.provider.getBlockNumber()
```

## Step 5: run the test suite against the node

```bash
npm run test:node
```

```
  199 passing
```

The tests deploy their own fresh suites and use node snapshots (`loadFixture`), so they don't disturb the
deployment from Step 2. `demo:node` still works afterwards.

Run a single file against the node:

```bash
npx hardhat test test/integration/kyc-lifecycle.e2e.test.ts --network localhost
```

## Step 6: optional, use MetaMask with the node

1. MetaMask → *Add network manually*: RPC `http://127.0.0.1:8545`, chain id `31337`, symbol `ETH`.
2. *Import account* with a private key printed by `npm run node` (e.g. Account #3 = Alice).
3. *Import token* with the token address from `deployments/localhost.json` (decimals `0`).

Only ever import these keys on the local network. They are public and anything sent to them on a real network is
lost.

## Step 7: stop or reset

* Stop the node: `Ctrl + C` in terminal 1. All state is gone.
* Start fresh: `npm run node` again, then `npm run deploy:node`.

## Troubleshooting

| Symptom | Cause / fix |
|---------|-------------|
| `deployments/localhost.json not found` | Run `npm run deploy:node` first (with the node running). |
| `No contract at the recorded token address` | The node was restarted. Run `npm run deploy:node` again. |
| `connect ECONNREFUSED 127.0.0.1:8545` | The node is not running. Start it in terminal 1. |
| `EADDRINUSE :8545` when starting the node | Another node is already running. Stop it, or use `npx hardhat node --port 8546` and set `LOCALHOST_RPC_URL=http://127.0.0.1:8546` in `.env`. |
| MetaMask "nonce too high" after a restart | MetaMask → Settings → Advanced → *Clear activity tab data*. |
| `Solidity 0.8.39 is not fully supported yet` | Informational only (Hardhat stack traces). See README "Compiler". |
