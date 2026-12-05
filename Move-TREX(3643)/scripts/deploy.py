#!/usr/bin/env python3
"""
Deploy the T-REX / ERC-3643 Move package to Aptos (localnet, devnet, testnet or mainnet).

Requirements: Python 3.9+ (standard library only) and the Aptos CLI (`aptos` on PATH, or APTOS_BIN).

Steps
  1. safety checks (network / chain id, config, issuers, mainnet multisig, typed confirmation)
  2. publish the package           aptos move publish --chunked-publish --named-addresses trex=<deployer>
  3. infrastructure (deterministic) IdFactory + TREXFactory (named objects) + register factory in IdFactory
  4. optional token suite          TREXFactory.deploy_trex_suite from deploy-config/<network>.json
  5. post-deployment checks + deployments/<network>.json

Examples
  python3 scripts/deploy.py --profile local   --network local
  python3 scripts/deploy.py --profile testnet --network testnet --config deploy-config/testnet.json
  CONFIRM_DEPLOYMENT=mainnet-1 python3 scripts/deploy.py --profile mainnet --network mainnet --config deploy-config/mainnet.json

Nothing is sent to devnet / testnet / mainnet unless --confirm (or CONFIRM_DEPLOYMENT=<network>-<chainId>) is given.
Private keys never pass through this script: the Aptos CLI signs with the key of the chosen profile.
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

ROOT = Path(__file__).resolve().parent.parent
APTOS = os.environ.get("APTOS_BIN", "aptos")
EXPECTED_CHAIN_IDS = {"local": 4, "testnet": 2, "mainnet": 1}  # devnet changes on every reset
SEED_ID_FACTORY = "trex-id-factory"
SEED_FACTORY = "trex-factory"
ADDR_RE = re.compile(r"^0x[0-9a-fA-F]{1,64}$")


class DeployError(Exception):
    pass


# ------------------------------------------------------------------ CLI helpers

def aptos(args, check=True):
    proc = subprocess.run([APTOS, *args], cwd=ROOT, capture_output=True, text=True)
    out = proc.stdout.strip()
    try:
        data = json.loads(out[out.index("{"):]) if "{" in out else {}
    except json.JSONDecodeError:
        data = {}
    if check and (proc.returncode != 0 or "Error" in data):
        raise DeployError(f"aptos {' '.join(args[:3])} failed: {data.get('Error') or proc.stderr.strip() or out}")
    return data


def profile_info(profile):
    data = aptos(["config", "show-profiles", "--profile", profile])
    p = data["Result"][profile]
    account = p["account"]
    rest = p["rest_url"].rstrip("/")
    if not rest.endswith("/v1"):
        rest += "/v1"
    return ("0x" + account) if not account.startswith("0x") else account, rest


def norm(addr):
    return "0x" + addr.lower().removeprefix("0x").rjust(64, "0")


def rest_get(rest, path):
    with urllib.request.urlopen(f"{rest}{path}", timeout=30) as r:
        return json.loads(r.read())


def view(profile, function_id, args=()):
    cmd = ["move", "view", "--profile", profile, "--function-id", function_id]
    if args:
        cmd += ["--args", *args]
    return aptos(cmd)["Result"]


def try_view(profile, function_id, args=()):
    try:
        return view(profile, function_id, args)
    except DeployError:
        return None


GAS_ARGS = ["--max-gas", "200000", "--gas-unit-price", "100"]


def run_json(profile, function_id, typed_args, label):
    payload_dir = ROOT / "build" / "deploy-payloads"
    payload_dir.mkdir(parents=True, exist_ok=True)
    f = payload_dir / f"{label}.json"
    f.write_text(json.dumps({"function_id": function_id, "type_args": [], "args": typed_args}, indent=2))
    data = aptos(["move", "run", "--profile", profile, "--json-file", str(f), "--assume-yes", *GAS_ARGS])
    res = data["Result"]
    if not res.get("success", False):
        raise DeployError(f"{label}: transaction failed ({res.get('vm_status')})")
    print(f"   {label}: ok  gas {res.get('gas_used')}  tx {res.get('transaction_hash')}")
    return res


def hexstr(s):
    return "0x" + s.encode().hex()


# ------------------------------------------------------------------ safety checks

def check_config(cfg, network, profile, deployer, errors, warnings):
    zero = norm("0x0")
    def addr(label, a):
        if not isinstance(a, str) or not ADDR_RE.match(a):
            errors.append(f"{label}: '{a}' is not an address")
            return False
        if norm(a) == zero:
            errors.append(f"{label}: zero address (fill in the template)")
            return False
        return True

    if not cfg.get("salt"):
        errors.append("salt must be a non-empty unique string")
    tok = cfg.get("token", {})
    if not tok.get("name") or not tok.get("symbol"):
        errors.append("token.name and token.symbol are required")
    if len(tok.get("name", "")) > 32 or len(tok.get("symbol", "")) > 32:
        errors.append("token name / symbol: max 32 characters (Aptos fungible asset limit)")
    if not isinstance(tok.get("decimals"), int) or not 0 <= tok["decimals"] <= 18:
        errors.append("token.decimals must be an integer 0-18")
    addr("owner", cfg.get("owner"))
    for k in ("tokenAgents", "irAgents"):
        if len(cfg.get(k, [])) > 5:
            errors.append(f"{k}: at most 5 (TREXFactory limit)")
        for i, a in enumerate(cfg.get(k, [])):
            addr(f"{k}[{i}]", a)
    if not cfg.get("tokenAgents"):
        errors.append("tokenAgents: at least one agent is required")
    topics = cfg.get("claimTopics", [])
    if not topics or len(topics) > 5:
        errors.append("claimTopics: 1 to 5 topics")
    issuers = cfg.get("trustedIssuers", [])
    if not issuers or len(issuers) > 5:
        errors.append("trustedIssuers: 1 to 5 issuers")
    covered = set()
    for i, iss in enumerate(issuers):
        if not addr(f"trustedIssuers[{i}]", iss.get("address")):
            continue
        covered.update(str(t) for t in iss.get("claimTopics", []))
        if not iss.get("claimTopics"):
            errors.append(f"trustedIssuers[{i}]: claimTopics cannot be empty")
        if network != "local" or cfg.get("checkIssuersOnChain", True):
            is_issuer = try_view(profile, "{trex}::identity::is_claim_issuer".format(trex=deployer), [f"address:{iss['address']}"])
            if not is_issuer or not is_issuer[0]:
                errors.append(f"trustedIssuers[{i}]: {iss['address']} is not an ONCHAINID ClaimIssuer on this network")
    for t in topics:
        if str(t) not in covered:
            errors.append(f"claim topic {t} has no trusted issuer: nobody could ever be verified")
    if network == "mainnet":
        if norm(cfg.get("owner", "0x0")) == norm(deployer):
            errors.append("owner equals the deployer: on mainnet ownership must end with a multisig account")
        ms = try_view(profile, "0x1::multisig_account::num_signatures_required", [f"address:{cfg.get('owner')}"])
        if ms is None:
            errors.append(f"owner {cfg.get('owner')} is not an Aptos multisig account (required on mainnet)")
    elif network in ("testnet", "devnet") and norm(cfg.get("owner", "0x0")) == norm(deployer):
        warnings.append("owner equals the deployer; use a multisig before mainnet")


# ------------------------------------------------------------------ main

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--profile", required=True, help="Aptos CLI profile that signs (aptos init --profile ...)")
    ap.add_argument("--network", required=True, choices=["local", "devnet", "testnet", "mainnet"])
    ap.add_argument("--config", help="suite config JSON (omit to deploy package + infrastructure only)")
    ap.add_argument("--skip-publish", action="store_true", help="package already published at the deployer address")
    ap.add_argument("--confirm", action="store_true", help="actually broadcast on devnet/testnet/mainnet")
    ap.add_argument("--max-gas", default="2000000", help="max gas units per publish transaction (skips the slow gas estimation)")
    ap.add_argument("--gas-unit-price", default="100", help="gas unit price in octas for the publish transactions")
    a = ap.parse_args()
    GAS_ARGS[3] = a.gas_unit_price

    deployer, rest = profile_info(a.profile)
    chain_id = int(rest_get(rest, "/")["chain_id"])
    cfg = json.loads(Path(a.config).read_text()) if a.config else None

    print("=" * 78)
    print(" T-REX (ERC-3643) Move deployment")
    print("=" * 78)
    print(f" network    {a.network}  (chain id {chain_id}, {rest})")
    print(f" profile    {a.profile}   deployer / package address {deployer}")
    if cfg:
        print(f" token      {cfg['token']['name']} ({cfg['token']['symbol']}) salt '{cfg['salt']}' owner {cfg['owner']}")
    print("-" * 78)

    errors, warnings = [], []
    expected = EXPECTED_CHAIN_IDS.get(a.network)
    if expected is not None and chain_id != expected:
        errors.append(f"profile points to chain id {chain_id}, but --network {a.network} is chain id {expected}")
    if cfg:
        if cfg.get("network") != a.network:
            errors.append(f"config is for '{cfg.get('network')}', not '{a.network}'")
        if a.skip_publish or a.network != "local":
            check_config(cfg, a.network, a.profile, deployer, errors, warnings)
    for w in warnings:
        print(f" WARNING  {w}")
    for e in errors:
        print(f" ERROR    {e}")
    if errors:
        raise DeployError(f"{len(errors)} safety check(s) failed. Nothing was sent.")
    confirm_word = f"{a.network}-{chain_id}"
    if a.network != "local" and not (a.confirm or os.environ.get("CONFIRM_DEPLOYMENT") == confirm_word):
        print(f"\n Dry run only. To broadcast: add --confirm, or set CONFIRM_DEPLOYMENT={confirm_word} for this run.")
        if a.network == "mainnet" and os.environ.get("CONFIRM_DEPLOYMENT") != confirm_word:
            print(" (mainnet requires CONFIRM_DEPLOYMENT; --confirm alone is not accepted)")
        return 2
    if a.network == "mainnet" and os.environ.get("CONFIRM_DEPLOYMENT") != confirm_word:
        raise DeployError(f"mainnet requires CONFIRM_DEPLOYMENT={confirm_word}")

    trex = deployer
    record = {
        "network": a.network, "chainId": chain_id, "deployedAt": datetime.now(timezone.utc).isoformat(),
        "deployer": deployer, "package": trex, "transactions": [],
    }

    if not a.skip_publish:
        print("\n1. Publishing package (chunked)")
        data = aptos(["move", "publish", "--profile", a.profile, "--named-addresses", f"trex={trex}",
                      "--chunked-publish", "--assume-yes", "--max-gas", a.max_gas, "--gas-unit-price", a.gas_unit_price])
        print("   published")
        record["transactions"].append({"step": "publish", "result": str(data.get("Result"))[:200]})

    print("2. Infrastructure")
    idf = view(a.profile, f"{trex}::id_factory::named_address", [f"address:{deployer}", f"hex:{hexstr(SEED_ID_FACTORY)}"])[0]
    factory = view(a.profile, f"{trex}::trex_factory::named_address", [f"address:{deployer}", f"hex:{hexstr(SEED_FACTORY)}"])[0]
    if try_view(a.profile, f"{trex}::roles::owner", [f"address:{idf}"]) is None:
        r = run_json(a.profile, f"{trex}::id_factory::create_named", [{"type": "hex", "value": hexstr(SEED_ID_FACTORY)}], "create_id_factory")
        record["transactions"].append({"step": "create_id_factory", "hash": r["transaction_hash"]})
    else:
        print("   IdFactory already exists")
    if try_view(a.profile, f"{trex}::roles::owner", [f"address:{factory}"]) is None:
        r = run_json(a.profile, f"{trex}::trex_factory::create_named",
                     [{"type": "address", "value": idf}, {"type": "hex", "value": hexstr(SEED_FACTORY)}], "create_trex_factory")
        record["transactions"].append({"step": "create_trex_factory", "hash": r["transaction_hash"]})
        r = run_json(a.profile, f"{trex}::id_factory::add_token_factory",
                     [{"type": "address", "value": idf}, {"type": "address", "value": factory}], "register_token_factory")
        record["transactions"].append({"step": "register_token_factory", "hash": r["transaction_hash"]})
    else:
        print("   TREXFactory already exists")
    record["infrastructure"] = {"idFactory": idf, "trexFactory": factory}

    if cfg:
        print(f"3. Token suite '{cfg['salt']}'")
        args = [
            {"type": "address", "value": factory},
            {"type": "string", "value": cfg["salt"]},
            {"type": "address", "value": cfg["owner"]},
            {"type": "string", "value": cfg["token"]["name"]},
            {"type": "string", "value": cfg["token"]["symbol"]},
            {"type": "u8", "value": cfg["token"]["decimals"]},
            {"type": "address", "value": cfg.get("identityStorage", "0x0")},
            {"type": "address", "value": cfg.get("tokenOnchainId", "0x0")},
            {"type": "address", "value": cfg.get("irAgents", [])},
            {"type": "address", "value": cfg["tokenAgents"]},
            {"type": "u256", "value": [str(t) for t in cfg["claimTopics"]]},
            {"type": "address", "value": [i["address"] for i in cfg["trustedIssuers"]]},
            {"type": "u256", "value": [[str(t) for t in i["claimTopics"]] for i in cfg["trustedIssuers"]]},
        ]
        r = run_json(a.profile, f"{trex}::trex_factory::deploy_trex_suite", args, "deploy_trex_suite")
        record["transactions"].append({"step": "deploy_trex_suite", "hash": r["transaction_hash"]})
        token = view(a.profile, f"{trex}::trex_factory::get_token", [f"address:{factory}", f"string:{cfg['salt']}"])[0]
        ir = view(a.profile, f"{trex}::token::identity_registry", [f"address:{token}"])[0]
        suite = {
            "token": token,
            "identityRegistry": ir,
            "compliance": view(a.profile, f"{trex}::token::compliance", [f"address:{token}"])[0],
            "identityRegistryStorage": view(a.profile, f"{trex}::identity_registry::identity_storage", [f"address:{ir}"])[0],
            "trustedIssuersRegistry": view(a.profile, f"{trex}::identity_registry::issuers_registry", [f"address:{ir}"])[0],
            "claimTopicsRegistry": view(a.profile, f"{trex}::identity_registry::topics_registry", [f"address:{ir}"])[0],
            "tokenOnchainId": view(a.profile, f"{trex}::token::onchain_id", [f"address:{token}"])[0],
        }
        record["suite"] = suite
        print("4. Post-deployment checks")
        checks = [
            ("token owner = configured owner", norm(view(a.profile, f"{trex}::roles::owner", [f"address:{token}"])[0]) == norm(cfg["owner"])),
            ("token paused (agents unpause after onboarding)", view(a.profile, f"{trex}::token::paused", [f"address:{token}"])[0] is True),
            ("total supply 0", int(view(a.profile, f"{trex}::token::total_supply", [f"address:{token}"])[0]) == 0),
            ("token is an IR agent (recovery)", view(a.profile, f"{trex}::roles::is_agent", [f"address:{ir}", f"address:{token}"])[0] is True),
            ("deployer has no token role", not view(a.profile, f"{trex}::roles::is_agent", [f"address:{token}", f"address:{deployer}"])[0]),
            ("version 4.1.3", view(a.profile, f"{trex}::token::version")[0] == "4.1.3"),
        ] + [
            (f"token agent {ag}", view(a.profile, f"{trex}::roles::is_agent", [f"address:{token}", f"address:{ag}"])[0] is True)
            for ag in cfg["tokenAgents"]
        ]
        for name, ok in checks:
            print(f"   {'OK  ' if ok else 'FAIL'} {name}")
        record["checks"] = [{"name": n, "ok": ok} for n, ok in checks]
        if not all(ok for _, ok in checks):
            raise DeployError("post-deployment checks failed")

    out = ROOT / "deployments" / f"{a.network}.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps(record, indent=2) + "\n")
    print(f"\nDeployment record: {out.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except DeployError as e:
        print(f"\n {e}")
        sys.exit(1)
