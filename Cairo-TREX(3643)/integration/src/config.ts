import "dotenv/config";
import fs from "node:fs";
import path from "node:path";
import { Account, RpcProvider } from "starknet";

export const RPC_URL = process.env.STARKNET_RPC_URL ?? "http://127.0.0.1:5050/rpc";
export const DEPLOYMENT_FILE = path.resolve(process.cwd(), process.env.DEPLOYMENT_FILE ?? "../deployments/devnet.json");

export const provider = new RpcProvider({ nodeUrl: RPC_URL });
export const IS_LOCAL = /localhost|127\.0\.0\.1/.test(RPC_URL);

/**
 * Transaction tip in FRI. Local nodes: 0 (devnet has too little history for tip estimation).
 * Public networks: unset = starknet.js estimates a tip from recent blocks; or fix one with STARKNET_TIP.
 */
export const TIP: bigint | undefined = process.env.STARKNET_TIP !== undefined ? BigInt(process.env.STARKNET_TIP) : IS_LOCAL ? 0n : undefined;
/** Receipt polling interval (ms). */
export const POLL_MS = IS_LOCAL ? 500 : 3000;

export interface SuiteAddresses {
  token: string;
  identityRegistry: string;
  identityRegistryStorage: string;
  claimTopicsRegistry: string;
  trustedIssuersRegistry: string;
  modularCompliance: string;
  tokenOnchainId: string;
}

/** Shape of `deployments/<network>.json` written by ../scripts/deploy.py (fields used here). */
export interface DeploymentRecord {
  network: string;
  chainId: string;
  classes: Record<string, string>;
  contracts: {
    idFactory: string;
    trexFactory: string;
    trexImplementationAuthority: string;
    suites: Record<string, SuiteAddresses>;
  };
}

export function loadDeployment(file = DEPLOYMENT_FILE): { record: DeploymentRecord; suite: SuiteAddresses } {
  if (!fs.existsSync(file)) throw new Error(`${file} not found. Deploy first (see ../Docs/11-devnet-guide.md).`);
  const record: DeploymentRecord = JSON.parse(fs.readFileSync(file, "utf8"));
  const suites = record.contracts.suites ?? {};
  const salt = process.env.SUITE_SALT ?? Object.keys(suites)[0];
  if (!salt || !suites[salt]) throw new Error(`No suite ${salt ?? ""} in ${file}`);
  return { record, suite: suites[salt] };
}

export const account = (address: string, privateKey: string) => new Account({ provider, address, signer: privateKey });

/** Account from <PREFIX>_ADDRESS / <PREFIX>_PRIVATE_KEY (public networks). */
export function envAccount(prefix: string): Account {
  const address = process.env[`${prefix}_ADDRESS`];
  const key = process.env[`${prefix}_PRIVATE_KEY`];
  if (!address || !key) throw new Error(`${prefix}_ADDRESS / ${prefix}_PRIVATE_KEY not set (see .env.example)`);
  return account(address, key);
}

/** devnet only: the node's predeployed (public test) accounts. */
export async function devnetAccounts(): Promise<Account[]> {
  const res = await fetch(RPC_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "devnet_getPredeployedAccounts", params: {} }),
  });
  const json = (await res.json()) as { result?: { address: string; private_key: string }[]; error?: { message: string } };
  if (!json.result) throw new Error(`Not a starknet-devnet node (${json.error?.message ?? "no result"})`);
  return json.result.map((a) => account(a.address, a.private_key));
}
