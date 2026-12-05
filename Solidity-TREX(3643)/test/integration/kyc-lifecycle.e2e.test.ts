import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { infrastructureFixture } from "../helpers/fixtures";
import { ClaimTopic, Country, DummyClaimData } from "../../utils/constants";
import { claimId, deployIdentity, signClaim, addClaim } from "../../utils/identity";

/**
 * End-to-end scenario (section 11), executed as ONE sequential story on a freshly deployed ecosystem.
 * Every step checks on-chain state, emitted events and revert reasons.
 */
describe("Integration: KYC lifecycle end-to-end", () => {
  it("deploy -> onboard Alice & Bob -> mint -> transfer -> revoke -> reject -> re-issue -> succeed", async () => {
    // 1. Deploy the complete ERC-3643 ecosystem (no investors yet)
    const infra = await loadFixture(infrastructureFixture);
    const { token, identityRegistry, claimTopicsRegistry, trustedIssuersRegistry } = infra.trex;
    const { claimIssuer } = infra.kyc;
    const { admin, agent, kycProvider, alice, bob } = infra.actors;
    const signer = infra.signingKeys.kycSigner;
    const issuer = await claimIssuer.getAddress();
    expect(await token.totalSupply()).to.equal(0n);
    expect(await claimTopicsRegistry.getClaimTopics()).to.deep.equal([ClaimTopic.KYC]);
    expect(await trustedIssuersRegistry.getTrustedIssuers()).to.deep.equal([issuer]);
    expect(await identityRegistry.contains(alice.address)).to.equal(false);

    // 2. Create Alice and Bob ONCHAINIDs
    const oidIA = await infra.onchainid.identityImplementationAuthority.getAddress();
    const aliceId = await deployIdentity(oidIA, alice.address, admin);
    const bobId = await deployIdentity(oidIA, bob.address, admin);

    // 3. Issue valid KYC claims (signed off-chain by the KYC provider's claim key, stored by the investor)
    const aliceClaim = await signClaim(signer, await aliceId.getAddress(), issuer, ClaimTopic.KYC, DummyClaimData.alice);
    await expect(addClaim(aliceId, alice, aliceClaim))
      .to.emit(aliceId, "ClaimAdded")
      .withArgs(claimId(issuer, ClaimTopic.KYC), ClaimTopic.KYC, 1n, issuer, aliceClaim.signature, aliceClaim.data, "");
    const bobClaim = await signClaim(signer, await bobId.getAddress(), issuer, ClaimTopic.KYC, DummyClaimData.bob);
    await expect(addClaim(bobId, bob, bobClaim)).to.emit(bobId, "ClaimAdded");

    // 4. Register both investors
    await expect(identityRegistry.connect(agent).registerIdentity(alice.address, await aliceId.getAddress(), Country.US))
      .to.emit(identityRegistry, "IdentityRegistered")
      .withArgs(alice.address, await aliceId.getAddress());
    await expect(identityRegistry.connect(agent).registerIdentity(bob.address, await bobId.getAddress(), Country.GB))
      .to.emit(identityRegistry, "IdentityRegistered")
      .withArgs(bob.address, await bobId.getAddress());
    expect(await identityRegistry.isVerified(alice.address)).to.equal(true);
    expect(await identityRegistry.isVerified(bob.address)).to.equal(true);

    // 5. Mint 1,000 tokens to Alice
    await expect(token.connect(agent).mint(alice.address, 1000n))
      .to.emit(token, "Transfer")
      .withArgs(ethers.ZeroAddress, alice.address, 1000n);
    expect(await token.totalSupply()).to.equal(1000n);

    // 6. Alice transfers 300 tokens to Bob
    await expect(token.connect(alice).transfer(bob.address, 300n))
      .to.emit(token, "Transfer")
      .withArgs(alice.address, bob.address, 300n);

    // 7. Verify balances
    expect(await token.balanceOf(alice.address)).to.equal(700n);
    expect(await token.balanceOf(bob.address)).to.equal(300n);
    expect(await token.totalSupply()).to.equal(1000n);

    // 8. Revoke Bob's KYC claim (by the issuer)
    await expect(claimIssuer.connect(kycProvider).revokeClaim(claimId(issuer, ClaimTopic.KYC), await bobId.getAddress()))
      .to.emit(claimIssuer, "ClaimRevoked")
      .withArgs(bobClaim.signature);
    expect(await claimIssuer.isClaimRevoked(bobClaim.signature)).to.equal(true);
    expect(await identityRegistry.isVerified(bob.address)).to.equal(false);

    // 9-10. Another transfer to Bob is rejected; nothing moves
    await expect(token.connect(alice).transfer(bob.address, 100n)).to.be.revertedWith("Transfer not possible");
    expect(await token.balanceOf(alice.address)).to.equal(700n);
    expect(await token.balanceOf(bob.address)).to.equal(300n);

    // 11. Issue a NEW valid claim to Bob (new data -> new signature, so the revocation does not apply)
    const renewed = await signClaim(signer, await bobId.getAddress(), issuer, ClaimTopic.KYC, DummyClaimData.bobRenewed);
    expect(renewed.signature).to.not.equal(bobClaim.signature);
    await expect(addClaim(bobId, bob, renewed)).to.emit(bobId, "ClaimChanged");
    expect(await identityRegistry.isVerified(bob.address)).to.equal(true);

    // 12-13. The transfer now succeeds
    await expect(token.connect(alice).transfer(bob.address, 100n))
      .to.emit(token, "Transfer")
      .withArgs(alice.address, bob.address, 100n);
    expect(await token.balanceOf(alice.address)).to.equal(600n);
    expect(await token.balanceOf(bob.address)).to.equal(400n);
    expect(await token.totalSupply()).to.equal(1000n);
  });

  it("re-submitting the REVOKED claim does not restore eligibility", async () => {
    const infra = await loadFixture(infrastructureFixture);
    const { identityRegistry } = infra.trex;
    const { claimIssuer } = infra.kyc;
    const { admin, agent, kycProvider, bob } = infra.actors;
    const issuer = await claimIssuer.getAddress();
    const bobId = await deployIdentity(await infra.onchainid.identityImplementationAuthority.getAddress(), bob.address, admin);
    const claim = await signClaim(infra.signingKeys.kycSigner, await bobId.getAddress(), issuer, ClaimTopic.KYC, DummyClaimData.bob);
    await addClaim(bobId, bob, claim);
    await identityRegistry.connect(agent).registerIdentity(bob.address, await bobId.getAddress(), Country.GB);
    await claimIssuer.connect(kycProvider).revokeClaimBySignature(claim.signature);
    // Identity.addClaim checks isClaimValid, which now returns false for the revoked signature
    await expect(addClaim(bobId, bob, claim)).to.be.revertedWith("invalid claim");
    expect(await identityRegistry.isVerified(bob.address)).to.equal(false);
  });
});
