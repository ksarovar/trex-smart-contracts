# Python-TREX: TypeScript integration (@algorandfoundation/algokit-utils v9)

A standalone package for apps and back-ends that drive the Python-TREX applications. It provides a client toolkit that sends
calls the way these contracts need, plus a token-level helper, a status report and an end-to-end local demo. Claims are
signed with **ethers** in the EVM ONCHAINID format.

```
integration/
├── src/trex.ts      PythonTrex: deploy / view (simulate) / send (simulate → place references → exact fees → send),
│                    revert reasons from the ARC-56 error map, reference distribution (AVM rules)
├── src/token.ts     TrexToken: info, investor status, preflight, holder / agent / registry actions
├── src/config.ts    algod (LocalNet or ALGOD_SERVER/PORT/TOKEN), artifacts, deployment record
├── src/status.ts    read-only report (any network)
└── src/demo.ts      end-to-end run on a local network
```

## Run against the local network

Deploy first, in `..`: `python3 scripts/deploy.py --network localnet --config deploy-config/localnet.json`. Then:

```bash
npm install
npm run status
npm run demo
npm run typecheck
```

```
1. KYC provider: ClaimIssuer + secp256k1 key (ethers)
2. token suite through the TREXGateway
   OK        token app 80725, ASA 80744, paused true
3. investors: ONCHAINID + signed claim + opt-in + registration
   OK        alice: ONCHAINID 80758, verified = true
4. issuance and transfer
   OK        preflight Alice -> Bob 250: would succeed
5. rejections
   REJECTED  direct ASA transfer (network)  ->  asset frozen
   REJECTED  Alice -> unregistered wallet  ->  Transfer not possible
   REJECTED  Alice sends with all tokens frozen  ->  Insufficient Balance
   REJECTED  transfer while paused  ->  Pausable: paused
   REJECTED  Alice -> Bob after Bob's claim was revoked  ->  Transfer not possible
```

The demo refuses to run against TestNet or MainNet. It tops up the TREXFactory and IdFactory, which pay the minimum
balances of the apps they create.

## Use in your code

```ts
import { algorand, trex } from "./src/config.js";
import { TrexToken } from "./src/token.js";

trex.reader = myAddress;                                   // funded account used for simulated reads
const token = new TrexToken(trex, 1234n);                  // token application id
console.log(await token.investor(walletAddress));          // registered, verified, identity, country, balance, frozen
const agent = algorand.account.fromMnemonic(process.env.AGENT_MNEMONIC!);
await token.mint(agent, walletAddress, 1_000n);            // grouped + referenced + fees computed automatically
const check = await token.preflightTransfer(holder, to, 10n);   // { ok, reason } via simulate
await trex.send(trex.client("ModularCompliance", mcId), "add_module", [moduleId], owner);   // any ABI method
```

`trex.send(app, method, args, signer)` works for any method of any Python-TREX contract. Pass `{ before: [txn] }` to put a
transaction in front of the call in the same group, for example the fee payment `TREXGateway.deploy_trex_suite` expects.
Holders must opt in to the token's ASA (`algorand.send.assetOptIn`) before they can receive it.

## Public networks

Set `ALGOD_SERVER` / `ALGOD_PORT` / `ALGOD_TOKEN`, `DEPLOYMENT_FILE` (for example `../deployments/testnet.json`), and
signers from mnemonics or a wallet (`algorand.account.fromMnemonic`, or a WalletConnect / Pera signer). Never commit
mnemonics. Claim signing belongs to the KYC provider's backend or HSM, and any Ethereum signer works.
