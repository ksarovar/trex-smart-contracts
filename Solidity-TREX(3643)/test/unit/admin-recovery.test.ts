import { expect } from "chai";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { ALICE_INITIAL, BOB_INITIAL, fundedSuiteFixture } from "../helpers/fixtures";
import { ClaimTopic, Country, DummyClaimData, KeyPurpose, KeyType } from "../../utils/constants";
import { addressKey, deployIdentity, issueClaim } from "../../utils/identity";

const AGENT_ERR = "AgentRole: caller does not have the Agent role";

describe("Unit: administration & recovery", () => {
  describe("agent management", () => {
    it("a newly added agent can operate; once removed it cannot", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await token.connect(actors.admin).addAgent(actors.outsider.address);
      await expect(token.connect(actors.outsider).mint(actors.alice.address, 1n)).to.emit(token, "Transfer");
      await token.connect(actors.admin).removeAgent(actors.outsider.address);
      await expect(token.connect(actors.outsider).mint(actors.alice.address, 1n)).to.be.revertedWith(AGENT_ERR);
    });

    it("identity registry agents are managed independently from token agents", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.admin).addAgent(actors.outsider.address);
      expect(await trex.identityRegistry.isAgent(actors.outsider.address)).to.equal(false);
      await expect(trex.identityRegistry.connect(actors.outsider).deleteIdentity(actors.bob.address)).to.be.revertedWith(AGENT_ERR);
    });
  });

  describe("pause / unpause", () => {
    it("pause blocks investor transfers but not agent operations", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await expect(token.connect(actors.agent).pause()).to.emit(token, "Paused").withArgs(actors.agent.address);
      expect(await token.paused()).to.equal(true);
      await expect(token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.revertedWith("Pausable: paused");
      await token.connect(actors.alice).approve(actors.bob.address, 10n);
      await expect(token.connect(actors.bob).transferFrom(actors.alice.address, actors.bob.address, 1n)).to.be.revertedWith("Pausable: paused");
      // official behaviour: mint / burn / forcedTransfer are not gated by pause
      await expect(token.connect(actors.agent).mint(actors.alice.address, 1n)).to.emit(token, "Transfer");
      await expect(token.connect(actors.agent).forcedTransfer(actors.alice.address, actors.bob.address, 1n)).to.emit(token, "Transfer");
      await expect(token.connect(actors.agent).pause()).to.be.revertedWith("Pausable: paused");
    });

    it("unpause restores transfers; unpause when not paused reverts", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await token.connect(actors.agent).pause();
      await expect(token.connect(actors.agent).unpause()).to.emit(token, "Unpaused").withArgs(actors.agent.address);
      await expect(token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.emit(token, "Transfer");
      await expect(token.connect(actors.agent).unpause()).to.be.revertedWith("Pausable: not paused");
    });
  });

  describe("wallet freezing", () => {
    it("a frozen wallet can neither send nor receive", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await expect(token.connect(actors.agent).setAddressFrozen(actors.bob.address, true))
        .to.emit(token, "AddressFrozen")
        .withArgs(actors.bob.address, true, actors.agent.address);
      expect(await token.isFrozen(actors.bob.address)).to.equal(true);
      await expect(token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.revertedWith("wallet is frozen");
      await expect(token.connect(actors.bob).transfer(actors.alice.address, 1n)).to.be.revertedWith("wallet is frozen");
      await token.connect(actors.agent).setAddressFrozen(actors.bob.address, false);
      await expect(token.connect(actors.bob).transfer(actors.alice.address, 1n)).to.emit(token, "Transfer");
    });

    it("batchSetAddressFrozen freezes several wallets", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.agent).batchSetAddressFrozen([actors.alice.address, actors.bob.address], [true, true]);
      expect(await trex.token.isFrozen(actors.alice.address)).to.equal(true);
      expect(await trex.token.isFrozen(actors.bob.address)).to.equal(true);
    });
  });

  describe("partial token freezing", () => {
    it("frozen tokens are excluded from the transferable balance", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await expect(token.connect(actors.agent).freezePartialTokens(actors.alice.address, 600n))
        .to.emit(token, "TokensFrozen")
        .withArgs(actors.alice.address, 600n);
      expect(await token.getFrozenTokens(actors.alice.address)).to.equal(600n);
      expect(await token.balanceOf(actors.alice.address)).to.equal(ALICE_INITIAL); // balance unchanged
      await expect(token.connect(actors.alice).transfer(actors.bob.address, 401n)).to.be.revertedWith("Insufficient Balance");
      await expect(token.connect(actors.alice).transfer(actors.bob.address, 400n)).to.emit(token, "Transfer");
    });

    it("cannot freeze more than the balance or unfreeze more than frozen", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await expect(token.connect(actors.agent).freezePartialTokens(actors.bob.address, BOB_INITIAL + 1n)).to.be.revertedWith("Amount exceeds available balance");
      await token.connect(actors.agent).freezePartialTokens(actors.bob.address, 100n);
      await expect(token.connect(actors.agent).unfreezePartialTokens(actors.bob.address, 101n)).to.be.revertedWith(
        "Amount should be less than or equal to frozen tokens",
      );
      await expect(token.connect(actors.agent).unfreezePartialTokens(actors.bob.address, 100n))
        .to.emit(token, "TokensUnfrozen")
        .withArgs(actors.bob.address, 100n);
      expect(await token.getFrozenTokens(actors.bob.address)).to.equal(0n);
    });

    it("batch freeze / unfreeze of partial tokens across wallets", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      const wallets = [actors.alice.address, actors.bob.address];
      await token.connect(actors.agent).batchFreezePartialTokens(wallets, [300n, 200n]);
      expect(await token.getFrozenTokens(actors.alice.address)).to.equal(300n);
      expect(await token.getFrozenTokens(actors.bob.address)).to.equal(200n);
      await expect(token.connect(actors.agent).batchUnfreezePartialTokens(wallets, [100n, 200n]))
        .to.emit(token, "TokensUnfrozen")
        .withArgs(actors.bob.address, 200n);
      expect(await token.getFrozenTokens(actors.alice.address)).to.equal(200n);
      expect(await token.getFrozenTokens(actors.bob.address)).to.equal(0n);
    });
  });

  describe("forced transfers", () => {
    it("agent moves tokens without the holder's consent, even from a frozen wallet", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await token.connect(actors.agent).setAddressFrozen(actors.alice.address, true);
      await expect(token.connect(actors.agent).forcedTransfer(actors.alice.address, actors.bob.address, 200n))
        .to.emit(token, "Transfer")
        .withArgs(actors.alice.address, actors.bob.address, 200n);
      expect(await token.balanceOf(actors.alice.address)).to.equal(ALICE_INITIAL - 200n);
      expect(await token.balanceOf(actors.bob.address)).to.equal(BOB_INITIAL + 200n);
    });

    it("unfreezes the partially frozen shortfall when needed", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await token.connect(actors.agent).freezePartialTokens(actors.alice.address, 900n);
      await expect(token.connect(actors.agent).forcedTransfer(actors.alice.address, actors.bob.address, 300n))
        .to.emit(token, "TokensUnfrozen")
        .withArgs(actors.alice.address, 200n);
      expect(await token.getFrozenTokens(actors.alice.address)).to.equal(700n);
    });

    it("still requires a verified receiver and enough balance", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const { token } = trex;
      await expect(token.connect(actors.agent).forcedTransfer(actors.alice.address, actors.charlie.address, 1n)).to.be.revertedWith("Transfer not possible");
      await expect(token.connect(actors.agent).forcedTransfer(actors.alice.address, actors.bob.address, ALICE_INITIAL + 1n)).to.be.revertedWith(
        "sender balance too low",
      );
      await token.connect(actors.agent).batchForcedTransfer([actors.alice.address, actors.bob.address], [actors.bob.address, actors.alice.address], [10n, 20n]);
      expect(await token.balanceOf(actors.alice.address)).to.equal(ALICE_INITIAL + 10n);
    });
  });

  describe("lost-wallet recovery", () => {
    async function prepareRecovery() {
      const s = await loadFixture(fundedSuiteFixture);
      // Alice proves control of her ONCHAINID by adding her new wallet as a MANAGEMENT key.
      await s.identities.alice
        .connect(s.actors.alice)
        .addKey(addressKey(s.actors.aliceNewWallet.address), KeyPurpose.MANAGEMENT, KeyType.ECDSA);
      return s;
    }

    it("moves balance, frozen state and identity registration to the new wallet", async () => {
      const s = await prepareRecovery();
      const { token, identityRegistry } = s.trex;
      const { agent, alice, aliceNewWallet } = s.actors;
      await token.connect(agent).freezePartialTokens(alice.address, 250n);
      await token.connect(agent).setAddressFrozen(alice.address, true);

      await expect(token.connect(agent).recoveryAddress(alice.address, aliceNewWallet.address, await s.identities.alice.getAddress()))
        .to.emit(token, "RecoverySuccess")
        .withArgs(alice.address, aliceNewWallet.address, await s.identities.alice.getAddress());

      expect(await token.balanceOf(alice.address)).to.equal(0n);
      expect(await token.balanceOf(aliceNewWallet.address)).to.equal(ALICE_INITIAL);
      expect(await token.getFrozenTokens(aliceNewWallet.address)).to.equal(250n);
      expect(await token.getFrozenTokens(alice.address)).to.equal(0n);
      expect(await token.isFrozen(aliceNewWallet.address)).to.equal(true);
      expect(await identityRegistry.contains(alice.address)).to.equal(false);
      expect(await identityRegistry.identity(aliceNewWallet.address)).to.equal(await s.identities.alice.getAddress());
      expect(await identityRegistry.investorCountry(aliceNewWallet.address)).to.equal(s.countries.alice);
      expect(await identityRegistry.isVerified(aliceNewWallet.address)).to.equal(true);
      expect(await token.totalSupply()).to.equal(ALICE_INITIAL + BOB_INITIAL);
    });

    it("is refused when the new wallet is not a management key of the identity", async () => {
      const s = await loadFixture(fundedSuiteFixture);
      await expect(
        s.trex.token.connect(s.actors.agent).recoveryAddress(s.actors.alice.address, s.actors.attacker.address, await s.identities.alice.getAddress()),
      ).to.be.revertedWith("Recovery not possible");
      expect(await s.trex.token.balanceOf(s.actors.alice.address)).to.equal(ALICE_INITIAL);
    });

    it("is refused for an empty wallet and for non-agents", async () => {
      const s = await prepareRecovery();
      await expect(
        s.trex.token.connect(s.actors.agent).recoveryAddress(s.actors.charlie.address, s.actors.aliceNewWallet.address, await s.identities.alice.getAddress()),
      ).to.be.revertedWith("no tokens to recover");
      await expect(
        s.trex.token.connect(s.actors.alice).recoveryAddress(s.actors.alice.address, s.actors.aliceNewWallet.address, await s.identities.alice.getAddress()),
      ).to.be.revertedWith(AGENT_ERR);
    });
  });

  describe("identity replacement & investor removal", () => {
    it("updateIdentity swaps the ONCHAINID; eligibility follows the new identity's claims", async () => {
      const s = await loadFixture(fundedSuiteFixture);
      const { identityRegistry, token } = s.trex;
      const { agent, alice, admin } = s.actors;
      const newId = await deployIdentity(await s.onchainid.identityImplementationAuthority.getAddress(), alice.address, admin);
      await expect(identityRegistry.connect(agent).updateIdentity(alice.address, await newId.getAddress()))
        .to.emit(identityRegistry, "IdentityUpdated")
        .withArgs(await s.identities.alice.getAddress(), await newId.getAddress());
      expect(await identityRegistry.identity(alice.address)).to.equal(await newId.getAddress());
      expect(await identityRegistry.isVerified(alice.address)).to.equal(false);
      await expect(token.connect(s.actors.bob).transfer(alice.address, 1n)).to.be.revertedWith("Transfer not possible");

      await issueClaim({ identity: newId, holder: alice, claimIssuer: s.kyc.claimIssuer, signingKey: s.signingKeys.kycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.alice });
      expect(await identityRegistry.isVerified(alice.address)).to.equal(true);
      await expect(token.connect(s.actors.bob).transfer(alice.address, 1n)).to.emit(token, "Transfer");
    });

    it("deleteIdentity removes the investor: cannot receive, existing balance is untouched", async () => {
      const s = await loadFixture(fundedSuiteFixture);
      const { identityRegistry, token } = s.trex;
      await identityRegistry.connect(s.actors.agent).deleteIdentity(s.actors.bob.address);
      await expect(token.connect(s.actors.alice).transfer(s.actors.bob.address, 1n)).to.be.revertedWith("Transfer not possible");
      expect(await token.balanceOf(s.actors.bob.address)).to.equal(BOB_INITIAL);
      // the agent can claw back the position with a forced transfer to a verified wallet
      await token.connect(s.actors.agent).forcedTransfer(s.actors.bob.address, s.actors.alice.address, BOB_INITIAL);
      expect(await token.balanceOf(s.actors.bob.address)).to.equal(0n);
    });

    it("re-registering a removed investor restores eligibility", async () => {
      const s = await loadFixture(fundedSuiteFixture);
      const { identityRegistry } = s.trex;
      await identityRegistry.connect(s.actors.agent).deleteIdentity(s.actors.bob.address);
      await identityRegistry.connect(s.actors.agent).registerIdentity(s.actors.bob.address, await s.identities.bob.getAddress(), Country.GB);
      expect(await identityRegistry.isVerified(s.actors.bob.address)).to.equal(true);
    });
  });

  describe("administrative permission checks", () => {
    it("investors cannot use any administrative function", async () => {
      const s = await loadFixture(fundedSuiteFixture);
      const { token } = s.trex;
      const { alice, bob } = s.actors;
      await expect(token.connect(alice).pause()).to.be.revertedWith(AGENT_ERR);
      await expect(token.connect(alice).setAddressFrozen(bob.address, true)).to.be.revertedWith(AGENT_ERR);
      await expect(token.connect(alice).freezePartialTokens(bob.address, 1n)).to.be.revertedWith(AGENT_ERR);
      await expect(token.connect(alice).forcedTransfer(bob.address, alice.address, 1n)).to.be.revertedWith(AGENT_ERR);
      await expect(token.connect(alice).addAgent(alice.address)).to.be.revertedWith("Ownable: caller is not the owner");
    });
  });
});
