# T-REX Solidity: TypeScript integration (ethers v6)

A standalone package for apps and back-ends that talk to a deployed ERC-3643 suite: a typed client, ONCHAINID claim helpers, a read-only status report and an end-to-end demo. It doesn't need Hardhat, only `ethers` and the ABIs in `abi/`.

```
integration/
├── abi/                 ABIs copied from ../artifacts (npm run sync-abi); IdentityProxy also keeps its bytecode
├── src/config.ts        RPC, deployment record, signers (local test accounts or env keys)
├── src/trex-client.ts   TrexClient: reads, holder / agent / registry actions, preflight, events
├── src/onchainid.ts     addressKey, claimId, signClaim (EIP-191), deployIdentity, addClaim
├── src/status.ts        read-only report (any network)
└── src/demo.ts          end-to-end run on the local Hardhat node
```

## Run against the local node

```bash
# in ..   (terminal 1)  npm run node
# in ..   (terminal 2)  npm run deploy:node
npm install
npm run status            # token, claim config, investors
npm run demo              # onboarding, mint, transfers, rejections, freeze, pause, forced transfer, revocation, events
npm run typecheck
```

Output of `npm run demo` (abridged):

```
1. Charlie: KYC provider signs a claim, Charlie stores it on his ONCHAINID
   OK        claim stored; Charlie verified = true
2. New investor (outsider): ONCHAINID + signed claim + registration
   OK        ONCHAINID deployed at 0x700b6A60ce7EaaEA56F065753d8dcB9653dbAD35
   OK        agent registered the wallet (country JP)
   OK        claim stored; outsider verified = true
3. Issuance and transfers
   OK        agent minted 500 to Charlie
   OK        preflight Charlie -> outsider 100: would succeed
4. Rejections (checked with preflight, nothing sent)
   REJECTED  Charlie -> unregistered wallet  ->  "Transfer not possible"
   REJECTED  attacker mints  ->  "AgentRole: caller does not have the Agent role"
   REJECTED  Charlie sends 1 with all 400 free tokens frozen  ->  "Insufficient Balance"
   REJECTED  transfer while paused  ->  "Pausable: paused"
5. Forced transfer, KYC revocation, history
   OK        KYC provider revoked the outsider's claim; verified = false
   3 Transfer events in this run
```

The demo can be run repeatedly. It refuses to run on any chain except 31337.

## Use in your code

```ts
import { provider, envSigner, loadDeployment } from "./src/config.js";
import { TrexClient } from "./src/trex-client.js";

const trex = new TrexClient(loadDeployment().contracts, provider);
console.log(await trex.investor("0xInvestor"));             // registered, verified, identity, country, balance, frozen...

const agent = trex.as(envSigner("AGENT_PRIVATE_KEY"));
const check = await agent.preflightTransfer("0xTo", 10n);   // { ok, reason } without sending
await agent.mint("0xInvestor", 1_000n);
await agent.freezePartial("0xInvestor", 100n);
const stop = trex.onTransfer((from, to, value) => console.log(from, to, value));
```

| Area | Methods |
|---|---|
| Reads | `tokenInfo`, `claimConfig`, `balanceOf`, `isAgent`, `investor`, `preflightTransfer`, `transfers`, `onTransfer` |
| Holder | `transfer`, `approve`, `transferFrom` |
| Token agent | `mint`, `burn`, `batchMint`, `forcedTransfer`, `setFrozen`, `freezePartial`, `unfreezePartial`, `pause`, `unpause`, `recover` |
| Registry agent | `registerInvestor`, `updateCountry`, `updateIdentity`, `deleteInvestor` |
| ONCHAINID | `deployIdentity`, `signClaim`, `addClaim`, `addressKey`, `claimId`, `identityAt`, `claimIssuerAt` |

Write failures throw `"<method>: <revert reason>"`. `revertReason(e)` extracts the reason from any ethers error.

## Public networks

Set `RPC_URL`, `DEPLOYMENT_FILE` (for example `../deployments/sepolia.json`) and the keys in `.env` (see `.env.example`). `status` works anywhere. `demo` is local-only by design. Never put private keys in code. Use a KMS or hardware signer (any ethers `Signer`) in production. Claim signing belongs to the KYC provider's backend or HSM.
