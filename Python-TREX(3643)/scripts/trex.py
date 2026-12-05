"""Shared Python tooling (tests, deploy script, demo): algokit-utils wrappers for the Python-TREX contracts.

  * `Chain`: Algorand client + accounts + deploy / call helpers working from artifacts/*.arc56.json
  * heavy calls are sent as an atomic group [call, pad, pad, ...]: Algorand allows 8 resource references per
    transaction, and a T-REX transfer touches more (token, registries, identity, issuer, compliance, modules, boxes);
    the bare-NoOp pad calls pool extra references (and opcode budget) for the whole group
  * inner-transaction fees are covered by the caller (`cover_app_call_inner_transaction_fees`)
"""
import base64
import hashlib
import json
import re
from dataclasses import dataclass
from pathlib import Path

import logging
import os

import algokit_utils as au
from algokit_utils import AlgoAmount, AlgorandClient, AppClient, AppClientMethodCallParams, SendParams
from algosdk import encoding
from algosdk.box_reference import BoxReference
from algosdk.transaction import OnComplete, assign_group_id, wait_for_confirmation

logging.getLogger("algokit_utils").setLevel(logging.CRITICAL)  # failures are raised as TxError with the reason

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
KYC = 1
MIN_FEE = 1_000


def spec(name: str) -> str:
    return (ARTIFACTS / f"{name}.arc56.json").read_text()


def sha512_256(b: bytes) -> bytes:
    return hashlib.new("sha512_256", b).digest()


def program_digest(program: bytes) -> bytes:
    """Digest the implementation authorities publish: sha512_256 over the sha512_256 of each 4096-byte page."""
    pages = [program[i:i + 4096] for i in range(0, len(program), 4096)] or [b""]
    return sha512_256(b"".join(sha512_256(p) for p in pages))


def addr_int(address: str) -> int:
    """Algorand address -> 32-byte public key as an integer (the abi.encode word used by ONCHAINID)."""
    return int.from_bytes(encoding.decode_address(address), "big")


class TxError(Exception):
    """A rejected call; `str(e)` contains the contract's revert message."""


@dataclass
class Sent:
    value: object
    tx_id: str
    confirmation: dict


class Chain:
    def __init__(self, algorand: AlgorandClient | None = None):
        self.algorand = algorand or AlgorandClient.default_localnet()
        self.algorand.set_suggested_params_cache_timeout(0)
        self._dispenser = None
        self._programs: dict[str, tuple[bytes, bytes]] = {}
        self.names: dict[int, str] = {}  # app id -> contract name (for revert messages)
        self.funder = None  # account paying app funding; defaults to the LocalNet dispenser (tests, demos)
        self._note = b""
        self.coverage = None
        if os.environ.get("TREX_COVERAGE"):
            from coverage import Collector  # scripts/coverage.py
            self.coverage = COLLECTOR if COLLECTOR is not None else Collector()

    # ------------------------------------------------------------------ accounts

    @property
    def dispenser(self):
        if self._dispenser is None:
            self._dispenser = self.algorand.account.localnet_dispenser()
        return self._dispenser

    def account(self, algos: float = 100):
        a = self.algorand.account.random()
        self.fund(a.address, algos)
        return a

    def fund(self, address: str, algos: float) -> None:
        payer = self.funder or self.dispenser
        self.algorand.send.payment(au.PaymentParams(sender=payer.address, receiver=address,
                                                    amount=AlgoAmount.from_micro_algo(int(algos * 1_000_000))))

    def opt_in(self, account, asset_id: int) -> None:
        self.algorand.send.asset_opt_in(au.AssetOptInParams(sender=account.address, asset_id=asset_id))

    # ------------------------------------------------------------------ programs

    def program(self, name: str) -> tuple[bytes, bytes]:
        """(approval, clear) bytecode as algod compiles the artifacts' TEAL."""
        if name not in self._programs:
            approval = self.algorand.app.compile_teal((ARTIFACTS / f"{name}.approval.teal").read_text()).compiled_base64_to_bytes
            clear = self.algorand.app.compile_teal((ARTIFACTS / f"{name}.clear.teal").read_text()).compiled_base64_to_bytes
            self._programs[name] = (approval, clear)
        return self._programs[name]

    def digest(self, name: str) -> bytes:
        return program_digest(self.program(name)[0])

    # ------------------------------------------------------------------ apps

    def client(self, name: str, app_id: int, sender=None) -> AppClient:
        self.names[app_id] = name
        return self.algorand.client.get_app_client_by_id(app_spec=spec(name), app_id=app_id,
                                                         default_sender=sender.address if sender else None)

    def deploy(self, name: str, sender, args: list | None = None, fund: float = 0.0, bare: bool = False) -> AppClient:
        factory = self.algorand.client.get_app_factory(app_spec=spec(name), default_sender=sender.address)
        if bare:
            client, _ = factory.send.bare.create()
        else:
            client, _ = factory.send.create(au.AppFactoryCreateMethodCallParams(method="create", args=args or [],
                                                                               max_fee=AlgoAmount.from_micro_algo(50_000)),
                                            send_params=SendParams(cover_app_call_inner_transaction_fees=True))
        self.names[client.app_id] = name
        if fund:
            self.fund(client.app_address, fund)
        return client

    PAD_STEPS = (0, 3, 6, 10, 15)  # a group holds at most 16 transactions

    def call(self, client: AppClient, method: str, args: list | None = None, sender=None, pads: int | None = None,
             max_fee: int = 300_000, before: list | None = None) -> object:
        return self.send(client, method, args, sender, pads, max_fee, before).value

    def send(self, client: AppClient, method: str, args: list | None = None, sender=None, pads: int | None = None,
             max_fee: int = 300_000, before: list | None = None) -> Sent:
        """Send a method call. `pads=None`: start without pad calls and add more while the simulation reports
        exhausted opcode budget or resource references (simulations are free; only the final group is sent)."""
        if pads is not None:
            return self._send(client, method, args, sender, pads, max_fee, before)
        last: TxError | None = None
        for p in self.PAD_STEPS:
            if p + 1 + len(before or []) > 16:
                break
            for _attempt in range(2):  # a rejected send is re-simulated once (fresh state) before growing the group
                try:
                    return self._send(client, method, args, sender, p, max_fee, before)
                except TxError as e:
                    if not _needs_more_room(e.__cause__):
                        raise
                    last = e
                    if "TransactionPool" not in _chain_text(e.__cause__):
                        break
        raise last  # type: ignore[misc]

    def _group(self, client: AppClient, method: str, args: list | None, sender_addr: str, pads: int, main_fee: int,
               before: list | None = None):
        params = client.params.call(AppClientMethodCallParams(method=method, args=args or [], sender=sender_addr,
                                                              static_fee=AlgoAmount.from_micro_algo(main_fee), note=self._note))
        group = self.algorand.new_group()
        for b in before or []:
            group.add_payment(b) if isinstance(b, au.PaymentParams) else group.add_asset_transfer(b)
        group = group.add_app_call_method_call(params)
        for i in range(pads):
            group.add_app_call(au.AppCallParams(sender=sender_addr, app_id=client.app_id, on_complete=OnComplete.NoOpOC,
                                                note=f"pad{i}".encode(), static_fee=AlgoAmount.from_micro_algo(MIN_FEE)))
        return group

    def _send(self, client: AppClient, method: str, args: list | None, sender, pads: int, max_fee: int,
              before: list | None = None) -> Sent:
        """Simulate once (unnamed resources allowed) to learn the inner-transaction count and every resource touched,
        write the resource references onto the group's transactions, then sign and send with exact fees."""
        sender_addr = sender.address if sender else client._default_sender  # noqa: SLF001
        self._note = os.urandom(8)  # identical calls must never be the same transaction (same txid)
        try:
            nb = len(before or [])
            sim = self._group(client, method, args, sender_addr, pads, max_fee, before).simulate(
                allow_unnamed_resources=True, skip_signatures=True, allow_empty_signatures=True, **self._trace())
            self._record(sim.simulate_response)
            tg = sim.simulate_response["txn-groups"][0]
            inner = _count_inner(tg["txn-results"][nb]["txn-result"])
            built = self._group(client, method, args, sender_addr, pads, (1 + inner) * MIN_FEE, before).build()
            txns = [t.txn for t in built.transactions]
            apps = txns[nb:]
            refs = distribute(tg, client.app_id, len(apps), [list(t.accounts or []) for t in apps],
                              [list(t.foreign_apps or []) for t in apps], [list(t.foreign_assets or []) for t in apps])
            for t in txns:
                t.group = None
            for t, r in zip(apps, refs, strict=True):
                t.accounts, t.foreign_apps, t.foreign_assets = r["accounts"], r["apps"], r["assets"]
                t.boxes = [BoxReference(0 if app == client.app_id else r["apps"].index(app) + 1, name) for app, name in r["boxes"]]
                t.group = None
            assign_group_id(txns)
            signers: dict = {}
            for i, t in enumerate(built.transactions):
                signers.setdefault(id(t.signer), (t.signer, []))[1].append(i)
            signed: list = [None] * len(txns)
            for signer, idx in signers.values():
                for i, st in zip(idx, signer.sign_transactions(txns, idx), strict=True):
                    signed[i] = st
            algod = self.algorand.client.algod
            tx_id = algod.send_transactions(signed)
            conf = wait_for_confirmation(algod, txns[nb].get_txid(), 10)
        except Exception as e:  # noqa: BLE001
            raise TxError(self.reason(e)) from e
        ret = None
        m = built.method_calls.get(nb)
        logs = [base64.b64decode(x) for x in conf.get("logs", [])]
        if m is not None and m.returns.type != "void" and logs and logs[-1][:4] == bytes.fromhex("151f7c75"):
            ret = m.returns.type.decode(logs[-1][4:])
        return Sent(ret, tx_id, conf)

    def update_app(self, app_id: int, sender, approval: bytes, method: str, foreign_apps: list[int] | None = None,
                   boxes: list[bytes] | None = None) -> str:
        """Send an UpdateApplication call that installs `approval` (the contract's upgrade method checks the digest)."""
        from algosdk import abi, transaction

        algod = self.algorand.client.algod
        sp = algod.suggested_params()
        sp.flat_fee, sp.fee = True, 2 * MIN_FEE
        txn = transaction.ApplicationUpdateTxn(sender.address, sp, app_id, approval, bytes.fromhex("0b810143"),
                                               app_args=[abi.Method.from_signature(method).get_selector()],
                                               foreign_apps=foreign_apps or [],
                                               boxes=[(app_id, b) for b in (boxes or [])])
        try:
            tx_id = algod.send_transaction(txn.sign(sender.private_key))
            wait_for_confirmation(algod, tx_id, 10)
        except Exception as e:  # noqa: BLE001
            raise TxError(self.reason(e)) from e
        return tx_id

    def view(self, client: AppClient, method: str, args: list | None = None) -> object:
        """Read-only call through simulate (nothing is sent; unnamed resources and extra budget allowed)."""
        sender_addr = client._default_sender or self.dispenser.address  # noqa: SLF001
        try:
            res = self._group(client, method, args, sender_addr, 0, 300_000).simulate(
                allow_unnamed_resources=True, skip_signatures=True, allow_empty_signatures=True, extra_opcode_budget=320_000,
                **self._trace())
            self._record(res.simulate_response)
        except Exception as e:  # noqa: BLE001
            raise TxError(self.reason(e)) from e
        return res.returns[0].value if res.returns else None

    def _trace(self) -> dict:
        if self.coverage is None:
            return {}
        from algosdk.v2client.models import SimulateTraceConfig
        return {"exec_trace_config": SimulateTraceConfig(enable=True)}

    def _record(self, response: dict) -> None:
        if self.coverage is not None:
            self.coverage.record(response)

    def reason(self, e: Exception) -> str:
        """The contract's revert message: from the ARC-56 pc -> errorMessage map, else the TEAL comment, else raw."""
        text = _chain_text(e)
        if "dynamic cost budget exceeded" in text:
            return "dynamic cost budget exceeded (add app calls to the group for more opcode budget)"
        for app, pc in reversed(re.findall(r"app=(\d+), pc=(\d+)", text)):
            msg = error_message(self.names.get(int(app), ""), int(pc))
            if msg:
                return msg
        for line in text.splitlines():
            if "<-- Error" in line and "//" in line:
                return line.split("//", 1)[1].replace("<-- Error", "").strip()
        return text


COLLECTOR = None  # shared coverage collector (set by tests/conftest.py when TREX_COVERAGE=1)

_ROOM = ("dynamic cost budget exceeded", "unavailable", "too many", "invalid Account reference", "invalid App reference",
         "invalid Box reference", "box read budget", "box write budget", "resource", "not available",
         "reference limit", "references exceed")


def _chain_text(e: BaseException | None) -> str:
    """Text of an exception and everything it was raised from (algokit wraps the node's error)."""
    parts, seen = [], set()
    while e is not None and id(e) not in seen:
        seen.add(id(e))
        parts.append(str(e))
        e = e.__cause__ or e.__context__
    return "\n".join(parts)


def _needs_more_room(e: BaseException | None) -> bool:
    text = _chain_text(e)
    return any(k in text for k in _ROOM)


MAX_REFS, MAX_ACCOUNTS = 8, 4


def distribute(sim_group: dict, called_app: int, n_txns: int, accounts0: list | None = None, apps0: list | None = None,
               assets0: list | None = None) -> list[dict]:
    """Place the resources a simulation reported as unnamed onto `n_txns` app calls (all calling `called_app`),
    following the AVM limits: 8 references per transaction (accounts + apps + assets + boxes), at most 4 accounts,
    an asset holding needs its account and asset in the same transaction, a box needs its app in the same
    transaction. Raises if the group is too small (callers then add pad calls)."""
    res: dict = {"accounts": set(), "apps": set(), "assets": set(), "boxes": [], "holdings": [], "locals": [], "extra": 0}
    found = [sim_group.get("unnamed-resources-accessed") or {}] + [
        r.get("unnamed-resources-accessed") or {} for r in sim_group.get("txn-results", [])]
    for u in found:
        res["accounts"] |= set(u.get("accounts", []))
        res["apps"] |= set(u.get("apps", []))
        res["assets"] |= set(u.get("assets", []))
        res["boxes"] += [(b["app"], base64.b64decode(b.get("name", ""))) for b in u.get("boxes", [])]
        res["holdings"] += [(h["account"], h["asset"]) for h in u.get("asset-holdings", [])]
        res["locals"] += [(lc["account"], lc["app"]) for lc in u.get("app-locals", [])]
        res["extra"] += u.get("extra-box-refs", 0)
    slots = [{"accounts": list((accounts0 or [[]] * n_txns)[i]), "apps": list((apps0 or [[]] * n_txns)[i]),
              "assets": list((assets0 or [[]] * n_txns)[i]), "boxes": []} for i in range(n_txns)]
    total = lambda t: len(t["accounts"]) + len(t["apps"]) + len(t["assets"]) + len(t["boxes"])  # noqa: E731
    placed = lambda kind, v: any(v in t[kind] for t in slots)  # noqa: E731

    def put_pair(kind2: str, acct: str, other: int) -> None:
        for t in slots:
            need = (acct not in t["accounts"]) + (other not in t[kind2])
            if total(t) + need <= MAX_REFS and len(t["accounts"]) + (acct not in t["accounts"]) <= MAX_ACCOUNTS:
                if acct not in t["accounts"]:
                    t["accounts"].append(acct)
                if other not in t[kind2]:
                    t[kind2].append(other)
                return
        raise RuntimeError("reference limit: no room for a holding / local pair")

    for acct, asset in dict.fromkeys(res["holdings"]):
        put_pair("assets", acct, asset)
    for acct, app in dict.fromkeys(res["locals"]):
        if app != called_app:
            put_pair("apps", acct, app)
    for box_app, name in dict.fromkeys(res["boxes"]):
        for t in sorted(slots, key=lambda t: box_app not in t["apps"] and box_app != called_app):
            need = 0 if (box_app == called_app or box_app in t["apps"]) else 1
            if total(t) + 1 + need <= MAX_REFS:
                if need:
                    t["apps"].append(box_app)
                t["boxes"].append((box_app, name))
                break
        else:
            raise RuntimeError("reference limit: no room for a box")
    for _ in range(res["extra"]):
        t = next((t for t in slots if total(t) < MAX_REFS), None)
        if t is None:
            raise RuntimeError("reference limit: no room for box I/O budget")
        t["boxes"].append((called_app, b""))
    for kind, values, cap in (("accounts", res["accounts"], MAX_ACCOUNTS), ("assets", res["assets"], MAX_REFS),
                              ("apps", res["apps"] - {called_app}, MAX_REFS)):
        for v in sorted(values, key=str):
            if placed(kind, v):
                continue
            t = next((t for t in slots if total(t) < MAX_REFS and len(t[kind]) < cap), None)
            if t is None:
                raise RuntimeError("reference limit: no room")
            t[kind].append(v)
    return slots


def _count_inner(txn_result: dict) -> int:
    inner = txn_result.get("inner-txns", []) or []
    return len(inner) + sum(_count_inner(i) for i in inner)


_ERRORS: dict[str, dict[int, str]] = {}


def error_message(name: str, pc: int) -> str | None:
    if not name or not (ARTIFACTS / f"{name}.arc56.json").exists():
        return None
    if name not in _ERRORS:
        info = json.loads(spec(name)).get("sourceInfo", {}).get("approval", {}).get("sourceInfo", [])
        _ERRORS[name] = {p: i["errorMessage"] for i in info if i.get("errorMessage") for p in i.get("pc", [])}
    return _ERRORS[name].get(pc)


# ---------------------------------------------------------------------------------------------- infrastructure

VERSION_4_1_3 = (4, 1, 3)
SUITE_KINDS = {"TOKEN": "Token", "CTR": "ClaimTopicsRegistry", "IR": "IdentityRegistry", "IRS": "IdentityRegistryStorage",
               "TIR": "TrustedIssuersRegistry", "MC": "ModularCompliance"}
CHUNK = 1800  # bytes per upload call (application args are limited to 2 KB per transaction)


def schema(name: str) -> tuple[int, int]:
    g = json.loads(spec(name))["state"]["schema"]["global"]
    return g["ints"], g["bytes"]


def trex_contracts(chain: "Chain", names: dict[str, str] | None = None) -> list[bytes]:
    """TREXContracts tuple (digests) in ABI order: token, ctr, ir, irs, tir, mc."""
    n = {**SUITE_KINDS, **(names or {})}
    return [chain.digest(n[k]) for k in ("TOKEN", "CTR", "IR", "IRS", "TIR", "MC")]


def upload_suite_programs(chain: "Chain", factory, owner, names: dict[str, str] | None = None) -> None:
    """Upload + seal the six suite programs into the TREXFactory (skips programs already sealed)."""
    for kind, name in {**SUITE_KINDS, **(names or {})}.items():
        program = chain.program(name)[0]
        digest = program_digest(program)
        if chain.view(factory, "is_program_sealed", [digest]):
            continue
        uints, nbytes = schema(name)
        for off in range(0, len(program), CHUNK):
            chain.call(factory, "upload_program", [digest, off, program[off:off + CHUNK], len(program), uints, nbytes], owner)
        chain.call(factory, "seal_program", [digest], owner)


def upload_identity_program(chain: "Chain", id_factory, owner, name: str = "Identity") -> None:
    program = chain.program(name)[0]
    for off in range(0, len(program), CHUNK):
        chain.call(id_factory, "upload_identity_program", [off, program[off:off + CHUNK], len(program)], owner)
    chain.call(id_factory, "seal_identity_program", [], owner)


@dataclass
class Infrastructure:
    oid_ia: AppClient
    id_factory: AppClient
    ia: AppClient
    factory: AppClient
    ia_factory: AppClient


def deploy_trex_infrastructure(chain: "Chain", owner, factory_funding: float = 20, id_factory_funding: float = 10) -> Infrastructure:
    """ONCHAINID IA -> IdFactory (+ Identity program) -> reference TREX IA (+ version 4.1.3) -> TREXFactory (+ six
    programs) -> IAFactory, and the wiring between them. `owner` deploys and owns everything."""
    oid_ia = chain.deploy("ImplementationAuthority", owner, [chain.digest("Identity"), owner.address], fund=0.2)
    id_factory = chain.deploy("IdFactory", owner, [oid_ia.app_id, owner.address], fund=id_factory_funding)
    upload_identity_program(chain, id_factory, owner)
    ia = chain.deploy("TREXImplementationAuthority", owner, [True, 0, 0, owner.address], fund=0.5)
    chain.call(ia, "add_and_use_trex_version", [list(VERSION_4_1_3), trex_contracts(chain)], owner)
    factory = chain.deploy("TREXFactory", owner, [ia.app_id, id_factory.app_id, owner.address], fund=factory_funding)
    upload_suite_programs(chain, factory, owner)
    chain.call(ia, "set_trex_factory", [factory.app_id], owner)
    ia_factory = chain.deploy("IAFactory", owner, [factory.app_id], fund=2)
    chain.call(ia, "set_ia_factory", [ia_factory.app_id], owner)
    chain.call(id_factory, "add_token_factory", [factory.app_address], owner)
    return Infrastructure(oid_ia, id_factory, ia, factory, ia_factory)


def token_details(owner: str, name: str = "Factory Token", symbol: str = "FTK", decimals: int = 0, irs: int = 0, onchain_id: int = 0,
                  ir_agents: list | None = None, token_agents: list | None = None, modules: list | None = None,
                  settings: list | None = None) -> list:
    return [owner, name, symbol, decimals, irs, onchain_id, ir_agents or [], token_agents or [], modules or [], settings or []]


def claim_details(topics: list | None = None, issuers: list | None = None, issuer_claims: list | None = None) -> list:
    return [topics or [], issuers or [], issuer_claims or []]
