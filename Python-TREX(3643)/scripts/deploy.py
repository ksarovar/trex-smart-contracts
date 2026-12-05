#!/usr/bin/env python3
"""
Deploy the Python-TREX contracts (ERC-3643 / T-REX v4.1.3 + ONCHAINID v2.2.1, TEAL compiled from Algorand Python) to
Algorand: localnet (AlgoKit LocalNet or any local algod), testnet or mainnet.

Requirements: Python 3.12+, `pip install -e '.[dev]'` (algokit-utils, py-algorand-sdk), compiled artifacts
(`python3 scripts/build.py`).

Steps (each one is recorded in deployments/<network>.json, so an interrupted run resumes where it stopped)
  1. safety checks       genesis id, config placeholders, final owner, --confirm, typed confirmation on mainnet
  2. ONCHAINID           ImplementationAuthority (Identity program digest) -> IdFactory (+ Identity program, sealed)
  3. T-REX               TREXImplementationAuthority (reference, version 4.1.3 digests) -> TREXFactory (+ the six suite
                         programs, sealed on-chain against their digests) -> IAFactory, and the wiring between them
  4. optional suite      TREXFactory.deploy_trex_suite from the config (token, agents, claim topics, trusted issuers)
  5. optional gateways   TREXGateway (factory ownership moves to it), ONCHAINID Gateway (IdFactory ownership moves to it)
  6. ownership handoff   infrastructure owned by the configured owner (a multisig account on mainnet)
  7. post-deployment checks

Deployer account
  localnet : the LocalNet dispenser (KMD), or DEPLOYER_MNEMONIC
  testnet / mainnet : DEPLOYER_MNEMONIC (25-word mnemonic of a funded account; never commit it)

Examples
  python3 scripts/deploy.py --network localnet --config deploy-config/localnet.json
  DEPLOYER_MNEMONIC="..." python3 scripts/deploy.py --network testnet --config deploy-config/testnet.json --confirm
  DEPLOYER_MNEMONIC="..." CONFIRM_DEPLOYMENT=mainnet-v1.0 python3 scripts/deploy.py --network mainnet \\
      --config deploy-config/mainnet.json
"""
import argparse
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import algokit_utils as au  # noqa: E402
from algokit_utils import AlgoAmount, AlgorandClient  # noqa: E402
from algosdk import encoding, mnemonic  # noqa: E402
from trex import (  # noqa: E402
    VERSION_4_1_3, Chain, claim_details, token_details, trex_contracts, upload_identity_program, upload_suite_programs,
)

ROOT = Path(__file__).resolve().parent.parent
GENESIS = {"testnet": "testnet-v1.0", "mainnet": "mainnet-v1.0"}
TEST_ONLY = {"TokenUpgradeProbe", "TestModule"}


class DeployError(Exception):
    pass


# ------------------------------------------------------------------ setup

def client_for(network: str) -> AlgorandClient:
    if network == "localnet":
        return AlgorandClient.from_environment() if os.environ.get("ALGOD_SERVER") else AlgorandClient.default_localnet()
    if os.environ.get("ALGOD_SERVER"):
        return AlgorandClient.from_environment()
    return AlgorandClient.testnet() if network == "testnet" else AlgorandClient.mainnet()


def deployer_account(chain: Chain, network: str):
    phrase = os.environ.get("DEPLOYER_MNEMONIC")
    if phrase:
        return chain.algorand.account.from_mnemonic(mnemonic=phrase.strip())
    if network == "localnet":
        return chain.dispenser
    raise DeployError("set DEPLOYER_MNEMONIC (25 words) for testnet / mainnet")


def load_config(path: str | None, network: str) -> dict:
    if not path:
        return {}
    cfg = json.loads(Path(path).read_text())
    if cfg.get("network") not in (None, network):
        raise DeployError(f"config is for {cfg.get('network')!r}, not {network!r}")
    return cfg


def check_address(label: str, value) -> None:
    if not isinstance(value, str) or not encoding.is_valid_address(value):
        raise DeployError(f"{label}: not an Algorand address: {value!r}")


def validate_config(cfg: dict, network: str, deployer: str) -> None:
    if network == "mainnet" and not cfg:
        raise DeployError("mainnet: --config is required (it must name the final owner, a multisig account)")
    if cfg.get("owner"):
        check_address("owner", cfg["owner"])
    suite = cfg.get("suite")
    if suite:
        for k in ("salt", "name", "symbol"):
            if not suite.get(k):
                raise DeployError(f"suite.{k} is required")
        if not 0 <= int(suite.get("decimals", 0)) <= 18:
            raise DeployError("suite.decimals must be 0..18")
        check_address("suite.tokenOwner", suite.get("tokenOwner"))
        for i, a in enumerate(suite.get("tokenAgents", []) + suite.get("irAgents", [])):
            check_address(f"suite agent #{i}", a)
        if len(suite.get("tokenAgents", [])) > 5 or len(suite.get("irAgents", [])) > 5:
            raise DeployError("max 5 token agents and 5 IR agents at deployment")
        if len(suite.get("claimTopics", [])) > 5 or len(suite.get("trustedIssuers", [])) > 5:
            raise DeployError("max 5 claim topics and 5 trusted issuers at deployment")
        for i, iss in enumerate(suite.get("trustedIssuers", [])):
            if not isinstance(iss.get("appId"), int) or iss["appId"] <= 0:
                raise DeployError(f"suite.trustedIssuers[{i}].appId must be the ClaimIssuer application id")
            if not iss.get("claimTopics"):
                raise DeployError(f"suite.trustedIssuers[{i}].claimTopics must not be empty")
    if network == "mainnet":
        if not cfg.get("owner"):
            raise DeployError("mainnet: config.owner (the final owner, a multisig account) is required")
        if cfg["owner"] == deployer:
            raise DeployError("mainnet: config.owner must not be the deployer account (use a multisig)")


# ------------------------------------------------------------------ state

class State:
    def __init__(self, network: str):
        self.path = ROOT / "deployments" / f"{network}.json"
        self.data = json.loads(self.path.read_text()) if self.path.exists() else {"network": network, "apps": {}, "steps": []}

    def save(self) -> None:
        self.path.parent.mkdir(exist_ok=True)
        self.data["updatedAt"] = datetime.now(timezone.utc).isoformat()
        self.path.write_text(json.dumps(self.data, indent=2) + "\n")

    def step(self, name: str, fn) -> None:
        if name in self.data["steps"]:
            print(f" = {name} (already done)")
            return
        print(f" > {name}")
        fn()
        self.data["steps"].append(name)
        self.save()


# ------------------------------------------------------------------ deployment

def deploy(chain: Chain, state: State, cfg: dict, deployer) -> None:
    A = state.data["apps"]
    c = lambda name, key: chain.client(name, A[key], deployer)  # noqa: E731
    d = deployer.address

    def oid_ia():
        A["oidImplementationAuthority"] = chain.deploy("ImplementationAuthority", deployer, [chain.digest("Identity"), d], fund=0.2).app_id
    state.step("deploy ONCHAINID ImplementationAuthority", oid_ia)

    def id_factory():
        A["idFactory"] = chain.deploy("IdFactory", deployer, [A["oidImplementationAuthority"], d],
                                      fund=cfg.get("idFactoryFunding", 5)).app_id
    state.step("deploy IdFactory", id_factory)
    state.step("upload + seal Identity program", lambda: upload_identity_program(chain, c("IdFactory", "idFactory"), deployer))

    def trex_ia():
        A["trexImplementationAuthority"] = chain.deploy("TREXImplementationAuthority", deployer, [True, 0, 0, d], fund=0.5).app_id
    state.step("deploy TREXImplementationAuthority", trex_ia)
    state.step("add + use T-REX version 4.1.3", lambda: chain.call(c("TREXImplementationAuthority", "trexImplementationAuthority"),
                                                                    "add_and_use_trex_version", [list(VERSION_4_1_3), trex_contracts(chain)], deployer))

    def factory():
        A["trexFactory"] = chain.deploy("TREXFactory", deployer, [A["trexImplementationAuthority"], A["idFactory"], d],
                                        fund=cfg.get("factoryFunding", 15)).app_id
    state.step("deploy TREXFactory", factory)
    state.step("upload + seal the six suite programs", lambda: upload_suite_programs(chain, c("TREXFactory", "trexFactory"), deployer))
    state.step("IA.set_trex_factory", lambda: chain.call(c("TREXImplementationAuthority", "trexImplementationAuthority"),
                                                          "set_trex_factory", [A["trexFactory"]], deployer))

    def ia_factory():
        A["iaFactory"] = chain.deploy("IAFactory", deployer, [A["trexFactory"]], fund=cfg.get("iaFactoryFunding", 1)).app_id
    state.step("deploy IAFactory", ia_factory)
    state.step("IA.set_ia_factory", lambda: chain.call(c("TREXImplementationAuthority", "trexImplementationAuthority"),
                                                        "set_ia_factory", [A["iaFactory"]], deployer))
    state.step("IdFactory.add_token_factory", lambda: chain.call(c("IdFactory", "idFactory"), "add_token_factory",
                                                                  [chain.algorand.app.get_by_id(A["trexFactory"]).app_address], deployer))

    suite = cfg.get("suite")
    if suite:
        def run_suite():
            issuers = suite.get("trustedIssuers", [])
            details = token_details(suite["tokenOwner"], suite["name"], suite["symbol"], int(suite.get("decimals", 0)),
                                    int(suite.get("identityStorage", 0)), int(suite.get("tokenOnchainId", 0)),
                                    suite.get("irAgents", []), suite.get("tokenAgents", []), suite.get("complianceModules", []),
                                    [[bytes.fromhex(a.removeprefix("0x")) for a in call] for call in suite.get("complianceSettings", [])])
            claims = claim_details(suite.get("claimTopics", []), [i["appId"] for i in issuers], [i["claimTopics"] for i in issuers])
            token = chain.call(c("TREXFactory", "trexFactory"), "deploy_trex_suite", [suite["salt"], details, claims], deployer)
            t = chain.client("Token", token)
            ir = chain.client("IdentityRegistry", chain.view(t, "identity_registry"))
            A.setdefault("suites", {})[suite["salt"]] = {
                "token": token, "asset": chain.view(t, "asset_id"), "identityRegistry": ir.app_id,
                "identityRegistryStorage": chain.view(ir, "identity_storage"), "claimTopicsRegistry": chain.view(ir, "topics_registry"),
                "trustedIssuersRegistry": chain.view(ir, "issuers_registry"), "modularCompliance": chain.view(t, "compliance"),
                "tokenOnchainId": chain.view(t, "onchain_id"),
            }
            print(f"   token app {token}, ASA {A['suites'][suite['salt']]['asset']}")
        state.step(f"suite {suite['salt']}", run_suite)

    gw = cfg.get("trexGateway") or {}
    if gw.get("enabled"):
        def run_gw():
            g = chain.deploy("TREXGateway", deployer, [A["trexFactory"], bool(gw.get("public", False)), d], fund=1)
            A["trexGateway"] = g.app_id
            chain.call(c("TREXFactory", "trexFactory"), "transfer_ownership", [g.app_address], deployer)
            for dep in gw.get("deployers", []):
                chain.call(g, "add_deployer", [dep], deployer)
        state.step("deploy TREXGateway", run_gw)
    og = cfg.get("onchainidGateway") or {}
    if og.get("enabled"):
        def run_og():
            g = chain.deploy("Gateway", deployer, [A["idFactory"], d], fund=1)
            A["onchainidGateway"] = g.app_id
            for signer in og.get("signers", []):
                chain.call(g, "approve_signer", [bytes.fromhex(signer.removeprefix("0x"))], deployer)
            chain.call(c("IdFactory", "idFactory"), "transfer_ownership", [g.app_address], deployer)
        state.step("deploy ONCHAINID Gateway", run_og)

    owner = cfg.get("owner")
    if owner and owner != d:
        targets = [("ImplementationAuthority", "oidImplementationAuthority"), ("TREXImplementationAuthority", "trexImplementationAuthority"),
                   ("TREXGateway", "trexGateway") if "trexGateway" in A else ("TREXFactory", "trexFactory"),
                   ("Gateway", "onchainidGateway") if "onchainidGateway" in A else ("IdFactory", "idFactory")]
        for name, key in targets:
            state.step(f"ownership {key} -> {owner}", lambda name=name, key=key: chain.call(c(name, key), "transfer_ownership", [owner], deployer))


def verify(chain: Chain, state: State, cfg: dict) -> None:
    A = state.data["apps"]
    ok = True

    def check(label: str, cond) -> None:
        nonlocal ok
        ok &= bool(cond)
        print(f"   [{'ok' if cond else 'FAIL'}] {label}")
    ia = chain.client("TREXImplementationAuthority", A["trexImplementationAuthority"])
    factory = chain.client("TREXFactory", A["trexFactory"])
    idf = chain.client("IdFactory", A["idFactory"])
    check("TREX IA current version 4.1.3", chain.view(ia, "get_current_version") == list(VERSION_4_1_3))
    check("TREXFactory -> TREX IA", chain.view(factory, "get_implementation_authority") == A["trexImplementationAuthority"])
    check("TREX IA -> TREXFactory", chain.view(ia, "get_trex_factory") == A["trexFactory"])
    check("IdFactory knows TREXFactory", chain.view(idf, "is_token_factory", [chain.algorand.app.get_by_id(A["trexFactory"]).app_address]))
    for kind, name in (("TOKEN", "Token"), ("IR", "IdentityRegistry"), ("MC", "ModularCompliance")):
        check(f"{name} program sealed in the factory", chain.view(factory, "is_program_sealed", [bytes(chain.view(ia, "get_implementation", [kind]))]))
    for salt, s in A.get("suites", {}).items():
        mc = chain.client("ModularCompliance", s["modularCompliance"])
        check(f"suite {salt}: compliance bound to the token", chain.view(mc, "get_token_bound") == s["token"])
        check(f"suite {salt}: Smart ASA created", s["asset"] != 0)
    if cfg.get("owner"):
        check("TREX IA owned by the final owner", chain.view(ia, "owner") == cfg["owner"])
    if not ok:
        raise DeployError("post-deployment checks failed")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--network", required=True, choices=["localnet", "testnet", "mainnet"])
    ap.add_argument("--config", help="deploy-config/<network>.json")
    ap.add_argument("--confirm", action="store_true", help="required for testnet / mainnet")
    ap.add_argument("--plan", action="store_true", help="print the plan and exit")
    args = ap.parse_args()

    chain = Chain(client_for(args.network))
    genesis = chain.algorand.client.algod.suggested_params().gen
    if args.network == "localnet":
        if genesis in GENESIS.values():
            raise DeployError(f"--network localnet but the node is {genesis}")
    elif genesis != GENESIS[args.network]:
        raise DeployError(f"node genesis is {genesis}, expected {GENESIS[args.network]} for {args.network}")
    deployer = deployer_account(chain, args.network)
    chain.funder = deployer  # every app funding is paid by the deployer
    cfg = load_config(args.config, args.network)
    validate_config(cfg, args.network, deployer.address)
    balance = chain.algorand.account.get_information(deployer.address).amount.algo
    print(f"network {args.network} ({genesis}), deployer {deployer.address} ({balance:.2f} ALGO)")
    print(f"suite: {cfg.get('suite', {}).get('salt', '-')}, final owner: {cfg.get('owner', deployer.address)}")
    if args.plan:
        return
    if balance < 30 and args.network != "localnet":
        raise DeployError("deployer needs at least ~30 ALGO (factory boxes, contract minimum balances, fees)")
    if args.network != "localnet":
        token = f"{args.network}-{genesis.split('-')[-1]}"
        if not (args.confirm or os.environ.get("CONFIRM_DEPLOYMENT") == token):
            raise DeployError(f"refusing to send transactions to {args.network} without --confirm (or CONFIRM_DEPLOYMENT={token})")
        if args.network == "mainnet":
            if input(f"Type '{token}' to deploy to MAINNET with owner {cfg['owner']}: ").strip() != token:
                raise DeployError("confirmation mismatch, nothing sent")

    state = State(args.network)
    state.data.update({"genesis": genesis, "deployer": deployer.address})
    deploy(chain, state, cfg, deployer)
    print(" > post-deployment checks")
    verify(chain, state, cfg)
    state.save()
    print(f"done: {state.path.relative_to(ROOT)}")


if __name__ == "__main__":
    try:
        main()
    except DeployError as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
