import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { deployExtraClaimIssuer, fundedSuiteFixture } from "../helpers/fixtures";
import { ClaimTopic, Country, KeyPurpose, KeyType, TREX_VERSION } from "../../utils/constants";
import { addressKey, claimId } from "../../utils/identity";
import type { Suite } from "../../utils/deploy-suite";

const AGENT_ERR = "AgentRole: caller does not have the Agent role";
const OWNER_ERR = "Ownable: caller is not the owner";

type Case = { name: string; call: (s: Suite) => Promise<unknown>; reason: string };

/**
 * Every privileged entry point is attacked by an account with no role (`attacker`, a plain
 * Hardhat test account). Each case asserts the exact revert reason of the official contracts.
 */
const cases: Case[] = [
  // ---------------- Token: agent functions
  { name: "Token.mint", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).mint(s.actors.bob.address, 1n) },
  { name: "Token.batchMint", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).batchMint([s.actors.bob.address], [1n]) },
  { name: "Token.burn", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).burn(s.actors.alice.address, 1n) },
  { name: "Token.batchBurn", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).batchBurn([s.actors.alice.address], [1n]) },
  { name: "Token.forcedTransfer", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).forcedTransfer(s.actors.alice.address, s.actors.bob.address, 1n) },
  { name: "Token.batchForcedTransfer", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).batchForcedTransfer([s.actors.alice.address], [s.actors.bob.address], [1n]) },
  { name: "Token.setAddressFrozen", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).setAddressFrozen(s.actors.alice.address, true) },
  { name: "Token.batchSetAddressFrozen", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).batchSetAddressFrozen([s.actors.alice.address], [true]) },
  { name: "Token.freezePartialTokens", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).freezePartialTokens(s.actors.alice.address, 1n) },
  { name: "Token.unfreezePartialTokens", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).unfreezePartialTokens(s.actors.alice.address, 0n) },
  { name: "Token.pause", reason: AGENT_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).pause() },
  { name: "Token.recoveryAddress", reason: AGENT_ERR, call: async (s) => s.trex.token.connect(s.actors.attacker).recoveryAddress(s.actors.alice.address, s.actors.attacker.address, await s.identities.alice.getAddress()) },
  // ---------------- Token: owner functions
  { name: "Token.setName", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).setName("pwned") },
  { name: "Token.setSymbol", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).setSymbol("PWN") },
  { name: "Token.setOnchainID", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).setOnchainID(s.actors.attacker.address) },
  { name: "Token.setIdentityRegistry", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).setIdentityRegistry(s.actors.attacker.address) },
  { name: "Token.setCompliance", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).setCompliance(s.actors.attacker.address) },
  { name: "Token.addAgent", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).addAgent(s.actors.attacker.address) },
  { name: "Token.removeAgent", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).removeAgent(s.actors.agent.address) },
  { name: "Token.transferOwnership", reason: OWNER_ERR, call: (s) => s.trex.token.connect(s.actors.attacker).transferOwnership(s.actors.attacker.address) },
  // ---------------- IdentityRegistry
  { name: "IR.registerIdentity", reason: AGENT_ERR, call: async (s) => s.trex.identityRegistry.connect(s.actors.attacker).registerIdentity(s.actors.attacker.address, await s.identities.alice.getAddress(), Country.US) },
  { name: "IR.batchRegisterIdentity", reason: AGENT_ERR, call: async (s) => s.trex.identityRegistry.connect(s.actors.attacker).batchRegisterIdentity([s.actors.attacker.address], [await s.identities.alice.getAddress()], [Country.US]) },
  { name: "IR.updateIdentity", reason: AGENT_ERR, call: async (s) => s.trex.identityRegistry.connect(s.actors.attacker).updateIdentity(s.actors.charlie.address, await s.identities.alice.getAddress()) },
  { name: "IR.updateCountry", reason: AGENT_ERR, call: (s) => s.trex.identityRegistry.connect(s.actors.attacker).updateCountry(s.actors.alice.address, Country.JP) },
  { name: "IR.deleteIdentity", reason: AGENT_ERR, call: (s) => s.trex.identityRegistry.connect(s.actors.attacker).deleteIdentity(s.actors.alice.address) },
  { name: "IR.setIdentityRegistryStorage", reason: OWNER_ERR, call: (s) => s.trex.identityRegistry.connect(s.actors.attacker).setIdentityRegistryStorage(s.actors.attacker.address) },
  { name: "IR.setClaimTopicsRegistry", reason: OWNER_ERR, call: (s) => s.trex.identityRegistry.connect(s.actors.attacker).setClaimTopicsRegistry(s.actors.attacker.address) },
  { name: "IR.setTrustedIssuersRegistry", reason: OWNER_ERR, call: (s) => s.trex.identityRegistry.connect(s.actors.attacker).setTrustedIssuersRegistry(s.actors.attacker.address) },
  { name: "IR.addAgent", reason: OWNER_ERR, call: (s) => s.trex.identityRegistry.connect(s.actors.attacker).addAgent(s.actors.attacker.address) },
  // ---------------- IdentityRegistryStorage (only bound IRs are agents)
  { name: "IRS.addIdentityToStorage", reason: AGENT_ERR, call: async (s) => s.trex.identityRegistryStorage.connect(s.actors.attacker).addIdentityToStorage(s.actors.attacker.address, await s.identities.alice.getAddress(), Country.US) },
  { name: "IRS.modifyStoredIdentity", reason: AGENT_ERR, call: async (s) => s.trex.identityRegistryStorage.connect(s.actors.attacker).modifyStoredIdentity(s.actors.alice.address, await s.identities.charlie.getAddress()) },
  { name: "IRS.modifyStoredInvestorCountry", reason: AGENT_ERR, call: (s) => s.trex.identityRegistryStorage.connect(s.actors.attacker).modifyStoredInvestorCountry(s.actors.alice.address, Country.JP) },
  { name: "IRS.removeIdentityFromStorage", reason: AGENT_ERR, call: (s) => s.trex.identityRegistryStorage.connect(s.actors.attacker).removeIdentityFromStorage(s.actors.alice.address) },
  { name: "IRS.bindIdentityRegistry", reason: OWNER_ERR, call: (s) => s.trex.identityRegistryStorage.connect(s.actors.attacker).bindIdentityRegistry(s.actors.attacker.address) },
  { name: "IRS.unbindIdentityRegistry", reason: OWNER_ERR, call: async (s) => s.trex.identityRegistryStorage.connect(s.actors.attacker).unbindIdentityRegistry(await s.trex.identityRegistry.getAddress()) },
  // ---------------- TrustedIssuersRegistry / ClaimTopicsRegistry
  { name: "TIR.addTrustedIssuer", reason: OWNER_ERR, call: (s) => s.trex.trustedIssuersRegistry.connect(s.actors.attacker).addTrustedIssuer(s.actors.attacker.address, [ClaimTopic.KYC]) },
  { name: "TIR.removeTrustedIssuer", reason: OWNER_ERR, call: async (s) => s.trex.trustedIssuersRegistry.connect(s.actors.attacker).removeTrustedIssuer(await s.kyc.claimIssuer.getAddress()) },
  { name: "TIR.updateIssuerClaimTopics", reason: OWNER_ERR, call: async (s) => s.trex.trustedIssuersRegistry.connect(s.actors.attacker).updateIssuerClaimTopics(await s.kyc.claimIssuer.getAddress(), [1n]) },
  { name: "CTR.addClaimTopic", reason: OWNER_ERR, call: (s) => s.trex.claimTopicsRegistry.connect(s.actors.attacker).addClaimTopic(1n) },
  { name: "CTR.removeClaimTopic", reason: OWNER_ERR, call: (s) => s.trex.claimTopicsRegistry.connect(s.actors.attacker).removeClaimTopic(ClaimTopic.KYC) },
  // ---------------- ModularCompliance
  { name: "MC.addModule", reason: OWNER_ERR, call: (s) => s.trex.compliance.connect(s.actors.attacker).addModule(s.actors.attacker.address) },
  { name: "MC.removeModule", reason: OWNER_ERR, call: async (s) => s.trex.compliance.connect(s.actors.attacker).removeModule(await s.trex.testModule.getAddress()) },
  { name: "MC.callModuleFunction", reason: OWNER_ERR, call: async (s) => s.trex.compliance.connect(s.actors.attacker).callModuleFunction(s.trex.testModule.interface.encodeFunctionData("blockModule", [true]), await s.trex.testModule.getAddress()) },
  { name: "MC.bindToken", reason: "only owner or token can call", call: (s) => s.trex.compliance.connect(s.actors.attacker).bindToken(s.actors.attacker.address) },
  { name: "MC.unbindToken", reason: "only owner or token can call", call: async (s) => s.trex.compliance.connect(s.actors.attacker).unbindToken(await s.trex.token.getAddress()) },
  { name: "MC.transferred (hook)", reason: "error : this address is not a token bound to the compliance contract", call: (s) => s.trex.compliance.connect(s.actors.attacker).transferred(s.actors.alice.address, s.actors.bob.address, 1n) },
  { name: "MC.created (hook)", reason: "error : this address is not a token bound to the compliance contract", call: (s) => s.trex.compliance.connect(s.actors.attacker).created(s.actors.attacker.address, 1n) },
  { name: "MC.destroyed (hook)", reason: "error : this address is not a token bound to the compliance contract", call: (s) => s.trex.compliance.connect(s.actors.attacker).destroyed(s.actors.alice.address, 1n) },
  { name: "TestModule.blockModule (direct)", reason: "only bound compliance can call", call: (s) => s.trex.testModule.connect(s.actors.attacker).blockModule(true) },
  // ---------------- Implementation authority
  { name: "IA.addAndUseTREXVersion", reason: OWNER_ERR, call: (s) => s.trex.implementationAuthority.connect(s.actors.attacker).addAndUseTREXVersion({ major: 9, minor: 9, patch: 9 }, { tokenImplementation: s.actors.attacker.address, ctrImplementation: s.actors.attacker.address, irImplementation: s.actors.attacker.address, irsImplementation: s.actors.attacker.address, tirImplementation: s.actors.attacker.address, mcImplementation: s.actors.attacker.address }) },
  { name: "IA.useTREXVersion", reason: OWNER_ERR, call: (s) => s.trex.implementationAuthority.connect(s.actors.attacker).useTREXVersion(TREX_VERSION) },
  // ---------------- ONCHAINID
  { name: "ClaimIssuer.addKey", reason: "Permissions: Sender does not have management key", call: (s) => s.kyc.claimIssuer.connect(s.actors.attacker).addKey(addressKey(s.actors.attacker.address), KeyPurpose.CLAIM, KeyType.ECDSA) },
  { name: "ClaimIssuer.revokeClaimBySignature", reason: "Permissions: Sender does not have management key", call: (s) => s.kyc.claimIssuer.connect(s.actors.attacker).revokeClaimBySignature("0x1234") },
  { name: "Identity(alice).addKey", reason: "Permissions: Sender does not have management key", call: (s) => s.identities.alice.connect(s.actors.attacker).addKey(addressKey(s.actors.attacker.address), KeyPurpose.MANAGEMENT, KeyType.ECDSA) },
  { name: "Identity(alice).removeClaim", reason: "Permissions: Sender does not have claim signer key", call: async (s) => s.identities.alice.connect(s.actors.attacker).removeClaim(claimId(await s.kyc.claimIssuer.getAddress(), ClaimTopic.KYC)) },
];

describe("Security: access control matrix (unauthorized caller)", () => {
  for (const c of cases) {
    it(`${c.name} -> "${c.reason}"`, async () => {
      const s = await loadFixture(fundedSuiteFixture);
      await expect(c.call(s)).to.be.revertedWith(c.reason);
    });
  }

  it(`covers ${cases.length} privileged entry points`, () => {
    expect(cases.length).to.be.greaterThanOrEqual(50);
  });
});

describe("Security: privilege separation", () => {
  it("the agent cannot use owner-only configuration (and the owner cannot use agent operations)", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    const { agent, admin } = s.actors;
    await expect(s.trex.token.connect(agent).setCompliance(agent.address)).to.be.revertedWith(OWNER_ERR);
    await expect(s.trex.trustedIssuersRegistry.connect(agent).addTrustedIssuer(agent.address, [ClaimTopic.KYC])).to.be.revertedWith(OWNER_ERR);
    await expect(s.trex.claimTopicsRegistry.connect(agent).removeClaimTopic(ClaimTopic.KYC)).to.be.revertedWith(OWNER_ERR);
    await expect(s.trex.compliance.connect(agent).addModule(agent.address)).to.be.revertedWith(OWNER_ERR);
    await expect(s.trex.token.connect(admin).mint(admin.address, 1n)).to.be.revertedWith(AGENT_ERR);
    await expect(s.trex.identityRegistry.connect(admin).deleteIdentity(s.actors.alice.address)).to.be.revertedWith(AGENT_ERR);
  });

  it("the KYC provider controls only its ClaimIssuer, not the token registries", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    const { kycProvider } = s.actors;
    await expect(s.trex.trustedIssuersRegistry.connect(kycProvider).removeTrustedIssuer(await s.kyc.claimIssuer.getAddress())).to.be.revertedWith(OWNER_ERR);
    await expect(s.trex.identityRegistry.connect(kycProvider).deleteIdentity(s.actors.alice.address)).to.be.revertedWith(AGENT_ERR);
  });

  it("an attacker binding a module to ITSELF cannot influence the real compliance", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    const { attacker, alice, bob } = s.actors;
    // AbstractModule.bindCompliance only requires msg.sender == _compliance -> anyone can bind themselves
    await s.trex.testModule.connect(attacker).bindCompliance(attacker.address);
    await s.trex.testModule.connect(attacker).blockModule(true); // blocks only the attacker's "compliance"
    expect(await s.trex.testModule.moduleCheck(alice.address, bob.address, 1n, attacker.address)).to.equal(false);
    expect(await s.trex.testModule.moduleCheck(alice.address, bob.address, 1n, await s.trex.compliance.getAddress())).to.equal(true);
    await expect(s.trex.token.connect(alice).transfer(bob.address, 1n)).to.emit(s.trex.token, "Transfer");
  });

  it("an attacker-run ClaimIssuer cannot make anyone eligible", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    const { claimIssuer, signingKey } = await deployExtraClaimIssuer(s.actors.attacker);
    const data = ethers.hexlify(ethers.toUtf8Bytes("KYC=PASSED;forged"));
    const digest = ethers.keccak256(ethers.AbiCoder.defaultAbiCoder().encode(["address", "uint256", "bytes"], [await s.identities.charlie.getAddress(), ClaimTopic.KYC, data]));
    const sig = await signingKey.signMessage(ethers.getBytes(digest));
    // Charlie (colluding) stores it - valid for that issuer, but the issuer is not trusted
    await s.identities.charlie.connect(s.actors.charlie).addClaim(ClaimTopic.KYC, 1, await claimIssuer.getAddress(), sig, data, "");
    expect(await s.trex.identityRegistry.isVerified(s.actors.charlie.address)).to.equal(false);
  });
});

describe("Security: initialization", () => {
  it("proxies cannot be re-initialized", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    const { attacker } = s.actors;
    const already = "Initializable: contract is already initialized";
    await expect(
      s.trex.token.connect(attacker).init(attacker.address, attacker.address, "x", "x", 0, ethers.ZeroAddress),
    ).to.be.revertedWith(already);
    await expect(s.trex.compliance.connect(attacker).init()).to.be.revertedWith(already);
    await expect(s.trex.claimTopicsRegistry.connect(attacker).init()).to.be.revertedWith(already);
    await expect(s.trex.trustedIssuersRegistry.connect(attacker).init()).to.be.revertedWith(already);
    await expect(s.trex.identityRegistryStorage.connect(attacker).init()).to.be.revertedWith(already);
    await expect(s.trex.identityRegistry.connect(attacker).init(attacker.address, attacker.address, attacker.address)).to.be.revertedWith(already);
  });

  it("INFORMATIONAL: bare implementation contracts are not locked, but taking one over does not affect proxies", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    const { attacker } = s.actors;
    const impl = await ethers.getContractAt("Token", s.trex.implementations.token);
    const ownCompliance = await ethers.deployContract("DefaultCompliance", attacker);
    // The official implementations do not call _disableInitializers(); anyone can init the bare logic contract.
    await impl.connect(attacker).init(attacker.address, await ownCompliance.getAddress(), "Impl", "IMP", 0, ethers.ZeroAddress);
    expect(await impl.owner()).to.equal(attacker.address);
    // ...which is harmless here: proxies keep their own storage and the logic has no selfdestruct/delegatecall.
    expect(await s.trex.token.owner()).to.equal(s.actors.admin.address);
    await expect(s.trex.token.connect(s.actors.alice).transfer(s.actors.bob.address, 1n)).to.emit(s.trex.token, "Transfer");
  });
});
