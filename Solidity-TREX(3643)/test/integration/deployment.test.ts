import { expect } from "chai";
import fs from "fs";
import path from "path";
import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import { suiteFixture } from "../helpers/fixtures";
import { verifySuite } from "../../utils/deploy-suite";
import { writeDeploymentRecord } from "../../utils/deployment-record";

describe("Integration: deployment system", () => {
  it("the deployed suite passes every connection check", async () => {
    const suite = await loadFixture(suiteFixture);
    const checks = await verifySuite(suite);
    expect(checks.length).to.be.greaterThanOrEqual(20);
    expect(checks.filter((c) => !c.ok).map((c) => c.name)).to.deep.equal([]);
  });

  it("every proxy resolves to the implementation registered in the TREXImplementationAuthority", async () => {
    const { trex } = await loadFixture(suiteFixture);
    const ia = trex.implementationAuthority;
    const contracts = await ia.getContracts({ major: 4, minor: 1, patch: 3 });
    expect(contracts.tokenImplementation).to.equal(trex.implementations.token);
    expect(contracts.irImplementation).to.equal(trex.implementations.ir);
    expect(contracts.irsImplementation).to.equal(trex.implementations.irs);
    expect(contracts.tirImplementation).to.equal(trex.implementations.tir);
    expect(contracts.ctrImplementation).to.equal(trex.implementations.ctr);
    expect(contracts.mcImplementation).to.equal(trex.implementations.mc);
    for (const [name, c] of Object.entries({
      TokenProxy: trex.token,
      IdentityRegistryProxy: trex.identityRegistry,
      IdentityRegistryStorageProxy: trex.identityRegistryStorage,
      TrustedIssuersRegistryProxy: trex.trustedIssuersRegistry,
      ClaimTopicsRegistryProxy: trex.claimTopicsRegistry,
      ModularComplianceProxy: trex.compliance,
    })) {
      const proxy = await ethers.getContractAt(name as "TokenProxy", await c.getAddress());
      expect(await proxy.getImplementationAuthority(), name).to.equal(await ia.getAddress());
    }
  });

  it("writes a deployment record JSON with all addresses and investor states", async () => {
    const suite = await loadFixture(suiteFixture);
    const outDir = path.join("cache", "test-deployments");
    const { file, record } = await writeDeploymentRecord(suite, { name: "integration-test", chainId: 31337n }, outDir);
    const parsed = JSON.parse(fs.readFileSync(file, "utf8"));
    expect(parsed).to.deep.equal(JSON.parse(JSON.stringify(record)));
    expect(parsed.chainId).to.equal(31337);
    expect(parsed.contracts.token).to.equal(await suite.trex.token.getAddress());
    expect(parsed.contracts.identityRegistry).to.equal(await suite.trex.identityRegistry.getAddress());
    for (const a of [
      parsed.contracts.trexImplementationAuthority,
      parsed.contracts.claimTopicsRegistry,
      parsed.contracts.trustedIssuersRegistry,
      parsed.contracts.identityRegistryStorage,
      parsed.contracts.modularCompliance,
      parsed.contracts.claimIssuer,
    ]) {
      expect(ethers.isAddress(a)).to.equal(true);
      expect(await ethers.provider.getCode(a)).to.not.equal("0x");
    }
    expect(parsed.investors.alice.verified).to.equal(true);
    expect(parsed.investors.bob.verified).to.equal(true);
    expect(parsed.investors.charlie.verified).to.equal(false);
    expect(parsed.investors.david.verified).to.equal(false);
    expect(parsed.token.version).to.equal("4.1.3");
  });
});
