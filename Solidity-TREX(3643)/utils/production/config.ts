import fs from "fs";
import { ethers } from "ethers";

/**
 * Production deployment configuration (deploy-config/<network>.json).
 * Contains addresses and parameters only. NEVER put private keys or API keys in it.
 */
export interface ProductionConfig {
  /** "sepolia" | "mainnet" | "hardhat" (local rehearsal). Must match the --network used. */
  network: string;
  /** Expected chain id: 11155111 (Sepolia), 1 (mainnet), 31337 (rehearsal). */
  chainId: number;
  /** Unique per token: TREXFactory uses it for CREATE2 and refuses to reuse it. */
  salt: string;
  token: { name: string; symbol: string; decimals: number };
  /** Final owner of Token, IR, TIR, CTR, compliance (and of the infrastructure if transferred). Use a multisig. */
  owner: string;
  /** Operational agents of the Token (mint, burn, freeze, pause, recovery). Max 5. */
  tokenAgents: string[];
  /** Agents of the IdentityRegistry (register investors). Max 5. */
  irAgents: string[];
  /** Existing token ONCHAINID, or the zero address to let the factory create one. */
  tokenOnchainId?: string;
  /** Required claim topics: labels (hashed with keccak256, e.g. "KYC") or decimal strings. Max 5. */
  claimTopics: string[];
  /** Trusted ClaimIssuer contracts of your real KYC provider(s). Max 5. */
  trustedIssuers: { address: string; claimTopics: string[] }[];
  /** Already-deployed compliance modules and optional configuration calldata. */
  complianceModules?: { address: string; settings?: string[] }[];
  /** Transfer ownership of IA, TREXFactory, IdFactory and the ONCHAINID IA to `owner` at the end. Default true. */
  transferInfrastructureOwnership?: boolean;
}

export const NETWORKS: Record<string, { chainId: number; public: boolean }> = {
  hardhat: { chainId: 31337, public: false },
  localhost: { chainId: 31337, public: false },
  sepolia: { chainId: 11155111, public: true },
  mainnet: { chainId: 1, public: true },
};

/** "KYC" -> uint256(keccak256("KYC")) (same derivation as the test-bed); "42" -> 42n. */
export function topicId(topic: string): bigint {
  return /^[0-9]+$/.test(topic) ? BigInt(topic) : BigInt(ethers.id(topic));
}

export function loadConfig(file: string): ProductionConfig {
  if (!fs.existsSync(file)) {
    throw new Error(`Deployment config not found: ${file}. Copy deploy-config/<network>.example.json to ${file} and fill it in.`);
  }
  return JSON.parse(fs.readFileSync(file, "utf8")) as ProductionConfig;
}

/** Build the official TREXFactory structs from the config. */
export function toFactoryArgs(cfg: ProductionConfig) {
  const modules = cfg.complianceModules ?? [];
  // TREXFactory pairs complianceSettings[i] with complianceModules[i]:
  // first every (module, setting) pair, then the modules that have no setting.
  const withSettings = modules.flatMap((m) => (m.settings ?? []).map((s) => ({ address: m.address, setting: s })));
  const withoutSettings = modules.filter((m) => !m.settings || m.settings.length === 0).map((m) => m.address);
  const tokenDetails = {
    owner: cfg.owner,
    name: cfg.token.name,
    symbol: cfg.token.symbol,
    decimals: cfg.token.decimals,
    irs: ethers.ZeroAddress, // deploy a new IdentityRegistryStorage
    ONCHAINID: cfg.tokenOnchainId ?? ethers.ZeroAddress,
    irAgents: cfg.irAgents,
    tokenAgents: cfg.tokenAgents,
    complianceModules: [...withSettings.map((x) => x.address), ...withoutSettings],
    complianceSettings: withSettings.map((x) => x.setting),
  };
  const claimDetails = {
    claimTopics: cfg.claimTopics.map(topicId),
    issuers: cfg.trustedIssuers.map((i) => i.address),
    issuerClaims: cfg.trustedIssuers.map((i) => i.claimTopics.map(topicId)),
  };
  return { tokenDetails, claimDetails };
}
