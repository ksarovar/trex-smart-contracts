import { ethers } from "hardhat";
import type { ContractTransactionReceipt, Signer } from "ethers";
import { TREX_VERSION } from "../constants";
import { ProductionConfig, toFactoryArgs, topicId } from "./config";

export type Logger = (m: string) => void;

export interface VerificationEntry {
  name: string;
  address: string;
  /** Fully qualified name for hardhat-verify. */
  contract: string;
  constructorArguments: unknown[];
}

export interface ProductionResult {
  infrastructure: Record<string, string>;
  implementations: Record<string, string>;
  suite: { token: string; identityRegistry: string; identityRegistryStorage: string; trustedIssuersRegistry: string; claimTopicsRegistry: string; modularCompliance: string; tokenOnchainId: string };
  verification: VerificationEntry[];
  transactions: { label: string; hash: string; gasUsed: string; costWei: string }[];
  checks: { name: string; ok: boolean }[];
}

const FQN = {
  Identity: "contracts/onchainid/Identity.sol:Identity",
  OIDImplementationAuthority: "contracts/onchainid/proxy/ImplementationAuthority.sol:ImplementationAuthority",
  IdFactory: "contracts/onchainid/factory/IdFactory.sol:IdFactory",
  IdentityProxy: "contracts/onchainid/proxy/IdentityProxy.sol:IdentityProxy",
  Token: "contracts/erc3643/token/Token.sol:Token",
  ClaimTopicsRegistry: "contracts/erc3643/registry/implementation/ClaimTopicsRegistry.sol:ClaimTopicsRegistry",
  TrustedIssuersRegistry: "contracts/erc3643/registry/implementation/TrustedIssuersRegistry.sol:TrustedIssuersRegistry",
  IdentityRegistryStorage: "contracts/erc3643/registry/implementation/IdentityRegistryStorage.sol:IdentityRegistryStorage",
  IdentityRegistry: "contracts/erc3643/registry/implementation/IdentityRegistry.sol:IdentityRegistry",
  ModularCompliance: "contracts/erc3643/compliance/modular/ModularCompliance.sol:ModularCompliance",
  TREXImplementationAuthority: "contracts/erc3643/proxy/authority/TREXImplementationAuthority.sol:TREXImplementationAuthority",
  TREXFactory: "contracts/erc3643/factory/TREXFactory.sol:TREXFactory",
  TokenProxy: "contracts/erc3643/proxy/TokenProxy.sol:TokenProxy",
  IdentityRegistryProxy: "contracts/erc3643/proxy/IdentityRegistryProxy.sol:IdentityRegistryProxy",
  IdentityRegistryStorageProxy: "contracts/erc3643/proxy/IdentityRegistryStorageProxy.sol:IdentityRegistryStorageProxy",
  TrustedIssuersRegistryProxy: "contracts/erc3643/proxy/TrustedIssuersRegistryProxy.sol:TrustedIssuersRegistryProxy",
  ClaimTopicsRegistryProxy: "contracts/erc3643/proxy/ClaimTopicsRegistryProxy.sol:ClaimTopicsRegistryProxy",
  ModularComplianceProxy: "contracts/erc3643/proxy/ModularComplianceProxy.sol:ModularComplianceProxy",
} as const;

/**
 * Production deployment through the official TREXFactory (the route the T-REX authors use in production).
 * Deploys NO test contracts, NO dummy investors and NO signing keys.
 *
 *  1. ONCHAINID: Identity implementation (library), ImplementationAuthority, IdFactory
 *  2. T-REX implementations + TREXImplementationAuthority (version 4.1.3)
 *  3. TREXFactory, registered in the IA (setTREXFactory) and in the IdFactory (addTokenFactory)
 *  4. TREXFactory.deployTREXSuite(salt, tokenDetails, claimDetails) - one transaction, all proxies via CREATE2
 *  5. Optional: hand IA / TREXFactory / IdFactory / ONCHAINID IA ownership to the configured owner
 *  6. Read-only checks of the result
 *
 * The token is left PAUSED (Token.init default); an agent unpauses it once investors are onboarded.
 */
export async function deployProduction(cfg: ProductionConfig, deployer: Signer, log: Logger = () => undefined): Promise<ProductionResult> {
  const deployerAddress = await deployer.getAddress();
  const transactions: ProductionResult["transactions"] = [];
  const verification: VerificationEntry[] = [];

  const track = (label: string, r: ContractTransactionReceipt | null) => {
    if (!r) throw new Error(`${label}: no receipt`);
    const cost = r.gasUsed * (r.gasPrice ?? 0n);
    transactions.push({ label, hash: r.hash, gasUsed: r.gasUsed.toString(), costWei: cost.toString() });
    log(`   ${label}: gas ${r.gasUsed} (${ethers.formatEther(cost)} ETH) tx ${r.hash}`);
  };
  async function deploy(name: keyof typeof FQN, args: unknown[] = []) {
    const c = await ethers.deployContract(FQN[name], args, deployer);
    const r = await c.deploymentTransaction()!.wait();
    track(`deploy ${name}`, r as ContractTransactionReceipt);
    const address = await c.getAddress();
    verification.push({ name, address, contract: FQN[name], constructorArguments: args });
    return { c, address };
  }
  async function send(label: string, p: Promise<{ wait(): Promise<ContractTransactionReceipt | null> }>) {
    track(label, await (await p).wait());
  }

  // 1. ONCHAINID infrastructure
  log("1. ONCHAINID: Identity implementation, ImplementationAuthority, IdFactory");
  const identityImpl = await deploy("Identity", [deployerAddress, true]);
  const oidIA = await deploy("OIDImplementationAuthority", [identityImpl.address]);
  const idFactory = await deploy("IdFactory", [oidIA.address]);

  // 2. T-REX implementations + IA
  log("2. T-REX implementations + TREXImplementationAuthority");
  const impl = {
    token: (await deploy("Token")).address,
    ctr: (await deploy("ClaimTopicsRegistry")).address,
    tir: (await deploy("TrustedIssuersRegistry")).address,
    irs: (await deploy("IdentityRegistryStorage")).address,
    ir: (await deploy("IdentityRegistry")).address,
    mc: (await deploy("ModularCompliance")).address,
  };
  const ia = await deploy("TREXImplementationAuthority", [true, ethers.ZeroAddress, ethers.ZeroAddress]);
  const iaC = await ethers.getContractAt("TREXImplementationAuthority", ia.address, deployer);
  await send(
    "IA.addAndUseTREXVersion",
    iaC.addAndUseTREXVersion(TREX_VERSION, {
      tokenImplementation: impl.token,
      ctrImplementation: impl.ctr,
      irImplementation: impl.ir,
      irsImplementation: impl.irs,
      tirImplementation: impl.tir,
      mcImplementation: impl.mc,
    }),
  );

  // 3. TREXFactory
  log("3. TREXFactory + registrations");
  const factory = await deploy("TREXFactory", [ia.address, idFactory.address]);
  const factoryC = await ethers.getContractAt("TREXFactory", factory.address, deployer);
  const idFactoryC = await ethers.getContractAt("IdFactory", idFactory.address, deployer);
  await send("IA.setTREXFactory", iaC.setTREXFactory(factory.address));
  await send("IdFactory.addTokenFactory", idFactoryC.addTokenFactory(factory.address));

  // 4. The suite
  log(`4. TREXFactory.deployTREXSuite('${cfg.salt}')`);
  const { tokenDetails, claimDetails } = toFactoryArgs(cfg);
  const tx = await factoryC.deployTREXSuite(cfg.salt, tokenDetails, claimDetails);
  const receipt = await tx.wait();
  track("TREXFactory.deployTREXSuite", receipt);
  const event = receipt!.logs
    .map((l) => {
      try {
        return factoryC.interface.parseLog(l);
      } catch {
        return null;
      }
    })
    .find((e) => e?.name === "TREXSuiteDeployed");
  if (!event) throw new Error("TREXSuiteDeployed event not found");
  const [token, ir, irs, tir, ctr, mc] = event.args as unknown as string[];
  const tokenC = await ethers.getContractAt("Token", token, deployer);
  const tokenOnchainId = await tokenC.onchainID();

  verification.push(
    { name: "TrustedIssuersRegistryProxy", address: tir, contract: FQN.TrustedIssuersRegistryProxy, constructorArguments: [ia.address] },
    { name: "ClaimTopicsRegistryProxy", address: ctr, contract: FQN.ClaimTopicsRegistryProxy, constructorArguments: [ia.address] },
    { name: "ModularComplianceProxy", address: mc, contract: FQN.ModularComplianceProxy, constructorArguments: [ia.address] },
    { name: "IdentityRegistryStorageProxy", address: irs, contract: FQN.IdentityRegistryStorageProxy, constructorArguments: [ia.address] },
    { name: "IdentityRegistryProxy", address: ir, contract: FQN.IdentityRegistryProxy, constructorArguments: [ia.address, tir, ctr, irs] },
    {
      name: "TokenProxy",
      address: token,
      contract: FQN.TokenProxy,
      constructorArguments: [ia.address, ir, mc, cfg.token.name, cfg.token.symbol, cfg.token.decimals, tokenDetails.ONCHAINID],
    },
  );
  if (tokenDetails.ONCHAINID === ethers.ZeroAddress) {
    verification.push({ name: "Token ONCHAINID (IdentityProxy)", address: tokenOnchainId, contract: FQN.IdentityProxy, constructorArguments: [oidIA.address, cfg.owner] });
  }

  // 5. Infrastructure ownership
  if (cfg.transferInfrastructureOwnership ?? true) {
    log(`5. Transferring infrastructure ownership to ${cfg.owner}`);
    await send("IA.transferOwnership", iaC.transferOwnership(cfg.owner));
    await send("TREXFactory.transferOwnership", factoryC.transferOwnership(cfg.owner));
    await send("IdFactory.transferOwnership", idFactoryC.transferOwnership(cfg.owner));
    const oidIAC = await ethers.getContractAt("ImplementationAuthority", oidIA.address, deployer);
    await send("ONCHAINID IA.transferOwnership", oidIAC.transferOwnership(cfg.owner));
  } else {
    log("5. Infrastructure ownership kept by the deployer (transferInfrastructureOwnership = false)");
  }

  // 6. Checks
  log("6. Post-deployment checks");
  const irC = await ethers.getContractAt("IdentityRegistry", ir, deployer);
  const irsC = await ethers.getContractAt("IdentityRegistryStorage", irs, deployer);
  const tirC = await ethers.getContractAt("TrustedIssuersRegistry", tir, deployer);
  const ctrC = await ethers.getContractAt("ClaimTopicsRegistry", ctr, deployer);
  const mcC = await ethers.getContractAt("ModularCompliance", mc, deployer);
  const eq = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
  const topics = (await ctrC.getClaimTopics()).map((t) => t.toString());
  const infraOwner = (cfg.transferInfrastructureOwnership ?? true) ? cfg.owner : deployerAddress;
  const checks: ProductionResult["checks"] = [
    { name: "Token owner = configured owner", ok: eq(await tokenC.owner(), cfg.owner) },
    { name: "IdentityRegistry owner = configured owner", ok: eq(await irC.owner(), cfg.owner) },
    { name: "TrustedIssuersRegistry owner = configured owner", ok: eq(await tirC.owner(), cfg.owner) },
    { name: "ClaimTopicsRegistry owner = configured owner", ok: eq(await ctrC.owner(), cfg.owner) },
    { name: "ModularCompliance owner = configured owner", ok: eq(await mcC.owner(), cfg.owner) },
    { name: "IdentityRegistryStorage owned by TREXFactory (official design)", ok: eq(await irsC.owner(), factory.address) },
    { name: "TREXFactory owner = expected", ok: eq(await factoryC.owner(), infraOwner) },
    { name: "IA owner = expected", ok: eq(await iaC.owner(), infraOwner) },
    { name: "Deployer has no role on the token", ok: !eq(await tokenC.owner(), deployerAddress) || eq(cfg.owner, deployerAddress) },
    { name: "Token wired to IR and compliance", ok: eq(await tokenC.identityRegistry(), ir) && eq(await tokenC.compliance(), mc) },
    { name: "Compliance bound to token", ok: eq(await mcC.getTokenBound(), token) },
    { name: "IR wired to IRS / TIR / CTR", ok: eq(await irC.identityStorage(), irs) && eq(await irC.issuersRegistry(), tir) && eq(await irC.topicsRegistry(), ctr) },
    { name: "Token is an IR agent (recovery)", ok: await irC.isAgent(token) },
    { name: "All token agents set", ok: (await Promise.all(cfg.tokenAgents.map((a) => tokenC.isAgent(a)))).every(Boolean) },
    { name: "All IR agents set", ok: (await Promise.all(cfg.irAgents.map((a) => irC.isAgent(a)))).every(Boolean) },
    { name: "Required claim topics set", ok: cfg.claimTopics.every((t) => topics.includes(topicId(t).toString())) },
    { name: "Trusted issuers set", ok: (await Promise.all(cfg.trustedIssuers.map((i) => tirC.isTrustedIssuer(i.address)))).every(Boolean) },
    { name: "Token metadata", ok: (await tokenC.name()) === cfg.token.name && (await tokenC.symbol()) === cfg.token.symbol && Number(await tokenC.decimals()) === cfg.token.decimals },
    { name: "Token has an ONCHAINID", ok: tokenOnchainId !== ethers.ZeroAddress },
    { name: "Token starts paused", ok: await tokenC.paused() },
    { name: "Total supply is 0", ok: (await tokenC.totalSupply()) === 0n },
  ];
  checks.forEach((c) => log(`   ${c.ok ? "OK  " : "FAIL"} ${c.name}`));

  return {
    infrastructure: {
      identityImplementation: identityImpl.address,
      onchainidImplementationAuthority: oidIA.address,
      idFactory: idFactory.address,
      trexImplementationAuthority: ia.address,
      trexFactory: factory.address,
    },
    implementations: impl,
    suite: { token, identityRegistry: ir, identityRegistryStorage: irs, trustedIssuersRegistry: tir, claimTopicsRegistry: ctr, modularCompliance: mc, tokenOnchainId },
    verification,
    transactions,
    checks,
  };
}
