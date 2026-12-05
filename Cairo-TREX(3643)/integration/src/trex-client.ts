import { AbiCoder, getBytes, hexlify, keccak256, toUtf8Bytes, type BaseWallet } from "ethers";
import { hash, type Account, type Call, type RpcProvider } from "starknet";
import { POLL_MS, TIP, type SuiteAddresses } from "./config.js";
import { bool, byteArray, decodeByteArray, felt, toU256, u256 } from "./codec.js";

const coder = AbiCoder.defaultAbiCoder();

/** ONCHAINID constants (identical to EVM ONCHAINID). */
export const KeyPurpose = { MANAGEMENT: 1n, ACTION: 2n, CLAIM: 3n } as const;
export const KEY_TYPE_ECDSA = 1n;
export const CLAIM_SCHEME_ECDSA = 1n;
export const KYC_TOPIC = 1n;

const WRAPPERS = new Set(["ENTRYPOINT_FAILED", "ENTRYPOINT_NOT_FOUND", "argent/multicall-failed", "Execution failed"]);

/** Human-readable revert reason from a starknet.js error: the innermost Cairo short-string panic message. */
export function revertReason(e: unknown): string {
  const msg = e instanceof Error ? e.message : String(e);
  const quoted = [...msg.matchAll(/\('([^']+)'\)/g)].map((m) => m[1]).filter((s) => !WRAPPERS.has(s));
  if (quoted.length) return quoted[0];
  for (const m of msg.matchAll(/0x([0-9a-fA-F]{6,62})\b/g)) {
    const text = Buffer.from(m[1].length % 2 ? "0" + m[1] : m[1], "hex").toString("latin1");
    if (/^[\x20-\x7e]{3,31}$/.test(text) && !WRAPPERS.has(text)) return text;
  }
  return msg.split("\n")[0].slice(0, 160);
}

/** ONCHAINID key of an Ethereum signer / Starknet account: keccak256(abi.encode(address as 32-byte word)). */
export const addressKey = (address: string): bigint => BigInt(keccak256(coder.encode(["uint256"], [BigInt(address)])));
/** ERC-735 claim id: keccak256(abi.encode(issuer, topic)). */
export const claimId = (issuer: string, topic: bigint): bigint => BigInt(keccak256(coder.encode(["uint256", "uint256"], [BigInt(issuer), topic])));

export interface SignedClaim {
  topic: bigint;
  data: Uint8Array;
  signature: Uint8Array;
}

/**
 * Sign a claim exactly as ONCHAINID does on EVM chains: EIP-191 personal signature over
 * keccak256(abi.encode(identity, topic, data)). Any Ethereum signer (HSM, KMS, ethers Wallet) can issue Starknet claims.
 */
export async function signClaim(kycSigner: BaseWallet, identity: string, topic: bigint, text: string): Promise<SignedClaim> {
  const data = toUtf8Bytes(text);
  const digest = keccak256(coder.encode(["uint256", "uint256", "bytes"], [BigInt(identity), topic, hexlify(data)]));
  const signature = getBytes(await kycSigner.signMessage(getBytes(digest)));
  return { topic, data, signature };
}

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

/**
 * Client for one T-REX suite on Starknet. Reads are `starknet_call`s; writes are invoke transactions sent from the
 * given account and awaited; `preflight` runs fee estimation, which executes the call and surfaces the revert reason.
 */
export class StarknetTrexClient {
  constructor(readonly provider: RpcProvider, readonly suite: SuiteAddresses, readonly idFactory?: string) {}

  async call(contractAddress: string, entrypoint: string, calldata: string[] = []): Promise<string[]> {
    return this.provider.callContract({ contractAddress, entrypoint, calldata });
  }

  async send(acc: Account, calls: Call | Call[]): Promise<string> {
    try {
      const { transaction_hash } = await acc.execute(calls, TIP !== undefined ? { tip: TIP } : {});
      const receipt = (await this.provider.waitForTransaction(transaction_hash, { retryInterval: POLL_MS })) as unknown as { execution_status?: string; revert_reason?: string };
      if (receipt.execution_status === "REVERTED") throw new Error(receipt.revert_reason ?? "reverted");
      return transaction_hash;
    } catch (e) {
      const entry = (Array.isArray(calls) ? calls[0] : calls).entrypoint;
      throw new Error(`${entry}: ${revertReason(e)}`);
    }
  }

  async preflight(acc: Account, calls: Call | Call[]): Promise<Preflight> {
    try {
      await acc.estimateInvokeFee(calls, TIP !== undefined ? { tip: TIP } : {});
      return { ok: true };
    } catch (e) {
      return { ok: false, reason: revertReason(e) };
    }
  }

  private tokenCall = (entrypoint: string, calldata: string[]): Call => ({ contractAddress: this.suite.token, entrypoint, calldata });
  private irCall = (entrypoint: string, calldata: string[]): Call => ({ contractAddress: this.suite.identityRegistry, entrypoint, calldata });

  // ------------------------------------------------------------------ reads

  async tokenInfo() {
    const t = this.suite.token;
    const [name, symbol, decimals, supply, paused, version, onchainId, owner] = await Promise.all([
      this.call(t, "name"), this.call(t, "symbol"), this.call(t, "decimals"), this.call(t, "total_supply"), this.call(t, "paused"),
      this.call(t, "version"), this.call(t, "onchain_id"), this.call(t, "owner"),
    ]);
    return {
      address: t, name: decodeByteArray(name), symbol: decodeByteArray(symbol), decimals: Number(BigInt(decimals[0])),
      totalSupply: toU256(supply[0], supply[1]), paused: BigInt(paused[0]) === 1n, version: decodeByteArray(version),
      onchainId: onchainId[0], owner: owner[0],
    };
  }

  async claimConfig() {
    const topicsRaw = await this.call(this.suite.claimTopicsRegistry, "get_claim_topics");
    const topics: bigint[] = [];
    for (let i = 0; i < Number(BigInt(topicsRaw[0])); i++) topics.push(toU256(topicsRaw[1 + 2 * i], topicsRaw[2 + 2 * i]));
    const issuers = (await this.call(this.suite.trustedIssuersRegistry, "get_trusted_issuers")).slice(1);
    const modules = (await this.call(this.suite.modularCompliance, "get_modules")).slice(1);
    return { requiredTopics: topics, trustedIssuers: issuers, modules };
  }

  async balanceOf(wallet: string): Promise<bigint> {
    const [low, high] = await this.call(this.suite.token, "balance_of", [wallet]);
    return toU256(low, high);
  }

  async isAgent(account: string): Promise<boolean> {
    return BigInt((await this.call(this.suite.token, "is_agent", [account]))[0]) === 1n;
  }

  async investor(wallet: string): Promise<InvestorStatus> {
    const ir = this.suite.identityRegistry;
    const [registered, verified, identity, country, balance, frozen, frozenTokens] = await Promise.all([
      this.call(ir, "contains", [wallet]), this.call(ir, "is_verified", [wallet]), this.call(ir, "identity", [wallet]),
      this.call(ir, "investor_country", [wallet]), this.balanceOf(wallet), this.call(this.suite.token, "is_frozen", [wallet]),
      this.call(this.suite.token, "get_frozen_tokens", [wallet]),
    ]);
    return {
      wallet, registered: BigInt(registered[0]) === 1n, verified: BigInt(verified[0]) === 1n, identity: identity[0],
      country: Number(BigInt(country[0])), balance, frozen: BigInt(frozen[0]) === 1n, frozenTokens: toU256(frozenTokens[0], frozenTokens[1]),
    };
  }

  /** Transfer events of the token since `fromBlock` (keys: selector, from, to; data: u256 value). */
  async transfers(fromBlock = 0) {
    const selector = hash.getSelectorFromName("Transfer");
    const out: { block: number; tx: string; from: string; to: string; value: bigint }[] = [];
    let token: string | undefined;
    do {
      const page = await this.provider.getEvents({
        address: this.suite.token, from_block: { block_number: fromBlock }, to_block: "latest", keys: [[selector]], chunk_size: 100,
        continuation_token: token,
      });
      for (const e of page.events) out.push({ block: e.block_number ?? 0, tx: e.transaction_hash, from: e.keys[1], to: e.keys[2], value: toU256(e.data[0], e.data[1]) });
      token = page.continuation_token;
    } while (token);
    return out;
  }

  // ------------------------------------------------------------------ holder actions

  transfer = (acc: Account, to: string, amount: bigint) => this.send(acc, this.tokenCall("transfer", [to, ...u256(amount)]));
  approve = (acc: Account, spender: string, amount: bigint) => this.send(acc, this.tokenCall("approve", [spender, ...u256(amount)]));
  transferFrom = (acc: Account, from: string, to: string, amount: bigint) => this.send(acc, this.tokenCall("transfer_from", [from, to, ...u256(amount)]));
  preflightTransfer = (acc: Account, to: string, amount: bigint) => this.preflight(acc, this.tokenCall("transfer", [to, ...u256(amount)]));

  // ------------------------------------------------------------------ token agent actions

  mintCall = (to: string, amount: bigint) => this.tokenCall("mint", [to, ...u256(amount)]);
  mint = (acc: Account, to: string, amount: bigint) => this.send(acc, this.mintCall(to, amount));
  burn = (acc: Account, from: string, amount: bigint) => this.send(acc, this.tokenCall("burn", [from, ...u256(amount)]));
  forcedTransfer = (acc: Account, from: string, to: string, amount: bigint) => this.send(acc, this.tokenCall("forced_transfer", [from, to, ...u256(amount)]));
  setFrozen = (acc: Account, wallet: string, frozen: boolean) => this.send(acc, this.tokenCall("set_address_frozen", [wallet, ...bool(frozen)]));
  freezePartial = (acc: Account, wallet: string, amount: bigint) => this.send(acc, this.tokenCall("freeze_partial_tokens", [wallet, ...u256(amount)]));
  unfreezePartial = (acc: Account, wallet: string, amount: bigint) => this.send(acc, this.tokenCall("unfreeze_partial_tokens", [wallet, ...u256(amount)]));
  pause = (acc: Account) => this.send(acc, this.tokenCall("pause", []));
  unpause = (acc: Account) => this.send(acc, this.tokenCall("unpause", []));
  /** Several agent operations atomically in one multicall transaction (native account abstraction). */
  batch = (acc: Account, calls: Call[]) => this.send(acc, calls);
  recover = (acc: Account, lost: string, newWallet: string, identity: string) => this.send(acc, this.tokenCall("recovery_address", [lost, newWallet, identity]));

  // ------------------------------------------------------------------ identity registry agent actions

  registerInvestor = (acc: Account, wallet: string, identity: string, country: number) => this.send(acc, this.irCall("register_identity", [wallet, identity, felt(country)]));
  updateCountry = (acc: Account, wallet: string, country: number) => this.send(acc, this.irCall("update_country", [wallet, felt(country)]));
  deleteInvestor = (acc: Account, wallet: string) => this.send(acc, this.irCall("delete_identity", [wallet]));

  // ------------------------------------------------------------------ ONCHAINID

  async identityOf(wallet: string): Promise<string> {
    if (!this.idFactory) throw new Error("idFactory address not configured");
    return (await this.call(this.idFactory, "get_identity", [wallet]))[0];
  }

  /** IdFactory owner deploys an ONCHAINID for `wallet` (management key = the wallet). Returns its address. */
  async createIdentity(factoryOwner: Account, wallet: string, salt: string): Promise<string> {
    if (!this.idFactory) throw new Error("idFactory address not configured");
    await this.send(factoryOwner, { contractAddress: this.idFactory, entrypoint: "create_identity", calldata: [wallet, ...byteArray(salt)] });
    return this.identityOf(wallet);
  }

  /** ClaimIssuer manager registers an Ethereum signing key as CLAIM key (purpose 3, ECDSA). */
  addClaimKey = (manager: Account, issuer: string, signerAddress: string) =>
    this.send(manager, { contractAddress: issuer, entrypoint: "add_key", calldata: [...u256(addressKey(signerAddress)), ...u256(KeyPurpose.CLAIM), ...u256(KEY_TYPE_ECDSA)] });

  /** Investor stores a signed claim on its ONCHAINID (validated on chain against the issuer). */
  addClaim = (investor: Account, identity: string, issuer: string, claim: SignedClaim) =>
    this.send(investor, {
      contractAddress: identity,
      entrypoint: "add_claim",
      calldata: [...u256(claim.topic), ...u256(CLAIM_SCHEME_ECDSA), issuer, ...byteArray(claim.signature), ...byteArray(claim.data), ...byteArray("")],
    });

  revokeClaim = (manager: Account, issuer: string, identity: string, topic: bigint) =>
    this.send(manager, { contractAddress: issuer, entrypoint: "revoke_claim", calldata: [...u256(claimId(issuer, topic)), identity] });

  async keyHasPurpose(identity: string, key: bigint, purpose: bigint): Promise<boolean> {
    return BigInt((await this.call(identity, "key_has_purpose", [...u256(key), ...u256(purpose)]))[0]) === 1n;
  }
}

