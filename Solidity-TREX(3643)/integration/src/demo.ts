/**
 * End-to-end integration run against the LOCAL Hardhat node (chain 31337), using the suite deployed by
 * `npm run deploy:node` in the parent folder. Every step is a real transaction:
 *
 *   1. Charlie (registered, no KYC yet) receives a signed KYC claim and becomes verified
 *   2. a brand-new investor (outsider) gets an ONCHAINID, a signed claim, and is registered by the agent
 *   3. agent mints; holders transfer (with a preflight check first)
 *   4. rejections: unregistered receiver, partially frozen balance, paused token
 *   5. forced transfer, KYC revocation, event history
 *
 *   npm run demo
 */
import { Wallet, id } from "ethers";
import { assertLocalChain, loadDeployment, localSigner, provider } from "./config.js";
import { ClaimTopic, KeyPurpose, addClaim, addressKey, claimId, claimIssuerAt, deployIdentity, identityAt, signClaim } from "./onchainid.js";
import { TrexClient, revertReason } from "./trex-client.js";

/** The test-bed's TEST-ONLY KYC signing key (derived from a public string; see ../utils/constants.ts). */
const kycSigningKey = new Wallet(id("erc3643-testbed/dummy-kyc-signing-key"));
const JP = 392;

const step = (n: number, text: string) => console.log(`\n${n}. ${text}`);
const ok = (text: string) => console.log(`   OK        ${text}`);
const rejected = (text: string, reason?: string) => console.log(`   REJECTED  ${text}  ->  "${reason}"`);

async function main() {
  await assertLocalChain();
  const record = loadDeployment();
  const issuer = record.contracts.claimIssuer!;
  const oidAuthority = record.contracts.onchainid!.identityImplementationAuthority!;
  const [agent, kycProvider, alice, charlie, outsider, attacker] = (["agent", "kycProvider", "alice", "charlie", "outsider", "attacker"] as const).map(localSigner);
  const addr = Object.fromEntries(
    await Promise.all(Object.entries({ agent, kycProvider, alice, charlie, outsider, attacker }).map(async ([k, s]) => [k, await s.getAddress()])),
  ) as Record<string, string>;

  const view = new TrexClient(record.contracts, provider);
  const asAgent = view.as(agent);
  const fromBlock = await provider.getBlockNumber();
  const info = await view.tokenInfo();
  console.log(`${info.name} (${info.symbol}) at ${info.address} · supply ${info.totalSupply} · paused ${info.paused}`);

  step(1, "Charlie: KYC provider signs a claim, Charlie stores it on his ONCHAINID");
  const charlieId = (await view.investor(addr.charlie)).identity;
  const claimC = await signClaim(kycSigningKey, charlieId, issuer, ClaimTopic.KYC, `KYC=PASSED;ref=INTEG-CHARLIE;ts=${Date.now()}`);
  await addClaim(charlieId, charlie, claimC);
  ok(`claim stored; Charlie verified = ${(await view.investor(addr.charlie)).verified}`);

  step(2, "New investor (outsider): ONCHAINID + signed claim + registration");
  let outsiderId = (await view.investor(addr.outsider)).identity;
  if ((await view.investor(addr.outsider)).registered) {
    ok(`already registered with ONCHAINID ${outsiderId}`);
  } else {
    outsiderId = await deployIdentity(oidAuthority, addr.outsider, outsider);
    ok(`ONCHAINID deployed at ${outsiderId}`);
    await asAgent.registerInvestor(addr.outsider, outsiderId, JP);
    ok("agent registered the wallet (country JP)");
  }
  const claimO = await signClaim(kycSigningKey, outsiderId, issuer, ClaimTopic.KYC, `KYC=PASSED;ref=INTEG-OUTSIDER;ts=${Date.now()}`);
  await addClaim(outsiderId, outsider, claimO);
  ok(`claim stored; outsider verified = ${(await view.investor(addr.outsider)).verified}`);
  console.log(`   key check: outsider is a MANAGEMENT key of its ONCHAINID = ${await identityAt(outsiderId, provider).keyHasPurpose(addressKey(addr.outsider), KeyPurpose.MANAGEMENT)}`);

  step(3, "Issuance and transfers");
  if (info.paused) await asAgent.unpause();
  await asAgent.mint(addr.charlie, 500n);
  ok("agent minted 500 to Charlie");
  const pre = await view.as(charlie).preflightTransfer(addr.outsider, 100n);
  ok(`preflight Charlie -> outsider 100: ${pre.ok ? "would succeed" : pre.reason}`);
  await view.as(charlie).transfer(addr.outsider, 100n);
  ok("Charlie -> outsider 100");

  step(4, "Rejections (checked with preflight, nothing sent)");
  rejected("Charlie -> unregistered wallet", (await view.as(charlie).preflightTransfer(addr.attacker, 1n)).reason);
  const attackerMint = await view.as(attacker).token.mint.staticCall(addr.attacker, 1n).then(() => "would succeed", revertReason);
  rejected("attacker mints", attackerMint);
  const free = (await view.balanceOf(addr.charlie)) - (await view.investor(addr.charlie)).frozenTokens;
  await asAgent.freezePartial(addr.charlie, free);
  rejected(`Charlie sends 1 with all ${free} free tokens frozen`, (await view.as(charlie).preflightTransfer(addr.alice, 1n)).reason);
  await asAgent.unfreezePartial(addr.charlie, free);
  await asAgent.pause();
  rejected("transfer while paused", (await view.as(charlie).preflightTransfer(addr.alice, 1n)).reason);
  await asAgent.unpause();
  ok("partial freeze lifted, token unpaused");

  step(5, "Forced transfer, KYC revocation, history");
  await asAgent.forcedTransfer(addr.outsider, addr.charlie, 50n);
  ok("agent forced transfer outsider -> Charlie 50");
  const issuerContract = claimIssuerAt(issuer, kycProvider);
  await (await issuerContract.revokeClaim(claimId(issuer, ClaimTopic.KYC), outsiderId)).wait();
  ok(`KYC provider revoked the outsider's claim; verified = ${(await view.investor(addr.outsider)).verified}`);
  rejected("Charlie -> outsider after revocation", (await view.as(charlie).preflightTransfer(addr.outsider, 1n)).reason);

  const history = await view.transfers(fromBlock + 1);
  console.log(`\n   ${history.length} Transfer events in this run:`);
  for (const t of history) console.log(`     block ${t.block}  ${t.from.slice(0, 10)}… -> ${t.to.slice(0, 10)}…  ${t.value}`);
  const [c, o] = await Promise.all([view.investor(addr.charlie), view.investor(addr.outsider)]);
  console.log(`\nBalances: Charlie ${c.balance}, outsider ${o.balance}; supply ${(await view.tokenInfo()).totalSupply}`);
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
