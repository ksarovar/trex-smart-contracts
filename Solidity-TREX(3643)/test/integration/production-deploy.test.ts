import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { Wallet } from "ethers";
import { deployProduction } from "../../utils/production/deploy";
import { checkDeploymentSafety, expectedConfirmation, SafetyContext } from "../../utils/production/safety";
import { loadConfig, ProductionConfig, topicId } from "../../utils/production/config";
import { addressKey, deployIdentity, issueClaim } from "../../utils/identity";
import { KeyPurpose, KeyType, TEST_ONLY_SIGNING_KEYS } from "../../utils/constants";

/**
 * Rehearsal of the PRODUCTION deployment path (TREXFactory) on the local Hardhat Network,
 * plus negative tests proving every safety gate blocks a dangerous public deployment.
 */
async function rehearsalFixture() {
  const signers = await ethers.getSigners();
  const [deployer, owner, tokenAgent, irAgent, kycManager, investor, investor2] = signers.slice(10);
  // A "real" KYC provider: its own ClaimIssuer with a freshly generated signing key (not a test-only key).
  const kycKey = Wallet.createRandom();
  const claimIssuer = await ethers.deployContract("ClaimIssuer", [kycManager.address], kycManager);
  await claimIssuer.connect(kycManager).addKey(addressKey(kycKey.address), KeyPurpose.CLAIM, KeyType.ECDSA);

  const cfg: ProductionConfig = {
    network: "hardhat",
    chainId: 31337,
    salt: "rehearsal-token-v1",
    token: { name: "Rehearsal Security Token", symbol: "RST", decimals: 0 },
    owner: owner.address,
    tokenAgents: [tokenAgent.address],
    irAgents: [irAgent.address],
    claimTopics: ["KYC"],
    trustedIssuers: [{ address: await claimIssuer.getAddress(), claimTopics: ["KYC"] }],
    complianceModules: [],
    transferInfrastructureOwnership: true,
  };
  const ctx = async (over: Partial<SafetyContext> = {}): Promise<SafetyContext> => ({
    network: "hardhat",
    chainId: 31337n,
    deployer: deployer.address,
    provider: ethers.provider,
    compiler: { solcVersion: "0.8.17", evmVersion: "london" },
    ...over,
  });
  return { cfg, ctx, deployer, owner, tokenAgent, irAgent, kycManager, kycKey, claimIssuer, investor, investor2 };
}

async function deployedFixture() {
  const r = await loadFixture(rehearsalFixture);
  const result = await deployProduction(r.cfg, r.deployer);
  return { ...r, result };
}

describe("Integration: production deployment (TREXFactory) - local rehearsal", () => {
  it("a correct configuration passes every safety check", async () => {
    const { cfg, ctx } = await loadFixture(rehearsalFixture);
    const report = await checkDeploymentSafety(cfg, await ctx());
    expect(report.errors).to.deep.equal([]);
  });

  it("deploys the full suite through the official factory and passes all post-deployment checks", async () => {
    const { result, owner, deployer } = await loadFixture(deployedFixture);
    expect(result.checks.filter((c) => !c.ok).map((c) => c.name)).to.deep.equal([]);
    const token = await ethers.getContractAt("Token", result.suite.token);
    expect(await token.owner()).to.equal(owner.address);
    expect(await token.isAgent(deployer.address)).to.equal(false);
    expect(await token.version()).to.equal("4.1.3");
    expect(await token.paused()).to.equal(true);
    const factory = await ethers.getContractAt("TREXFactory", result.infrastructure.trexFactory);
    expect(await factory.getToken("rehearsal-token-v1")).to.equal(result.suite.token);
  });

  it("the suite transaction fits under the per-transaction gas cap (EIP-7825, 16,777,216)", async () => {
    const { result } = await loadFixture(deployedFixture);
    const suiteTx = result.transactions.find((t) => t.label === "TREXFactory.deployTREXSuite")!;
    expect(BigInt(suiteTx.gasUsed)).to.be.lessThan(16_777_216n);
    expect(result.transactions.every((t) => BigInt(t.gasUsed) < 16_777_216n)).to.equal(true);
  });

  it("records verification data for every deployed contract", async () => {
    const { result } = await loadFixture(deployedFixture);
    const names = result.verification.map((v) => v.name);
    for (const n of ["Token", "TREXFactory", "TREXImplementationAuthority", "IdFactory", "TokenProxy", "IdentityRegistryProxy", "Token ONCHAINID (IdentityProxy)"]) {
      expect(names, n).to.include(n);
    }
    for (const v of result.verification) {
      expect(await ethers.provider.getCode(v.address), v.name).to.not.equal("0x");
    }
  });

  it("the factory-deployed token works end-to-end with the operators' roles", async () => {
    const { result, owner, tokenAgent, irAgent, kycKey, claimIssuer, investor, investor2 } = await loadFixture(deployedFixture);
    const token = await ethers.getContractAt("Token", result.suite.token);
    const ir = await ethers.getContractAt("IdentityRegistry", result.suite.identityRegistry);
    const oidIA = result.infrastructure.onchainidImplementationAuthority;
    for (const inv of [investor, investor2]) {
      const id = await deployIdentity(oidIA, inv.address, owner);
      await issueClaim({ identity: id, holder: inv, claimIssuer, signingKey: kycKey, topic: topicId("KYC"), data: "KYC=PASSED;ref=REHEARSAL" });
      await ir.connect(irAgent).registerIdentity(inv.address, await id.getAddress(), 250);
    }
    await token.connect(tokenAgent).mint(investor.address, 100n);
    await token.connect(tokenAgent).unpause();
    await expect(token.connect(investor).transfer(investor2.address, 40n)).to.emit(token, "Transfer");
    expect(await token.balanceOf(investor2.address)).to.equal(40n);
  });

  it("the IdentityRegistryStorage stays owned by the factory and is recoverable by the new owner", async () => {
    const { result, owner } = await loadFixture(deployedFixture);
    const irs = await ethers.getContractAt("IdentityRegistryStorage", result.suite.identityRegistryStorage);
    const factory = await ethers.getContractAt("TREXFactory", result.infrastructure.trexFactory);
    expect(await irs.owner()).to.equal(result.infrastructure.trexFactory);
    await factory.connect(owner).recoverContractOwnership(result.suite.identityRegistryStorage, owner.address);
    expect(await irs.owner()).to.equal(owner.address);
  });

  it("the same salt cannot be deployed twice", async () => {
    const { result, owner, cfg } = await loadFixture(deployedFixture);
    const factory = await ethers.getContractAt("TREXFactory", result.infrastructure.trexFactory);
    const { toFactoryArgs } = await import("../../utils/production/config");
    const { tokenDetails, claimDetails } = toFactoryArgs(cfg);
    await expect(factory.connect(owner).deployTREXSuite(cfg.salt, tokenDetails, claimDetails)).to.be.revertedWith("token already deployed");
  });
});

describe("Integration: production safety gates (simulated public network)", () => {
  const has = (errors: string[], fragment: string) => expect(errors.some((e) => e.includes(fragment)), `expected an error containing "${fragment}"\n${errors.join("\n")}`).to.equal(true);

  it("blocks the unedited mainnet and Sepolia templates", async () => {
    const { ctx } = await loadFixture(rehearsalFixture);
    for (const [file, network, chainId] of [["deploy-config/mainnet.example.json", "mainnet", 1n], ["deploy-config/sepolia.example.json", "sepolia", 11155111n]] as const) {
      const { errors } = await checkDeploymentSafety(loadConfig(file), await ctx({ network, chainId }));
      has(errors, "zero address (fill in the template)");
    }
  });

  it("blocks a wrong compiler / EVM target, wrong chain and default Hardhat accounts", async () => {
    const { cfg, ctx } = await loadFixture(rehearsalFixture);
    const { errors } = await checkDeploymentSafety(
      { ...cfg, network: "mainnet", chainId: 1 },
      await ctx({ network: "mainnet", chainId: 31337n, compiler: { solcVersion: "0.8.39", evmVersion: "osaka" } }),
    );
    has(errors, "Public deployments must use solc 0.8.17");
    has(errors, "must use 'london'");
    has(errors, "does not match the connected chain");
    has(errors, "is a default Hardhat test account");
    has(errors, "Deployer");
  });

  it("blocks an EOA owner on mainnet (multisig required)", async () => {
    const { cfg, ctx } = await loadFixture(rehearsalFixture);
    const { errors } = await checkDeploymentSafety({ ...cfg, network: "mainnet", chainId: 1 }, await ctx({ network: "mainnet", chainId: 1n }));
    has(errors, "must be a multisig");
  });

  it("blocks a trusted issuer that holds the test-bed's public signing key", async () => {
    const { cfg, ctx, kycManager } = await loadFixture(rehearsalFixture);
    const leaky = await ethers.deployContract("ClaimIssuer", [kycManager.address], kycManager);
    const testKey = new Wallet(TEST_ONLY_SIGNING_KEYS.kycSigner);
    await leaky.connect(kycManager).addKey(addressKey(testKey.address), KeyPurpose.CLAIM, KeyType.ECDSA);
    const { errors } = await checkDeploymentSafety({ ...cfg, trustedIssuers: [{ address: await leaky.getAddress(), claimTopics: ["KYC"] }] }, await ctx());
    has(errors, "TEST-ONLY / publicly known signing key");
  });

  it("on a public network, blocks an issuer managed by a publicly known (default Hardhat) key", async () => {
    const { cfg, ctx } = await loadFixture(rehearsalFixture);
    const { errors } = await checkDeploymentSafety({ ...cfg, network: "sepolia", chainId: 11155111 }, await ctx({ network: "sepolia", chainId: 11155111n }));
    has(errors, "trustedIssuers[0]: holds a TEST-ONLY / publicly known signing key");
  });

  it("blocks issuers without code, uncovered topics and test/example compliance modules", async () => {
    const { cfg, ctx, investor } = await loadFixture(rehearsalFixture);
    const testModule = await ethers.deployContract("TestModule");
    const { errors } = await checkDeploymentSafety(
      {
        ...cfg,
        network: "sepolia",
        chainId: 11155111,
        claimTopics: ["KYC", "ACCREDITED_INVESTOR"],
        trustedIssuers: [...cfg.trustedIssuers, { address: Wallet.createRandom().address, claimTopics: ["KYC"] }],
        complianceModules: [{ address: await testModule.getAddress() }],
      },
      await ctx({ network: "sepolia", chainId: 11155111n, deployer: investor.address }),
    );
    has(errors, "has no contract code");
    has(errors, "has no trusted issuer");
    has(errors, "'TestModule' is a test/example module");
  });

  it("requires the exact typed confirmation string", () => {
    expect(expectedConfirmation("mainnet", 1n)).to.equal("mainnet-1");
    expect(expectedConfirmation("sepolia", 11155111n)).to.equal("sepolia-11155111");
  });
});
