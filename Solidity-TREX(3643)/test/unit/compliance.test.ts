import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { deployExtraClaimIssuer, extraSigners, fundedSuiteFixture } from "../helpers/fixtures";
import { ClaimTopic, Country, DummyClaimData } from "../../utils/constants";
import { claimId, deployIdentity, issueClaim } from "../../utils/identity";

const NOT_POSSIBLE = "Transfer not possible";

/**
 * ERC-3643 transfer validation in the official Token v4.1.3:
 *   transfer(): require !frozen(from,to), amount <= free balance,
 *               then identityRegistry.isVerified(to) && compliance.canTransfer(from,to,amount)
 *               else revert("Transfer not possible").
 * NOTE: only the RECEIVER's identity is verified on transfer. The sender is not re-checked.
 */
describe("Unit: ERC-3643 compliance validation", () => {
  it("verified investor -> verified investor succeeds", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 100n))
      .to.emit(trex.token, "Transfer")
      .withArgs(actors.alice.address, actors.bob.address, 100n);
    expect(await trex.token.balanceOf(actors.bob.address)).to.equal(600n);
  });

  it("verified investor -> unverified investor (Charlie, registered but no claim) is rejected", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.alice).transfer(actors.charlie.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    expect(await trex.token.balanceOf(actors.charlie.address)).to.equal(0n);
  });

  it("unverified investors cannot receive tokens by transfer, transferFrom or mint", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.alice).transfer(actors.david.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    await trex.token.connect(actors.alice).approve(actors.bob.address, 10n);
    await expect(trex.token.connect(actors.bob).transferFrom(actors.alice.address, actors.charlie.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    await expect(trex.token.connect(actors.agent).mint(actors.charlie.address, 1n)).to.be.revertedWith("Identity is not verified.");
  });

  it("investor WITHOUT required claims as SENDER: official Token does not re-verify the sender", async () => {
    const { trex, actors, identities, kyc } = await loadFixture(fundedSuiteFixture);
    // Bob drops his KYC claim -> no longer verified
    await identities.bob.connect(actors.bob).removeClaim(claimId(await kyc.claimIssuer.getAddress(), ClaimTopic.KYC));
    expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(false);
    // ...he can no longer RECEIVE
    await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    // ...but as a SENDER to a verified receiver, the official v4.1.3 Token lets the transfer through.
    await expect(trex.token.connect(actors.bob).transfer(actors.alice.address, 100n)).to.emit(trex.token, "Transfer");
    expect(await trex.token.balanceOf(actors.bob.address)).to.equal(400n);
    // Issuers who need to block a non-compliant sender use freezing (agent) or a compliance module.
    await trex.token.connect(actors.agent).setAddressFrozen(actors.bob.address, true);
    await expect(trex.token.connect(actors.bob).transfer(actors.alice.address, 1n)).to.be.revertedWith("wallet is frozen");
  });

  it("investor with a REVOKED claim cannot receive; restoring compliance re-enables it", async () => {
    const { trex, actors, identities, kyc, signingKeys } = await loadFixture(fundedSuiteFixture);
    await kyc.claimIssuer.connect(actors.kycProvider).revokeClaim(claimId(await kyc.claimIssuer.getAddress(), ClaimTopic.KYC), await identities.bob.getAddress());
    await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    await issueClaim({ identity: identities.bob, holder: actors.bob, claimIssuer: kyc.claimIssuer, signingKey: signingKeys.kycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.bobRenewed });
    await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.emit(trex.token, "Transfer");
  });

  it("transfer to an unregistered wallet is rejected", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    expect(await trex.identityRegistry.contains(actors.outsider.address)).to.equal(false);
    await expect(trex.token.connect(actors.alice).transfer(actors.outsider.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
  });

  describe("transfer to a wallet with an invalid identity", () => {
    it("identity holds only a self-issued KYC claim (issuer = itself) -> rejected", async () => {
      const { trex, actors, identities } = await loadFixture(fundedSuiteFixture);
      const self = await identities.charlie.getAddress();
      // ONCHAINID skips signature validation when issuer == the identity itself
      await identities.charlie.connect(actors.charlie).addClaim(ClaimTopic.KYC, 1, self, "0x", ethers.toUtf8Bytes("self-asserted"), "");
      expect((await identities.charlie.getClaimIdsByTopic(ClaimTopic.KYC)).length).to.equal(1);
      expect(await trex.identityRegistry.isVerified(actors.charlie.address)).to.equal(false);
      await expect(trex.token.connect(actors.alice).transfer(actors.charlie.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    });

    it("identity holds a KYC claim from an untrusted issuer -> rejected", async () => {
      const { trex, actors, identities } = await loadFixture(fundedSuiteFixture);
      const [rogueManager] = await extraSigners();
      const { claimIssuer, signingKey } = await deployExtraClaimIssuer(rogueManager);
      await issueClaim({ identity: identities.charlie, holder: actors.charlie, claimIssuer, signingKey, topic: ClaimTopic.KYC, data: DummyClaimData.generic });
      await expect(trex.token.connect(actors.alice).transfer(actors.charlie.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    });

    it("wallet registered with an address that is NOT an ONCHAINID contract -> isVerified reverts, transfer reverts", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const notAnIdentity = await trex.testModule.getAddress(); // a contract without getClaim()
      await trex.identityRegistry.connect(actors.agent).registerIdentity(actors.outsider.address, notAnIdentity, Country.US);
      await expect(trex.identityRegistry.isVerified(actors.outsider.address)).to.be.reverted;
      await expect(trex.token.connect(actors.alice).transfer(actors.outsider.address, 1n)).to.be.reverted;
      expect(await trex.token.balanceOf(actors.outsider.address)).to.equal(0n);
    });
  });

  describe("trusted issuer & claim topic administration", () => {
    it("admin ADDS a trusted issuer -> holders of its claims become eligible", async () => {
      const { trex, actors, identities } = await loadFixture(fundedSuiteFixture);
      const [issuerManager] = await extraSigners();
      const { claimIssuer, signingKey } = await deployExtraClaimIssuer(issuerManager);
      await issueClaim({ identity: identities.charlie, holder: actors.charlie, claimIssuer, signingKey, topic: ClaimTopic.KYC, data: DummyClaimData.generic });
      await expect(trex.token.connect(actors.alice).transfer(actors.charlie.address, 5n)).to.be.revertedWith(NOT_POSSIBLE);

      await expect(trex.trustedIssuersRegistry.connect(actors.admin).addTrustedIssuer(await claimIssuer.getAddress(), [ClaimTopic.KYC]))
        .to.emit(trex.trustedIssuersRegistry, "TrustedIssuerAdded");
      expect(await trex.identityRegistry.isVerified(actors.charlie.address)).to.equal(true);
      await expect(trex.token.connect(actors.alice).transfer(actors.charlie.address, 5n)).to.emit(trex.token, "Transfer");
      expect(await trex.token.balanceOf(actors.charlie.address)).to.equal(5n);
    });

    it("admin REMOVES the trusted issuer -> its claims stop counting", async () => {
      const { trex, actors, kyc } = await loadFixture(fundedSuiteFixture);
      await expect(trex.trustedIssuersRegistry.connect(actors.admin).removeTrustedIssuer(await kyc.claimIssuer.getAddress()))
        .to.emit(trex.trustedIssuersRegistry, "TrustedIssuerRemoved");
      expect(await trex.identityRegistry.isVerified(actors.alice.address)).to.equal(false);
      expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(false);
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    });

    it("admin CHANGES required claim topics -> investors need the new claim too", async () => {
      const { trex, actors, identities, kyc, signingKeys } = await loadFixture(fundedSuiteFixture);
      await trex.claimTopicsRegistry.connect(actors.admin).addClaimTopic(ClaimTopic.ACCREDITED_INVESTOR);
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);

      // KYC provider is trusted for the new topic and issues an accreditation claim to Bob
      await trex.trustedIssuersRegistry
        .connect(actors.admin)
        .updateIssuerClaimTopics(await kyc.claimIssuer.getAddress(), [ClaimTopic.KYC, ClaimTopic.ACCREDITED_INVESTOR]);
      await issueClaim({ identity: identities.bob, holder: actors.bob, claimIssuer: kyc.claimIssuer, signingKey: signingKeys.kycSigner, topic: ClaimTopic.ACCREDITED_INVESTOR, data: "ACCREDITED=YES;ref=TEST-BOB-ACC" });
      expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(true);
      expect(await trex.identityRegistry.isVerified(actors.alice.address)).to.equal(false); // Alice lacks it
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.emit(trex.token, "Transfer");
      await expect(trex.token.connect(actors.bob).transfer(actors.alice.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
    });
  });

  describe("compliance contract (ModularCompliance + official TestModule)", () => {
    it("compliance rules prevent an otherwise valid transfer, mint is blocked too", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const block = trex.testModule.interface.encodeFunctionData("blockModule", [true]);
      await expect(trex.compliance.connect(actors.admin).callModuleFunction(block, await trex.testModule.getAddress()))
        .to.emit(trex.compliance, "ModuleInteraction");
      expect(await trex.compliance.canTransfer(actors.alice.address, actors.bob.address, 1n)).to.equal(false);
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
      await expect(trex.token.connect(actors.agent).mint(actors.alice.address, 1n)).to.be.revertedWith("Compliance not followed");
      // identity is still fine - it is the compliance layer that refuses
      expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(true);
    });

    it("the same transfer succeeds once the rule is lifted", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const mod = await trex.testModule.getAddress();
      await trex.compliance.connect(actors.admin).callModuleFunction(trex.testModule.interface.encodeFunctionData("blockModule", [true]), mod);
      await trex.compliance.connect(actors.admin).callModuleFunction(trex.testModule.interface.encodeFunctionData("blockModule", [false]), mod);
      expect(await trex.compliance.canTransfer(actors.alice.address, actors.bob.address, 1n)).to.equal(true);
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.emit(trex.token, "Transfer");
    });

    it("a removed module no longer participates", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const mod = await trex.testModule.getAddress();
      await trex.compliance.connect(actors.admin).callModuleFunction(trex.testModule.interface.encodeFunctionData("blockModule", [true]), mod);
      await expect(trex.compliance.connect(actors.admin).removeModule(mod)).to.emit(trex.compliance, "ModuleRemoved").withArgs(mod);
      expect(await trex.compliance.getModules()).to.deep.equal([]);
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.emit(trex.token, "Transfer");
    });
  });

  it("valid transfers succeed after an investor becomes compliant (Charlie onboarding)", async () => {
    const { trex, actors, identities, kyc, signingKeys } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.alice).transfer(actors.charlie.address, 50n)).to.be.revertedWith(NOT_POSSIBLE);
    await issueClaim({ identity: identities.charlie, holder: actors.charlie, claimIssuer: kyc.claimIssuer, signingKey: signingKeys.kycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.generic });
    await expect(trex.token.connect(actors.alice).transfer(actors.charlie.address, 50n))
      .to.emit(trex.token, "Transfer")
      .withArgs(actors.alice.address, actors.charlie.address, 50n);
    expect(await trex.token.balanceOf(actors.charlie.address)).to.equal(50n);
  });

  it("a new wallet can be onboarded end-to-end by the agent", async () => {
    const { trex, actors, kyc, signingKeys, onchainid } = await loadFixture(fundedSuiteFixture);
    const id = await deployIdentity(await onchainid.identityImplementationAuthority.getAddress(), actors.outsider.address, actors.admin);
    await issueClaim({ identity: id, holder: actors.outsider, claimIssuer: kyc.claimIssuer, signingKey: signingKeys.kycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.generic });
    await expect(trex.token.connect(actors.alice).transfer(actors.outsider.address, 1n)).to.be.revertedWith(NOT_POSSIBLE); // not registered yet
    await trex.identityRegistry.connect(actors.agent).registerIdentity(actors.outsider.address, await id.getAddress(), Country.JP);
    await expect(trex.token.connect(actors.alice).transfer(actors.outsider.address, 1n)).to.emit(trex.token, "Transfer");
  });
});
