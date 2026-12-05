import "dotenv/config";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { Account, Aptos, AptosConfig, Ed25519PrivateKey, Network } from "@aptos-labs/ts-sdk";

export const NODE_URL = process.env.APTOS_NODE_URL ?? "http://localhost:8080/v1";
export const FAUCET_URL = process.env.APTOS_FAUCET_URL ?? "http://localhost:8081";
export const DEPLOYMENT_FILE = path.resolve(process.cwd(), process.env.DEPLOYMENT_FILE ?? "../deployments/local.json");
export const LOCAL_CHAIN_ID = 4;

const isLocal = /localhost|127\.0\.0\.1/.test(NODE_URL);
const NAMED: Record<string, Network> = { testnet: Network.TESTNET, mainnet: Network.MAINNET, devnet: Network.DEVNET };
const network = isLocal ? Network.LOCAL : (NAMED[process.env.APTOS_NETWORK ?? ""] ?? Network.CUSTOM);
export const aptos = new Aptos(new AptosConfig({ network, fullnode: NODE_URL, faucet: FAUCET_URL }));

/** Shape of `deployments/<network>.json` written by ../scripts/deploy.py (fields used here). */
export interface DeploymentRecord {
  network: string;
  package: string;
  infrastructure: { idFactory: string; trexFactory: string };
  suite: {
    token: string;
    identityRegistry: string;
    identityRegistryStorage: string;
    claimTopicsRegistry: string;
    trustedIssuersRegistry: string;
    compliance: string;
    tokenOnchainId: string;
  };
}

export function loadDeployment(file = DEPLOYMENT_FILE): DeploymentRecord {
  if (!fs.existsSync(file)) throw new Error(`${file} not found. Deploy a suite first (see ../Docs/11-localnet-guide.md).`);
  return JSON.parse(fs.readFileSync(file, "utf8"));
}

/** Account for an Aptos CLI profile (reads the private key from the CLI's config.yaml; nothing is copied anywhere). */
export function profileAccount(profile: string): Account {
  const candidates = [process.env.APTOS_CONFIG, "../.aptos/config.yaml", path.join(os.homedir(), ".aptos/config.yaml")]
    .filter((p): p is string => !!p)
    .map((p) => path.resolve(process.cwd(), p));
  const file = candidates.find((p) => fs.existsSync(p));
  if (!file) throw new Error(`No Aptos CLI config found (tried ${candidates.join(", ")}). Set APTOS_CONFIG.`);
  const text = fs.readFileSync(file, "utf8");
  const block = new RegExp(`^  ${profile}:\\n((?:    .*\\n?)+)`, "m").exec(text)?.[1];
  const key = block && /private_key:\s*"?([^"\n]+)"?/.exec(block)?.[1];
  if (!key) throw new Error(`Profile '${profile}' with a private key not found in ${file}`);
  return Account.fromPrivateKey({ privateKey: new Ed25519PrivateKey(key.trim()) });
}

export async function assertLocalChain(): Promise<void> {
  const info = await aptos.getLedgerInfo();
  if (info.chain_id !== LOCAL_CHAIN_ID) throw new Error(`Refusing: chain id ${info.chain_id} is not an Aptos localnet (4).`);
}
