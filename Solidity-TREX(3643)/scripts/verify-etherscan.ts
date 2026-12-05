/**
 * Verify every contract of a production deployment on Etherscan.
 *
 *   npm run verify:sepolia
 *   npm run verify:mainnet
 *
 * Reads deployments/<network>-production.json (written by deploy-production.ts) and needs
 * ETHERSCAN_API_KEY in .env. Must run with the same compiler settings as the deployment
 * (the npm scripts pin solc 0.8.17 / london).
 */
import fs from "fs";
import path from "path";
import hre, { network } from "hardhat";

async function main() {
  if (!process.env.ETHERSCAN_API_KEY) throw new Error("ETHERSCAN_API_KEY is not set in .env");
  const file = path.join("deployments", `${network.name}-production.json`);
  if (!fs.existsSync(file)) throw new Error(`${file} not found. Deploy first.`);
  const record = JSON.parse(fs.readFileSync(file, "utf8"));
  const entries: { name: string; address: string; contract: string; constructorArguments: unknown[] }[] = record.verification;

  let ok = 0;
  const failed: string[] = [];
  for (const e of entries) {
    console.log(`\n-- ${e.name} ${e.address}`);
    try {
      await hre.run("verify:verify", { address: e.address, contract: e.contract, constructorArguments: e.constructorArguments });
      ok++;
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      if (/already verified/i.test(msg)) {
        console.log("   already verified");
        ok++;
      } else {
        console.log(`   FAILED: ${msg.split("\n")[0]}`);
        failed.push(e.name);
      }
    }
  }
  console.log(`\n${ok}/${entries.length} verified.`);
  if (failed.length) {
    console.log(`Failed: ${failed.join(", ")}. Re-run later (Etherscan may need time to index new contracts).`);
    process.exitCode = 1;
  }
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
