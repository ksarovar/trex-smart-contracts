/** Typed helpers for one deployed T-REX suite (Token + IdentityRegistry + compliance) on Algorand. */
import type { AppClient } from "@algorandfoundation/algokit-utils/types/app-client";
import { type Signer, PythonTrex } from "./trex.js";

export interface InvestorStatus {
  wallet: string;
  registered: boolean;
  verified: boolean;
  identity: bigint;
  country: number;
  balance: bigint;
  frozen: boolean;
  frozenTokens: bigint;
}

export class TrexToken {
  readonly token: AppClient;

  constructor(readonly t: PythonTrex, tokenAppId: bigint) {
    this.token = t.client("Token", tokenAppId);
  }

  async registry(): Promise<AppClient> {
    return this.t.client("IdentityRegistry", await this.t.view<bigint>(this.token, "identity_registry"));
  }

  async compliance(): Promise<AppClient> {
    return this.t.client("ModularCompliance", await this.t.view<bigint>(this.token, "compliance"));
  }

  async info() {
    const v = <T>(m: string) => this.t.view<T>(this.token, m);
    return {
      appId: this.token.appId, asset: await v<bigint>("asset_id"), name: await v<string>("name"), symbol: await v<string>("symbol"),
      decimals: Number(await v<bigint>("decimals")), totalSupply: await v<bigint>("total_supply"), paused: await v<boolean>("paused"),
      version: await v<string>("version"), onchainId: await v<bigint>("onchain_id"), owner: await v<string>("owner"),
    };
  }

  async investor(wallet: string): Promise<InvestorStatus> {
    const ir = await this.registry();
    const [registered, verified, identity, country, balance, frozen, frozenTokens] = await Promise.all([
      this.t.view<boolean>(ir, "contains", [wallet]), this.t.view<boolean>(ir, "is_verified", [wallet]),
      this.t.view<bigint>(ir, "identity", [wallet]), this.t.view<bigint>(ir, "investor_country", [wallet]),
      this.t.view<bigint>(this.token, "balance_of", [wallet]), this.t.view<boolean>(this.token, "is_frozen", [wallet]),
      this.t.view<bigint>(this.token, "get_frozen_tokens", [wallet]),
    ]);
    return { wallet, registered, verified, identity, country: Number(country), balance, frozen, frozenTokens };
  }

  /** Would `transfer` succeed for `from`? Runs the call in simulate only. */
  async preflightTransfer(from: Signer, to: string, amount: bigint): Promise<{ ok: boolean; reason?: string }> {
    try {
      await this.t.view(this.token, "transfer", [to, amount], from);
      return { ok: true };
    } catch (e) {
      return { ok: false, reason: (e as Error).message };
    }
  }

  // holder
  transfer = (s: Signer, to: string, amount: bigint) => this.t.send(this.token, "transfer", [to, amount], s);
  approve = (s: Signer, spender: string, amount: bigint) => this.t.send(this.token, "approve", [spender, amount], s);
  transferFrom = (s: Signer, from: string, to: string, amount: bigint) => this.t.send(this.token, "transfer_from", [from, to, amount], s);
  // agent
  mint = (s: Signer, to: string, amount: bigint) => this.t.send(this.token, "mint", [to, amount], s);
  burn = (s: Signer, from: string, amount: bigint) => this.t.send(this.token, "burn", [from, amount], s);
  forcedTransfer = (s: Signer, from: string, to: string, amount: bigint) => this.t.send(this.token, "forced_transfer", [from, to, amount], s);
  setFrozen = (s: Signer, wallet: string, frozen: boolean) => this.t.send(this.token, "set_address_frozen", [wallet, frozen], s);
  freezePartial = (s: Signer, wallet: string, amount: bigint) => this.t.send(this.token, "freeze_partial_tokens", [wallet, amount], s);
  unfreezePartial = (s: Signer, wallet: string, amount: bigint) => this.t.send(this.token, "unfreeze_partial_tokens", [wallet, amount], s);
  pause = (s: Signer) => this.t.send(this.token, "pause", [], s);
  unpause = (s: Signer) => this.t.send(this.token, "unpause", [], s);
  recover = (s: Signer, lost: string, wallet: string, identity: bigint) => this.t.send(this.token, "recovery_address", [lost, wallet, identity], s);
  async registerInvestor(s: Signer, wallet: string, identity: bigint, country: number) {
    return this.t.send(await this.registry(), "register_identity", [wallet, identity, country], s);
  }
}
