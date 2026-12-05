import { ethers } from "ethers";

/**
 * ERC-734 key purposes as implemented by ONCHAINID v2.2.1 (`Identity.keyHasPurpose`).
 * Note: a MANAGEMENT key (1) satisfies every purpose check in ONCHAINID.
 */
export const KeyPurpose = {
  MANAGEMENT: 1n,
  ACTION: 2n,
  CLAIM: 3n,
} as const;

/** ERC-734 key type: 1 = ECDSA. */
export const KeyType = { ECDSA: 1n } as const;

/** Claim signature scheme used by the official tests: 1 = ECDSA. */
export const CLAIM_SCHEME_ECDSA = 1n;

/**
 * Claim topics (uint256). Derived from keccak256 of a label, the same way the official
 * ERC-3643 test-suite derives its topic (`ethers.utils.id('CLAIM_TOPIC')`).
 */
export const ClaimTopic = {
  KYC: BigInt(ethers.id("KYC")),
  ACCREDITED_INVESTOR: BigInt(ethers.id("ACCREDITED_INVESTOR")),
} as const;

/**
 * Dummy ISO-3166 numeric country codes used for test investors.
 * They are only labels for the compliance rules; no real person is represented.
 */
export const Country = {
  US: 840,
  GB: 826,
  DE: 276,
  FR: 250,
  JP: 392,
} as const;

/** Token parameters used by the default local suite. Dummy values. */
export const TOKEN = {
  name: "Test Security Token",
  symbol: "TST",
  decimals: 0n,
} as const;

/** T-REX version registered in the TREXImplementationAuthority (matches Token.version() = "4.1.3"). */
export const TREX_VERSION = { major: 4, minor: 1, patch: 3 } as const;

/**
 * Deterministic, TEST-ONLY private keys for the KYC provider's claim-signing keys.
 * They are derived from public strings, hold no funds and must never be used outside a local network.
 */
export const TEST_ONLY_SIGNING_KEYS = {
  kycSigner: ethers.id("erc3643-testbed/dummy-kyc-signing-key"),
  retiredKycSigner: ethers.id("erc3643-testbed/dummy-retired-kyc-signing-key"),
} as const;

/** Dummy, non-personal claim payloads. */
export const DummyClaimData = {
  alice: "KYC=PASSED;level=basic;ref=TEST-ALICE-0001",
  bob: "KYC=PASSED;level=basic;ref=TEST-BOB-0001",
  bobRenewed: "KYC=PASSED;level=basic;ref=TEST-BOB-0002",
  david: "KYC=PASSED;level=basic;ref=TEST-DAVID-0001;signer=retired",
  generic: "KYC=PASSED;level=basic;ref=TEST-GENERIC",
} as const;
