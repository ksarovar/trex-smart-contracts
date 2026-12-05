/**
 * PRODUCTION deployment (Sepolia / mainnet) through the official TREXFactory.
 *
 *   npm run deploy:sepolia      (solc 0.8.17 / london enforced by the npm script)
 *   npm run deploy:mainnet
 *
 * Inputs:
 *   deploy-config/<network>.json   addresses & parameters (see deploy-config/*.example.json)
 *   .env                           SEPOLIA_RPC_URL / MAINNET_RPC_URL, DEPLOYER_PRIVATE_KEY, CONFIRM_DEPLOYMENT
 *
 * Nothing is broadcast unless every safety check passes AND CONFIRM_DEPLOYMENT=<network>-<chainId>.
 */
import fs from "fs";
import path from "path";
import hre, { ethers, network } from "hardhat";
import { loadConfig, NETWORKS } from "../utils/production/config";
import { checkDeploymentSafety, expectedConfirmation } from "../utils/production/safety";
import { deployProduction } from "../utils/production/deploy";

async function main() {
  const net = NETWORKS[network.name];
  if (!net) throw new Error(`Unsupported network '${network.name}'. Use --network sepolia | mainnet (or hardhat for a rehearsal).`);
  if (net.public) {
    const rpcVar = network.name === "mainnet" ? "MAINNET_RPC_URL" : "SEPOLIA_RPC_URL";
    if (!process.env[rpcVar]) throw new Error(`${rpcVar} is not set in .env`);
    if (!process.env.DEPLOYER_PRIVATE_KEY) throw new Error("DEPLOYER_PRIVATE_KEY is not set in .env");
  }

  const configFile = process.env.DEPLOY_CONFIG || path.join("deploy-config", `${network.name}.json`);
  const cfg = loadConfig(configFile);
  const [deployer] = await ethers.getSigners();
  if (!deployer) throw new Error("No deployer account. Set DEPLOYER_PRIVATE_KEY in .env.");
  const deployerAddress = await deployer.getAddress();
  const { chainId } = await ethers.provider.getNetwork();
  const buildInfo = await hre.artifacts.getBuildInfo("contracts/erc3643/token/Token.sol:Token");
  if (!buildInfo) throw new Error("No build info. Run the compile step first.");
  const compiler = { solcVersion: buildInfo.solcVersion, evmVersion: buildInfo.input.settings.evmVersion };

  console.log("=".repeat(78));
  console.log(` ERC-3643 production deployment`);
  console.log("=".repeat(78));
  console.log(` network      ${network.name} (chainId ${chainId})`);
  console.log(` config       ${configFile}`);
  console.log(` compiler     solc ${compiler.solcVersion}, evm ${compiler.evmVersion}`);
  console.log(` deployer     ${deployerAddress}`);
  const balance = await ethers.provider.getBalance(deployerAddress);
  console.log(` balance      ${ethers.formatEther(balance)} ETH`);
  console.log(` token        ${cfg.token.name} (${cfg.token.symbol}), ${cfg.token.decimals} decimals, salt '${cfg.salt}'`);
  console.log(` owner        ${cfg.owner}`);
  console.log(` tokenAgents  ${cfg.tokenAgents.join(", ")}`);
  console.log(` irAgents     ${cfg.irAgents.join(", ") || "-"}`);
  console.log(` topics       ${cfg.claimTopics.join(", ")}`);
  cfg.trustedIssuers.forEach((i) => console.log(` issuer       ${i.address} [${i.claimTopics.join(", ")}]`));
  console.log("-".repeat(78));

  const report = await checkDeploymentSafety(cfg, { network: network.name, chainId, deployer: deployerAddress, provider: ethers.provider, compiler });
  report.warnings.forEach((w) => console.log(` WARNING  ${w}`));
  report.errors.forEach((e) => console.log(` ERROR    ${e}`));
  if (net.public && balance === 0n) report.errors.push("Deployer balance is 0.");
  if (report.errors.length > 0) {
    throw new Error(`${report.errors.length} safety check(s) failed. Nothing was deployed.`);
  }
  console.log(" All safety checks passed.");

  if (net.public) {
    const expected = expectedConfirmation(network.name, chainId);
    if (process.env.CONFIRM_DEPLOYMENT !== expected) {
      console.log(`\n Review the summary above. To broadcast, re-run with CONFIRM_DEPLOYMENT=${expected}`);
      console.log(" (set it on the command line for this one run, not permanently in .env).");
      process.exitCode = 2;
      return;
    }
  }

  console.log("\n Deploying...\n");
  const result = await deployProduction(cfg, deployer, (m) => console.log(m));
  const failed = result.checks.filter((c) => !c.ok);

  const totalCost = result.transactions.reduce((a, t) => a + BigInt(t.costWei), 0n);
  const record = {
    network: network.name,
    chainId: Number(chainId),
    deployedAt: new Date().toISOString(),
    deployer: deployerAddress,
    configFile,
    config: cfg,
    compiler,
    sources: { "@erc3643org/erc-3643": "4.1.3", "@onchain-id/solidity": "2.2.1" },
    ...result,
    totalCostEth: ethers.formatEther(totalCost),
  };
  fs.mkdirSync("deployments", { recursive: true });
  const out = path.join("deployments", `${network.name}-production.json`);
  fs.writeFileSync(out, JSON.stringify(record, (_, v) => (typeof v === "bigint" ? v.toString() : v), 2) + "\n");

  console.log(`\n Total cost: ${record.totalCostEth} ETH over ${result.transactions.length} transactions`);
  console.log(` Record written to ${out}`);
  console.log(`\n Token: ${result.suite.token}`);
  console.log(" Next steps (by the owner / agents):");
  if (net.public) console.log(`   - npm run verify:${network.name}   (Etherscan source verification)`);
  console.log("   - deploy / attach audited compliance modules if needed (owner)");
  console.log("   - register investors in the IdentityRegistry (irAgents)");
  console.log("   - token.unpause() by a token agent when ready");
  if (failed.length) {
    throw new Error(`Post-deployment checks failed: ${failed.map((c) => c.name).join(", ")}`);
  }
}

main().catch((e) => {
  console.error(`\n ${e instanceof Error ? e.message : e}`);
  process.exitCode = process.exitCode || 1;
});
