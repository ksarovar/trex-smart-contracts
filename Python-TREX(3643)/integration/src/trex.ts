/**
 * Client toolkit for the Python-TREX applications (TypeScript port of ../scripts/trex.py).
 *
 * Every call goes out as an atomic group [method call, pad, pad, ...]: Algorand allows 8 resource references per
 * transaction and a T-REX transfer touches ~20 (apps, the ASA, holdings, boxes). `send()`:
 *   1. simulates the group (unnamed resources allowed) to learn the inner-transaction count and the resources touched,
 *   2. places the references on the group's transactions (AVM rules: 8 per txn, <= 4 accounts, a holding needs its
 *      account + asset in the same txn, a box needs its app in the same txn),
 *   3. sends with exact fees: call = (1 + inner) x min fee, pads = min fee.
 * Pads are bare NoOp calls every Python-TREX contract accepts; they also add opcode budget (700 each).
 */
import fs from "node:fs";
import path from "node:path";
import { AlgorandClient, microAlgo } from "@algorandfoundation/algokit-utils";
import type { AppClient } from "@algorandfoundation/algokit-utils/types/app-client";
import type { TransactionSignerAccount } from "@algorandfoundation/algokit-utils/types/account";
import algosdk from "algosdk";
import { getBytes, keccak256 } from "ethers";

export type Signer = { addr: algosdk.Address; signer: algosdk.TransactionSigner } & Partial<TransactionSignerAccount>;
const MIN_FEE = 1000n;
const PAD_STEPS = [0, 3, 6, 10, 15];
const ROOM = ["dynamic cost budget exceeded", "unavailable", "too many", "invalid Account reference", "invalid App reference",
  "invalid Box reference", "box read budget", "box write budget", "resource", "reference limit", "references exceed"];

export class TxError extends Error {}

interface Refs { accounts: string[]; apps: bigint[]; assets: bigint[]; boxes: { appId: bigint; name: Uint8Array }[] }

export class PythonTrex {
  private specs = new Map<string, string>();
  private names = new Map<bigint, string>();
  private errors = new Map<string, Map<number, string>>();

  /** Funded address simulations are run as (signatures are skipped, but simulated fees must be affordable). */
  reader = "";

  constructor(readonly algorand: AlgorandClient, readonly artifacts: string) {}

  spec(name: string): string {
    if (!this.specs.has(name)) this.specs.set(name, fs.readFileSync(path.join(this.artifacts, `${name}.arc56.json`), "utf8"));
    return this.specs.get(name)!;
  }

  client(name: string, appId: bigint, sender?: Signer): AppClient {
    this.names.set(appId, name);
    return this.algorand.client.getAppClientById({ appSpec: this.spec(name), appId, defaultSender: sender?.addr });
  }

  async deploy(name: string, sender: Signer, args: unknown[] | null, fundAlgo = 0): Promise<AppClient> {
    const factory = this.algorand.client.getAppFactory({ appSpec: this.spec(name), defaultSender: sender.addr });
    const { appClient } = args === null
      ? await factory.send.bare.create()
      : await factory.send.create({ method: "create", args: args as never[] });
    this.names.set(appClient.appId, name);
    if (fundAlgo) await this.algorand.send.payment({ sender: sender.addr, receiver: appClient.appAddress, amount: microAlgo(BigInt(Math.round(fundAlgo * 1e6))) });
    return appClient;
  }

  // ------------------------------------------------------------------ reads

  /** Read-only call through simulate: free, nothing is sent. */
  async view<T = unknown>(app: AppClient, method: string, args: unknown[] = [], as?: Signer): Promise<T> {
    const sender = as?.addr.toString() ?? this.reader;
    const group = await this.group(app, method, args, sender, 0, 300_000n, []);
    try {
      const res = await group.simulate({ allowUnnamedResources: true, skipSignatures: true, extraOpcodeBudget: 320_000 });
      return res.returns?.[0]?.returnValue as T;
    } catch (e) {
      throw new TxError(this.reason(e));
    }
  }

  // ------------------------------------------------------------------ writes

  async send<T = unknown>(app: AppClient, method: string, args: unknown[], sender: Signer, opts: { before?: algosdk.Transaction[] } = {}): Promise<T> {
    let last: unknown;
    for (const pads of PAD_STEPS) {
      try {
        return await this.sendWith<T>(app, method, args, sender, pads, opts.before ?? []);
      } catch (e) {
        if (!ROOM.some((k) => String((e as Error).message ?? e).includes(k))) throw e;
        last = e;
      }
    }
    throw last;
  }

  private async group(app: AppClient, method: string, args: unknown[], sender: string, pads: number, fee: bigint, before: algosdk.Transaction[],
                      refs?: Refs[]) {
    const r = (i: number) => (refs ? {
      accountReferences: refs[i].accounts, appReferences: refs[i].apps, assetReferences: refs[i].assets, boxReferences: refs[i].boxes,
    } : {});
    const group = this.algorand.newGroup();
    for (const t of before) group.addTransaction(t);
    // unique note: two identical calls must never be the same transaction (same txid within the validity window)
    group.addAppCallMethodCall(await app.params.call({ method, args: args as never[], sender, staticFee: microAlgo(fee), note: this.nonce, ...r(0) }));
    for (let i = 0; i < pads; i++) {
      group.addAppCall({ sender, appId: app.appId, onComplete: algosdk.OnApplicationComplete.NoOpOC, note: `pad${i}`, staticFee: microAlgo(MIN_FEE), ...r(i + 1) });
    }
    return group;
  }

  private nonce = "";

  private async sendWith<T>(app: AppClient, method: string, args: unknown[], sender: Signer, pads: number, before: algosdk.Transaction[]): Promise<T> {
    const addr = sender.addr.toString();
    this.nonce = `trex:${Date.now()}:${Math.random().toString(36).slice(2, 10)}`;
    try {
      const sim = await (await this.group(app, method, args, addr, pads, 300_000n, before))
        .simulate({ allowUnnamedResources: true, skipSignatures: true });
      const tg = sim.simulateResponse.txnGroups[0];
      if (tg.failureMessage) throw new Error(tg.failureMessage);
      const inner = countInner(tg.txnResults[before.length].txnResult);
      const refs = distribute(tg, app.appId, pads + 1);
      const res = await (await this.group(app, method, args, addr, pads, (1n + BigInt(inner)) * MIN_FEE, before, refs))
        .send({ populateAppCallResources: false, coverAppCallInnerTransactionFees: false });
      return res.returns?.[0]?.returnValue as T;
    } catch (e) {
      throw new TxError(this.reason(e));
    }
  }

  // ------------------------------------------------------------------ errors

  /** The contract's revert message (ARC-56 pc -> errorMessage), else the node's message. */
  reason(e: unknown): string {
    const text = String((e as Error)?.message ?? e);
    if (text.includes("dynamic cost budget exceeded")) return "dynamic cost budget exceeded";
    const runtime = /Runtime error when executing \S+ \(appId: \d+\) in transaction \w+: ([^\n]+)/.exec(text);
    if (runtime) return runtime[1].trim();
    const hits = [...text.matchAll(/app=(\d+), pc=(\d+)/g)].reverse();
    for (const [, app, pc] of hits) {
      const name = this.names.get(BigInt(app));
      if (!name) continue;
      if (!this.errors.has(name)) {
        const info = JSON.parse(this.spec(name)).sourceInfo?.approval?.sourceInfo ?? [];
        this.errors.set(name, new Map(info.filter((i: { errorMessage?: string }) => i.errorMessage)
          .flatMap((i: { pc: number[]; errorMessage: string }) => i.pc.map((p) => [p, i.errorMessage] as [number, string]))));
      }
      const msg = this.errors.get(name)!.get(Number(pc));
      if (msg) return msg;
    }
    return text.split("\n")[0].slice(0, 300);
  }
}

function countInner(r: algosdk.modelsv2.PendingTransactionResponse): number {
  const inner = r.innerTxns ?? [];
  return inner.length + inner.reduce((n, i) => n + countInner(i), 0);
}

/** Place unnamed resources on `n` app calls (all calling `called`) following the AVM reference rules. */
export function distribute(tg: algosdk.modelsv2.SimulateTransactionGroupResult, called: bigint, n: number): Refs[] {
  const all = [tg.unnamedResourcesAccessed, ...tg.txnResults.map((r) => r.unnamedResourcesAccessed)].filter(Boolean) as algosdk.modelsv2.SimulateUnnamedResourcesAccessed[];
  const accounts = new Set<string>(); const apps = new Set<bigint>(); const assets = new Set<bigint>();
  const boxes = new Map<string, { appId: bigint; name: Uint8Array }>(); const holdings = new Map<string, [string, bigint]>();
  let extra = 0;
  for (const u of all) {
    u.accounts?.forEach((a) => accounts.add(a.toString()));
    u.apps?.forEach((a) => apps.add(BigInt(a)));
    u.assets?.forEach((a) => assets.add(BigInt(a)));
    u.boxes?.forEach((b) => boxes.set(`${b.app}:${Buffer.from(b.name).toString("hex")}`, { appId: BigInt(b.app), name: b.name }));
    u.assetHoldings?.forEach((h) => holdings.set(`${h.account}:${h.asset}`, [h.account.toString(), BigInt(h.asset)]));
    extra += Number(u.extraBoxRefs ?? 0);
  }
  const slots: Refs[] = Array.from({ length: n }, () => ({ accounts: [], apps: [], assets: [], boxes: [] }));
  const total = (t: Refs) => t.accounts.length + t.apps.length + t.assets.length + t.boxes.length;
  const placed = (k: "accounts" | "apps" | "assets", v: string | bigint) => slots.some((t) => (t[k] as (string | bigint)[]).includes(v));
  for (const [acct, asset] of holdings.values()) {
    const t = slots.find((s) => total(s) + (s.accounts.includes(acct) ? 0 : 1) + (s.assets.includes(asset) ? 0 : 1) <= 8
      && s.accounts.length + (s.accounts.includes(acct) ? 0 : 1) <= 4);
    if (!t) throw new TxError("reference limit: holding");
    if (!t.accounts.includes(acct)) t.accounts.push(acct);
    if (!t.assets.includes(asset)) t.assets.push(asset);
  }
  for (const b of boxes.values()) {
    const own = b.appId === called;
    const t = slots.find((s) => (own || s.apps.includes(b.appId)) && total(s) < 8) ?? slots.find((s) => total(s) + (own ? 1 : 2) <= 8);
    if (!t) throw new TxError("reference limit: box");
    if (!own && !t.apps.includes(b.appId)) t.apps.push(b.appId);
    t.boxes.push({ appId: own ? 0n : b.appId, name: b.name });
  }
  for (let i = 0; i < extra; i++) {
    const t = slots.find((s) => total(s) < 8);
    if (!t) throw new TxError("reference limit: box budget");
    t.boxes.push({ appId: 0n, name: new Uint8Array() });
  }
  for (const a of accounts) if (!placed("accounts", a)) {
    const t = slots.find((s) => total(s) < 8 && s.accounts.length < 4);
    if (!t) throw new TxError("reference limit: account");
    t.accounts.push(a);
  }
  for (const a of assets) if (!placed("assets", a)) {
    const t = slots.find((s) => total(s) < 8);
    if (!t) throw new TxError("reference limit: asset");
    t.assets.push(a);
  }
  for (const a of apps) if (a !== called && !placed("apps", a)) {
    const t = slots.find((s) => total(s) < 8);
    if (!t) throw new TxError("reference limit: app");
    t.apps.push(a);
  }
  return slots;
}

/** 32-byte public key of an Algorand address (the abi.encode word ONCHAINID hashes). */
export const publicKey = (address: string): Uint8Array => algosdk.Address.fromString(address).publicKey;

/** ONCHAINID key of an Algorand address: keccak256(abi.encode(32-byte public key)). */
export const accountKey = (address: string): Uint8Array => getBytes(keccak256(publicKey(address)));
