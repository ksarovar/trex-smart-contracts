/**
 * End-to-end run on a LOCAL network (dummy data), after `python3 scripts/deploy.py --network localnet` in ..:
 *   1. KYC provider: ClaimIssuer app + Ethereum (secp256k1) signing key from ethers
 *   2. a token suite through the TREXGateway (one application call)
 *   3. Alice and Bob: ONCHAINID from the IdFactory, claim signed with ethers (EIP-191), ASA opt-in, registration
 *   4. agent unpauses and mints; Alice -> Bob, with a preflight check
 *   5. rejections: direct ASA transfer (network), unregistered receiver, partial freeze, pause, revoked claim
 *
 *   npm run demo
 */
import { microAlgo } from "@algorandfoundation/algokit-utils";
import algosdk from "algosdk";
import { AbiCoder, Wallet, getBytes, keccak256, toUtf8Bytes } from "ethers";
import { algorand, assertLocalNetwork, loadDeployment, trex } from "./config.js";
import { TrexToken } from "./token.js";
import { publicKey } from "./trex.js";

const KYC = 1n;
const coder = AbiCoder.defaultAbiCoder();
const ok = (t: string) => console.log(`   OK        ${t}`);
const rejected = (t: string, r?: string) => console.log(`   REJECTED  ${t}  ->  ${r}`);

async function main() {
  await assertLocalNetwork();
  const d = loadDeployment();
  const dispenser = await algorand.account.localNetDispenser();
  trex.reader = dispenser.addr.toString();
  const fund = async (algo: number) => {
    const a = algorand.account.random();
    await algorand.send.payment({ sender: dispenser.addr, receiver: a.addr, amount: microAlgo(BigInt(algo * 1e6)) });
    return a;
  };
  const [owner, agent, kyc, alice, bob, stranger] = await Promise.all([20, 20, 20, 10, 10, 10].map(fund));

  console.log("1. KYC provider: ClaimIssuer + secp256k1 key (ethers)");
  const issuer = await trex.deploy("ClaimIssuer", kyc, [kyc.addr.toString()], 1);
  await trex.send(issuer, "initialize", [], kyc);
  const signer = Wallet.createRandom();
  await trex.send(issuer, "add_key", [getBytes(keccak256(coder.encode(["address"], [signer.address]))), 3n, 1n], kyc);
  ok(`ClaimIssuer app ${issuer.appId}, signer ${signer.address}`);

  console.log("2. token suite through the TREXGateway");
  // the factories pay the minimum balances of what they create (suite apps, identities): keep them funded
  for (const app of [d.apps.trexFactory, d.apps.idFactory]) {
    await algorand.send.payment({ sender: dispenser.addr, receiver: algosdk.getApplicationAddress(BigInt(app)), amount: microAlgo(5_000_000n) });
  }
  const gw = trex.client("TREXGateway", BigInt(d.apps.trexGateway));
  if (!(await trex.view<boolean>(gw, "is_deployer", [dispenser.addr.toString()]))) await trex.send(gw, "add_deployer", [dispenser.addr.toString()], dispenser);
  const name = `TS Demo Bond ${issuer.appId}`;
  const details = [owner.addr.toString(), name, "TSDB", 0, 0n, 0n, [agent.addr.toString()], [agent.addr.toString()], [], []];
  const tokenId = await trex.send<bigint>(gw, "deploy_trex_suite", [details, [[KYC], [issuer.appId], [[KYC]]]], dispenser);
  const tok = new TrexToken(trex, tokenId);
  const info = await tok.info();
  ok(`token app ${tokenId}, ASA ${info.asset}, paused ${info.paused}`);

  console.log("3. investors: ONCHAINID + signed claim + opt-in + registration");
  const idf = trex.client("IdFactory", BigInt(d.apps.idFactory));
  const ids: Record<string, bigint> = {};
  for (const [label, who, country] of [["alice", alice, 840], ["bob", bob, 826]] as const) {
    const identityId = await trex.send<bigint>(idf, "create_identity", [who.addr.toString(), `${label}-${tokenId}`], dispenser);
    const identity = trex.client("Identity", identityId);
    const data = toUtf8Bytes(`KYC=PASSED;ref=TS-${label.toUpperCase()}`);
    const digest = keccak256(coder.encode(["bytes32", "uint256", "bytes"], [publicKey(identity.appAddress.toString()), KYC, data]));
    const sig = getBytes(await signer.signMessage(getBytes(digest)));
    await trex.send(identity, "add_claim", [KYC, 1n, issuer.appId, sig, data, ""], who);
    await algorand.send.assetOptIn({ sender: who.addr, assetId: info.asset });
    await tok.registerInvestor(agent, who.addr.toString(), identityId, country);
    ids[label] = identityId;
    ok(`${label}: ONCHAINID ${identityId}, verified = ${(await tok.investor(who.addr.toString())).verified}`);
  }

  console.log("4. issuance and transfer");
  await tok.unpause(agent);
  await tok.mint(agent, alice.addr.toString(), 1000n);
  const pre = await tok.preflightTransfer(alice, bob.addr.toString(), 250n);
  ok(`preflight Alice -> Bob 250: ${pre.ok ? "would succeed" : pre.reason}`);
  await tok.transfer(alice, bob.addr.toString(), 250n);
  ok(`balances: Alice ${(await tok.investor(alice.addr.toString())).balance}, Bob ${(await tok.investor(bob.addr.toString())).balance}`);

  console.log("5. rejections");
  try {
    await algorand.send.assetTransfer({ sender: alice.addr, receiver: bob.addr, assetId: info.asset, amount: 1n });
  } catch (e) {
    rejected("direct ASA transfer (network)", /frozen/.test(String(e)) ? "asset frozen" : String(e).slice(0, 80));
  }
  await algorand.send.assetOptIn({ sender: stranger.addr, assetId: info.asset });
  rejected("Alice -> unregistered wallet", (await tok.preflightTransfer(alice, stranger.addr.toString(), 1n)).reason);
  await tok.freezePartial(agent, alice.addr.toString(), 750n);
  rejected("Alice sends with all tokens frozen", (await tok.preflightTransfer(alice, bob.addr.toString(), 1n)).reason);
  await tok.unfreezePartial(agent, alice.addr.toString(), 750n);
  await tok.pause(agent);
  rejected("transfer while paused", (await tok.preflightTransfer(alice, bob.addr.toString(), 1n)).reason);
  await tok.unpause(agent);
  const claimId = getBytes(keccak256(coder.encode(["bytes32", "uint256"], [publicKey(issuer.appAddress.toString()), KYC])));
  await trex.send(issuer, "revoke_claim", [claimId, ids.bob], kyc);
  rejected("Alice -> Bob after Bob's claim was revoked", (await tok.preflightTransfer(alice, bob.addr.toString(), 1n)).reason);
  console.log(`\nsupply ${(await tok.info()).totalSupply} · demo OK`);
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
