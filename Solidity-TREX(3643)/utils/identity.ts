import { ethers } from "hardhat";
import type { BaseWallet, Signer, ContractTransactionResponse } from "ethers";
import type { ClaimIssuer, Identity } from "../typechain-types";
import { CLAIM_SCHEME_ECDSA, KeyPurpose, KeyType } from "./constants";

/** keccak256(abi.encode(address)) - the ERC-734 key representation of an Ethereum address. */
export function addressKey(address: string): string {
  return ethers.keccak256(ethers.AbiCoder.defaultAbiCoder().encode(["address"], [address]));
}

/** Claim id used by ONCHAINID: keccak256(abi.encode(issuer, topic)). */
export function claimId(issuer: string, topic: bigint): string {
  return ethers.keccak256(ethers.AbiCoder.defaultAbiCoder().encode(["address", "uint256"], [issuer, topic]));
}

/**
 * Deploy an ONCHAINID identity behind an `IdentityProxy` that points at the ONCHAINID
 * `ImplementationAuthority` (the same pattern as the official ERC-3643 fixture).
 */
export async function deployIdentity(
  identityImplementationAuthority: string,
  managementKey: string,
  deployer: Signer,
): Promise<Identity> {
  const proxy = await ethers.deployContract("IdentityProxy", [identityImplementationAuthority, managementKey], deployer);
  await proxy.waitForDeployment();
  return ethers.getContractAt("Identity", await proxy.getAddress());
}

export interface SignedClaim {
  identity: string;
  issuer: string;
  topic: bigint;
  scheme: bigint;
  data: string;
  signature: string;
  uri: string;
}

/**
 * Build and sign a claim exactly as `ClaimIssuer.isClaimValid` expects:
 * signer signs (EIP-191 personal message) keccak256(abi.encode(identity, topic, data)).
 */
export async function signClaim(
  signingKey: BaseWallet,
  identity: string,
  issuer: string,
  topic: bigint,
  plainData: string,
  uri = "",
): Promise<SignedClaim> {
  const data = ethers.hexlify(ethers.toUtf8Bytes(plainData));
  const digest = ethers.keccak256(
    ethers.AbiCoder.defaultAbiCoder().encode(["address", "uint256", "bytes"], [identity, topic, data]),
  );
  const signature = await signingKey.signMessage(ethers.getBytes(digest));
  return { identity, issuer, topic, scheme: CLAIM_SCHEME_ECDSA, data, signature, uri };
}

/** The identity holder (a CLAIM or MANAGEMENT key of the identity) stores a signed claim on its ONCHAINID. */
export async function addClaim(
  identity: Identity,
  holder: Signer,
  claim: SignedClaim,
): Promise<ContractTransactionResponse> {
  return identity.connect(holder).addClaim(claim.topic, claim.scheme, claim.issuer, claim.signature, claim.data, claim.uri);
}

/** Convenience: sign a KYC claim with the issuer key and store it on the investor's identity. */
export async function issueClaim(params: {
  identity: Identity;
  holder: Signer;
  claimIssuer: ClaimIssuer;
  signingKey: BaseWallet;
  topic: bigint;
  data: string;
}): Promise<SignedClaim> {
  const claim = await signClaim(
    params.signingKey,
    await params.identity.getAddress(),
    await params.claimIssuer.getAddress(),
    params.topic,
    params.data,
  );
  await (await addClaim(params.identity, params.holder, claim)).wait();
  return claim;
}

/** Register an additional CLAIM signing key on a ClaimIssuer (purpose 3, ECDSA). */
export async function addClaimSigningKey(claimIssuer: ClaimIssuer, manager: Signer, signingKeyAddress: string) {
  return claimIssuer.connect(manager).addKey(addressKey(signingKeyAddress), KeyPurpose.CLAIM, KeyType.ECDSA);
}
