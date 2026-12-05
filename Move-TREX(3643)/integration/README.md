# T-REX Aptos: TypeScript integration (@aptos-labs/ts-sdk)

A standalone package that drives the Move T-REX package on Aptos: a typed client, ed25519 claim signing, transaction simulation (preflight), a status report and an end-to-end demo.

```
integration/
├── src/config.ts        node / faucet URLs, deployment record, accounts from Aptos CLI profiles
├── src/trex-client.ts   AptosTrexClient: views, entry functions, simulation, ONCHAINID + claims
├── src/status.ts        read-only report (any network)
└── src/demo.ts          end-to-end run on a localnet
```

## Run against the localnet

Follow `../Docs/11-localnet-guide.md` steps 1–5 (localnet, profiles, `deploy.py`, ClaimIssuer, suite). Then:

```bash
npm install
npm run status
npm run demo        # uses CLI profiles agent / kyc / alice (APTOS_CONFIG points at the CLI config.yaml)
npm run typecheck
```

Output of `npm run demo` (abridged):

```
1. KYC provider adds a fresh ed25519 CLAIM key to its ClaimIssuer
2. New investor: account, ONCHAINID, signed claim, registration
   OK        account 0x0ccf… funded by the local faucet
   OK        ONCHAINID 0x55a0…
   OK        signed KYC claim stored (checked on chain by the identity)
   OK        agent registered the wallet (JP); verified = true
3. Issuance and transfers
   OK        investor -> Alice 100 (token::transfer)
   OK        Alice -> investor 10 (primary_fungible_store::transfer, checked by the hooks)
4. Rejections (simulated, nothing submitted)
   REJECTED  investor -> unregistered wallet  ->  token: E_TRANSFER_NOT_POSSIBLE
   REJECTED  investor mints  ->  roles: E_NOT_AGENT
   REJECTED  send with all tokens partially frozen  ->  token: E_INSUFFICIENT_BALANCE
   REJECTED  transfer while paused  ->  token: E_PAUSED
5. Forced transfer and KYC revocation
   REJECTED  Alice -> investor after revocation  ->  token: E_TRANSFER_NOT_POSSIBLE
```

Each run creates a fresh investor account. The demo refuses to run on any chain except 4 (localnet).

## Use in your code

```ts
import { aptos, loadDeployment, profileAccount } from "./src/config.js";
import { AptosTrexClient } from "./src/trex-client.js";

const trex = new AptosTrexClient(aptos, loadDeployment());
const agent = profileAccount("agent");
await trex.mint(agent, "0xInvestor", 1_000n);
const sim = await trex.preflightTransfer(agent, "0xTo", 5n);   // { ok, reason } via simulation
console.log(await trex.investor("0xInvestor"));
```

| Area | Methods |
|---|---|
| Reads | `tokenInfo`, `claimConfig`, `balanceOf`, `investor`, `view`, `preflight`, `preflightTransfer` |
| Holder | `transfer`, `walletTransfer` (plain FA transfer, still checked by the hooks), `approve` |
| Token agent | `mint`, `burn`, `forcedTransfer`, `setFrozen`, `freezePartial`, `unfreezePartial`, `pause`, `unpause`, `recover` |
| Registry agent | `registerInvestor`, `updateCountry`, `deleteInvestor` |
| ONCHAINID | `createIdentity`, `addClaimKey`, `signClaim` (ed25519 over the on-chain `claim_digest`), `addClaim`, `claimId`, `revokeClaim` |

`submit(signer, function, args)` and `view(module, name, args)` reach any other function of the package.

## Public networks

Set `APTOS_NETWORK=testnet|mainnet`, `APTOS_NODE_URL`, `DEPLOYMENT_FILE` and use CLI profiles created for that network (`aptos init --network testnet`). Keys are read from the CLI config at runtime and never copied. In production, sign with a wallet adapter, KMS or hardware key. Claim signing belongs to the KYC provider's backend or HSM.
