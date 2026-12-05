# T-REX Starknet: TypeScript integration (starknet.js v10)

A standalone package that drives the Cairo T-REX contracts on Starknet: a client, Cairo calldata codec, claim signing with **ethers** (the same EIP-191 / secp256k1 format as ONCHAINID on Ethereum), fee-estimation preflight, multicall batches, event history, a status report and an end-to-end demo.

```
integration/
├── src/config.ts        RPC, deployment record, accounts (devnet predeployed or env)
├── src/codec.ts         felt / u256 / bool / ByteArray encoding and decoding (no ABI needed)
├── src/trex-client.ts   StarknetTrexClient: reads, holder / agent / registry actions, multicall, preflight, events, ONCHAINID
├── src/status.ts        read-only report (any network)
└── src/demo.ts          end-to-end run on starknet-devnet
```

## Run against starknet-devnet

Follow `../Docs/11-devnet-guide.md` (start devnet, `deploy.py --network devnet`, `demo_local.py`, which sets up the KYC ClaimIssuer). Then:

```bash
npm install
npm run status
npm run demo
npm run typecheck
```

Output of `npm run demo` (abridged):

```
1. KYC provider registers a fresh Ethereum signing key (secp256k1) on its ClaimIssuer
   OK        signer 0xE4C8…e11A is a CLAIM key = true
2. Investor 0x4f348398…: ONCHAINID + signed claim
   OK        IdFactory deployed ONCHAINID 0x5c257c85…
   OK        claim signed with ethers (EIP-191) and stored; validated on chain by the ClaimIssuer
3. Agent registers + mints in one multicall; investor transfers
   OK        registered (JP) and minted 500 in one transaction; verified = true
4. Rejections (fee estimation executes the call, nothing is sent)
   REJECTED  investor -> unregistered wallet  ->  Transfer not possible
   REJECTED  investor mints  ->  AgentRole: caller not Agent
   REJECTED  send with all tokens partially frozen  ->  Insufficient Balance
   REJECTED  transfer while paused  ->  Pausable: paused
5. Forced transfer, KYC revocation, history
   REJECTED  Alice -> investor after revocation  ->  Transfer not possible
   3 Transfer events in this run
```

The demo can be run repeatedly. It only works on starknet-devnet, because it needs `devnet_getPredeployedAccounts`.

## Use in your code

```ts
import { envAccount, loadDeployment, provider } from "./src/config.js";
import { StarknetTrexClient } from "./src/trex-client.js";

const { record, suite } = loadDeployment();
const trex = new StarknetTrexClient(provider, suite, record.contracts.idFactory);
const agent = envAccount("AGENT");                                  // AGENT_ADDRESS / AGENT_PRIVATE_KEY
await trex.batch(agent, [trex.mintCall("0xA", 100n), trex.mintCall("0xB", 200n)]);   // one transaction
console.log(await trex.preflightTransfer(agent, "0xTo", 1n));       // { ok, reason }
console.log(await trex.transfers(0));                                // Transfer event history
```

| Area | Methods |
|---|---|
| Reads | `tokenInfo`, `claimConfig`, `balanceOf`, `isAgent`, `investor`, `transfers`, `call`, `preflight`, `preflightTransfer` |
| Holder | `transfer`, `approve`, `transferFrom` |
| Token agent | `mint` / `mintCall`, `burn`, `forcedTransfer`, `setFrozen`, `freezePartial`, `unfreezePartial`, `pause`, `unpause`, `recover`, `batch` |
| Registry agent | `registerInvestor`, `updateCountry`, `deleteInvestor` |
| ONCHAINID | `createIdentity`, `identityOf`, `addClaimKey`, `signClaim`, `addClaim`, `revokeClaim`, `keyHasPurpose`, `addressKey`, `claimId` |

Errors read like `"transfer: Transfer not possible"`: the innermost Cairo panic message.

## Public networks

Set `STARKNET_RPC_URL`, `DEPLOYMENT_FILE` (for example `../deployments/sepolia.json`) and `<ROLE>_ADDRESS` / `<ROLE>_PRIVATE_KEY` for deployed accounts (Argent, Braavos or OpenZeppelin). Tips are estimated automatically unless `STARKNET_TIP` is set. In production, sign through a wallet (get-starknet) or a KMS-backed signer. Claim signing belongs to the KYC provider's backend or HSM, and any Ethereum signer works.
