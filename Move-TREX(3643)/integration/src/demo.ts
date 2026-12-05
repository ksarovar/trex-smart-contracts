/**
 * End-to-end integration run on an Aptos LOCALNET (chain 4) against the suite in ../deployments/local.json.
 *
 *   1. KYC provider adds a fresh ed25519 CLAIM key to its ClaimIssuer
 *   2. a brand-new investor account (funded by the local faucet) creates its ONCHAINID, stores a signed KYC claim,
 *      and is registered by the agent
 *   3. agent mints; transfers via token::transfer and via an ordinary fungible-asset wallet transfer (hooks)
 *   4. rejections by simulation: unregistered receiver, non-agent mint, partially frozen balance, paused token
 *   5. forced transfer and KYC revocation
 *
 *   npm run demo        (profiles agent / kyc / alice from the Aptos CLI config, see .env.example)
 */
import { Account, Ed25519PrivateKey } from "@aptos-labs/ts-sdk";
import { aptos, assertLocalChain, loadDeployment, profileAccount } from "./config.js";
import { AptosTrexClient, KYC_TOPIC } from "./trex-client.js";

const JP = 392;
const step = (n: number, text: string) => console.log(`\n${n}. ${text}`);
const ok = (text: string) => console.log(`   OK        ${text}`);
const rejected = (text: string, reason?: string) => console.log(`   REJECTED  ${text}  ->  ${reason}`);

async function main() {
  await assertLocalChain();
  const record = loadDeployment();
  const trex = new AptosTrexClient(aptos, record);
  const agent = profileAccount(process.env.AGENT_PROFILE ?? "agent");
  const kyc = profileAccount(process.env.KYC_PROFILE ?? "kyc");
  const alice = profileAccount(process.env.ALICE_PROFILE ?? "alice");
  const [issuer] = (await trex.claimConfig()).trustedIssuers;
  if (!issuer) throw new Error("The suite has no trusted issuer; deploy it with a ClaimIssuer (see ../Docs/11-localnet-guide.md)");

  const info = await trex.tokenInfo();
  console.log(`${info.name} (${info.symbol}) at ${info.address} · supply ${info.totalSupply} · paused ${info.paused}`);

  step(1, "KYC provider adds a fresh ed25519 CLAIM key to its ClaimIssuer");
  const claimKey = Ed25519PrivateKey.generate();
  await trex.addClaimKey(kyc, issuer, claimKey);
  ok(`claim key ${claimKey.publicKey().toString().slice(0, 18)}… on issuer ${issuer.slice(0, 12)}…`);

  step(2, "New investor: account, ONCHAINID, signed claim, registration");
  const investor = Account.generate();
  const wallet = investor.accountAddress.toString();
  await aptos.fundAccount({ accountAddress: investor.accountAddress, amount: 500_000_000, options: { waitForIndexer: false } });
  ok(`account ${wallet} funded by the local faucet`);
  const identity = await trex.createIdentity(investor);
  ok(`ONCHAINID ${identity}`);
  const claim = await trex.signClaim(claimKey, identity, KYC_TOPIC, `KYC=PASSED;ref=INTEG-${Date.now()}`);
  await trex.addClaim(investor, identity, issuer, claim);
  ok("signed KYC claim stored (checked on chain by the identity)");
  await trex.registerInvestor(agent, wallet, identity, JP);
  ok(`agent registered the wallet (JP); verified = ${(await trex.investor(wallet)).verified}`);

  step(3, "Issuance and transfers");
  if ((await trex.tokenInfo()).paused) await trex.unpause(agent);
  await trex.mint(agent, wallet, 500n);
  ok("agent minted 500 to the investor");
  ok(`preflight investor -> Alice 100: ${(await trex.preflightTransfer(investor, alice.accountAddress.toString(), 100n)).ok ? "would succeed" : "fails"}`);
  await trex.transfer(investor, alice.accountAddress.toString(), 100n);
  ok("investor -> Alice 100 (token::transfer)");
  await trex.walletTransfer(alice, wallet, 10n);
  ok("Alice -> investor 10 (primary_fungible_store::transfer, checked by the hooks)");

  step(4, "Rejections (simulated, nothing submitted)");
  rejected("investor -> unregistered wallet", (await trex.preflightTransfer(investor, kyc.accountAddress.toString(), 1n)).reason);
  rejected("investor mints", (await trex.preflight(investor, `${trex.pkg}::token::mint`, [record.suite.token, wallet, 1n])).reason);
  const s = await trex.investor(wallet);
  await trex.freezePartial(agent, wallet, s.balance - s.frozenTokens);
  rejected("send with all tokens partially frozen", (await trex.preflightTransfer(investor, alice.accountAddress.toString(), 1n)).reason);
  await trex.unfreezePartial(agent, wallet, s.balance - s.frozenTokens);
  await trex.pause(agent);
  rejected("transfer while paused", (await trex.preflightTransfer(investor, alice.accountAddress.toString(), 1n)).reason);
  await trex.unpause(agent);
  ok("partial freeze lifted, token unpaused");

  step(5, "Forced transfer and KYC revocation");
  await trex.forcedTransfer(agent, wallet, alice.accountAddress.toString(), 50n);
  ok("agent forced transfer investor -> Alice 50");
  await trex.revokeClaim(kyc, issuer, identity, KYC_TOPIC);
  ok(`KYC provider revoked the claim; verified = ${(await trex.investor(wallet)).verified}`);
  rejected("Alice -> investor after revocation", (await trex.preflightTransfer(alice, wallet, 1n)).reason);

  const [inv, al] = await Promise.all([trex.investor(wallet), trex.investor(alice.accountAddress.toString())]);
  console.log(`\nBalances: investor ${inv.balance}, Alice ${al.balance}; supply ${(await trex.tokenInfo()).totalSupply}`);
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
