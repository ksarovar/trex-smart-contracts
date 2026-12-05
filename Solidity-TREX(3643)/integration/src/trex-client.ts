import { Contract, type ContractRunner, type ContractTransactionReceipt, type EventLog, type Signer } from "ethers";
import { abi } from "./abi.js";
import type { DeploymentRecord } from "./config.js";

/** Readable revert reason from an ethers v6 error ("Transfer not possible", "AgentRole: caller does not have the Agent role", ...). */
export function revertReason(e: unknown): string {
  const err = e as { reason?: string; shortMessage?: string; info?: { error?: { message?: string } }; message?: string };
  const nested = /reason string '([^']*)'/.exec(err.info?.error?.message ?? err.message ?? "")?.[1];
  return err.reason ?? nested ?? err.shortMessage ?? err.message ?? String(e);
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

export interface TransferPreflight {
  ok: boolean;
  reason?: string;
}

/**
 * Typed wrapper around one deployed T-REX suite (Token + registries + ModularCompliance).
 * Pass a provider for reads, a Signer for writes; `as(signer)` returns a copy bound to another signer.
 */
export class TrexClient {
  readonly token: Contract;
  readonly identityRegistry: Contract;
  readonly identityStorage: Contract;
  readonly claimTopics: Contract;
  readonly trustedIssuers: Contract;
  readonly compliance: Contract;

  constructor(readonly addresses: DeploymentRecord["contracts"], readonly runner: ContractRunner) {
    this.token = new Contract(addresses.token, abi("Token"), runner);
    this.identityRegistry = new Contract(addresses.identityRegistry, abi("IdentityRegistry"), runner);
    this.identityStorage = new Contract(addresses.identityRegistryStorage, abi("IdentityRegistryStorage"), runner);
    this.claimTopics = new Contract(addresses.claimTopicsRegistry, abi("ClaimTopicsRegistry"), runner);
    this.trustedIssuers = new Contract(addresses.trustedIssuersRegistry, abi("TrustedIssuersRegistry"), runner);
    this.compliance = new Contract(addresses.modularCompliance, abi("ModularCompliance"), runner);
  }

  as(signer: Signer): TrexClient {
    return new TrexClient(this.addresses, signer);
  }

  private async send(contract: Contract, method: string, ...args: unknown[]): Promise<ContractTransactionReceipt> {
    try {
      const tx = await contract.getFunction(method)(...args);
      const receipt = await tx.wait();
      if (!receipt || receipt.status !== 1) throw new Error(`${method} failed`);
      return receipt as ContractTransactionReceipt;
    } catch (e) {
      throw new Error(`${method}: ${revertReason(e)}`);
    }
  }

  // ------------------------------------------------------------------ reads

  async tokenInfo() {
    const t = this.token;
    const [name, symbol, decimals, totalSupply, paused, version, onchainId, owner] = await Promise.all([
      t.name(), t.symbol(), t.decimals(), t.totalSupply(), t.paused(), t.version(), t.onchainID(), t.owner(),
    ]);
    return { address: this.addresses.token, name, symbol, decimals: Number(decimals), totalSupply, paused, version, onchainId, owner };
  }

  async claimConfig() {
    const topics: bigint[] = await this.claimTopics.getClaimTopics();
    const issuers: string[] = await this.trustedIssuers.getTrustedIssuers();
    const issuerTopics = await Promise.all(issuers.map(async (i) => ({ issuer: i, topics: (await this.trustedIssuers.getTrustedIssuerClaimTopics(i)) as bigint[] })));
    return { requiredTopics: topics, trustedIssuers: issuerTopics, modules: (await this.compliance.getModules()) as string[] };
  }

  balanceOf(wallet: string): Promise<bigint> {
    return this.token.balanceOf(wallet);
  }

  isAgent(account: string): Promise<boolean> {
    return this.token.isAgent(account);
  }

  async investor(wallet: string): Promise<InvestorStatus> {
    const [registered, verified, identity, country, balance, frozen, frozenTokens] = await Promise.all([
      this.identityRegistry.contains(wallet), this.identityRegistry.isVerified(wallet), this.identityRegistry.identity(wallet),
      this.identityRegistry.investorCountry(wallet), this.token.balanceOf(wallet), this.token.isFrozen(wallet),
      this.token.getFrozenTokens(wallet),
    ]);
    return { wallet, registered, verified, identity, country: Number(country), balance, frozen, frozenTokens };
  }

  /** Simulates `transfer` from the bound signer: tells you whether (and why not) it would succeed, without sending. */
  async preflightTransfer(to: string, amount: bigint): Promise<TransferPreflight> {
    try {
      await this.token.transfer.staticCall(to, amount);
      return { ok: true };
    } catch (e) {
      return { ok: false, reason: revertReason(e) };
    }
  }

  /** Transfer events of the token (optionally for one wallet). */
  async transfers(fromBlock = 0, wallet?: string) {
    const events = (await this.token.queryFilter(this.token.filters.Transfer(), fromBlock)) as EventLog[];
    return events
      .map((e) => ({ block: e.blockNumber, tx: e.transactionHash, from: e.args[0] as string, to: e.args[1] as string, value: e.args[2] as bigint }))
      .filter((t) => !wallet || [t.from, t.to].some((a) => a.toLowerCase() === wallet.toLowerCase()));
  }

  /** Live subscription to transfers; returns an unsubscribe function. */
  onTransfer(listener: (from: string, to: string, value: bigint) => void): () => Promise<void> {
    const handler = (from: string, to: string, value: bigint) => listener(from, to, value);
    void this.token.on("Transfer", handler);
    return async () => {
      await this.token.off("Transfer", handler);
    };
  }

  // ------------------------------------------------------------------ holder actions

  transfer = (to: string, amount: bigint) => this.send(this.token, "transfer", to, amount);
  approve = (spender: string, amount: bigint) => this.send(this.token, "approve", spender, amount);
  transferFrom = (from: string, to: string, amount: bigint) => this.send(this.token, "transferFrom", from, to, amount);

  // ------------------------------------------------------------------ token agent actions

  mint = (to: string, amount: bigint) => this.send(this.token, "mint", to, amount);
  burn = (from: string, amount: bigint) => this.send(this.token, "burn", from, amount);
  batchMint = (to: string[], amounts: bigint[]) => this.send(this.token, "batchMint", to, amounts);
  forcedTransfer = (from: string, to: string, amount: bigint) => this.send(this.token, "forcedTransfer", from, to, amount);
  setFrozen = (wallet: string, frozen: boolean) => this.send(this.token, "setAddressFrozen", wallet, frozen);
  freezePartial = (wallet: string, amount: bigint) => this.send(this.token, "freezePartialTokens", wallet, amount);
  unfreezePartial = (wallet: string, amount: bigint) => this.send(this.token, "unfreezePartialTokens", wallet, amount);
  pause = () => this.send(this.token, "pause");
  unpause = () => this.send(this.token, "unpause");
  /** Lost wallet: `newWallet` must already be a MANAGEMENT key of `identity`. */
  recover = (lostWallet: string, newWallet: string, identity: string) => this.send(this.token, "recoveryAddress", lostWallet, newWallet, identity);

  // ------------------------------------------------------------------ identity registry agent actions

  registerInvestor = (wallet: string, identity: string, country: number) => this.send(this.identityRegistry, "registerIdentity", wallet, identity, country);
  updateCountry = (wallet: string, country: number) => this.send(this.identityRegistry, "updateCountry", wallet, country);
  updateIdentity = (wallet: string, identity: string) => this.send(this.identityRegistry, "updateIdentity", wallet, identity);
  deleteInvestor = (wallet: string) => this.send(this.identityRegistry, "deleteIdentity", wallet);
}
