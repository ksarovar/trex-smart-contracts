import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { Wallet } from "ethers";
import { deployExtraClaimIssuer, extraSigners, suiteFixture } from "../helpers/fixtures";
import { ClaimTopic, Country, DummyClaimData, KeyPurpose, KeyType } from "../../utils/constants";
import { addClaim, addressKey, claimId, deployIdentity, issueClaim, signClaim } from "../../utils/identity";

const AGENT_ERR = "AgentRole: caller does not have the Agent role";
const OWNER_ERR = "Ownable: caller is not the owner";

describe("Unit: Identity (ONCHAINID) & KYC simulation", () => {
  describe("identity creation", () => {
    it("each investor wallet is the MANAGEMENT key of its own ONCHAINID", async () => {
      const { identities, actors } = await loadFixture(suiteFixture);
      for (const [name, id] of Object.entries(identities)) {
        const wallet = actors[name as keyof typeof identities];
        expect(await id.keyHasPurpose(addressKey(wallet.address), KeyPurpose.MANAGEMENT), name).to.equal(true);
        expect(await id.keyHasPurpose(addressKey(actors.attacker.address), KeyPurpose.MANAGEMENT), name).to.equal(false);
      }
    });

    it("a new identity proxy delegates to the ONCHAINID implementation and can manage keys", async () => {
      const { onchainid, actors } = await loadFixture(suiteFixture);
      const [fresh] = await extraSigners();
      const id = await deployIdentity(await onchainid.identityImplementationAuthority.getAddress(), fresh.address, actors.admin);
      const proxy = await ethers.getContractAt("IdentityProxy", await id.getAddress());
      expect(await proxy.implementationAuthority()).to.equal(await onchainid.identityImplementationAuthority.getAddress());
      const actionKey = Wallet.createRandom().address;
      await expect(id.connect(fresh).addKey(addressKey(actionKey), KeyPurpose.ACTION, KeyType.ECDSA))
        .to.emit(id, "KeyAdded")
        .withArgs(addressKey(actionKey), KeyPurpose.ACTION, KeyType.ECDSA);
      expect(await id.keyHasPurpose(addressKey(actionKey), KeyPurpose.ACTION)).to.equal(true);
      expect(await id.keyHasPurpose(addressKey(actionKey), KeyPurpose.CLAIM)).to.equal(false);
    });

    it("the ONCHAINID implementation (library) itself cannot be used", async () => {
      const { onchainid, actors } = await loadFixture(suiteFixture);
      await expect(
        onchainid.identityImplementation.connect(actors.admin).addKey(addressKey(actors.attacker.address), KeyPurpose.MANAGEMENT, KeyType.ECDSA),
      ).to.be.revertedWith("Interacting with the library contract is forbidden.");
    });
  });

  describe("claim issuance & verification", () => {
    it("a claim signed by the trusted issuer's CLAIM key is stored and valid", async () => {
      const { identities, kyc } = await loadFixture(suiteFixture);
      const id = claimId(await kyc.claimIssuer.getAddress(), ClaimTopic.KYC);
      const [topic, scheme, issuer, sig, data] = await identities.alice.getClaim(id);
      expect(topic).to.equal(ClaimTopic.KYC);
      expect(scheme).to.equal(1n);
      expect(issuer).to.equal(await kyc.claimIssuer.getAddress());
      expect(ethers.toUtf8String(data)).to.equal(DummyClaimData.alice);
      expect(await kyc.claimIssuer.isClaimValid(await identities.alice.getAddress(), ClaimTopic.KYC, sig, data)).to.equal(true);
      expect(await identities.alice.getClaimIdsByTopic(ClaimTopic.KYC)).to.deep.equal([id]);
    });

    it("issuing a claim emits ClaimAdded and makes the investor verified", async () => {
      const { identities, kyc, actors, signingKeys, trex } = await loadFixture(suiteFixture);
      expect(await trex.identityRegistry.isVerified(actors.charlie.address)).to.equal(false);
      const claim = await signClaim(signingKeys.kycSigner, await identities.charlie.getAddress(), await kyc.claimIssuer.getAddress(), ClaimTopic.KYC, DummyClaimData.generic);
      await expect(addClaim(identities.charlie, actors.charlie, claim)).to.emit(identities.charlie, "ClaimAdded");
      expect(await trex.identityRegistry.isVerified(actors.charlie.address)).to.equal(true);
    });

    it("re-issuing a claim for the same issuer/topic emits ClaimChanged (not a duplicate)", async () => {
      const { identities, kyc, actors, signingKeys } = await loadFixture(suiteFixture);
      const claim = await signClaim(signingKeys.kycSigner, await identities.alice.getAddress(), await kyc.claimIssuer.getAddress(), ClaimTopic.KYC, "KYC=PASSED;ref=TEST-ALICE-0002");
      await expect(addClaim(identities.alice, actors.alice, claim)).to.emit(identities.alice, "ClaimChanged");
      expect((await identities.alice.getClaimIdsByTopic(ClaimTopic.KYC)).length).to.equal(1);
    });

    it("a claim signed by a key the issuer does not hold is rejected at storage time", async () => {
      const { identities, kyc, actors } = await loadFixture(suiteFixture);
      const rogue = Wallet.createRandom();
      const claim = await signClaim(rogue, await identities.charlie.getAddress(), await kyc.claimIssuer.getAddress(), ClaimTopic.KYC, DummyClaimData.generic);
      await expect(addClaim(identities.charlie, actors.charlie, claim)).to.be.revertedWith("invalid claim");
    });

    it("only a CLAIM/MANAGEMENT key of the identity can add claims to it", async () => {
      const { identities, kyc, actors, signingKeys } = await loadFixture(suiteFixture);
      const claim = await signClaim(signingKeys.kycSigner, await identities.charlie.getAddress(), await kyc.claimIssuer.getAddress(), ClaimTopic.KYC, DummyClaimData.generic);
      await expect(addClaim(identities.charlie, actors.attacker, claim)).to.be.revertedWith("Permissions: Sender does not have claim signer key");
    });
  });

  describe("claim removal & revocation", () => {
    it("the holder removes its claim (ClaimRemoved) and loses verification", async () => {
      const { identities, kyc, actors, trex } = await loadFixture(suiteFixture);
      const id = claimId(await kyc.claimIssuer.getAddress(), ClaimTopic.KYC);
      await expect(identities.bob.connect(actors.bob).removeClaim(id)).to.emit(identities.bob, "ClaimRemoved");
      expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(false);
      await expect(identities.bob.connect(actors.bob).removeClaim(id)).to.be.revertedWith("NonExisting: There is no claim with this ID");
    });

    it("the issuer revokes a claim (ClaimRevoked): claim stays stored but is no longer valid", async () => {
      const { identities, kyc, actors, trex } = await loadFixture(suiteFixture);
      const id = claimId(await kyc.claimIssuer.getAddress(), ClaimTopic.KYC);
      const [, , , sig] = await identities.bob.getClaim(id);
      await expect(kyc.claimIssuer.connect(actors.kycProvider).revokeClaim(id, await identities.bob.getAddress()))
        .to.emit(kyc.claimIssuer, "ClaimRevoked");
      expect(await kyc.claimIssuer.isClaimRevoked(sig)).to.equal(true);
      expect((await identities.bob.getClaim(id))[0]).to.equal(ClaimTopic.KYC);
      expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(false);
      await expect(kyc.claimIssuer.connect(actors.kycProvider).revokeClaim(id, await identities.bob.getAddress())).to.be.revertedWith("Conflict: Claim already revoked");
    });

    it("only the issuer's management key can revoke", async () => {
      const { identities, kyc, actors } = await loadFixture(suiteFixture);
      const id = claimId(await kyc.claimIssuer.getAddress(), ClaimTopic.KYC);
      await expect(kyc.claimIssuer.connect(actors.attacker).revokeClaim(id, await identities.bob.getAddress())).to.be.revertedWith(
        "Permissions: Sender does not have management key",
      );
    });

    it("David: credential signed by a retired key is invalid until a fresh claim is issued", async () => {
      const { identities, kyc, actors, trex, signingKeys } = await loadFixture(suiteFixture);
      const id = claimId(await kyc.claimIssuer.getAddress(), ClaimTopic.KYC);
      const [topic, , , sig, data] = await identities.david.getClaim(id);
      expect(topic).to.equal(ClaimTopic.KYC); // the claim is still on his identity...
      expect(await kyc.claimIssuer.keyHasPurpose(addressKey(signingKeys.retiredKycSigner.address), KeyPurpose.CLAIM)).to.equal(false);
      expect(await kyc.claimIssuer.isClaimValid(await identities.david.getAddress(), ClaimTopic.KYC, sig, data)).to.equal(false);
      expect(await trex.identityRegistry.isVerified(actors.david.address)).to.equal(false);
      // renewal with the current key
      await issueClaim({ identity: identities.david, holder: actors.david, claimIssuer: kyc.claimIssuer, signingKey: signingKeys.kycSigner, topic: ClaimTopic.KYC, data: "KYC=PASSED;ref=TEST-DAVID-0002" });
      expect(await trex.identityRegistry.isVerified(actors.david.address)).to.equal(true);
    });
  });

  describe("trusted issuer management", () => {
    it("lists the KYC issuer as trusted for the KYC topic", async () => {
      const { trex, kyc } = await loadFixture(suiteFixture);
      const issuer = await kyc.claimIssuer.getAddress();
      expect(await trex.trustedIssuersRegistry.getTrustedIssuers()).to.deep.equal([issuer]);
      expect(await trex.trustedIssuersRegistry.isTrustedIssuer(issuer)).to.equal(true);
      expect(await trex.trustedIssuersRegistry.getTrustedIssuerClaimTopics(issuer)).to.deep.equal([ClaimTopic.KYC]);
      expect(await trex.trustedIssuersRegistry.getTrustedIssuersForClaimTopic(ClaimTopic.KYC)).to.deep.equal([issuer]);
    });

    it("owner adds, updates and removes a trusted issuer with events", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      const [manager] = await extraSigners();
      const { claimIssuer } = await deployExtraClaimIssuer(manager);
      const addr = await claimIssuer.getAddress();
      await expect(trex.trustedIssuersRegistry.connect(actors.admin).addTrustedIssuer(addr, [ClaimTopic.KYC]))
        .to.emit(trex.trustedIssuersRegistry, "TrustedIssuerAdded")
        .withArgs(addr, [ClaimTopic.KYC]);
      await expect(trex.trustedIssuersRegistry.connect(actors.admin).addTrustedIssuer(addr, [ClaimTopic.KYC])).to.be.revertedWith("trusted Issuer already exists");
      await expect(trex.trustedIssuersRegistry.connect(actors.admin).updateIssuerClaimTopics(addr, [ClaimTopic.KYC, ClaimTopic.ACCREDITED_INVESTOR]))
        .to.emit(trex.trustedIssuersRegistry, "ClaimTopicsUpdated");
      expect(await trex.trustedIssuersRegistry.hasClaimTopic(addr, ClaimTopic.ACCREDITED_INVESTOR)).to.equal(true);
      await expect(trex.trustedIssuersRegistry.connect(actors.admin).removeTrustedIssuer(addr))
        .to.emit(trex.trustedIssuersRegistry, "TrustedIssuerRemoved")
        .withArgs(addr);
      expect(await trex.trustedIssuersRegistry.isTrustedIssuer(addr)).to.equal(false);
      await expect(trex.trustedIssuersRegistry.connect(actors.admin).removeTrustedIssuer(addr)).to.be.revertedWith("NOT a trusted issuer");
    });

    it("rejects an issuer with an empty topic list", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      const [manager] = await extraSigners();
      const { claimIssuer } = await deployExtraClaimIssuer(manager);
      await expect(trex.trustedIssuersRegistry.connect(actors.admin).addTrustedIssuer(await claimIssuer.getAddress(), [])).to.be.revertedWith(
        "trusted claim topics cannot be empty",
      );
    });

    it("a claim from a valid but UNTRUSTED issuer does not verify the investor", async () => {
      const { identities, actors, trex } = await loadFixture(suiteFixture);
      const [manager] = await extraSigners();
      const { claimIssuer, signingKey } = await deployExtraClaimIssuer(manager);
      await issueClaim({ identity: identities.charlie, holder: actors.charlie, claimIssuer, signingKey, topic: ClaimTopic.KYC, data: DummyClaimData.generic });
      expect(await claimIssuer.isClaimValid(await identities.charlie.getAddress(), ClaimTopic.KYC, (await identities.charlie.getClaim(claimId(await claimIssuer.getAddress(), ClaimTopic.KYC)))[3], ethers.hexlify(ethers.toUtf8Bytes(DummyClaimData.generic)))).to.equal(true);
      expect(await trex.identityRegistry.isVerified(actors.charlie.address)).to.equal(false);
    });
  });

  describe("required claim topics", () => {
    it("owner adds / removes required topics with events; duplicates rejected", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.claimTopicsRegistry.connect(actors.admin).addClaimTopic(ClaimTopic.ACCREDITED_INVESTOR))
        .to.emit(trex.claimTopicsRegistry, "ClaimTopicAdded")
        .withArgs(ClaimTopic.ACCREDITED_INVESTOR);
      expect(await trex.claimTopicsRegistry.getClaimTopics()).to.deep.equal([ClaimTopic.KYC, ClaimTopic.ACCREDITED_INVESTOR]);
      await expect(trex.claimTopicsRegistry.connect(actors.admin).addClaimTopic(ClaimTopic.KYC)).to.be.revertedWith("claimTopic already exists");
      await expect(trex.claimTopicsRegistry.connect(actors.admin).removeClaimTopic(ClaimTopic.ACCREDITED_INVESTOR))
        .to.emit(trex.claimTopicsRegistry, "ClaimTopicRemoved")
        .withArgs(ClaimTopic.ACCREDITED_INVESTOR);
    });

    it("a new required topic with no trusted issuer makes everyone unverified", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await trex.claimTopicsRegistry.connect(actors.admin).addClaimTopic(ClaimTopic.ACCREDITED_INVESTOR);
      expect(await trex.identityRegistry.isVerified(actors.alice.address)).to.equal(false);
      expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(false);
    });

    it("official behaviour: with ZERO required topics, every REGISTERED identity is verified", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await trex.claimTopicsRegistry.connect(actors.admin).removeClaimTopic(ClaimTopic.KYC);
      expect(await trex.claimTopicsRegistry.getClaimTopics()).to.deep.equal([]);
      expect(await trex.identityRegistry.isVerified(actors.charlie.address)).to.equal(true);
      expect(await trex.identityRegistry.isVerified(actors.david.address)).to.equal(true);
      expect(await trex.identityRegistry.isVerified(actors.outsider.address)).to.equal(false); // still needs registration
    });
  });

  describe("identity registration & removal", () => {
    it("agent registers an identity: IdentityRegistered, stored identity and country", async () => {
      const { trex, actors, onchainid } = await loadFixture(suiteFixture);
      const id = await deployIdentity(await onchainid.identityImplementationAuthority.getAddress(), actors.outsider.address, actors.admin);
      await expect(trex.identityRegistry.connect(actors.agent).registerIdentity(actors.outsider.address, await id.getAddress(), Country.JP))
        .to.emit(trex.identityRegistry, "IdentityRegistered")
        .withArgs(actors.outsider.address, await id.getAddress());
      expect(await trex.identityRegistry.contains(actors.outsider.address)).to.equal(true);
      expect(await trex.identityRegistry.identity(actors.outsider.address)).to.equal(await id.getAddress());
      expect(await trex.identityRegistry.investorCountry(actors.outsider.address)).to.equal(Country.JP);
      expect(await trex.identityRegistryStorage.storedIdentity(actors.outsider.address)).to.equal(await id.getAddress());
      expect(await trex.identityRegistry.isVerified(actors.outsider.address)).to.equal(false); // registered, no claim yet
    });

    it("a wallet cannot be registered twice", async () => {
      const { trex, actors, identities } = await loadFixture(suiteFixture);
      await expect(
        trex.identityRegistry.connect(actors.agent).registerIdentity(actors.alice.address, await identities.alice.getAddress(), Country.US),
      ).to.be.revertedWith("address stored already");
    });

    it("agent updates the investor country (CountryUpdated)", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.identityRegistry.connect(actors.agent).updateCountry(actors.alice.address, Country.JP))
        .to.emit(trex.identityRegistry, "CountryUpdated")
        .withArgs(actors.alice.address, Country.JP);
      expect(await trex.identityRegistry.investorCountry(actors.alice.address)).to.equal(Country.JP);
    });

    it("agent deletes an identity (IdentityRemoved): wallet is no longer registered or verified", async () => {
      const { trex, actors, identities } = await loadFixture(suiteFixture);
      await expect(trex.identityRegistry.connect(actors.agent).deleteIdentity(actors.bob.address))
        .to.emit(trex.identityRegistry, "IdentityRemoved")
        .withArgs(actors.bob.address, await identities.bob.getAddress());
      expect(await trex.identityRegistry.contains(actors.bob.address)).to.equal(false);
      expect(await trex.identityRegistry.isVerified(actors.bob.address)).to.equal(false);
      await expect(trex.identityRegistry.connect(actors.agent).deleteIdentity(actors.bob.address)).to.be.revertedWith("address not stored yet");
    });

    it("registration functions are agent-only; registry wiring is owner-only", async () => {
      const { trex, actors, identities } = await loadFixture(suiteFixture);
      await expect(
        trex.identityRegistry.connect(actors.admin).registerIdentity(actors.outsider.address, await identities.charlie.getAddress(), Country.US),
      ).to.be.revertedWith(AGENT_ERR);
      await expect(trex.identityRegistry.connect(actors.agent).setClaimTopicsRegistry(actors.agent.address)).to.be.revertedWith(OWNER_ERR);
    });
  });

  describe("investor eligibility matrix", () => {
    it("Alice ✔  Bob ✔  Charlie ✘ (no claim)  David ✘ (retired key)  outsider ✘ (unregistered)", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      const ir = trex.identityRegistry;
      expect(await ir.isVerified(actors.alice.address)).to.equal(true);
      expect(await ir.isVerified(actors.bob.address)).to.equal(true);
      expect(await ir.isVerified(actors.charlie.address)).to.equal(false);
      expect(await ir.isVerified(actors.david.address)).to.equal(false);
      expect(await ir.isVerified(actors.outsider.address)).to.equal(false);
      expect(await ir.contains(actors.charlie.address)).to.equal(true);
      expect(await ir.contains(actors.david.address)).to.equal(true);
      expect(await ir.contains(actors.outsider.address)).to.equal(false);
    });
  });
});
