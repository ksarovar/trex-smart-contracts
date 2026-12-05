#!/usr/bin/env python3
"""
Walk-through on an Aptos LOCALNET, using a suite deployed by scripts/deploy.py (deployments/local.json).

  KYC provider adds a fresh ed25519 CLAIM key to its ClaimIssuer
  Alice and Bob create ONCHAINIDs and store SIGNED KYC claims
  agent registers them, mints, unpauses
  transfers via token::transfer and via 0x1::primary_fungible_store::transfer (FA hooks)
  rejections: investor mint, transfer to an unregistered wallet, frozen wallet, revoked KYC
  agent forced transfer

  python3 scripts/demo_local.py --issuer <claim issuer address>

Profiles (defaults): agent, kyc, alice, bob; `local` is used for views. Refuses to run on any chain but 4 (localnet).
Every transaction is real; run it again to repeat with new identities.
"""
import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import deploy as d  # noqa: E402
import ed25519_ref  # noqa: E402

KYC_TOPIC = "1"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--issuer", required=True, help="ClaimIssuer address (trusted for topic 1)")
    for role in ("view", "agent", "kyc", "alice", "bob"):
        ap.add_argument(f"--{role}", default="local" if role == "view" else role, help=f"CLI profile for {role}")
    a = ap.parse_args()

    _, rest = d.profile_info(a.view)
    if int(d.rest_get(rest, "/")["chain_id"]) != 4:
        raise d.DeployError("demo_local.py only runs on a localnet (chain id 4)")
    rec = json.loads((d.ROOT / "deployments" / "local.json").read_text())
    trex, token, ir = rec["package"], rec["suite"]["token"], rec["suite"]["identityRegistry"]
    wallet = {r: d.profile_info(getattr(a, r))[0] for r in ("alice", "bob", "kyc")}
    A = lambda v: {"type": "address", "value": v}  # noqa: E731
    U64 = lambda v: {"type": "u64", "value": str(v)}  # noqa: E731
    META = ["0x1::fungible_asset::Metadata"]

    def run(profile, fn, args, label, type_args=None, expect_fail=False):
        f = d.ROOT / "build" / "deploy-payloads" / "demo.json"
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(json.dumps({"function_id": fn, "type_args": type_args or [], "args": args}))
        data = d.aptos(["move", "run", "--profile", profile, "--json-file", str(f), "--assume-yes", *d.GAS_ARGS], check=False)
        res = data.get("Result") or {}
        if res.get("success"):
            if expect_fail:
                raise d.DeployError(f"{label}: expected a rejection but it succeeded")
            print(f"   OK        {label}")
            return res
        if not expect_fail:
            raise d.DeployError(f"{label}: {res.get('vm_status') or data.get('Error')}")
        msg = str(res.get("vm_status") or data.get("Error", ""))
        reason = msg.split("Move abort in ")[-1][:90] if "Move abort" in msg else msg[:90]
        print(f"   REJECTED  {label}  ->  {reason}")

    def view(fn, args):
        return d.view(a.view, fn, args)[0]

    def balance(w):
        return view(f"{trex}::token::balance_of", [f"address:{token}", f"address:{w}"])

    print("1. KYC provider registers a fresh ed25519 CLAIM key on its ClaimIssuer")
    secret = os.urandom(32)
    pub = ed25519_ref.public_key(secret)
    run(a.kyc, f"{trex}::identity::add_key",
        [A(a.issuer), {"type": "hex", "value": "0x" + pub.hex()}, U64(3), U64(2)], "add CLAIM key (purpose 3, ed25519)")

    print("2. Alice and Bob create ONCHAINIDs and store signed KYC claims")
    ids = {}
    for who in ("alice", "bob"):
        res = run(getattr(a, who), f"{trex}::identity::create", [A(wallet[who])], f"{who}: create identity")
        tx = d.rest_get(rest, f"/transactions/by_hash/{res['transaction_hash']}")
        ids[who] = next(e["data"]["identity"] for e in tx["events"] if e["type"].endswith("::identity::KeyAdded"))
        data = ("KYC=PASSED;ref=DEMO-" + who.upper()).encode()
        digest = view(f"{trex}::identity::claim_digest", [f"address:{ids[who]}", f"u256:{KYC_TOPIC}", f"hex:0x{data.hex()}"])
        signature = pub + ed25519_ref.sign(secret, bytes.fromhex(digest.removeprefix("0x")))
        run(getattr(a, who), f"{trex}::identity::add_claim", [
            A(ids[who]), {"type": "u256", "value": KYC_TOPIC}, U64(1), A(a.issuer),
            {"type": "hex", "value": "0x" + signature.hex()}, {"type": "hex", "value": "0x" + data.hex()},
            {"type": "string", "value": ""},
        ], f"{who}: add signed KYC claim (verified on-chain)")

    print("3. Agent registers both investors; they are now verified")
    run(a.agent, f"{trex}::identity_registry::register_identity", [A(ir), A(wallet["alice"]), A(ids["alice"]), {"type": "u16", "value": 840}], "register Alice (US)")
    run(a.agent, f"{trex}::identity_registry::register_identity", [A(ir), A(wallet["bob"]), A(ids["bob"]), {"type": "u16", "value": 826}], "register Bob (GB)")
    for who in ("alice", "bob"):
        print(f"   is_verified({who}) = {view(f'{trex}::identity_registry::is_verified', [f'address:{ir}', 'address:' + wallet[who]])}")

    print("4. Supply and transfers")
    run(a.alice, f"{trex}::token::mint", [A(token), A(wallet["alice"]), U64(1)], "investor tries to mint", expect_fail=True)
    run(a.agent, f"{trex}::token::mint", [A(token), A(wallet["alice"]), U64(1000)], "agent mints 1000 to Alice")
    if view(f"{trex}::token::paused", [f"address:{token}"]):
        run(a.agent, f"{trex}::token::unpause", [A(token)], "agent unpauses")
    run(a.alice, f"{trex}::token::transfer", [A(token), A(wallet["bob"]), U64(300)], "Alice -> Bob 300 (token::transfer)")
    run(a.bob, "0x1::primary_fungible_store::transfer", [A(token), A(wallet["alice"]), U64(50)],
        "Bob -> Alice 50 (wallet transfer through FA hooks)", type_args=META)
    run(a.alice, "0x1::primary_fungible_store::transfer", [A(token), A(wallet["kyc"]), U64(1)],
        "Alice -> unregistered wallet", type_args=META, expect_fail=True)

    print("5. Freeze, forced transfer, revocation")
    run(a.agent, f"{trex}::token::set_address_frozen", [A(token), A(wallet["bob"]), {"type": "bool", "value": True}], "agent freezes Bob")
    run(a.bob, "0x1::primary_fungible_store::transfer", [A(token), A(wallet["alice"]), U64(1)], "frozen Bob sends", type_args=META, expect_fail=True)
    run(a.agent, f"{trex}::token::forced_transfer", [A(token), A(wallet["bob"]), A(wallet["alice"]), U64(10)], "agent forced transfer Bob -> Alice 10")
    run(a.agent, f"{trex}::token::set_address_frozen", [A(token), A(wallet["bob"]), {"type": "bool", "value": False}], "agent unfreezes Bob")
    claim_id = view(f"{trex}::identity::claim_id", [f"address:{a.issuer}", f"u256:{KYC_TOPIC}"])
    run(a.kyc, f"{trex}::claim_issuer::revoke_claim", [A(a.issuer), {"type": "hex", "value": claim_id}, A(ids["bob"])], "KYC provider revokes Bob's claim")
    run(a.alice, f"{trex}::token::transfer", [A(token), A(wallet["bob"]), U64(1)], "Alice -> Bob after revocation", expect_fail=True)

    print(f"\nBalances: Alice {balance(wallet['alice'])}, Bob {balance(wallet['bob'])}, "
          f"supply {view(f'{trex}::token::total_supply', [f'address:{token}'])}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except d.DeployError as e:
        print(f"\n {e}")
        sys.exit(1)
