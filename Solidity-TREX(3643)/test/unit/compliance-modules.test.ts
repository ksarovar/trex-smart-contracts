import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture, time } from "@nomicfoundation/hardhat-network-helpers";
import { suiteFixture } from "../helpers/fixtures";
import { ClaimTopic, Country, DummyClaimData } from "../../utils/constants";
import { issueClaim } from "../../utils/identity";
import type { Suite } from "../../utils/deploy-suite";

/**
 * What the official v4.1.3 package actually ships (inspected before writing these tests):
 *
 *  Modular compliance (v4 architecture): ModularCompliance + `TestModule` only.
 *  Legacy compliance features, each with a deployable `*Test` wrapper:
 *     CountryRestrictions, CountryWhitelisting, MaxBalance, SupplyLimit,
 *     DayMonthLimits (time based), ExchangeMonthlyLimits (time based), ApproveTransfer.
 *  No "maximum number of holders" module exists in the package -> covered by the clearly-labelled
 *  project example `ExampleMaxHoldersModule` (contracts/modules), plugged into the official ModularCompliance.
 *
 * Legacy compliances are swapped in with the official `Token.setCompliance` (owner only), which unbinds
 * the current compliance and binds the new one.
 */

const NOT_POSSIBLE = "Transfer not possible";
const NOT_FOLLOWED = "Compliance not followed";

async function useLegacyCompliance<T extends { getAddress(): Promise<string> }>(s: Suite, name: string): Promise<T> {
  const c = (await ethers.deployContract(name, s.actors.admin)) as unknown as T;
  await expect(s.trex.token.connect(s.actors.admin).setCompliance(await c.getAddress()))
    .to.emit(s.trex.token, "ComplianceAdded")
    .withArgs(await c.getAddress());
  return c;
}

async function verifyCharlie(s: Suite) {
  await issueClaim({ identity: s.identities.charlie, holder: s.actors.charlie, claimIssuer: s.kyc.claimIssuer, signingKey: s.signingKeys.kycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.generic });
}

describe("Unit: compliance modules", () => {
  describe("CountryRestrictions (legacy, official)", () => {
    it("blocks receivers from a restricted country, allows others; owner-only config", async () => {
      const s = await loadFixture(suiteFixture);
      const c: any = await useLegacyCompliance(s, "CountryRestrictionsTest");
      const { token } = s.trex;
      const { admin, agent, alice, bob } = s.actors;
      await expect(c.connect(admin).addCountryRestriction(Country.GB)).to.emit(c, "AddedRestrictedCountry").withArgs(Country.GB);
      expect(await c.isCountryRestricted(Country.GB)).to.equal(true);
      await expect(c.connect(alice).addCountryRestriction(Country.US)).to.be.revertedWith("Ownable: caller is not the owner");

      await token.connect(agent).mint(alice.address, 100n); // US: allowed
      await expect(token.connect(agent).mint(bob.address, 100n)).to.be.revertedWith(NOT_FOLLOWED); // GB: restricted
      await expect(token.connect(alice).transfer(bob.address, 10n)).to.be.revertedWith(NOT_POSSIBLE);

      await c.connect(admin).removeCountryRestriction(Country.GB);
      await expect(token.connect(alice).transfer(bob.address, 10n)).to.emit(token, "Transfer");
      await expect(c.connect(admin).removeCountryRestriction(Country.GB)).to.be.revertedWith("country not restricted");
    });

    it("batch restriction rejects duplicates atomically", async () => {
      const s = await loadFixture(suiteFixture);
      const c: any = await useLegacyCompliance(s, "CountryRestrictionsTest");
      await c.connect(s.actors.admin).batchRestrictCountries([Country.GB, Country.DE]);
      await expect(c.connect(s.actors.admin).batchRestrictCountries([Country.FR, Country.GB])).to.be.revertedWith("country already restricted");
      expect(await c.isCountryRestricted(Country.FR)).to.equal(false);
    });
  });

  describe("CountryWhitelisting (legacy, official)", () => {
    it("only receivers from whitelisted countries are accepted", async () => {
      const s = await loadFixture(suiteFixture);
      const c: any = await useLegacyCompliance(s, "CountryWhitelistingTest");
      const { token } = s.trex;
      const { admin, agent, alice, bob } = s.actors;
      await expect(token.connect(agent).mint(alice.address, 1n)).to.be.revertedWith(NOT_FOLLOWED); // nothing whitelisted
      await expect(c.connect(admin).whitelistCountry(Country.US)).to.emit(c, "WhitelistedCountry").withArgs(Country.US);
      await token.connect(agent).mint(alice.address, 100n);
      await expect(token.connect(alice).transfer(bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE); // GB not whitelisted
      await c.connect(admin).whitelistCountry(Country.GB);
      await expect(token.connect(alice).transfer(bob.address, 1n)).to.emit(token, "Transfer");
    });
  });

  describe("MaxBalance (legacy, official) - maximum token ownership per identity", () => {
    it("enforces a per-ONCHAINID balance cap on mint and transfer", async () => {
      const s = await loadFixture(suiteFixture);
      const c: any = await useLegacyCompliance(s, "MaxBalanceTest");
      const { token } = s.trex;
      const { admin, agent, alice, bob } = s.actors;
      await expect(c.connect(admin).setMaxBalance(1000n)).to.emit(c, "MaxBalanceSet").withArgs(1000n);

      await token.connect(agent).mint(alice.address, 1000n); // exactly the cap
      await expect(token.connect(agent).mint(alice.address, 1n)).to.be.revertedWith(NOT_FOLLOWED);
      expect(await c.IDBalance(await s.identities.alice.getAddress())).to.equal(1000n);

      await token.connect(alice).transfer(bob.address, 600n);
      expect(await c.IDBalance(await s.identities.bob.getAddress())).to.equal(600n);
      await token.connect(agent).mint(bob.address, 400n); // bob at cap
      await expect(token.connect(alice).transfer(bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
      await expect(token.connect(alice).transfer(bob.address, 1001n)).to.be.revertedWith("Insufficient Balance");
    });
  });

  describe("SupplyLimit (legacy, official)", () => {
    it("caps total supply: the post-mint hook reverts above the limit", async () => {
      const s = await loadFixture(suiteFixture);
      const c: any = await useLegacyCompliance(s, "SupplyLimitTest");
      const { token } = s.trex;
      const { admin, agent, alice, bob } = s.actors;
      await expect(c.connect(admin).setSupplyLimit(1500n)).to.emit(c, "SupplyLimitSet").withArgs(1500n);
      await token.connect(agent).mint(alice.address, 1000n);
      await token.connect(agent).mint(bob.address, 500n);
      await expect(token.connect(agent).mint(bob.address, 1n)).to.be.revertedWith("cannot mint more tokens");
      expect(await token.totalSupply()).to.equal(1500n);
      await token.connect(agent).burn(bob.address, 100n);
      await token.connect(agent).mint(alice.address, 100n);
      expect(await token.totalSupply()).to.equal(1500n);
    });
  });

  describe("ApproveTransfer (legacy, official) - transfer restrictions", () => {
    it("every investor transfer needs a prior approval by an admin; approvals are single-use", async () => {
      const s = await loadFixture(suiteFixture);
      const { token } = s.trex;
      const { admin, agent, alice, bob, attacker } = s.actors;
      await token.connect(agent).mint(alice.address, 1000n); // mint under the default compliance
      const c: any = await useLegacyCompliance(s, "ApproveTransferTest");

      await expect(token.connect(alice).transfer(bob.address, 100n)).to.be.revertedWith(NOT_POSSIBLE);
      await expect(c.connect(attacker).approveTransfer(alice.address, bob.address, 100n)).to.be.revertedWith("can be called only by Admin address");
      // a token agent counts as admin of the legacy compliance
      await expect(c.connect(agent).approveTransfer(alice.address, bob.address, 100n))
        .to.emit(c, "TransferApproved")
        .withArgs(alice.address, bob.address, 100n, await token.getAddress());
      await expect(token.connect(alice).transfer(bob.address, 99n)).to.be.revertedWith(NOT_POSSIBLE); // amount must match
      await expect(token.connect(alice).transfer(bob.address, 100n)).to.emit(c, "ApprovalRemoved");
      await expect(token.connect(alice).transfer(bob.address, 100n)).to.be.revertedWith(NOT_POSSIBLE); // consumed
      expect(await token.balanceOf(bob.address)).to.equal(100n);

      await c.connect(admin).approveTransfer(alice.address, bob.address, 5n);
      await expect(c.connect(admin).removeApproval(alice.address, bob.address, 5n)).to.emit(c, "ApprovalRemoved");
      await expect(token.connect(alice).transfer(bob.address, 5n)).to.be.revertedWith(NOT_POSSIBLE);
    });
  });

  describe("DayMonthLimits (legacy, official) - time-based restriction", () => {
    it("enforces a daily and a 30-day rolling limit per sender identity", async () => {
      const s = await loadFixture(suiteFixture);
      const { token } = s.trex;
      const { admin, agent, alice, bob } = s.actors;
      await token.connect(agent).mint(alice.address, 1000n); // mint first: limits also apply to from = 0x0
      const c: any = await useLegacyCompliance(s, "DayMonthLimitsTest");
      await c.connect(admin).setDailyLimit(100n);
      await c.connect(admin).setMonthlyLimit(250n);

      await expect(token.connect(alice).transfer(bob.address, 101n)).to.be.revertedWith(NOT_POSSIBLE); // > daily
      await token.connect(alice).transfer(bob.address, 100n); // day 1: 100
      await expect(token.connect(alice).transfer(bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE); // daily used

      await time.increase(24 * 3600);
      await token.connect(alice).transfer(bob.address, 100n); // day 2: month = 200
      await time.increase(24 * 3600);
      await expect(token.connect(alice).transfer(bob.address, 100n)).to.be.revertedWith(NOT_POSSIBLE); // month would be 300
      await token.connect(alice).transfer(bob.address, 50n); // month = 250
      await time.increase(24 * 3600);
      await expect(token.connect(alice).transfer(bob.address, 1n)).to.be.revertedWith(NOT_POSSIBLE); // month exhausted

      await time.increase(30 * 24 * 3600);
      await expect(token.connect(alice).transfer(bob.address, 100n)).to.emit(token, "Transfer"); // new window
      // agents are exempt from the limits
      await expect(token.connect(agent).forcedTransfer(alice.address, bob.address, 300n)).to.emit(token, "Transfer");
      expect(await token.balanceOf(bob.address)).to.equal(650n);
    });
  });

  describe("ExchangeMonthlyLimits (legacy, official) - time-based restriction", () => {
    it("enforces the per-transfer cap towards a tagged exchange identity", async () => {
      const s = await loadFixture(suiteFixture);
      const { token } = s.trex;
      const { admin, agent, alice, bob } = s.actors;
      await token.connect(agent).mint(alice.address, 1000n);
      const c: any = await useLegacyCompliance(s, "ExchangeMonthlyLimitsTest");
      const bobId = await s.identities.bob.getAddress();
      await expect(c.connect(admin).addExchangeID(bobId)).to.emit(c, "ExchangeIDAdded").withArgs(bobId);
      await c.connect(admin).setExchangeMonthlyLimit(bobId, 100n);
      expect(await c.getExchangeMonthlyLimit(bobId)).to.equal(100n);

      await expect(token.connect(alice).transfer(bob.address, 101n)).to.be.revertedWith(NOT_POSSIBLE);
      await expect(token.connect(alice).transfer(bob.address, 100n)).to.emit(token, "Transfer");
    });

    it("FINDING (official legacy code): the 30-day cumulative counter never accumulates", async () => {
      // ExchangeMonthlyLimits._transferActionOnExchangeMonthlyLimits calls
      //   _increaseExchangeCounters(senderIdentity, receiverIdentity, _value)
      // but the function signature is _increaseExchangeCounters(_exchangeID, _investorID, _value).
      // The swapped arguments make the counter key [sender][exchange] and compare against the
      // SENDER's limit (0), so nothing is ever counted. Only the per-transfer cap is effective.
      const s = await loadFixture(suiteFixture);
      const { token } = s.trex;
      const { admin, agent, alice, bob } = s.actors;
      await token.connect(agent).mint(alice.address, 1000n);
      const c: any = await useLegacyCompliance(s, "ExchangeMonthlyLimitsTest");
      const bobId = await s.identities.bob.getAddress();
      const aliceId = await s.identities.alice.getAddress();
      await c.connect(admin).addExchangeID(bobId);
      await c.connect(admin).setExchangeMonthlyLimit(bobId, 100n);

      await token.connect(alice).transfer(bob.address, 100n);
      await token.connect(alice).transfer(bob.address, 100n); // would exceed a real monthly limit
      await token.connect(alice).transfer(bob.address, 100n);
      expect(await c.getMonthlyCounter(bobId, aliceId)).to.equal(0n);
      expect(await c.getMonthlyCounter(aliceId, bobId)).to.equal(0n);
      expect(await token.balanceOf(bob.address)).to.equal(300n);
    });
  });

  describe("ExampleMaxHoldersModule (PROJECT EXAMPLE, not official) on the official ModularCompliance", () => {
    async function withMaxHolders(limit: bigint) {
      const s = await loadFixture(suiteFixture);
      const mod = await ethers.deployContract("ExampleMaxHoldersModule", s.actors.admin);
      await expect(s.trex.compliance.connect(s.actors.admin).addModule(await mod.getAddress()))
        .to.emit(s.trex.compliance, "ModuleAdded")
        .withArgs(await mod.getAddress());
      await s.trex.compliance
        .connect(s.actors.admin)
        .callModuleFunction(mod.interface.encodeFunctionData("setHolderLimit", [limit]), await mod.getAddress());
      await verifyCharlie(s);
      return { s, mod };
    }

    it("refuses a new holder once the limit is reached, frees a slot when a holder exits", async () => {
      const { s, mod } = await withMaxHolders(2n);
      const { token, compliance } = s.trex;
      const { agent, alice, bob, charlie } = s.actors;
      const mc = await compliance.getAddress();
      expect(await mod.getHolderLimit(mc)).to.equal(2n);

      await token.connect(agent).mint(alice.address, 1000n);
      await token.connect(agent).mint(bob.address, 500n);
      expect(await mod.getHolderCount(mc)).to.equal(2n);
      await expect(token.connect(agent).mint(charlie.address, 1n)).to.be.revertedWith(NOT_FOLLOWED);
      await expect(token.connect(alice).transfer(charlie.address, 1n)).to.be.revertedWith(NOT_POSSIBLE);
      await expect(token.connect(alice).transfer(bob.address, 1n)).to.emit(token, "Transfer"); // existing holder OK

      await token.connect(bob).transfer(alice.address, 501n); // Bob exits
      expect(await mod.getHolderCount(mc)).to.equal(1n);
      await expect(token.connect(alice).transfer(charlie.address, 10n)).to.emit(token, "Transfer");
      expect(await mod.getHolderCount(mc)).to.equal(2n);
    });

    it("burning a full balance releases a holder slot", async () => {
      const { s, mod } = await withMaxHolders(1n);
      const { token, compliance } = s.trex;
      const { agent, alice, bob } = s.actors;
      await token.connect(agent).mint(alice.address, 10n);
      await expect(token.connect(agent).mint(bob.address, 10n)).to.be.revertedWith(NOT_FOLLOWED);
      await token.connect(agent).burn(alice.address, 10n);
      expect(await mod.getHolderCount(await compliance.getAddress())).to.equal(0n);
      await token.connect(agent).mint(bob.address, 10n);
    });

    it("cannot be bound once tokens are in circulation; setter only callable by a bound compliance", async () => {
      const s = await loadFixture(suiteFixture);
      await s.trex.token.connect(s.actors.agent).mint(s.actors.alice.address, 1n);
      const mod = await ethers.deployContract("ExampleMaxHoldersModule", s.actors.admin);
      await expect(s.trex.compliance.connect(s.actors.admin).addModule(await mod.getAddress())).to.be.revertedWith(
        "compliance is not suitable for binding to the module",
      );
      await expect(mod.connect(s.actors.attacker).setHolderLimit(100n)).to.be.revertedWith("only bound compliance can call");
    });
  });
});
