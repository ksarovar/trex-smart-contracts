import "dotenv/config";
import fs from "node:fs";
import path from "node:path";
import { AlgorandClient, Config } from "@algorandfoundation/algokit-utils";
import { nullLogger } from "@algorandfoundation/algokit-utils/types/logging";
import { PythonTrex } from "./trex.js";

export const ARTIFACTS = path.resolve(process.cwd(), process.env.ARTIFACTS_DIR ?? "../artifacts");
export const DEPLOYMENT_FILE = path.resolve(process.cwd(), process.env.DEPLOYMENT_FILE ?? "../deployments/localnet.json");

// failures surface as TxError with the contract's reason; keep algokit quiet otherwise
Config.configure({ logger: process.env.ALGOKIT_DEBUG ? Config.logger : nullLogger });

/** Local network unless ALGOD_SERVER is set (algokit-utils reads ALGOD_SERVER / ALGOD_PORT / ALGOD_TOKEN). */
export const algorand = process.env.ALGOD_SERVER ? AlgorandClient.fromEnvironment() : AlgorandClient.defaultLocalNet();
algorand.setSuggestedParamsCacheTimeout(0);
export const trex = new PythonTrex(algorand, ARTIFACTS);

export interface Deployment {
  network: string;
  genesis: string;
  deployer: string;
  apps: Record<string, number> & { suites?: Record<string, Record<string, number>> };
}

export function loadDeployment(file = DEPLOYMENT_FILE): Deployment {
  if (!fs.existsSync(file)) throw new Error(`${file} not found. Run \`python3 scripts/deploy.py --network localnet\` in .. first.`);
  return JSON.parse(fs.readFileSync(file, "utf8"));
}

export async function assertLocalNetwork(): Promise<void> {
  const { genesisID } = await algorand.client.algod.getTransactionParams().do();
  if (["testnet-v1.0", "mainnet-v1.0"].includes(genesisID)) throw new Error(`Refusing: ${genesisID} is a public network.`);
}
