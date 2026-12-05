import { ethers, HDNodeWallet, Provider, Wallet } from "ethers";
import { TEST_ONLY_SIGNING_KEYS } from "../constants";
import { NETWORKS, ProductionConfig, topicId } from "./config";

/** Addresses of the default Hardhat / Anvil mnemonic: their private keys are public. */
export function wellKnownTestAccounts(count = 20): Set<string> {
  const phrase = "test test test test test test test test test test test junk";
  const out = new Set<string>();
  for (let i = 0; i < count; i++) {
    out.add(HDNodeWallet.fromPhrase(phrase, undefined, `m/44'/60'/0'/0/${i}`).address.toLowerCase());
  }
  return out;
}

/** Signing keys used by the local test-bed. Derived from public strings: anyone can sign with them. */
export function testOnlySigningKeyAddresses(): string[] {
  return Object.values(TEST_ONLY_SIGNING_KEYS).map((pk) => new Wallet(pk).address);
}

const addressKey = (a: string) => ethers.keccak256(ethers.AbiCoder.defaultAbiCoder().encode(["address"], [a]));

const CLAIM_ISSUER_ABI = ["function keyHasPurpose(bytes32 key, uint256 purpose) view returns (bool)"];
const MODULE_ABI = ["function name() view returns (string)"];
/** Official / project modules that must never reach a public network. */
const FORBIDDEN_MODULES = ["TestModule", "ReentrantAttackModule", "ExampleMaxHoldersModule"];

export interface SafetyContext {
  network: string;
  chainId: bigint;
  deployer: string;
  provider: Provider;
  /** solc version + evmVersion the artifacts were built with. */
  compiler: { solcVersion: string; evmVersion: string | undefined };
}

export interface SafetyReport {
  errors: string[];
  warnings: string[];
}

/**
 * Every check that must pass before a deployment is broadcast.
 * Errors block the deployment; warnings are printed.
 */
export async function checkDeploymentSafety(cfg: ProductionConfig, ctx: SafetyContext): Promise<SafetyReport> {
  const errors: string[] = [];
  const warnings: string[] = [];
  const net = NETWORKS[ctx.network];
  const isPublic = net?.public ?? true;
  const isMainnet = ctx.network === "mainnet";
  const known = wellKnownTestAccounts();
  const zero = ethers.ZeroAddress.toLowerCase();

  // ---------------------------------------------------------------- network
  if (!net) errors.push(`Unknown network '${ctx.network}'. Supported: ${Object.keys(NETWORKS).join(", ")}.`);
  if (cfg.network !== ctx.network) errors.push(`Config is for '${cfg.network}' but --network is '${ctx.network}'.`);
  if (BigInt(cfg.chainId) !== ctx.chainId) errors.push(`Config chainId ${cfg.chainId} does not match the connected chain ${ctx.chainId}.`);
  if (net && BigInt(net.chainId) !== ctx.chainId) errors.push(`Connected chain ${ctx.chainId} is not ${ctx.network} (${net.chainId}).`);

  // ---------------------------------------------------------------- compiler: the audited build
  if (isPublic) {
    if (ctx.compiler.solcVersion !== "0.8.17") {
      errors.push(`Artifacts were built with solc ${ctx.compiler.solcVersion}. Public deployments must use solc 0.8.17 (official audited build). Use the npm deploy:<network> scripts.`);
    }
    if (ctx.compiler.evmVersion !== "london") {
      errors.push(`Artifacts target EVM '${ctx.compiler.evmVersion}'. Public deployments must use 'london' (official build settings).`);
    }
  }

  // ---------------------------------------------------------------- token parameters
  if (!cfg.salt || cfg.salt.trim() === "") errors.push("salt must be a non-empty unique string.");
  if (!cfg.token?.name?.trim() || !cfg.token?.symbol?.trim()) errors.push("token.name and token.symbol must be non-empty.");
  if (!Number.isInteger(cfg.token?.decimals) || cfg.token.decimals < 0 || cfg.token.decimals > 18) errors.push("token.decimals must be an integer 0-18.");

  // ---------------------------------------------------------------- addresses
  const checkAddress = (label: string, a: string | undefined, { mustBeContract = false } = {}) => {
    if (!a || !ethers.isAddress(a)) return void errors.push(`${label}: '${a}' is not a valid address.`);
    if (a.toLowerCase() === zero) return void errors.push(`${label}: zero address (fill in the template).`);
    if (isPublic && known.has(a.toLowerCase())) errors.push(`${label}: ${a} is a default Hardhat test account (its private key is public).`);
    return mustBeContract;
  };
  checkAddress("owner", cfg.owner);
  if (!Array.isArray(cfg.tokenAgents) || cfg.tokenAgents.length === 0) errors.push("tokenAgents: at least one agent is required.");
  if (cfg.tokenAgents?.length > 5 || cfg.irAgents?.length > 5) errors.push("At most 5 tokenAgents and 5 irAgents (TREXFactory limit).");
  cfg.tokenAgents?.forEach((a, i) => checkAddress(`tokenAgents[${i}]`, a));
  cfg.irAgents?.forEach((a, i) => checkAddress(`irAgents[${i}]`, a));
  if (cfg.tokenOnchainId && cfg.tokenOnchainId.toLowerCase() !== zero) checkAddress("tokenOnchainId", cfg.tokenOnchainId);

  if (isPublic && known.has(ctx.deployer.toLowerCase())) {
    errors.push(`Deployer ${ctx.deployer} is a default Hardhat test account. Set DEPLOYER_PRIVATE_KEY to your own funded key.`);
  }

  // owner should be a multisig (contract) on mainnet
  if (cfg.owner && ethers.isAddress(cfg.owner) && cfg.owner.toLowerCase() !== zero) {
    const code = await ctx.provider.getCode(cfg.owner);
    if (code === "0x") {
      if (isMainnet) errors.push(`owner ${cfg.owner} is an EOA. On mainnet the owner must be a multisig / smart-contract wallet.`);
      else if (isPublic) warnings.push(`owner ${cfg.owner} is an EOA. Use a multisig before going to mainnet.`);
    }
    if (cfg.owner.toLowerCase() === ctx.deployer.toLowerCase() && isPublic) {
      (isMainnet ? errors : warnings).push("owner equals the deployer key. Ownership should end with a separate multisig.");
    }
  }

  // ---------------------------------------------------------------- claim topics & issuers
  if (!cfg.claimTopics?.length) errors.push("claimTopics: at least one required topic (e.g. KYC).");
  if (cfg.claimTopics?.length > 5) errors.push("At most 5 claimTopics at deployment (TREXFactory limit).");
  if (!cfg.trustedIssuers?.length) errors.push("trustedIssuers: at least one trusted ClaimIssuer is required.");
  if (cfg.trustedIssuers?.length > 5) errors.push("At most 5 trustedIssuers at deployment (TREXFactory limit).");
  const required = new Set((cfg.claimTopics ?? []).map((t) => topicId(t).toString()));
  const covered = new Set<string>();
  const testKeys = testOnlySigningKeyAddresses();
  for (const [i, issuer] of (cfg.trustedIssuers ?? []).entries()) {
    const label = `trustedIssuers[${i}]`;
    checkAddress(label, issuer.address);
    if (!issuer.claimTopics?.length) errors.push(`${label}: claimTopics cannot be empty.`);
    issuer.claimTopics?.forEach((t) => covered.add(topicId(t).toString()));
    if (!issuer.address || !ethers.isAddress(issuer.address) || issuer.address.toLowerCase() === zero) continue;
    if ((await ctx.provider.getCode(issuer.address)) === "0x") {
      errors.push(`${label}: ${issuer.address} has no contract code. It must be your KYC provider's deployed ClaimIssuer.`);
      continue;
    }
    const ci = new ethers.Contract(issuer.address, CLAIM_ISSUER_ABI, ctx.provider);
    // Test-bed signing keys are refused everywhere. Default Hardhat accounts are refused on public
    // networks only (on a local chain every account is one). In ONCHAINID a MANAGEMENT key also
    // satisfies the CLAIM purpose, so a publicly known manager key could sign claims too.
    for (const k of [...testKeys, ...(isPublic ? known : [])]) {
      try {
        if (await ci.keyHasPurpose(addressKey(k), 3n)) {
          errors.push(`${label}: holds a TEST-ONLY / publicly known signing key (${k}). Anyone could forge KYC claims.`);
          break;
        }
      } catch {
        errors.push(`${label}: ${issuer.address} is not an ONCHAINID ClaimIssuer (keyHasPurpose failed).`);
        break;
      }
    }
  }
  for (const t of required) if (!covered.has(t)) errors.push(`Required claim topic ${t} has no trusted issuer: nobody could ever be verified.`);

  // ---------------------------------------------------------------- compliance modules
  for (const [i, m] of (cfg.complianceModules ?? []).entries()) {
    const label = `complianceModules[${i}]`;
    checkAddress(label, m.address);
    if (!m.address || !ethers.isAddress(m.address) || m.address.toLowerCase() === zero) continue;
    if ((await ctx.provider.getCode(m.address)) === "0x") {
      errors.push(`${label}: ${m.address} has no contract code.`);
      continue;
    }
    try {
      const name: string = await new ethers.Contract(m.address, MODULE_ABI, ctx.provider).name();
      if (isPublic && FORBIDDEN_MODULES.includes(name)) errors.push(`${label}: '${name}' is a test/example module and must not be used on a public network.`);
    } catch {
      warnings.push(`${label}: could not read name(); make sure it is an audited IModule.`);
    }
  }
  if ((cfg.complianceModules ?? []).length === 0) warnings.push("No compliance modules: only identity verification will restrict transfers.");

  return { errors, warnings };
}

/** Explicit, typed confirmation required before broadcasting to a public network. */
export function expectedConfirmation(network: string, chainId: bigint): string {
  return `${network}-${chainId}`;
}
