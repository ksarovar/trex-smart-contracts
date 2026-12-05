import {
  type Account,
  type Aptos,
  type CommittedTransactionResponse,
  type InputEntryFunctionData,
  type MoveValue,
  Ed25519PrivateKey,
  Hex,
} from "@aptos-labs/ts-sdk";
import type { DeploymentRecord } from "./config.js";

type Arg = NonNullable<InputEntryFunctionData["functionArguments"]>[number];

/** ERC-734 purposes / key types of the Move ONCHAINID port. */
export const KeyPurpose = { MANAGEMENT: 1, ACTION: 2, CLAIM: 3 } as const;
export const KEY_TYPE_ED25519 = 2;
export const CLAIM_SCHEME = 1;
export const KYC_TOPIC = 1n;
const FA_METADATA = "0x1::fungible_asset::Metadata";

export interface InvestorStatus {
  wallet: string;
  registered: boolean;
  verified: boolean;
  identity: string;
  country: number;
  balance: bigint;
  frozen: boolean;
  frozenTokens: bigint;
}

export interface Preflight {
  ok: boolean;
  reason?: string;
}

/** Short reason from a Move abort / VM status ("token: E_TRANSFER_NOT_POSSIBLE", "roles: E_NOT_AGENT", ...). */
export function abortReason(vmStatus: string): string {
  const m = /Move abort in [^:]+::([a-z_]+): ([A-Z_0-9]+)/.exec(vmStatus);
  return m ? `${m[1]}: ${m[2]}` : vmStatus.slice(0, 120);
}

/**
 * Typed client for one T-REX suite of the Move package. Reads use view functions; writes build, sign, submit and
 * wait for entry-function transactions; `preflight` simulates a transaction without submitting it.
 */
export class AptosTrexClient {
  readonly pkg: string;
  readonly suite: DeploymentRecord["suite"];

  constructor(readonly aptos: Aptos, record: DeploymentRecord) {
    this.pkg = record.package;
    this.suite = record.suite;
  }

  private fn(module: string, name: string): `${string}::${string}::${string}` {
    return `${this.pkg}::${module}::${name}`;
  }

  async view<T extends MoveValue[] = MoveValue[]>(module: string, name: string, args: Arg[]): Promise<T> {
    return (await this.aptos.view({ payload: { function: this.fn(module, name), functionArguments: args as never } })) as T;
  }

  /** Submit an entry function and wait. Throws with the Move abort reason on failure. */
  async submit(signer: Account, fn: `${string}::${string}::${string}`, args: Arg[], typeArguments: string[] = []): Promise<CommittedTransactionResponse> {
    const transaction = await this.aptos.transaction.build.simple({
      sender: signer.accountAddress,
      data: { function: fn, typeArguments, functionArguments: args },
      options: { maxGasAmount: 200_000 },
    });
    const pending = await this.aptos.signAndSubmitTransaction({ signer, transaction });
    const res = await this.aptos.waitForTransaction({ transactionHash: pending.hash, options: { checkSuccess: false } });
    if (!("success" in res) || !res.success) throw new Error(`${fn.split("::").slice(1).join("::")}: ${abortReason((res as { vm_status?: string }).vm_status ?? "failed")}`);
    return res;
  }

  /** Simulate an entry function for `signer` without submitting it. */
  async preflight(signer: Account, fn: `${string}::${string}::${string}`, args: Arg[], typeArguments: string[] = []): Promise<Preflight> {
    const transaction = await this.aptos.transaction.build.simple({
      sender: signer.accountAddress,
      data: { function: fn, typeArguments, functionArguments: args },
      options: { maxGasAmount: 200_000 },
    });
    const [sim] = await this.aptos.transaction.simulate.simple({ signerPublicKey: signer.publicKey, transaction });
    return sim.success ? { ok: true } : { ok: false, reason: abortReason(sim.vm_status) };
  }

  // ------------------------------------------------------------------ reads

  async tokenInfo() {
    const t = this.suite.token;
    const [[name], [symbol], [decimals], [supply], [paused], [version], [onchainId]] = await Promise.all([
      this.view("token", "name", [t]), this.view("token", "symbol", [t]), this.view("token", "decimals", [t]),
      this.view("token", "total_supply", [t]), this.view("token", "paused", [t]), this.view("token", "version", []),
      this.view("token", "onchain_id", [t]),
    ]);
    return { address: t, name: String(name), symbol: String(symbol), decimals: Number(decimals), totalSupply: BigInt(supply as string), paused: Boolean(paused), version: String(version), onchainId: String(onchainId) };
  }

  async claimConfig() {
    const [topics] = await this.view<[string[]]>("claim_topics_registry", "get_claim_topics", [this.suite.claimTopicsRegistry]);
    const [issuers] = await this.view<[string[]]>("trusted_issuers_registry", "get_trusted_issuers", [this.suite.trustedIssuersRegistry]);
    const [modules] = await this.view<[string[]]>("modular_compliance", "get_modules", [this.suite.compliance]);
    return { requiredTopics: topics.map(BigInt), trustedIssuers: issuers, modules };
  }

  async balanceOf(wallet: string): Promise<bigint> {
    const [b] = await this.view("token", "balance_of", [this.suite.token, wallet]);
    return BigInt(b as string);
  }

  async investor(wallet: string): Promise<InvestorStatus> {
    const ir = this.suite.identityRegistry;
    const [[registered], [verified], balance, [frozen], [frozenTokens]] = await Promise.all([
      this.view("identity_registry", "contains", [ir, wallet]), this.view("identity_registry", "is_verified", [ir, wallet]),
      this.balanceOf(wallet), this.view("token", "is_frozen", [this.suite.token, wallet]),
      this.view("token", "get_frozen_tokens", [this.suite.token, wallet]),
    ]);
    let identity = "0x0";
    let country = 0;
    if (registered) {
      identity = String((await this.view("identity_registry", "identity", [ir, wallet]))[0]);
      country = Number((await this.view("identity_registry", "investor_country", [ir, wallet]))[0]);
    }
    return { wallet, registered: Boolean(registered), verified: Boolean(verified), identity, country, balance, frozen: Boolean(frozen), frozenTokens: BigInt(frozenTokens as string) };
  }

  // ------------------------------------------------------------------ holder actions

  transfer = (s: Account, to: string, amount: bigint) => this.submit(s, this.fn("token", "transfer"), [this.suite.token, to, amount]);
  /** Ordinary wallet transfer of the fungible asset; the token's dispatch hooks still enforce every rule. */
  walletTransfer = (s: Account, to: string, amount: bigint) =>
    this.submit(s, "0x1::primary_fungible_store::transfer", [this.suite.token, to, amount], [FA_METADATA]);
  approve = (s: Account, spender: string, amount: bigint) => this.submit(s, this.fn("token", "approve"), [this.suite.token, spender, amount]);
  preflightTransfer = (s: Account, to: string, amount: bigint) => this.preflight(s, this.fn("token", "transfer"), [this.suite.token, to, amount]);

  // ------------------------------------------------------------------ token agent actions

  mint = (s: Account, to: string, amount: bigint) => this.submit(s, this.fn("token", "mint"), [this.suite.token, to, amount]);
  burn = (s: Account, from: string, amount: bigint) => this.submit(s, this.fn("token", "burn"), [this.suite.token, from, amount]);
  forcedTransfer = (s: Account, from: string, to: string, amount: bigint) => this.submit(s, this.fn("token", "forced_transfer"), [this.suite.token, from, to, amount]);
  setFrozen = (s: Account, wallet: string, frozen: boolean) => this.submit(s, this.fn("token", "set_address_frozen"), [this.suite.token, wallet, frozen]);
  freezePartial = (s: Account, wallet: string, amount: bigint) => this.submit(s, this.fn("token", "freeze_partial_tokens"), [this.suite.token, wallet, amount]);
  unfreezePartial = (s: Account, wallet: string, amount: bigint) => this.submit(s, this.fn("token", "unfreeze_partial_tokens"), [this.suite.token, wallet, amount]);
  pause = (s: Account) => this.submit(s, this.fn("token", "pause"), [this.suite.token]);
  unpause = (s: Account) => this.submit(s, this.fn("token", "unpause"), [this.suite.token]);
  recover = (s: Account, lost: string, newWallet: string, identity: string) => this.submit(s, this.fn("token", "recovery_address"), [this.suite.token, lost, newWallet, identity]);

  // ------------------------------------------------------------------ identity registry agent actions

  registerInvestor = (s: Account, wallet: string, identity: string, country: number) =>
    this.submit(s, this.fn("identity_registry", "register_identity"), [this.suite.identityRegistry, wallet, identity, country]);
  updateCountry = (s: Account, wallet: string, country: number) => this.submit(s, this.fn("identity_registry", "update_country"), [this.suite.identityRegistry, wallet, country]);
  deleteInvestor = (s: Account, wallet: string) => this.submit(s, this.fn("identity_registry", "delete_identity"), [this.suite.identityRegistry, wallet]);

  // ------------------------------------------------------------------ ONCHAINID

  /** The investor creates its own ONCHAINID (management key = its account). Returns the identity address. */
  async createIdentity(investor: Account): Promise<string> {
    const res = (await this.submit(investor, this.fn("identity", "create"), [investor.accountAddress.toString()])) as CommittedTransactionResponse & { events: { type: string; data: { identity: string } }[] };
    const ev = res.events.find((e) => e.type.endsWith("::identity::KeyAdded"));
    if (!ev) throw new Error("identity::create emitted no KeyAdded event");
    return ev.data.identity;
  }

  /** KYC provider registers an ed25519 CLAIM key on its ClaimIssuer (key = 32-byte public key). */
  addClaimKey = (manager: Account, issuer: string, key: Ed25519PrivateKey) =>
    this.submit(manager, this.fn("identity", "add_key"), [issuer, key.publicKey().toUint8Array(), KeyPurpose.CLAIM, KEY_TYPE_ED25519]);

  /**
   * KYC provider side: sign a claim. The on-chain `claim_digest(identity, topic, data)` gives the exact bytes;
   * the signature stored on chain is public key (32) || ed25519 signature (64).
   */
  async signClaim(key: Ed25519PrivateKey, identity: string, topic: bigint, text: string) {
    const data = new TextEncoder().encode(text);
    const [digest] = await this.view<[string]>("identity", "claim_digest", [identity, topic, data]);
    const sig = key.sign(Hex.fromHexInput(digest).toUint8Array()).toUint8Array();
    const signature = new Uint8Array([...key.publicKey().toUint8Array(), ...sig]);
    return { topic, data, signature };
  }

  /** Investor stores the signed claim; the identity verifies it against the issuer on chain. */
  addClaim = (investor: Account, identity: string, issuer: string, claim: { topic: bigint; data: Uint8Array; signature: Uint8Array }) =>
    this.submit(investor, this.fn("identity", "add_claim"), [identity, claim.topic, CLAIM_SCHEME, issuer, claim.signature, claim.data, ""]);

  async claimId(issuer: string, topic: bigint): Promise<string> {
    return String((await this.view("identity", "claim_id", [issuer, topic]))[0]);
  }

  revokeClaim = async (manager: Account, issuer: string, identity: string, topic: bigint) =>
    this.submit(manager, this.fn("claim_issuer", "revoke_claim"), [issuer, Hex.fromHexInput(await this.claimId(issuer, topic)).toUint8Array(), identity]);
}
