import { ethers } from "hardhat";
import { Wallet } from "ethers";
import type { HardhatEthersSigner } from "@nomicfoundation/hardhat-ethers/signers";
import type {
  ClaimIssuer,
  ClaimTopicsRegistry,
  Identity,
  IdentityRegistry,
  IdentityRegistryStorage,
  ImplementationAuthority,
  ModularCompliance,
  TestModule,
  Token,
  TREXImplementationAuthority,
  TrustedIssuersRegistry,
} from "../typechain-types";
import { ClaimTopic, Country, DummyClaimData, KeyPurpose, TEST_ONLY_SIGNING_KEYS, TOKEN, TREX_VERSION } from "./constants";
import { addClaimSigningKey, addressKey, deployIdentity, issueClaim } from "./identity";

export interface Actors {
  /** Owner of every contract (token owner / system administrator). */
  admin: HardhatEthersSigner;
  /** Operational agent of the Token and the IdentityRegistry. */
  agent: HardhatEthersSigner;
  /** Management key of the KYC provider's ClaimIssuer contract. */
  kycProvider: HardhatEthersSigner;
  alice: HardhatEthersSigner;
  bob: HardhatEthersSigner;
  charlie: HardhatEthersSigner;
  david: HardhatEthersSigner;
  attacker: HardhatEthersSigner;
  /** Fresh wallet Alice uses for lost-wallet recovery tests. */
  aliceNewWallet: HardhatEthersSigner;
  /** A wallet with no identity at all. */
  outsider: HardhatEthersSigner;
}

export interface Infrastructure {
  actors: Actors;
  signingKeys: { kycSigner: Wallet; retiredKycSigner: Wallet };
  onchainid: {
    identityImplementation: Identity;
    identityImplementationAuthority: ImplementationAuthority;
  };
  trex: {
    implementationAuthority: TREXImplementationAuthority;
    implementations: Record<"token" | "ctr" | "tir" | "irs" | "ir" | "mc", string>;
    claimTopicsRegistry: ClaimTopicsRegistry;
    trustedIssuersRegistry: TrustedIssuersRegistry;
    identityRegistryStorage: IdentityRegistryStorage;
    identityRegistry: IdentityRegistry;
    compliance: ModularCompliance;
    testModule: TestModule;
    token: Token;
    tokenIdentity: Identity;
  };
  kyc: { claimIssuer: ClaimIssuer };
}

export interface InvestorSetup {
  identities: { alice: Identity; bob: Identity; charlie: Identity; david: Identity };
  countries: { alice: number; bob: number; charlie: number; david: number };
}

export type Suite = Infrastructure & InvestorSetup;

export type Logger = (message: string) => void;
const silent: Logger = () => undefined;

export async function getActors(): Promise<Actors> {
  const [admin, agent, kycProvider, alice, bob, charlie, david, attacker, aliceNewWallet, outsider] = await ethers.getSigners();
  return { admin, agent, kycProvider, alice, bob, charlie, david, attacker, aliceNewWallet, outsider };
}

async function deployed<T extends { waitForDeployment(): Promise<unknown> }>(p: Promise<T>): Promise<T> {
  const c = await p;
  await c.waitForDeployment();
  return c;
}

async function send(p: Promise<{ wait(): Promise<unknown> }>) {
  await (await p).wait();
}

/**
 * Deploy and configure the complete ERC-3643 ecosystem from the official contracts.
 *
 * The sequence mirrors the official `deploy-full-suite.fixture.ts`, re-ordered into the
 * steps requested for this project. Every contract that the T-REX suite deploys behind a proxy
 * is deployed behind its official proxy and resolved through the TREXImplementationAuthority.
 */
export async function deployTREXSuite(log: Logger = silent): Promise<Suite> {
  const infra = await deployInfrastructure(log);
  const investors = await onboardTestInvestors(infra, log);
  const suite: Suite = { ...infra, ...investors };

  log("14. Verifying contract connections");
  const checks = await verifySuite(suite);
  const failed = checks.filter((c) => !c.ok);
  checks.forEach((c) => log(`   ${c.ok ? "OK  " : "FAIL"} ${c.name}`));
  if (failed.length > 0) {
    throw new Error(`Suite verification failed: ${failed.map((c) => c.name).join(", ")}`);
  }
  return suite;
}

/**
 * Steps 0-12: everything except the test investors. Leaves the token unpaused with zero supply.
 */
export async function deployInfrastructure(log: Logger = silent): Promise<Infrastructure> {
  const actors = await getActors();
  const { admin, agent, kycProvider } = actors;
  const signingKeys = {
    kycSigner: new Wallet(TEST_ONLY_SIGNING_KEYS.kycSigner),
    retiredKycSigner: new Wallet(TEST_ONLY_SIGNING_KEYS.retiredKycSigner),
  };

  // ------------------------------------------------------------------ 0. ONCHAINID infrastructure
  log("0. ONCHAINID: Identity implementation (library) + ImplementationAuthority");
  const identityImplementation = await deployed(ethers.deployContract("Identity", [admin.address, true], admin));
  const identityImplementationAuthority = await deployed(
    ethers.deployContract("ImplementationAuthority", [await identityImplementation.getAddress()], admin),
  );
  const oidIA = await identityImplementationAuthority.getAddress();

  // ------------------------------------------------------------------ 1. Implementation authority
  log("1. T-REX implementations + TREXImplementationAuthority");
  const impl = {
    token: await deployed(ethers.deployContract("Token", admin)),
    ctr: await deployed(ethers.deployContract("ClaimTopicsRegistry", admin)),
    tir: await deployed(ethers.deployContract("TrustedIssuersRegistry", admin)),
    irs: await deployed(ethers.deployContract("IdentityRegistryStorage", admin)),
    ir: await deployed(ethers.deployContract("IdentityRegistry", admin)),
    mc: await deployed(ethers.deployContract("ModularCompliance", admin)),
  };
  const implementations = {
    token: await impl.token.getAddress(),
    ctr: await impl.ctr.getAddress(),
    tir: await impl.tir.getAddress(),
    irs: await impl.irs.getAddress(),
    ir: await impl.ir.getAddress(),
    mc: await impl.mc.getAddress(),
  };
  // (referenceStatus = true, no TREXFactory, no IAFactory) - same arguments as the official fixture
  const implementationAuthority = await deployed(
    ethers.deployContract("TREXImplementationAuthority", [true, ethers.ZeroAddress, ethers.ZeroAddress], admin),
  );
  await send(
    implementationAuthority.addAndUseTREXVersion(TREX_VERSION, {
      tokenImplementation: implementations.token,
      ctrImplementation: implementations.ctr,
      irImplementation: implementations.ir,
      irsImplementation: implementations.irs,
      tirImplementation: implementations.tir,
      mcImplementation: implementations.mc,
    }),
  );
  const ia = await implementationAuthority.getAddress();

  // ------------------------------------------------------------------ 2. Claim topics registry
  log("2. ClaimTopicsRegistry (proxy)");
  const ctrProxy = await deployed(ethers.deployContract("ClaimTopicsRegistryProxy", [ia], admin));
  const claimTopicsRegistry = await ethers.getContractAt("ClaimTopicsRegistry", await ctrProxy.getAddress());

  // ------------------------------------------------------------------ 3. Trusted issuers registry
  log("3. TrustedIssuersRegistry (proxy)");
  const tirProxy = await deployed(ethers.deployContract("TrustedIssuersRegistryProxy", [ia], admin));
  const trustedIssuersRegistry = await ethers.getContractAt("TrustedIssuersRegistry", await tirProxy.getAddress());

  // ------------------------------------------------------------------ 4. Identity registry storage
  log("4. IdentityRegistryStorage (proxy)");
  const irsProxy = await deployed(ethers.deployContract("IdentityRegistryStorageProxy", [ia], admin));
  const identityRegistryStorage = await ethers.getContractAt("IdentityRegistryStorage", await irsProxy.getAddress());

  // ------------------------------------------------------------------ 5. Identity registry
  log("5. IdentityRegistry (proxy) + bind it to the storage");
  const irProxy = await deployed(
    ethers.deployContract(
      "IdentityRegistryProxy",
      [ia, await trustedIssuersRegistry.getAddress(), await claimTopicsRegistry.getAddress(), await identityRegistryStorage.getAddress()],
      admin,
    ),
  );
  const identityRegistry = await ethers.getContractAt("IdentityRegistry", await irProxy.getAddress());
  // bindIdentityRegistry makes the IR an agent of the IRS (only the IRS owner can do it)
  await send(identityRegistryStorage.connect(admin).bindIdentityRegistry(await identityRegistry.getAddress()));

  // ------------------------------------------------------------------ 6. Compliance
  log("6. ModularCompliance (proxy) + official TestModule");
  const mcProxy = await deployed(ethers.deployContract("ModularComplianceProxy", [ia], admin));
  const compliance = await ethers.getContractAt("ModularCompliance", await mcProxy.getAddress());
  const testModule = await deployed(ethers.deployContract("TestModule", admin));

  // ------------------------------------------------------------------ 7. Token ONCHAINID
  log("7. ONCHAINID identity for the token itself");
  const tokenIdentity = await deployIdentity(oidIA, admin.address, admin);

  // ------------------------------------------------------------------ 8. Trusted claim issuer
  log("8. KYC ClaimIssuer + signing keys, registered as trusted issuer for KYC");
  const claimIssuer = await deployed(ethers.deployContract("ClaimIssuer", [kycProvider.address], kycProvider));
  await send(addClaimSigningKey(claimIssuer, kycProvider, signingKeys.kycSigner.address));
  await send(addClaimSigningKey(claimIssuer, kycProvider, signingKeys.retiredKycSigner.address));
  await send(trustedIssuersRegistry.connect(admin).addTrustedIssuer(await claimIssuer.getAddress(), [ClaimTopic.KYC]));

  // ------------------------------------------------------------------ 9. Required claim topics
  log("9. Required claim topic: KYC");
  await send(claimTopicsRegistry.connect(admin).addClaimTopic(ClaimTopic.KYC));

  // ------------------------------------------------------------------ 10-11. Token (identity registry bound at init)
  log("10/11. Token (proxy) bound to IdentityRegistry + ModularCompliance");
  const tokenProxy = await deployed(
    ethers.deployContract(
      "TokenProxy",
      [ia, await identityRegistry.getAddress(), await compliance.getAddress(), TOKEN.name, TOKEN.symbol, TOKEN.decimals, await tokenIdentity.getAddress()],
      admin,
    ),
  );
  const token = await ethers.getContractAt("Token", await tokenProxy.getAddress());

  // ------------------------------------------------------------------ 12. Configure compliance & roles
  log("12. Compliance modules, agents");
  await send(compliance.connect(admin).addModule(await testModule.getAddress()));
  await send(token.connect(admin).addAgent(agent.address));
  await send(identityRegistry.connect(admin).addAgent(agent.address));
  // The Token must be an IR agent so `recoveryAddress` can register / delete identities.
  await send(identityRegistry.connect(admin).addAgent(await token.getAddress()));

  // Token starts paused (Token.init); the agent opens it for trading.
  await send(token.connect(agent).unpause());

  return {
    actors,
    signingKeys,
    onchainid: { identityImplementation, identityImplementationAuthority },
    trex: {
      implementationAuthority,
      implementations,
      claimTopicsRegistry,
      trustedIssuersRegistry,
      identityRegistryStorage,
      identityRegistry,
      compliance,
      testModule,
      token,
      tokenIdentity,
    },
    kyc: { claimIssuer },
  };
}

/**
 * Investor identities, KYC claims and registration (dummy data only):
 *  - Alice, Bob : valid KYC claim from the trusted issuer          -> verified
 *  - Charlie    : identity registered, no claim                    -> NOT verified
 *  - David      : claim signed by a key the issuer has since retired -> NOT verified ("expired")
 */
export async function onboardTestInvestors(infra: Infrastructure, log: Logger = silent): Promise<InvestorSetup> {
  const { admin, agent, kycProvider, alice, bob, charlie, david } = infra.actors;
  const { claimIssuer } = infra.kyc;
  const { identityRegistry } = infra.trex;
  const { signingKeys } = infra;
  const oidIA = await infra.onchainid.identityImplementationAuthority.getAddress();

  log("13a. ONCHAINID identities: Alice, Bob, Charlie, David");
  const identities = {
    alice: await deployIdentity(oidIA, alice.address, admin),
    bob: await deployIdentity(oidIA, bob.address, admin),
    charlie: await deployIdentity(oidIA, charlie.address, admin),
    david: await deployIdentity(oidIA, david.address, admin),
  };

  log("13b. KYC claims (Alice, Bob valid; David signed by a key that is then retired; Charlie none)");
  await issueClaim({ identity: identities.alice, holder: alice, claimIssuer, signingKey: signingKeys.kycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.alice });
  await issueClaim({ identity: identities.bob, holder: bob, claimIssuer, signingKey: signingKeys.kycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.bob });
  await issueClaim({ identity: identities.david, holder: david, claimIssuer, signingKey: signingKeys.retiredKycSigner, topic: ClaimTopic.KYC, data: DummyClaimData.david });
  await send(claimIssuer.connect(kycProvider).removeKey(addressKey(signingKeys.retiredKycSigner.address), KeyPurpose.CLAIM));

  log("13c. Register identities in the IdentityRegistry");
  const countries = { alice: Country.US, bob: Country.GB, charlie: Country.DE, david: Country.FR };
  await send(
    identityRegistry.connect(agent).batchRegisterIdentity(
      [alice.address, bob.address, charlie.address, david.address],
      [await identities.alice.getAddress(), await identities.bob.getAddress(), await identities.charlie.getAddress(), await identities.david.getAddress()],
      [countries.alice, countries.bob, countries.charlie, countries.david],
    ),
  );
  return { identities, countries };
}

export interface Check {
  name: string;
  ok: boolean;
}

/** Read-only verification of every wiring the suite depends on. */
export async function verifySuite(s: Suite): Promise<Check[]> {
  const { token, identityRegistry: ir, identityRegistryStorage: irs, compliance, claimTopicsRegistry: ctr, trustedIssuersRegistry: tir } = s.trex;
  const addr = async (c: { getAddress(): Promise<string> }) => c.getAddress();
  const eq = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
  const { alice, bob, charlie, david, agent, admin } = s.actors;
  const v = await s.trex.implementationAuthority.getCurrentVersion();

  return [
    { name: "IA current version is 4.1.3", ok: v.major === 4n && v.minor === 1n && v.patch === 3n },
    { name: "Token.identityRegistry() == IdentityRegistry", ok: eq(await token.identityRegistry(), await addr(ir)) },
    { name: "Token.compliance() == ModularCompliance", ok: eq(await token.compliance(), await addr(compliance)) },
    { name: "ModularCompliance.getTokenBound() == Token", ok: eq(await compliance.getTokenBound(), await addr(token)) },
    { name: "TestModule bound to compliance", ok: await compliance.isModuleBound(await addr(s.trex.testModule)) },
    { name: "IR.identityStorage() == IRS", ok: eq(await ir.identityStorage(), await addr(irs)) },
    { name: "IR.topicsRegistry() == CTR", ok: eq(await ir.topicsRegistry(), await addr(ctr)) },
    { name: "IR.issuersRegistry() == TIR", ok: eq(await ir.issuersRegistry(), await addr(tir)) },
    { name: "IRS linked to IR", ok: (await irs.linkedIdentityRegistries()).map((x) => x.toLowerCase()).includes((await addr(ir)).toLowerCase()) },
    { name: "IR is an agent of IRS", ok: await irs.isAgent(await addr(ir)) },
    { name: "Token is an agent of IR", ok: await ir.isAgent(await addr(token)) },
    { name: "Agent is a Token agent", ok: await token.isAgent(agent.address) },
    { name: "Agent is an IR agent", ok: await ir.isAgent(agent.address) },
    { name: "Admin owns Token", ok: eq(await token.owner(), admin.address) },
    { name: "KYC topic required", ok: (await ctr.getClaimTopics()).includes(ClaimTopic.KYC) },
    { name: "ClaimIssuer trusted for KYC", ok: await tir.hasClaimTopic(await addr(s.kyc.claimIssuer), ClaimTopic.KYC) },
    { name: "Alice verified", ok: await ir.isVerified(alice.address) },
    { name: "Bob verified", ok: await ir.isVerified(bob.address) },
    { name: "Charlie NOT verified (no claim)", ok: !(await ir.isVerified(charlie.address)) },
    { name: "David NOT verified (retired signing key)", ok: !(await ir.isVerified(david.address)) },
    { name: "Token unpaused", ok: !(await token.paused()) },
  ];
}
