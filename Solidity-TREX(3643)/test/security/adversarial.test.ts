import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { ALICE_INITIAL, BOB_INITIAL, fundedSuiteFixture, suiteFixture } from "../helpers/fixtures";
import { ClaimTopic, Country, DummyClaimData } from "../../utils/constants";
import { signClaim, addClaim } from "../../utils/identity";
import type { Suite } from "../../utils/deploy-suite";

const ATTACK = { NONE: 0, MINT: 1, FORCED_TRANSFER: 2, BURN: 3, TRANSFER: 4 } as const;
const AGENT_ERR = "AgentRole: caller does not have the Agent role";

describe("Security: reentrancy through the compliance hook chain", () => {
  // Token.transfer/mint/burn -> ModularCompliance.transferred/created/destroyed -> module hooks.
  // The only external call-outs from the Token are to its IdentityRegistry and Compliance (no ETH,
  // no receiver callbacks). A hostile module is the only reentrancy vector; it is simulated here.
  async function withAttacker(attack: number) {
    const s = await loadFixture(fundedSuiteFixture);
    const mod = await ethers.deployContract("ReentrantAttackModule", s.actors.admin);
    await s.trex.compliance.connect(s.actors.admin).addModule(await mod.getAddress());
    await mod.configure(await s.trex.token.getAddress(), attack, s.actors.alice.address, s.actors.bob.address);
    return { s, mod };
  }

  for (const [label, attack, trigger] of [
    ["mint", ATTACK.MINT, "transfer"],
    ["forcedTransfer", ATTACK.FORCED_TRANSFER, "transfer"],
    ["burn", ATTACK.BURN, "mint"],
    ["transfer", ATTACK.TRANSFER, "burn"],
  ] as const) {
    it(`re-entering Token.${label} from inside a ${trigger} hook fails and changes nothing`, async () => {
      const { s, mod } = await withAttacker(attack);
      const { token } = s.trex;
      const { alice, bob, agent } = s.actors;
      const supplyBefore = await token.totalSupply();
      if (trigger === "transfer") await token.connect(alice).transfer(bob.address, 10n);
      if (trigger === "mint") await token.connect(agent).mint(alice.address, 10n);
      if (trigger === "burn") await token.connect(agent).burn(alice.address, 10n);

      expect(await mod.attempts()).to.equal(1n);
      expect(await mod.successes()).to.equal(0n);
      expect(await mod.lastRevertReason()).to.equal(label === "transfer" ? "Insufficient Balance" : AGENT_ERR);
      const expectedSupply = trigger === "mint" ? supplyBefore + 10n : trigger === "burn" ? supplyBefore - 10n : supplyBefore;
      expect(await token.totalSupply()).to.equal(expectedSupply);
      expect(await token.balanceOf(await mod.getAddress())).to.equal(0n);
    });
  }

  it("a reverting module hook makes the whole outer transfer revert atomically", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    // TestModule hooks are onlyComplianceCall; unbinding it from the compliance via an inconsistent
    // state is impossible, so we instead use the official legacy SupplyLimit whose hook reverts.
    const c = await ethers.deployContract("SupplyLimitTest", s.actors.admin);
    await s.trex.token.connect(s.actors.admin).setCompliance(await c.getAddress());
    await c.connect(s.actors.admin).setSupplyLimit(ALICE_INITIAL + BOB_INITIAL);
    const before = await s.trex.token.balanceOf(s.actors.bob.address);
    await expect(s.trex.token.connect(s.actors.agent).mint(s.actors.bob.address, 1n)).to.be.revertedWith("cannot mint more tokens");
    expect(await s.trex.token.balanceOf(s.actors.bob.address)).to.equal(before);
    expect(await s.trex.token.totalSupply()).to.equal(ALICE_INITIAL + BOB_INITIAL);
  });
});

describe("Security: zero-address handling", () => {
  it("token operations reject the zero address", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    const Z = ethers.ZeroAddress;
    await expect(trex.token.connect(actors.agent).mint(Z, 1n)).to.be.revertedWith("Identity is not verified.");
    await expect(trex.token.connect(actors.alice).transfer(Z, 1n)).to.be.revertedWith("Transfer not possible");
    await expect(trex.token.connect(actors.alice).approve(Z, 1n)).to.be.revertedWith("ERC20: approve to the zero address");
    await expect(trex.token.connect(actors.agent).burn(Z, 0n)).to.be.revertedWith("ERC20: burn from the zero address");
    await expect(trex.token.connect(actors.agent).forcedTransfer(Z, actors.bob.address, 0n)).to.be.revertedWith("ERC20: transfer from the zero address");
    await expect(trex.token.connect(actors.admin).addAgent(Z)).to.be.revertedWith("invalid argument - zero address");
    await expect(trex.token.connect(actors.agent).recoveryAddress(actors.alice.address, Z, Z)).to.be.reverted;
  });

  it("registries and compliance reject the zero address", async () => {
    const { trex, actors, identities } = await loadFixture(fundedSuiteFixture);
    const Z = ethers.ZeroAddress;
    await expect(trex.identityRegistry.connect(actors.agent).registerIdentity(Z, await identities.charlie.getAddress(), Country.US)).to.be.revertedWith("invalid argument - zero address");
    await expect(trex.identityRegistry.connect(actors.agent).registerIdentity(actors.outsider.address, Z, Country.US)).to.be.revertedWith("invalid argument - zero address");
    await expect(trex.trustedIssuersRegistry.connect(actors.admin).addTrustedIssuer(Z, [ClaimTopic.KYC])).to.be.revertedWith("invalid argument - zero address");
    await expect(trex.identityRegistryStorage.connect(actors.admin).bindIdentityRegistry(Z)).to.be.revertedWith("invalid argument - zero address");
    await expect(trex.compliance.connect(actors.admin).addModule(Z)).to.be.revertedWith("invalid argument - zero address");
    await expect(trex.compliance.connect(actors.admin).bindToken(Z)).to.be.revertedWith("invalid argument - zero address");
    expect(await trex.identityRegistry.isVerified(Z)).to.equal(false);
  });

  it("proxy constructors reject zero addresses and empty / invalid metadata", async () => {
    const { trex, actors } = await loadFixture(suiteFixture);
    const ia = await trex.implementationAuthority.getAddress();
    const ir = await trex.identityRegistry.getAddress();
    const mc = await ethers.deployContract("DefaultCompliance", actors.admin);
    const F = await ethers.getContractFactory("TokenProxy", actors.admin);
    await expect(F.deploy(ethers.ZeroAddress, ir, await mc.getAddress(), "N", "S", 0, ethers.ZeroAddress)).to.be.revertedWith("invalid argument - zero address");
    await expect(F.deploy(ia, ethers.ZeroAddress, await mc.getAddress(), "N", "S", 0, ethers.ZeroAddress)).to.be.revertedWith("invalid argument - zero address");
    await expect(F.deploy(ia, ir, await mc.getAddress(), "", "S", 0, ethers.ZeroAddress)).to.be.revertedWith("invalid argument - empty string");
    await expect(F.deploy(ia, ir, await mc.getAddress(), "N", "S", 19, ethers.ZeroAddress)).to.be.revertedWith("decimals between 0 and 18");
  });

  it("ADMIN FOOTGUN (official behaviour): owner can point the token at a zero identity registry, halting transfers", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.admin).setIdentityRegistry(ethers.ZeroAddress))
      .to.emit(trex.token, "IdentityRegistryAdded")
      .withArgs(ethers.ZeroAddress);
    await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.be.reverted;
    await trex.token.connect(actors.admin).setIdentityRegistry(await trex.identityRegistry.getAddress());
    await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 1n)).to.emit(trex.token, "Transfer");
  });
});

describe("Security: integer & boundary conditions", () => {
  it("transfer of exactly the free balance succeeds; one more unit fails", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.bob).transfer(actors.alice.address, BOB_INITIAL + 1n)).to.be.revertedWith("Insufficient Balance");
    await trex.token.connect(actors.bob).transfer(actors.alice.address, BOB_INITIAL);
    expect(await trex.token.balanceOf(actors.bob.address)).to.equal(0n);
  });

  it("zero-value transfer / mint / burn are rejected by ModularCompliance hooks", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 0n)).to.be.revertedWith("invalid argument - no value transfer");
    await expect(trex.token.connect(actors.agent).mint(actors.alice.address, 0n)).to.be.revertedWith("invalid argument - no value mint");
    await expect(trex.token.connect(actors.agent).burn(actors.alice.address, 0n)).to.be.revertedWith("invalid argument - no value burn");
  });

  it("total supply overflow reverts with arithmetic panic (0x11)", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    const headroom = ethers.MaxUint256 - (await trex.token.totalSupply());
    await trex.token.connect(actors.agent).mint(actors.alice.address, headroom);
    expect(await trex.token.totalSupply()).to.equal(ethers.MaxUint256);
    await expect(trex.token.connect(actors.agent).mint(actors.bob.address, 1n)).to.be.revertedWithPanic(0x11);
  });

  it("max-uint allowance is decremented (no infinite-approval special case)", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await trex.token.connect(actors.alice).approve(actors.bob.address, ethers.MaxUint256);
    await trex.token.connect(actors.bob).transferFrom(actors.alice.address, actors.bob.address, 7n);
    expect(await trex.token.allowance(actors.alice.address, actors.bob.address)).to.equal(ethers.MaxUint256 - 7n);
  });

  it("decreaseAllowance below zero reverts with arithmetic panic", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await trex.token.connect(actors.alice).approve(actors.bob.address, 5n);
    await expect(trex.token.connect(actors.alice).decreaseAllowance(actors.bob.address, 6n)).to.be.revertedWithPanic(0x11);
  });

  it("mismatched batch array lengths revert with array out-of-bounds panic (0x32)", async () => {
    const { trex, actors } = await loadFixture(fundedSuiteFixture);
    await expect(trex.token.connect(actors.alice).batchTransfer([actors.bob.address, actors.bob.address], [1n])).to.be.revertedWithPanic(0x32);
    await expect(trex.token.connect(actors.agent).batchMint([actors.alice.address, actors.bob.address], [1n])).to.be.revertedWithPanic(0x32);
  });

  it("registry size limits: 15 required topics, 25 compliance modules", async () => {
    const { trex, actors } = await loadFixture(suiteFixture);
    for (let i = 1; i <= 14; i++) await trex.claimTopicsRegistry.connect(actors.admin).addClaimTopic(BigInt(i));
    expect((await trex.claimTopicsRegistry.getClaimTopics()).length).to.equal(15);
    await expect(trex.claimTopicsRegistry.connect(actors.admin).addClaimTopic(99n)).to.be.revertedWith("cannot require more than 15 topics");

    for (let i = 0; i < 24; i++) {
      const m = await ethers.deployContract("TestModule", actors.admin);
      await trex.compliance.connect(actors.admin).addModule(await m.getAddress());
    }
    expect((await trex.compliance.getModules()).length).to.equal(25);
    const extra = await ethers.deployContract("TestModule", actors.admin);
    await expect(trex.compliance.connect(actors.admin).addModule(await extra.getAddress())).to.be.revertedWith("cannot add more than 25 modules");
  });

  it("trusted issuer topic list is capped at 15", async () => {
    const { trex, actors, kyc } = await loadFixture(suiteFixture);
    const topics = Array.from({ length: 16 }, (_, i) => BigInt(i + 1));
    await expect(trex.trustedIssuersRegistry.connect(actors.admin).updateIssuerClaimTopics(await kyc.claimIssuer.getAddress(), topics)).to.be.revertedWith(
      "cannot have more than 15 claim topics",
    );
  });
});

describe("Security: claim forgery", () => {
  it("replaying Alice's valid signature onto Charlie's identity is rejected", async () => {
    const { identities, actors, kyc } = await loadFixture(suiteFixture);
    const aliceClaim = await identities.alice.getClaim(ethers.keccak256(ethers.AbiCoder.defaultAbiCoder().encode(["address", "uint256"], [await kyc.claimIssuer.getAddress(), ClaimTopic.KYC])));
    await expect(
      identities.charlie.connect(actors.charlie).addClaim(ClaimTopic.KYC, 1, await kyc.claimIssuer.getAddress(), aliceClaim.signature, aliceClaim.data, ""),
    ).to.be.revertedWith("invalid claim");
  });

  it("a claim signed for a different topic cannot be stored under the KYC topic", async () => {
    const { identities, actors, kyc, signingKeys } = await loadFixture(suiteFixture);
    const accredited = await signClaim(signingKeys.kycSigner, await identities.charlie.getAddress(), await kyc.claimIssuer.getAddress(), ClaimTopic.ACCREDITED_INVESTOR, DummyClaimData.generic);
    await expect(addClaim(identities.charlie, actors.charlie, { ...accredited, topic: ClaimTopic.KYC })).to.be.revertedWith("invalid claim");
  });
});

describe("Security: no state change after reverted transactions", () => {
  async function snapshot(s: Suite) {
    const { token, identityRegistry, compliance } = s.trex;
    const wallets = [s.actors.alice, s.actors.bob, s.actors.charlie, s.actors.david, s.actors.outsider, s.actors.aliceNewWallet].map((w) => w.address);
    return {
      supply: await token.totalSupply(),
      paused: await token.paused(),
      balances: await Promise.all(wallets.map((w) => token.balanceOf(w))),
      frozenTokens: await Promise.all(wallets.map((w) => token.getFrozenTokens(w))),
      frozen: await Promise.all(wallets.map((w) => token.isFrozen(w))),
      registered: await Promise.all(wallets.map((w) => identityRegistry.contains(w))),
      allowanceAB: await token.allowance(s.actors.alice.address, s.actors.bob.address),
      modules: await compliance.getModules(),
      topics: await s.trex.claimTopicsRegistry.getClaimTopics(),
      issuers: await s.trex.trustedIssuersRegistry.getTrustedIssuers(),
    };
  }

  it("partially-valid batches and failed admin operations are fully rolled back", async () => {
    const s = await loadFixture(fundedSuiteFixture);
    const { token, identityRegistry } = s.trex;
    const { alice, bob, charlie, agent, attacker, outsider, aliceNewWallet } = s.actors;
    await token.connect(alice).approve(bob.address, 50n);
    const before = await snapshot(s);

    // first leg valid, second leg to an unverified wallet
    await expect(token.connect(alice).batchTransfer([bob.address, charlie.address], [10n, 10n])).to.be.revertedWith("Transfer not possible");
    await expect(token.connect(agent).batchMint([alice.address, charlie.address], [5n, 5n])).to.be.revertedWith("Identity is not verified.");
    await expect(token.connect(agent).batchForcedTransfer([alice.address, bob.address], [bob.address, charlie.address], [1n, 1n])).to.be.revertedWith("Transfer not possible");
    await expect(token.connect(agent).batchFreezePartialTokens([alice.address, bob.address], [1n, BOB_INITIAL + 1n])).to.be.revertedWith("Amount exceeds available balance");
    await expect(token.connect(agent).batchSetAddressFrozen([alice.address, bob.address], [true])).to.be.revertedWithPanic(0x32);
    await expect(
      identityRegistry.connect(agent).batchRegisterIdentity([outsider.address, alice.address], [await s.identities.charlie.getAddress(), await s.identities.alice.getAddress()], [Country.US, Country.US]),
    ).to.be.revertedWith("address stored already");
    await expect(token.connect(bob).transferFrom(alice.address, bob.address, 51n)).to.be.revertedWithPanic(0x11);
    await expect(token.connect(agent).recoveryAddress(alice.address, aliceNewWallet.address, await s.identities.alice.getAddress())).to.be.revertedWith("Recovery not possible");
    await expect(token.connect(attacker).mint(attacker.address, 1n)).to.be.revertedWith(AGENT_ERR);

    expect(await snapshot(s)).to.deep.equal(before);
  });
});
