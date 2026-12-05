import { expect } from "chai";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { ALICE_INITIAL, BOB_INITIAL, fundedSuiteFixture, suiteFixture } from "../helpers/fixtures";
import { TOKEN } from "../../utils/constants";

const AGENT_ERR = "AgentRole: caller does not have the Agent role";
const OWNER_ERR = "Ownable: caller is not the owner";

describe("Unit: Token (official T-REX v4.1.3)", () => {
  describe("deployment & metadata", () => {
    it("exposes the configured name, symbol, decimals, version and ONCHAINID", async () => {
      const { trex } = await loadFixture(suiteFixture);
      expect(await trex.token.name()).to.equal(TOKEN.name);
      expect(await trex.token.symbol()).to.equal(TOKEN.symbol);
      expect(await trex.token.decimals()).to.equal(TOKEN.decimals);
      expect(await trex.token.version()).to.equal("4.1.3");
      expect(await trex.token.onchainID()).to.equal(await trex.tokenIdentity.getAddress());
    });

    it("starts with zero supply and is wired to its identity registry and compliance", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      expect(await trex.token.totalSupply()).to.equal(0n);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(0n);
      expect(await trex.token.identityRegistry()).to.equal(await trex.identityRegistry.getAddress());
      expect(await trex.token.compliance()).to.equal(await trex.compliance.getAddress());
    });

    it("is resolved through the TREXImplementationAuthority (proxy -> Token implementation)", async () => {
      const { trex } = await loadFixture(suiteFixture);
      expect(await trex.implementationAuthority.getTokenImplementation()).to.equal(trex.implementations.token);
      const proxy = await ethers.getContractAt("TokenProxy", await trex.token.getAddress());
      expect(await proxy.getImplementationAuthority()).to.equal(await trex.implementationAuthority.getAddress());
    });

    it("lets only the owner update name / symbol / ONCHAINID, and emits UpdatedTokenInformation", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.token.connect(actors.admin).setName("Renamed Test Token")).to.emit(trex.token, "UpdatedTokenInformation");
      await expect(trex.token.connect(actors.admin).setSymbol("RTT")).to.emit(trex.token, "UpdatedTokenInformation");
      expect(await trex.token.name()).to.equal("Renamed Test Token");
      expect(await trex.token.symbol()).to.equal("RTT");
      await expect(trex.token.connect(actors.agent).setName("x")).to.be.revertedWith(OWNER_ERR);
      await expect(trex.token.connect(actors.admin).setSymbol("")).to.be.revertedWith("invalid argument - empty string");
      await trex.token.connect(actors.admin).setOnchainID(ethers.ZeroAddress);
      expect(await trex.token.onchainID()).to.equal(ethers.ZeroAddress);
    });
  });

  describe("minting", () => {
    it("agent mints to a verified investor: balance, supply and Transfer(0x0 -> to) event", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.token.connect(actors.agent).mint(actors.alice.address, 1000n))
        .to.emit(trex.token, "Transfer")
        .withArgs(ethers.ZeroAddress, actors.alice.address, 1000n);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(1000n);
      expect(await trex.token.totalSupply()).to.equal(1000n);
    });

    it("refuses to mint to an unverified investor", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.token.connect(actors.agent).mint(actors.charlie.address, 1n)).to.be.revertedWith("Identity is not verified.");
      await expect(trex.token.connect(actors.agent).mint(actors.david.address, 1n)).to.be.revertedWith("Identity is not verified.");
      await expect(trex.token.connect(actors.agent).mint(actors.outsider.address, 1n)).to.be.revertedWith("Identity is not verified.");
    });

    it("batchMint mints to several verified investors", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await trex.token.connect(actors.agent).batchMint([actors.alice.address, actors.bob.address], [10n, 20n]);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(10n);
      expect(await trex.token.balanceOf(actors.bob.address)).to.equal(20n);
      expect(await trex.token.totalSupply()).to.equal(30n);
    });

    it("non-agents cannot mint (owner included)", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.token.connect(actors.admin).mint(actors.alice.address, 1n)).to.be.revertedWith(AGENT_ERR);
      await expect(trex.token.connect(actors.alice).mint(actors.alice.address, 1n)).to.be.revertedWith(AGENT_ERR);
    });
  });

  describe("burning", () => {
    it("agent burns tokens: balance, supply and Transfer(from -> 0x0) event", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await expect(trex.token.connect(actors.agent).burn(actors.alice.address, 100n))
        .to.emit(trex.token, "Transfer")
        .withArgs(actors.alice.address, ethers.ZeroAddress, 100n);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(ALICE_INITIAL - 100n);
      expect(await trex.token.totalSupply()).to.equal(ALICE_INITIAL + BOB_INITIAL - 100n);
    });

    it("cannot burn more than the balance", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await expect(trex.token.connect(actors.agent).burn(actors.bob.address, BOB_INITIAL + 1n)).to.be.revertedWith("cannot burn more than balance");
    });

    it("burning into frozen tokens unfreezes the shortfall (TokensUnfrozen)", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.agent).freezePartialTokens(actors.alice.address, 900n);
      // free balance = 100, burning 300 must unfreeze 200
      await expect(trex.token.connect(actors.agent).burn(actors.alice.address, 300n))
        .to.emit(trex.token, "TokensUnfrozen")
        .withArgs(actors.alice.address, 200n);
      expect(await trex.token.getFrozenTokens(actors.alice.address)).to.equal(700n);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(700n);
    });

    it("batchBurn burns from several wallets; non-agents cannot burn", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.agent).batchBurn([actors.alice.address, actors.bob.address], [1n, 2n]);
      expect(await trex.token.totalSupply()).to.equal(ALICE_INITIAL + BOB_INITIAL - 3n);
      await expect(trex.token.connect(actors.alice).burn(actors.bob.address, 1n)).to.be.revertedWith(AGENT_ERR);
    });
  });

  describe("transfers", () => {
    it("transfer between verified investors moves balances and emits Transfer", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, 300n))
        .to.emit(trex.token, "Transfer")
        .withArgs(actors.alice.address, actors.bob.address, 300n);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(700n);
      expect(await trex.token.balanceOf(actors.bob.address)).to.equal(800n);
      expect(await trex.token.totalSupply()).to.equal(ALICE_INITIAL + BOB_INITIAL);
    });

    it("rejects a transfer larger than the free balance", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await expect(trex.token.connect(actors.alice).transfer(actors.bob.address, ALICE_INITIAL + 1n)).to.be.revertedWith("Insufficient Balance");
    });

    it("batchTransfer sends to several verified investors", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const extra = actors.bob.address;
      await trex.token.connect(actors.alice).batchTransfer([extra, extra], [100n, 50n]);
      expect(await trex.token.balanceOf(actors.bob.address)).to.equal(BOB_INITIAL + 150n);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(ALICE_INITIAL - 150n);
    });
  });

  describe("approvals & transferFrom", () => {
    it("approve sets the allowance and emits Approval", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await expect(trex.token.connect(actors.alice).approve(actors.charlie.address, 250n))
        .to.emit(trex.token, "Approval")
        .withArgs(actors.alice.address, actors.charlie.address, 250n);
      expect(await trex.token.allowance(actors.alice.address, actors.charlie.address)).to.equal(250n);
    });

    it("increaseAllowance / decreaseAllowance adjust the allowance", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.alice).approve(actors.charlie.address, 100n);
      await trex.token.connect(actors.alice).increaseAllowance(actors.charlie.address, 50n);
      expect(await trex.token.allowance(actors.alice.address, actors.charlie.address)).to.equal(150n);
      await trex.token.connect(actors.alice).decreaseAllowance(actors.charlie.address, 120n);
      expect(await trex.token.allowance(actors.alice.address, actors.charlie.address)).to.equal(30n);
    });

    it("transferFrom by an approved spender (who need not be verified) to a verified receiver", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.alice).approve(actors.charlie.address, 400n);
      await expect(trex.token.connect(actors.charlie).transferFrom(actors.alice.address, actors.bob.address, 300n))
        .to.emit(trex.token, "Transfer")
        .withArgs(actors.alice.address, actors.bob.address, 300n);
      expect(await trex.token.allowance(actors.alice.address, actors.charlie.address)).to.equal(100n);
      expect(await trex.token.balanceOf(actors.alice.address)).to.equal(700n);
      expect(await trex.token.balanceOf(actors.bob.address)).to.equal(800n);
    });

    it("transferFrom beyond the allowance reverts with an arithmetic panic", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.alice).approve(actors.charlie.address, 10n);
      await expect(
        trex.token.connect(actors.charlie).transferFrom(actors.alice.address, actors.bob.address, 11n),
      ).to.be.revertedWithPanic(0x11);
    });

    it("transferFrom to an unverified receiver is rejected even with allowance", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      await trex.token.connect(actors.alice).approve(actors.bob.address, 100n);
      await expect(
        trex.token.connect(actors.bob).transferFrom(actors.alice.address, actors.charlie.address, 10n),
      ).to.be.revertedWith("Transfer not possible");
    });
  });

  describe("balance & supply tracking", () => {
    it("sum of balances always equals totalSupply across mint / transfer / burn", async () => {
      const { trex, actors } = await loadFixture(fundedSuiteFixture);
      const holders = [actors.alice, actors.bob];
      const sum = async () => (await Promise.all(holders.map((h) => trex.token.balanceOf(h.address)))).reduce((a, b) => a + b, 0n);
      expect(await sum()).to.equal(await trex.token.totalSupply());
      await trex.token.connect(actors.alice).transfer(actors.bob.address, 123n);
      expect(await sum()).to.equal(await trex.token.totalSupply());
      await trex.token.connect(actors.agent).burn(actors.bob.address, 23n);
      expect(await sum()).to.equal(await trex.token.totalSupply());
      await trex.token.connect(actors.agent).mint(actors.alice.address, 77n);
      expect(await sum()).to.equal(await trex.token.totalSupply());
      expect(await trex.token.totalSupply()).to.equal(ALICE_INITIAL + BOB_INITIAL - 23n + 77n);
    });
  });

  describe("ownership & agent permissions", () => {
    it("admin owns the token; agent holds the agent role; roles are distinct", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      expect(await trex.token.owner()).to.equal(actors.admin.address);
      expect(await trex.token.isAgent(actors.agent.address)).to.equal(true);
      expect(await trex.token.isAgent(actors.admin.address)).to.equal(false);
    });

    it("owner adds / removes agents with events; duplicates are rejected", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.token.connect(actors.admin).addAgent(actors.bob.address)).to.emit(trex.token, "AgentAdded").withArgs(actors.bob.address);
      await expect(trex.token.connect(actors.admin).addAgent(actors.bob.address)).to.be.revertedWith("Roles: account already has role");
      await expect(trex.token.connect(actors.admin).removeAgent(actors.bob.address)).to.emit(trex.token, "AgentRemoved").withArgs(actors.bob.address);
      await expect(trex.token.connect(actors.admin).removeAgent(actors.bob.address)).to.be.revertedWith("Roles: account does not have role");
    });

    it("an agent cannot manage agents and cannot take ownership", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.token.connect(actors.agent).addAgent(actors.agent.address)).to.be.revertedWith(OWNER_ERR);
      await expect(trex.token.connect(actors.agent).transferOwnership(actors.agent.address)).to.be.revertedWith(OWNER_ERR);
    });

    it("ownership transfer hands owner powers to the new owner only", async () => {
      const { trex, actors } = await loadFixture(suiteFixture);
      await expect(trex.token.connect(actors.admin).transferOwnership(actors.bob.address))
        .to.emit(trex.token, "OwnershipTransferred")
        .withArgs(actors.admin.address, actors.bob.address);
      await expect(trex.token.connect(actors.admin).setName("x")).to.be.revertedWith(OWNER_ERR);
      await trex.token.connect(actors.bob).setName("New Owner Name");
      expect(await trex.token.name()).to.equal("New Owner Name");
    });
  });
});
