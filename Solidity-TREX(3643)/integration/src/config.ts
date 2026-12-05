import "dotenv/config";
import fs from "node:fs";
import path from "node:path";
import { HDNodeWallet, JsonRpcProvider, NonceManager, Wallet, type Signer } from "ethers";

export const RPC_URL = process.env.RPC_URL ?? "http://127.0.0.1:8545";
export const DEPLOYMENT_FILE = path.resolve(process.cwd(), process.env.DEPLOYMENT_FILE ?? "../deployments/localhost.json");
export const LOCAL_CHAIN_ID = 31337n;

/** Shape of `deployments/<network>.json` written by the parent project's deploy scripts (the fields used here). */
export interface DeploymentRecord {
  network: string;
  chainId?: number | string;
  contracts: {
    token: string;
    identityRegistry: string;
    identityRegistryStorage: string;
    claimTopicsRegistry: string;
    trustedIssuersRegistry: string;
    modularCompliance: string;
    trexImplementationAuthority?: string;
    claimIssuer?: string;
    tokenOnchainId?: string;
    onchainid?: { identityImplementationAuthority?: string };
  };
  roles?: Record<string, string>;
  investors?: Record<string, { wallet: string; identity: string }>;
}

export function loadDeployment(file = DEPLOYMENT_FILE): DeploymentRecord {
  if (!fs.existsSync(file)) {
    throw new Error(`${file} not found. Deploy first (in the parent folder: npm run node, then npm run deploy:node).`);
  }
  return JSON.parse(fs.readFileSync(file, "utf8"));
}

/** cacheTimeout -1: no response caching, so consecutive transactions always see fresh nonces / state. */
export const provider = new JsonRpcProvider(RPC_URL, undefined, { cacheTimeout: -1 });

/** Public Hardhat test mnemonic: the accounts of `npx hardhat node`. Holds value on no real network. */
const HARDHAT_MNEMONIC = "test test test test test test test test test test test junk";
export const LOCAL_ACCOUNT_INDEX = {
  admin: 0, agent: 1, kycProvider: 2, alice: 3, bob: 4, charlie: 5, david: 6, attacker: 7, aliceNewWallet: 8, outsider: 9,
} as const;
export type LocalRole = keyof typeof LOCAL_ACCOUNT_INDEX;

/** Signer for a test-bed role on the local node only. */
export function localSigner(role: LocalRole): Signer {
  return new NonceManager(HDNodeWallet.fromPhrase(HARDHAT_MNEMONIC, undefined, `m/44'/60'/0'/0/${LOCAL_ACCOUNT_INDEX[role]}`).connect(provider));
}

/** Signer from an environment variable holding a private key (public networks). */
export function envSigner(variable: string): Signer {
  const key = process.env[variable];
  if (!key) throw new Error(`${variable} is not set (see .env.example)`);
  return new NonceManager(new Wallet(key, provider));
}

export async function assertLocalChain(): Promise<void> {
  const { chainId } = await provider.getNetwork();
  if (chainId !== LOCAL_CHAIN_ID) throw new Error(`Refusing: chain ${chainId} is not the local Hardhat chain (31337).`);
}
