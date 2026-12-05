import { ethers } from "hardhat";
import { loadFixture } from "@nomicfoundation/hardhat-network-helpers";
import type { HardhatEthersSigner } from "@nomicfoundation/hardhat-ethers/signers";
import { Wallet } from "ethers";
import { deployInfrastructure, deployTREXSuite, Suite } from "../../utils/deploy-suite";
import { addClaimSigningKey } from "../../utils/identity";
import type { ClaimIssuer } from "../../typechain-types";

/**
 * Fixtures are snapshotted by Hardhat Network (`loadFixture`), so the full suite is deployed
 * once per fixture and each test starts from a reverted snapshot instead of redeploying.
 */

/** Infrastructure only: no investor identities, zero supply. */
export async function infrastructureFixture() {
  return deployInfrastructure();
}

/** Full suite with Alice/Bob verified, Charlie/David not verified. Zero supply, token unpaused. */
export async function suiteFixture(): Promise<Suite> {
  return deployTREXSuite();
}

export const ALICE_INITIAL = 1000n;
export const BOB_INITIAL = 500n;

/** Full suite + Alice holds 1000 and Bob holds 500 tokens. */
export async function fundedSuiteFixture(): Promise<Suite> {
  const suite = await loadFixture(suiteFixture);
  const { token } = suite.trex;
  const { agent, alice, bob } = suite.actors;
  await (await token.connect(agent).mint(alice.address, ALICE_INITIAL)).wait();
  await (await token.connect(agent).mint(bob.address, BOB_INITIAL)).wait();
  return suite;
}

let extraIssuerCounter = 0;

/** Deploy an additional ClaimIssuer controlled by `manager`, with a fresh CLAIM signing key. */
export async function deployExtraClaimIssuer(
  manager: HardhatEthersSigner,
): Promise<{ claimIssuer: ClaimIssuer; signingKey: Wallet }> {
  const claimIssuer = await ethers.deployContract("ClaimIssuer", [manager.address], manager);
  await claimIssuer.waitForDeployment();
  extraIssuerCounter += 1;
  const signingKey = new Wallet(ethers.id(`dummy-extra-issuer-key/${manager.address}/${extraIssuerCounter}`));
  await (await addClaimSigningKey(claimIssuer, manager, signingKey.address)).wait();
  return { claimIssuer, signingKey };
}

/** Extra Hardhat signers beyond the named actors (index 10+). */
export async function extraSigners(): Promise<HardhatEthersSigner[]> {
  return (await ethers.getSigners()).slice(10);
}
