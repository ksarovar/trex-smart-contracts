/**
 * End-to-end integration run on starknet-devnet against the suite in ../deployments/devnet.json
 * (after ../scripts/deploy.py --network devnet and ../scripts/demo_local.py, which sets up KYC topic + ClaimIssuer).
 *
 *   1. KYC provider registers a fresh Ethereum (secp256k1) signing key on its ClaimIssuer
 *   2. investor (devnet account #3) gets an ONCHAINID from the IdFactory and stores a claim signed with ethers
 *   3. agent registers + mints in ONE multicall transaction; investor transfers (preflight first)
 *   4. rejections by fee estimation: unregistered receiver, non-agent mint, partially frozen balance, paused token
 *   5. forced transfer, KYC revocation, Transfer event history
 *
 *   npm run demo
 */
import { Wallet } from "ethers";
import { devnetAccounts, loadDeployment, provider } from "./config.js";
import { felt } from "./codec.js";
import { KYC_TOPIC, KeyPurpose, StarknetTrexClient, addressKey, signClaim } from "./trex-client.js";

const JP = 392;
const step = (n: number, text: string) => console.log(`\n${n}. ${text}`);
const ok = (text: string) => console.log(`   OK        ${text}`);
const rejected = (text: string, reason?: string) => console.log(`   REJECTED  ${text}  ->  ${reason}`);
const short = (a: string) => `${a.slice(0, 10)}…`;

async function main() {
  const { record, suite } = loadDeployment();
  const trex = new StarknetTrexClient(provider, suite, record.contracts.idFactory);
  const accounts = await devnetAccounts(); // throws unless the node is starknet-devnet
  const [agent, alice, , investor, stranger] = accounts; // #0 owner/agent/issuer manager, #1 Alice, #3 investor, #4 unregistered
  const [issuer] = (await trex.claimConfig()).trustedIssuers;
  if (!issuer) throw new Error("No trusted issuer yet: run ../scripts/demo_local.py once (it deploys the KYC ClaimIssuer).");
  const fromBlock = (await provider.getBlockNumber()) + 1;

  const info = await trex.tokenInfo();
  console.log(`${info.name} (${info.symbol}) at ${short(info.address)} · supply ${info.totalSupply} · paused ${info.paused}`);

  step(1, "KYC provider registers a fresh Ethereum signing key (secp256k1) on its ClaimIssuer");
  const kycSigner = Wallet.createRandom();
  await trex.addClaimKey(agent, issuer, kycSigner.address);
  ok(`signer ${kycSigner.address} is a CLAIM key = ${await trex.keyHasPurpose(issuer, addressKey(kycSigner.address), KeyPurpose.CLAIM)}`);

  step(2, `Investor ${short(investor.address)}: ONCHAINID + signed claim`);
  let identity = await trex.identityOf(investor.address);
  if (BigInt(identity) === 0n) {
    identity = await trex.createIdentity(agent, investor.address, `integration-${investor.address}`);
    ok(`IdFactory deployed ONCHAINID ${short(identity)}`);
  } else ok(`existing ONCHAINID ${short(identity)}`);
  const claim = await signClaim(kycSigner, identity, KYC_TOPIC, `KYC=PASSED;ref=INTEG-${Date.now()}`);
  await trex.addClaim(investor, identity, issuer, claim);
  ok("claim signed with ethers (EIP-191) and stored; validated on chain by the ClaimIssuer");

  step(3, "Agent registers + mints in one multicall; investor transfers");
  if ((await trex.tokenInfo()).paused) await trex.unpause(agent);
  const registered = (await trex.investor(investor.address)).registered;
  await trex.batch(agent, [
    ...(registered ? [] : [{ contractAddress: suite.identityRegistry, entrypoint: "register_identity", calldata: [investor.address, identity, felt(JP)] }]),
    trex.mintCall(investor.address, 500n),
  ]);
  ok(`${registered ? "already registered; " : "registered (JP) and "}minted 500 in one transaction; verified = ${(await trex.investor(investor.address)).verified}`);
  ok(`preflight investor -> Alice 100: ${(await trex.preflightTransfer(investor, alice.address, 100n)).ok ? "would succeed" : "fails"}`);
  await trex.transfer(investor, alice.address, 100n);
  ok("investor -> Alice 100");

  step(4, "Rejections (fee estimation executes the call, nothing is sent)");
  rejected("investor -> unregistered wallet", (await trex.preflightTransfer(investor, stranger.address, 1n)).reason);
  rejected("investor mints", (await trex.preflight(investor, trex.mintCall(investor.address, 1n))).reason);
  const s = await trex.investor(investor.address);
  await trex.freezePartial(agent, investor.address, s.balance - s.frozenTokens);
  rejected("send with all tokens partially frozen", (await trex.preflightTransfer(investor, alice.address, 1n)).reason);
  await trex.unfreezePartial(agent, investor.address, s.balance - s.frozenTokens);
  await trex.pause(agent);
  rejected("transfer while paused", (await trex.preflightTransfer(investor, alice.address, 1n)).reason);
  await trex.unpause(agent);
  ok("partial freeze lifted, token unpaused");

  step(5, "Forced transfer, KYC revocation, history");
  await trex.forcedTransfer(agent, investor.address, alice.address, 50n);
  ok("agent forced transfer investor -> Alice 50");
  await trex.revokeClaim(agent, issuer, identity, KYC_TOPIC);
  ok(`KYC provider revoked the claim; verified = ${(await trex.investor(investor.address)).verified}`);
  rejected("Alice -> investor after revocation", (await trex.preflightTransfer(alice, investor.address, 1n)).reason);

  const history = await trex.transfers(fromBlock);
  console.log(`\n   ${history.length} Transfer events in this run:`);
  for (const t of history) console.log(`     block ${t.block}  ${short(t.from)} -> ${short(t.to)}  ${t.value}`);
  const [inv, al] = await Promise.all([trex.investor(investor.address), trex.investor(alice.address)]);
  console.log(`\nBalances: investor ${inv.balance}, Alice ${al.balance}; supply ${(await trex.tokenInfo()).totalSupply}`);
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
