import { ethers, network } from "hardhat";
import { deployTREXSuite } from "../utils/deploy-suite";
import { writeDeploymentRecord } from "../utils/deployment-record";

/**
 * Deploy the full ERC-3643 suite to a LOCAL network only and write deployments/<network>.json.
 *   npm run deploy:local   -> in-process Hardhat Network
 *   npm run node + npm run deploy:node -> persistent localhost node
 */
async function main() {
  const { chainId } = await ethers.provider.getNetwork();
  if (chainId !== 31337n) {
    throw new Error(`Refusing to deploy: chainId ${chainId} is not the local Hardhat chain (31337).`);
  }
  console.log(`Deploying ERC-3643 suite to '${network.name}' (chainId ${chainId})\n`);
  const suite = await deployTREXSuite((m) => console.log(m));
  const { file, record } = await writeDeploymentRecord(suite, { name: network.name, chainId });
  console.log(`\nToken ${record.token.name} (${record.token.symbol}) at ${record.contracts.token}`);
  console.log(`Deployment record written to ${file}`);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
