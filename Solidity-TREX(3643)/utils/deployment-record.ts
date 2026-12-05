import fs from "fs";
import path from "path";
import type { Suite } from "./deploy-suite";
import { ClaimTopic } from "./constants";

/** Serialize the deployed suite to deployments/<network>.json */
export async function writeDeploymentRecord(suite: Suite, network: { name: string; chainId: bigint }, outDir = "deployments") {
  const a = async (c: { getAddress(): Promise<string> }) => c.getAddress();
  const { trex, onchainid, kyc, identities, actors, countries } = suite;

  const record = {
    network: network.name,
    chainId: Number(network.chainId),
    deployedAt: new Date().toISOString(),
    sources: {
      "@erc3643org/erc-3643": "4.1.3",
      "@onchain-id/solidity": "2.2.1",
      solc: "0.8.17",
    },
    note: "Local test deployment. All accounts and data are dummy values from the default Hardhat mnemonic.",
    roles: {
      admin: actors.admin.address,
      agent: actors.agent.address,
      kycProvider: actors.kycProvider.address,
      kycSigningKey: suite.signingKeys.kycSigner.address,
      retiredKycSigningKey: suite.signingKeys.retiredKycSigner.address,
    },
    contracts: {
      onchainid: {
        identityImplementation: await a(onchainid.identityImplementation),
        identityImplementationAuthority: await a(onchainid.identityImplementationAuthority),
      },
      trexImplementationAuthority: await a(trex.implementationAuthority),
      implementations: trex.implementations,
      claimTopicsRegistry: await a(trex.claimTopicsRegistry),
      trustedIssuersRegistry: await a(trex.trustedIssuersRegistry),
      identityRegistryStorage: await a(trex.identityRegistryStorage),
      identityRegistry: await a(trex.identityRegistry),
      modularCompliance: await a(trex.compliance),
      complianceModules: { TestModule: await a(trex.testModule) },
      token: await a(trex.token),
      tokenOnchainId: await a(trex.tokenIdentity),
      claimIssuer: await a(kyc.claimIssuer),
    },
    claimTopics: { KYC: ClaimTopic.KYC.toString() },
    token: {
      name: await trex.token.name(),
      symbol: await trex.token.symbol(),
      decimals: Number(await trex.token.decimals()),
      version: await trex.token.version(),
      totalSupply: (await trex.token.totalSupply()).toString(),
      paused: await trex.token.paused(),
    },
    investors: {
      alice: { wallet: actors.alice.address, identity: await a(identities.alice), country: countries.alice, verified: await trex.identityRegistry.isVerified(actors.alice.address) },
      bob: { wallet: actors.bob.address, identity: await a(identities.bob), country: countries.bob, verified: await trex.identityRegistry.isVerified(actors.bob.address) },
      charlie: { wallet: actors.charlie.address, identity: await a(identities.charlie), country: countries.charlie, verified: await trex.identityRegistry.isVerified(actors.charlie.address) },
      david: { wallet: actors.david.address, identity: await a(identities.david), country: countries.david, verified: await trex.identityRegistry.isVerified(actors.david.address) },
    },
  };

  fs.mkdirSync(outDir, { recursive: true });
  const file = path.join(outDir, `${network.name}.json`);
  fs.writeFileSync(file, JSON.stringify(record, null, 2) + "\n");
  return { file, record };
}
