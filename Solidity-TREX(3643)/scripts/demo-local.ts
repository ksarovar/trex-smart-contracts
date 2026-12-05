/**
 * Walk-through against a RUNNING local node, using the suite deployed by `npm run deploy:node`.
 *
 *   terminal 1:  npm run node
 *   terminal 2:  npm run deploy:node && npm run demo:node
 *
 * Reads deployments/localhost.json and plays a short story with the dummy test actors:
 * mint to Alice, Alice -> Bob, Alice -> Charlie (rejected: no KYC), freeze Bob, unfreeze.
 * Every step is a real transaction on the node, so you can watch it in the node's log.
 */
import fs from "fs";
import path from "path";
import { ethers, network } from "hardhat";
import { getActors } from "../utils/deploy-suite";

async function main() {
  const { chainId } = await ethers.provider.getNetwork();
  if (chainId !== 31337n) throw new Error(`Refusing: chainId ${chainId} is not the local Hardhat chain.`);
  const file = path.join("deployments", `${network.name}.json`);
  if (!fs.existsSync(file)) throw new Error(`${file} not found. Run 'npm run deploy:node' first (with 'npm run node' running).`);
  const record = JSON.parse(fs.readFileSync(file, "utf8"));
  const token = await ethers.getContractAt("Token", record.contracts.token);
  const ir = await ethers.getContractAt("IdentityRegistry", record.contracts.identityRegistry);
  if ((await ethers.provider.getCode(record.contracts.token)) === "0x") {
    throw new Error("No contract at the recorded token address. The node was restarted: run 'npm run deploy:node' again.");
  }
  const { agent, alice, bob, charlie } = await getActors();

  const show = async (title: string) => {
    const [a, b, c, s] = await Promise.all([
      token.balanceOf(alice.address),
      token.balanceOf(bob.address),
      token.balanceOf(charlie.address),
      token.totalSupply(),
    ]);
    console.log(`   ${title.padEnd(34)} Alice ${a}  Bob ${b}  Charlie ${c}  (supply ${s})`);
  };
  const step = (n: number, text: string) => console.log(`\n${n}. ${text}`);
  const reason = (e: unknown) => {
    const msg = e instanceof Error ? e.message : String(e);
    return /reason string '([^']*)'/.exec(msg)?.[1] ?? (e as { reason?: string }).reason ?? msg;
  };

  console.log(`Token ${await token.name()} (${await token.symbol()}) at ${record.contracts.token}`);
  console.log(`Verified: Alice ${await ir.isVerified(alice.address)}, Bob ${await ir.isVerified(bob.address)}, Charlie ${await ir.isVerified(charlie.address)}`);
  await show("start");

  step(1, "Agent mints 1000 to Alice");
  await (await token.connect(agent).mint(alice.address, 1000n)).wait();
  await show("after mint");

  step(2, "Alice transfers 300 to Bob (both KYC-verified)");
  await (await token.connect(alice).transfer(bob.address, 300n)).wait();
  await show("after transfer");

  step(3, "Alice tries to transfer 50 to Charlie (no KYC claim)");
  try {
    await token.connect(alice).transfer.staticCall(charlie.address, 50n);
    console.log("   unexpected: transfer would succeed");
  } catch (e) {
    console.log(`   rejected as expected: "${reason(e)}"`);
  }

  step(4, "Agent freezes Bob; Bob tries to send 10 back");
  await (await token.connect(agent).setAddressFrozen(bob.address, true)).wait();
  try {
    await token.connect(bob).transfer.staticCall(alice.address, 10n);
  } catch (e) {
    console.log(`   rejected as expected: "${reason(e)}"`);
  }

  step(5, "Agent unfreezes Bob; Bob sends 10 back");
  await (await token.connect(agent).setAddressFrozen(bob.address, false)).wait();
  await (await token.connect(bob).transfer(alice.address, 10n)).wait();
  await show("end");
  console.log("\nDone. Run again to repeat (balances keep growing until the node is restarted).");
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
