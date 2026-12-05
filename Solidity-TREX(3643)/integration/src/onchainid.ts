import { AbiCoder, Contract, ContractFactory, getBytes, hexlify, id, keccak256, toUtf8Bytes, type BaseWallet, type ContractRunner, type Signer } from "ethers";
import { abi, artifact } from "./abi.js";

const coder = AbiCoder.defaultAbiCoder();

/** ERC-734 key purposes (a MANAGEMENT key satisfies every purpose in ONCHAINID). */
export const KeyPurpose = { MANAGEMENT: 1n, ACTION: 2n, CLAIM: 3n } as const;
export const KEY_TYPE_ECDSA = 1n;
export const CLAIM_SCHEME_ECDSA = 1n;

/** Claim topics of the test-bed: keccak256 of a label (as in the official T-REX tests). */
export const ClaimTopic = { KYC: BigInt(id("KYC")), ACCREDITED_INVESTOR: BigInt(id("ACCREDITED_INVESTOR")) } as const;

/** keccak256(abi.encode(address)): the ERC-734 key of an address. */
export const addressKey = (address: string): string => keccak256(coder.encode(["address"], [address]));

/** keccak256(abi.encode(issuer, topic)): the ERC-735 claim id. */
export const claimId = (issuer: string, topic: bigint): string => keccak256(coder.encode(["address", "uint256"], [issuer, topic]));

export interface SignedClaim {
  topic: bigint;
  scheme: bigint;
  issuer: string;
  signature: string;
  data: string;
  uri: string;
}

/**
 * Sign a claim the way `ClaimIssuer.isClaimValid` checks it:
 * EIP-191 personal signature over keccak256(abi.encode(identity, topic, data)).
 * In production the KYC provider signs in its own backend / HSM; the investor only receives the signed claim.
 */
export async function signClaim(signingKey: BaseWallet, identity: string, issuer: string, topic: bigint, text: string, uri = ""): Promise<SignedClaim> {
  const data = hexlify(toUtf8Bytes(text));
  const digest = keccak256(coder.encode(["address", "uint256", "bytes"], [identity, topic, data]));
  const signature = await signingKey.signMessage(getBytes(digest));
  return { topic, scheme: CLAIM_SCHEME_ECDSA, issuer, signature, data, uri };
}

export const identityAt = (address: string, runner: ContractRunner | null = null) => new Contract(address, abi("Identity"), runner);
export const claimIssuerAt = (address: string, runner: ContractRunner | null = null) => new Contract(address, abi("ClaimIssuer"), runner);

/** Deploy an investor ONCHAINID (IdentityProxy pointing at the ONCHAINID implementation authority). */
export async function deployIdentity(implementationAuthority: string, managementKeyOwner: string, deployer: Signer): Promise<string> {
  const { abi: proxyAbi, bytecode } = artifact("IdentityProxy");
  const factory = new ContractFactory(proxyAbi, bytecode!, deployer);
  const proxy = await factory.deploy(implementationAuthority, managementKeyOwner);
  await proxy.waitForDeployment();
  return proxy.getAddress();
}

/** The investor (management/claim key of the identity) stores a signed claim on its ONCHAINID. */
export async function addClaim(identity: string, holder: Signer, claim: SignedClaim): Promise<void> {
  const tx = await identityAt(identity, holder).addClaim(claim.topic, claim.scheme, claim.issuer, claim.signature, claim.data, claim.uri);
  await tx.wait();
}
