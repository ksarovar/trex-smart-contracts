#!/usr/bin/env python3
"""
End-to-end demo on a local starknet-devnet (dummy data only), after `scripts/deploy.py --network devnet`:

  1. a KYC provider ClaimIssuer is deployed and given a secp256k1 claim-signing key (signed here with eth_ref.py)
  2. claim topic KYC (1) is required and the issuer is trusted for it
  3. Alice and Bob (devnet accounts #1, #2) get ONCHAINIDs from the IdFactory, add their signed KYC claims,
     and are registered in the Identity Registry by the agent (devnet account #0)
  4. the agent unpauses the token and mints to Alice; Alice transfers to Bob
  5. negative checks: a transfer to an unregistered wallet fails; after the issuer revokes Bob's claim, Bob can no
     longer receive tokens

Usage
  starknet-devnet --seed 0 --port 5050 &
  python3 scripts/deploy.py --network devnet --url http://127.0.0.1:5050 --accounts-file deployments/devnet-accounts.json \
      --account devnet0 --config deploy-config/devnet.json
  python3 scripts/demo_local.py --url http://127.0.0.1:5050

The devnet predeployed accounts are fetched from the node (devnet_getPredeployedAccounts) and imported into
deployments/devnet-accounts.json (git-ignored). Never reuse devnet keys anywhere else.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from deploy import ROOT, SNCAST, DeployError, Starknet  # noqa: E402
from eth_ref import address_key, array, byte_array, eth_address, keccak_int, sign_claim, u256  # noqa: E402

KYC = 1


class Args:
    def __init__(self, url, accounts_file, account):
        self.url, self.accounts_file, self.account, self.keystore, self.verbose = url, accounts_file, account, None, False


def import_accounts(url, accounts_file, n=3):
    sn = Starknet(Args(url, None, None))
    accs = sn.rpc("devnet_getPredeployedAccounts", {})["result"][:n]
    existing = json.loads(Path(accounts_file).read_text()) if Path(accounts_file).exists() else {}
    names = {k for net in existing.values() for k in net}
    for i, a in enumerate(accs):
        name = f"devnet{i}"
        if name in names:
            continue
        subprocess.run([SNCAST, "--accounts-file", accounts_file, "account", "import", "--url", url, "--name", name,
                        "--address", a["address"], "--private-key", a["private_key"], "--type", "oz", "--silent"],
                       cwd=ROOT, check=True, capture_output=True)
    return [a["address"] for a in accs]


def expect_failure(fn, needle):
    try:
        fn()
    except DeployError as e:
        if needle.encode().hex() in str(e) or needle in str(e):
            return
        raise DeployError(f"failed for an unexpected reason (wanted {needle!r}): {e}")
    raise DeployError(f"expected failure {needle!r} but the transaction succeeded")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--url", default="http://127.0.0.1:5050")
    ap.add_argument("--accounts-file", default=str(ROOT / "deployments" / "devnet-accounts.json"))
    ap.add_argument("--salt", default=None, help="suite salt (default: the first suite in deployments/devnet.json)")
    args = ap.parse_args()

    state = json.loads((ROOT / "deployments" / "devnet.json").read_text())
    C, K = state["contracts"], state["classes"]
    suite = C["suites"][args.salt or next(iter(C["suites"]))]
    token, ir, ctr, tir = suite["token"], suite["identityRegistry"], suite["claimTopicsRegistry"], suite["trustedIssuersRegistry"]

    Path(args.accounts_file).parent.mkdir(exist_ok=True)
    agent_addr, alice, bob = import_accounts(args.url, args.accounts_file)
    agent = Starknet(Args(args.url, args.accounts_file, "devnet0"))
    alice_sn = Starknet(Args(args.url, args.accounts_file, "devnet1"))

    print("1. KYC provider ClaimIssuer + signing key")
    issuer = agent.deploy(K["ClaimIssuer"], [agent_addr])
    kyc_priv = keccak_int(b"devnet-demo-kyc-signing-key (dummy)")
    signer = eth_address(kyc_priv)
    agent.invoke(issuer, "add_key", [*u256(address_key(signer)), *u256(3), *u256(1)])
    print(f"   issuer {issuer}, signer 0x{signer:040x}")

    print("2. require KYC, trust the issuer")
    agent.invoke(ctr, "add_claim_topic", u256(KYC))
    agent.invoke(tir, "add_trusted_issuer", [issuer, *array([KYC], u256)])

    print("3. investor ONCHAINIDs + signed claims + registration")
    ids, sigs = {}, {}
    for name, idx, wallet in (("alice", 1, alice), ("bob", 2, bob)):
        agent.invoke(C["idFactory"], "create_identity", [wallet, *byte_array(f"{name}-devnet-demo")])
        identity = agent.call(C["idFactory"], "get_identity", [wallet])[0]
        data = f"KYC=PASSED;ref=DEVNET-{name.upper()}-0001".encode()
        sig = sign_claim(kyc_priv, int(identity, 16), KYC, data)
        holder = Starknet(Args(args.url, args.accounts_file, f"devnet{idx}"))
        holder.invoke(identity, "add_claim", [*u256(KYC), *u256(1), issuer, *byte_array(sig), *byte_array(data), *byte_array("")])
        agent.invoke(ir, "register_identity", [wallet, identity, hex(840 if name == "alice" else 826)])
        ids[name], sigs[name] = identity, sig
        verified = int(agent.call(ir, "is_verified", [wallet])[0], 16) == 1
        print(f"   {name}: wallet {wallet}, ONCHAINID {identity}, verified={verified}")
        if not verified:
            raise DeployError(f"{name} should be verified")

    print("4. issuance and transfer")
    if int(agent.call(token, "paused")[0], 16) == 1:
        agent.invoke(token, "unpause")
    agent.invoke(token, "mint", [alice, *u256(1000)])
    alice_sn.invoke(token, "transfer", [bob, *u256(250)])
    bal = lambda w: int(agent.call(token, "balance_of", [w])[0], 16)  # noqa: E731
    print(f"   balances: alice {bal(alice)}, bob {bal(bob)}, supply {int(agent.call(token, 'total_supply')[0], 16)}")
    assert bal(alice) == 750 and bal(bob) == 250

    print("5. negative checks")
    expect_failure(lambda: alice_sn.invoke(token, "transfer", [agent_addr, *u256(1)]), "Transfer not possible")
    print("   transfer to an unregistered wallet: rejected")
    agent.invoke(issuer, "revoke_claim_by_signature", byte_array(sigs["bob"]))
    assert int(agent.call(ir, "is_verified", [bob])[0], 16) == 0
    expect_failure(lambda: alice_sn.invoke(token, "transfer", [bob, *u256(1)]), "Transfer not possible")
    print("   Bob's claim revoked: Bob no longer verified, transfer to Bob rejected")
    print("demo OK")


if __name__ == "__main__":
    try:
        main()
    except (DeployError, AssertionError) as e:
        print(f"error: {e}", file=sys.stderr)
        sys.exit(1)
