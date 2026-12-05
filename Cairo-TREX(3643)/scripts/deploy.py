#!/usr/bin/env python3
"""
Deploy the T-REX (ERC-3643 v4.1.3) + ONCHAINID (v2.2.1) Cairo contracts to Starknet (devnet, sepolia or mainnet).

Requirements: Python 3.9+ (standard library only), Scarb 2.18 and Starknet Foundry 0.64 (`sncast` on PATH or SNCAST_BIN),
and an sncast account (accounts file or keystore) funded with STRK for fees.

Steps (each one is recorded in deployments/<network>.json, so an interrupted run resumes where it stopped)
  1. safety checks       network / chain id, config placeholders, final owner, typed confirmation
  2. declare classes     Token, IR, IRS, CTR, TIR, ModularCompliance, TREX IA, IAFactory, TREXFactory, TREXGateway,
                         Identity, ClaimIssuer, ONCHAINID IA, IdFactory, Gateway (+ optional extra classes)
  3. infrastructure      ONCHAINID IA -> IdFactory -> TREX IA (+ version 4.1.3) -> TREXFactory -> IAFactory, wiring
  4. optional suite      TREXFactory.deploy_trex_suite from the config (token, agents, claim topics, trusted issuers)
  5. optional gateways   TREXGateway (factory ownership moves to it), ONCHAINID Gateway (IdFactory ownership moves to it)
  6. ownership handoff   every infrastructure contract to the configured owner (a multisig account on mainnet)
  7. post-deployment checks

Examples
  python3 scripts/deploy.py --network devnet  --url http://127.0.0.1:5050 --accounts-file acc.json --account dev0
  python3 scripts/deploy.py --network sepolia --url $STARKNET_RPC --account deployer --config deploy-config/sepolia.json --confirm
  CONFIRM_DEPLOYMENT=mainnet-SN_MAIN python3 scripts/deploy.py --network mainnet --url $STARKNET_RPC \
      --keystore ~/.starkli/keystore.json --account ~/.starkli/account.json --config deploy-config/mainnet.json

Nothing is sent to sepolia / mainnet without --confirm (or CONFIRM_DEPLOYMENT=<network>-<chainId>); mainnet also asks
for a typed confirmation. Private keys never pass through this script: sncast signs with the chosen account.
`--plan` prints what would be done and exits.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from eth_ref import array, boolean, byte_array, felt, u256  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
SNCAST = os.environ.get("SNCAST_BIN", "sncast")
CHAIN_IDS = {"sepolia": "SN_SEPOLIA", "mainnet": "SN_MAIN"}  # devnet: whatever the local node reports
ADDR_RE = re.compile(r"^0x[0-9a-fA-F]{1,64}$")
VERSION = (4, 1, 3)

CORE_CLASSES = [
    "Token", "ClaimTopicsRegistry", "IdentityRegistry", "IdentityRegistryStorage", "TrustedIssuersRegistry",
    "ModularCompliance", "TREXImplementationAuthority", "IAFactory", "TREXFactory", "TREXGateway",
    "Identity", "ClaimIssuer", "ImplementationAuthority", "IdFactory", "Gateway",
]
OPTIONAL_CLASSES = [
    "ExampleMaxHoldersModule", "Verifier", "DefaultCompliance", "CountryRestrictionsCompliance",
    "CountryWhitelistingCompliance", "MaxBalanceCompliance", "SupplyLimitCompliance", "ApproveTransferCompliance",
    "DayMonthLimitsCompliance", "ExchangeMonthlyLimitsCompliance",
]
TEST_ONLY_CLASSES = ["UpgradeProbe", "TestModule"]


class DeployError(Exception):
    pass


# ------------------------------------------------------------------ sncast / RPC

class Starknet:
    def __init__(self, args):
        self.url = args.url
        self.account_args = []
        if args.keystore:
            self.account_args += ["--keystore", args.keystore]
        if args.accounts_file:
            self.account_args += ["--accounts-file", args.accounts_file]
        if args.account:
            self.account_args += ["--account", args.account]
        self.verbose = args.verbose

    def _run(self, cmd, signed):
        full = [SNCAST, *(self.account_args if signed else []), "--json", *cmd, "--url", self.url]
        if self.verbose:
            print("   $", " ".join(full))
        proc = subprocess.run(full, cwd=ROOT, capture_output=True, text=True)
        last = {}
        for line in proc.stdout.splitlines():
            line = line.strip()
            if line.startswith("{"):
                try:
                    obj = json.loads(line)
                except json.JSONDecodeError:
                    continue
                if "command" in obj:  # the response line (skip build / progress lines)
                    last = obj
        if self.verbose:
            print("   ->", last or proc.stdout.strip()[-300:])
        if proc.returncode != 0 or last.get("type") == "error" or "error" in last or not last:
            raise DeployError(f"sncast {cmd[0]} failed: {last.get('error') or proc.stderr.strip() or proc.stdout.strip()}")
        return last

    def rpc(self, method, params):
        body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params}).encode()
        req = urllib.request.Request(self.url, data=body, headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.loads(r.read())

    def chain_id(self):
        res = self.rpc("starknet_chainId", [])["result"]
        return bytes.fromhex(res[2:].rjust(len(res[2:]) + len(res[2:]) % 2, "0")).decode()

    def is_declared(self, class_hash):
        return "result" in self.rpc("starknet_getClass", {"block_id": "latest", "class_hash": class_hash})

    def is_deployed(self, address):
        return "result" in self.rpc("starknet_getClassHashAt", {"block_id": "latest", "contract_address": address})

    def class_hash(self, name):
        proc = subprocess.run([SNCAST, "--json", "utils", "class-hash", "--contract-name", name], cwd=ROOT,
                              capture_output=True, text=True)
        for line in proc.stdout.splitlines():
            if '"class_hash"' in line:
                return json.loads(line)["class_hash"]
        raise DeployError(f"cannot compute class hash of {name}: {proc.stderr.strip()}")

    def declare(self, name):
        try:
            return self._run(["declare", "--contract-name", name], True)["class_hash"]
        except DeployError as e:
            m = re.search(r"class hash (0x[0-9a-fA-F]+) is already declared", str(e))
            if m:
                return m.group(1)
            raise

    def deploy(self, class_hash, calldata, salt=None):
        cmd = ["deploy", "--class-hash", class_hash]
        if calldata:
            cmd += ["--constructor-calldata", *calldata]
        if salt is not None:
            cmd += ["--salt", hex(salt)]
        return self._run(cmd, True)["contract_address"]

    def invoke(self, address, fn, calldata=()):
        cmd = ["invoke", "--contract-address", address, "--function", fn]
        if calldata:
            cmd += ["--calldata", *calldata]
        return self._run(cmd, True)["transaction_hash"]

    def call(self, address, fn, calldata=()):
        cmd = ["call", "--contract-address", address, "--function", fn]
        if calldata:
            cmd += ["--calldata", *calldata]
        return self._run(cmd, False)["response_raw"]


# ------------------------------------------------------------------ config

def load_config(path, network):
    if not path:
        return {}
    cfg = json.loads(Path(path).read_text())
    if cfg.get("network") not in (None, network):
        raise DeployError(f"config is for network {cfg.get('network')!r}, not {network!r}")
    return cfg


def check_address(label, value, allow_zero=False):
    if not isinstance(value, str) or not ADDR_RE.match(value):
        raise DeployError(f"{label}: not an address: {value!r}")
    if int(value, 16) == 0 and not allow_zero:
        raise DeployError(f"{label}: placeholder 0x0 must be replaced")


def validate_config(cfg, network, deployer):
    if network == "mainnet" and not cfg:
        raise DeployError("mainnet: --config is required (it must name the final owner, a multisig account)")
    if not cfg:
        return
    if "owner" in cfg:
        check_address("owner", cfg["owner"])
    suite = cfg.get("suite")
    if suite:
        for k in ("salt", "name", "symbol"):
            if not suite.get(k):
                raise DeployError(f"suite.{k} is required")
        if not 0 <= int(suite.get("decimals", 0)) <= 18:
            raise DeployError("suite.decimals must be 0..18")
        check_address("suite.tokenOwner", suite.get("tokenOwner", "0x0"))
        for i, a in enumerate(suite.get("tokenAgents", []) + suite.get("irAgents", [])):
            check_address(f"suite agent #{i}", a)
        if len(suite.get("tokenAgents", [])) > 5 or len(suite.get("irAgents", [])) > 5:
            raise DeployError("max 5 token agents and 5 IR agents at deployment")
        if len(suite.get("claimTopics", [])) > 5 or len(suite.get("trustedIssuers", [])) > 5:
            raise DeployError("max 5 claim topics and 5 trusted issuers at deployment")
        for i, iss in enumerate(suite.get("trustedIssuers", [])):
            check_address(f"suite.trustedIssuers[{i}].address", iss.get("address"))
            if not iss.get("claimTopics"):
                raise DeployError(f"suite.trustedIssuers[{i}].claimTopics must not be empty")
        for k in ("identityStorage", "tokenOnchainId"):
            check_address(f"suite.{k}", suite.get(k, "0x0"), allow_zero=True)
    if network == "mainnet":
        if not cfg.get("owner"):
            raise DeployError("mainnet: config.owner (the final owner, a multisig account) is required")
        if int(cfg["owner"], 16) == int(deployer or "0x0", 16):
            raise DeployError("mainnet: config.owner must not be the deployer account (use a multisig)")
    for name in cfg.get("extraClasses", []):
        if name in TEST_ONLY_CLASSES and network != "devnet":
            raise DeployError(f"{name} is a test-only class and is never declared outside devnet")
        if name not in OPTIONAL_CLASSES + TEST_ONLY_CLASSES:
            raise DeployError(f"unknown extra class {name}")


# ------------------------------------------------------------------ state

class State:
    def __init__(self, network):
        self.path = ROOT / "deployments" / f"{network}.json"
        self.data = json.loads(self.path.read_text()) if self.path.exists() else {"network": network, "classes": {}, "contracts": {}, "steps": []}

    def save(self):
        self.path.parent.mkdir(exist_ok=True)
        self.data["updatedAt"] = datetime.now(timezone.utc).isoformat()
        self.path.write_text(json.dumps(self.data, indent=2) + "\n")

    def done(self, step):
        return step in self.data["steps"]

    def mark(self, step):
        self.data["steps"].append(step)
        self.save()


# ------------------------------------------------------------------ steps

def step(state, name, fn):
    if state.done(name):
        print(f" = {name} (already done)")
        return
    print(f" > {name}")
    fn()
    state.mark(name)


def declare_all(sn, state, names):
    for name in names:
        def run(name=name):
            ch = sn.class_hash(name)
            if sn.is_declared(ch):
                print(f"   {name}: already declared {ch}")
            else:
                ch = sn.declare(name)
                print(f"   {name}: declared {ch}")
            state.data["classes"][name] = ch
            state.save()
        step(state, f"declare:{name}", run)


def deploy_infrastructure(sn, state, deployer):
    C, K = state.data["contracts"], state.data["classes"]

    def oid_ia():
        C["oidImplementationAuthority"] = sn.deploy(K["ImplementationAuthority"], [K["Identity"], deployer])
    step(state, "deploy:ONCHAINID ImplementationAuthority", oid_ia)

    def id_factory():
        C["idFactory"] = sn.deploy(K["IdFactory"], [C["oidImplementationAuthority"], deployer])
    step(state, "deploy:IdFactory", id_factory)

    def trex_ia():
        C["trexImplementationAuthority"] = sn.deploy(K["TREXImplementationAuthority"], [*boolean(True), "0x0", "0x0", deployer])
    step(state, "deploy:TREXImplementationAuthority", trex_ia)

    def add_version():
        contracts = [K[n] for n in ("Token", "ClaimTopicsRegistry", "IdentityRegistry", "IdentityRegistryStorage",
                                    "TrustedIssuersRegistry", "ModularCompliance")]
        sn.invoke(C["trexImplementationAuthority"], "add_and_use_trex_version", [*(hex(v) for v in VERSION), *contracts])
    step(state, "invoke:add_and_use_trex_version 4.1.3", add_version)

    def factory():
        C["trexFactory"] = sn.deploy(K["TREXFactory"], [C["trexImplementationAuthority"], C["idFactory"], deployer])
    step(state, "deploy:TREXFactory", factory)

    step(state, "invoke:IA.set_trex_factory", lambda: sn.invoke(C["trexImplementationAuthority"], "set_trex_factory", [C["trexFactory"]]))

    def ia_factory():
        C["iaFactory"] = sn.deploy(K["IAFactory"], [C["trexFactory"], K["TREXImplementationAuthority"]])
    step(state, "deploy:IAFactory", ia_factory)
    step(state, "invoke:IA.set_ia_factory", lambda: sn.invoke(C["trexImplementationAuthority"], "set_ia_factory", [C["iaFactory"]]))
    step(state, "invoke:IdFactory.add_token_factory", lambda: sn.invoke(C["idFactory"], "add_token_factory", [C["trexFactory"]]))


def token_details_calldata(suite):
    out = [felt(suite["tokenOwner"]), *byte_array(suite["name"]), *byte_array(suite["symbol"]), hex(int(suite.get("decimals", 0))),
           felt(suite.get("identityStorage", "0x0")), felt(suite.get("tokenOnchainId", "0x0")),
           *array(suite.get("irAgents", [])), *array(suite.get("tokenAgents", [])), *array(suite.get("complianceModules", []))]
    settings = suite.get("complianceSettings", [])
    out.append(hex(len(settings)))
    for s in settings:
        out += [felt(s["selector"]), *array(s.get("calldata", []))]
    return out


def claim_details_calldata(suite):
    issuers = suite.get("trustedIssuers", [])
    out = array(suite.get("claimTopics", []), u256)
    out += array([i["address"] for i in issuers])
    out.append(hex(len(issuers)))
    for i in issuers:
        out += array(i["claimTopics"], u256)
    return out


def deploy_suite(sn, state, suite):
    C = state.data["contracts"]

    def run():
        sn.invoke(C["trexFactory"], "deploy_trex_suite", [*byte_array(suite["salt"]), *token_details_calldata(suite), *claim_details_calldata(suite)])
        token = sn.call(C["trexFactory"], "get_token", byte_array(suite["salt"]))[0]
        if int(token, 16) == 0:
            raise DeployError("suite deployment did not register a token")
        ir = sn.call(token, "identity_registry")[0]
        irs = sn.call(ir, "identity_storage")[0]
        C.setdefault("suites", {})[suite["salt"]] = {
            "token": token, "identityRegistry": ir, "identityRegistryStorage": irs,
            "claimTopicsRegistry": sn.call(ir, "topics_registry")[0], "trustedIssuersRegistry": sn.call(ir, "issuers_registry")[0],
            "modularCompliance": sn.call(token, "compliance")[0], "tokenOnchainId": sn.call(token, "onchain_id")[0],
        }
        print(f"   token {token}")
    step(state, f"suite:{suite['salt']}", run)


def deploy_gateways(sn, state, cfg, deployer):
    C, K = state.data["contracts"], state.data["classes"]
    gw = cfg.get("trexGateway")
    if gw and gw.get("enabled"):
        def run():
            C["trexGateway"] = sn.deploy(K["TREXGateway"], [C["trexFactory"], *boolean(gw.get("public", False)), deployer])
            sn.invoke(C["trexFactory"], "transfer_ownership", [C["trexGateway"]])
            for d in gw.get("deployers", []):
                sn.invoke(C["trexGateway"], "add_deployer", [felt(d)])
        step(state, "deploy:TREXGateway", run)
    og = cfg.get("onchainidGateway")
    if og and og.get("enabled"):
        def run_oid():
            C["onchainidGateway"] = sn.deploy(K["Gateway"], [C["idFactory"], *array(og.get("signers", [])), deployer])
            sn.invoke(C["idFactory"], "transfer_ownership", [C["onchainidGateway"]])
        step(state, "deploy:ONCHAINID Gateway", run_oid)


def hand_over(sn, state, owner):
    C = state.data["contracts"]
    targets = ["oidImplementationAuthority", "trexImplementationAuthority"]
    targets.append("trexGateway" if "trexGateway" in C else "trexFactory")
    targets.append("onchainidGateway" if "onchainidGateway" in C else "idFactory")
    for key in targets:
        step(state, f"ownership:{key} -> {owner}", lambda key=key: sn.invoke(C[key], "transfer_ownership", [owner]))


def verify(sn, state, cfg):
    C = state.data["contracts"]
    ok = True

    def check(label, cond):
        nonlocal ok
        ok &= bool(cond)
        print(f"   [{'ok' if cond else 'FAIL'}] {label}")
    version = [int(x, 16) for x in sn.call(C["trexImplementationAuthority"], "get_current_version")]
    check("TREX IA current version 4.1.3", tuple(version) == VERSION)
    check("TREXFactory -> TREX IA", int(sn.call(C["trexFactory"], "get_implementation_authority")[0], 16) == int(C["trexImplementationAuthority"], 16))
    check("TREX IA -> TREXFactory", int(sn.call(C["trexImplementationAuthority"], "get_trex_factory")[0], 16) == int(C["trexFactory"], 16))
    check("IdFactory knows TREXFactory", int(sn.call(C["idFactory"], "is_token_factory", [C["trexFactory"]])[0], 16) == 1)
    for salt, s in C.get("suites", {}).items():
        check(f"suite {salt}: token bound to compliance", int(sn.call(s["modularCompliance"], "get_token_bound")[0], 16) == int(s["token"], 16))
        check(f"suite {salt}: token ONCHAINID set", int(s["tokenOnchainId"], 16) != 0)
    if cfg.get("owner"):
        owner = int(cfg["owner"], 16)
        check("TREX IA owned by final owner", int(sn.call(C["trexImplementationAuthority"], "owner")[0], 16) == owner)
    if not ok:
        raise DeployError("post-deployment checks failed")


# ------------------------------------------------------------------ main

def ensure_devnet_accounts(args, n=3):
    """devnet only: import the node's predeployed accounts (devnet0..devnet{n-1}) into the accounts file if missing."""
    path = Path(args.accounts_file).expanduser()
    existing = json.loads(path.read_text()) if path.exists() else {}
    names = {k for net in existing.values() for k in net}
    if args.account in names:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    accs = Starknet(args).rpc("devnet_getPredeployedAccounts", {}).get("result", [])[:n]
    for i, a in enumerate(accs):
        name = f"devnet{i}"
        if name not in names:
            subprocess.run([SNCAST, "--accounts-file", str(path), "account", "import", "--url", args.url, "--name", name,
                            "--address", a["address"], "--private-key", a["private_key"], "--type", "oz", "--silent"],
                           cwd=ROOT, check=True, capture_output=True)
    print(f"imported {len(accs)} devnet predeployed accounts into {path}")


def account_address(args):
    if args.accounts_file and args.account:
        data = json.loads(Path(args.accounts_file).expanduser().read_text())
        for net in data.values():
            if args.account in net:
                return net[args.account]["address"]
    if args.keystore and args.account:
        acc = json.loads(Path(args.account).expanduser().read_text())
        return acc.get("deployment", {}).get("address")
    return os.environ.get("DEPLOYER_ADDRESS")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--network", required=True, choices=["devnet", "sepolia", "mainnet"])
    ap.add_argument("--url", required=True, help="Starknet JSON-RPC URL")
    ap.add_argument("--account", help="sncast account name (with --accounts-file) or account JSON path (with --keystore)")
    ap.add_argument("--accounts-file")
    ap.add_argument("--keystore")
    ap.add_argument("--config", help="deploy-config/<network>.json")
    ap.add_argument("--confirm", action="store_true", help="required for sepolia / mainnet")
    ap.add_argument("--plan", action="store_true", help="print the plan and exit")
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()

    sn = Starknet(args)
    cfg = load_config(args.config, args.network)
    if args.network == "devnet" and args.accounts_file and args.account:
        ensure_devnet_accounts(args)
    deployer = account_address(args)
    if not deployer:
        raise DeployError("cannot determine the deployer address (use --accounts-file/--account, or set DEPLOYER_ADDRESS)")
    validate_config(cfg, args.network, deployer)

    chain = sn.chain_id()
    if args.network == "devnet":
        if not re.match(r"^https?://(127\.0\.0\.1|localhost|0\.0\.0\.0)(:\d+)?", args.url):
            raise DeployError("--network devnet only talks to a local node")
    elif chain != CHAIN_IDS[args.network]:
        raise DeployError(f"RPC chain id is {chain}, expected {CHAIN_IDS[args.network]} for {args.network}")
    if not sn.is_deployed(deployer):
        raise DeployError(f"deployer account {deployer} is not deployed on {chain}")

    classes = CORE_CLASSES + list(cfg.get("extraClasses", []))
    print(f"network {args.network} (chain {chain}), deployer {deployer}")
    print(f"classes: {', '.join(classes)}")
    print(f"suite: {cfg.get('suite', {}).get('salt', '-')}, final owner: {cfg.get('owner', deployer)}")
    if args.plan:
        return

    if args.network != "devnet":
        token = f"{args.network}-{chain}"
        if not (args.confirm or os.environ.get("CONFIRM_DEPLOYMENT") == token):
            raise DeployError(f"refusing to send transactions to {args.network} without --confirm (or CONFIRM_DEPLOYMENT={token})")
        if args.network == "mainnet":
            typed = input(f"Type '{token}' to deploy to MAINNET with owner {cfg['owner']}: ").strip()
            if typed != token:
                raise DeployError("confirmation mismatch, nothing sent")

    state = State(args.network)
    state.data.update({"chainId": chain, "deployer": deployer})
    declare_all(sn, state, classes)
    deploy_infrastructure(sn, state, deployer)
    if cfg.get("suite"):
        deploy_suite(sn, state, cfg["suite"])
    deploy_gateways(sn, state, cfg, deployer)
    if cfg.get("owner") and int(cfg["owner"], 16) != int(deployer, 16):
        hand_over(sn, state, felt(cfg["owner"]))
    print(" > post-deployment checks")
    verify(sn, state, cfg)
    state.save()
    print(f"done: {state.path.relative_to(ROOT)}")


if __name__ == "__main__":
    try:
        main()
    except DeployError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
