#!/usr/bin/env python3
"""
End-to-end demo on a LOCAL network (dummy data only), after `scripts/deploy.py --network localnet`:

  1. a KYC provider deploys its ClaimIssuer and registers an Ethereum (secp256k1) claim-signing key
  2. a token suite is deployed through the TREXGateway -> TREXFactory (one application call)
  3. Alice and Bob get ONCHAINIDs from the IdFactory, store KYC claims signed by the provider, opt in to the ASA
     and are registered by the agent
  4. the agent unpauses and mints; Alice transfers to Bob
  5. negative checks: direct ASA transfer (refused by the network: holdings are frozen), transfer to an unregistered
     wallet, transfer after the provider revoked Bob's claim

  python3 scripts/demo_local.py
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import json  # noqa: E402

import algokit_utils as au  # noqa: E402
import eth_ref  # noqa: E402
from algosdk import encoding  # noqa: E402
from trex import KYC, Chain, TxError, addr_int, claim_details, token_details  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent


def main() -> int:
    state = json.loads((ROOT / "deployments" / "localnet.json").read_text())
    A = state["apps"]
    c = Chain()
    if c.algorand.client.algod.suggested_params().gen in ("testnet-v1.0", "mainnet-v1.0"):
        raise SystemExit("demo_local.py only runs on a local network")
    deployer = c.dispenser
    issuer_owner, agent, kyc, alice, bob, stranger = (c.account(a) for a in (20, 20, 20, 10, 10, 10))

    print("1. KYC provider: ClaimIssuer + secp256k1 signing key")
    issuer = c.deploy("ClaimIssuer", kyc, [kyc.address], fund=1)
    c.call(issuer, "initialize", [], kyc)
    kyc_priv = eth_ref.keccak_int(b"python-trex/localnet-demo-kyc-key (dummy)")
    signer = eth_ref.eth_address(kyc_priv)
    c.call(issuer, "add_key", [eth_ref.keccak256(signer.to_bytes(32, "big")), 3, 1], kyc)
    print(f"   ClaimIssuer app {issuer.app_id}, signer 0x{signer:040x}")

    print("2. token suite through the TREXGateway")
    gw = c.client("TREXGateway", A["trexGateway"], deployer)
    if not c.view(gw, "is_deployer", [deployer.address]):
        c.call(gw, "add_deployer", [deployer.address], deployer)
    name = f"Localnet Demo Bond {issuer.app_id}"
    details = token_details(issuer_owner.address, name, "LDB", 0, ir_agents=[agent.address], token_agents=[agent.address])
    token_id = c.call(gw, "deploy_trex_suite", [details, claim_details([KYC], [issuer.app_id], [[KYC]])], deployer)
    token = c.client("Token", token_id)
    asset = c.view(token, "asset_id")
    ir = c.client("IdentityRegistry", c.view(token, "identity_registry"))
    print(f"   token app {token_id}, ASA {asset}, identity registry {ir.app_id}, token ONCHAINID {c.view(token, 'onchain_id')}")

    print("3. investors: ONCHAINID + signed KYC claim + opt-in + registration")
    id_factory = c.client("IdFactory", A["idFactory"], deployer)
    for who, label, country in ((alice, "alice", 840), (bob, "bob", 826)):
        ident_id = c.call(id_factory, "create_identity", [who.address, f"{label}-{token_id}"], deployer)
        ident = c.client("Identity", ident_id)
        data = f"KYC=PASSED;ref=LOCALNET-{label.upper()}".encode()
        sig = eth_ref.sign_claim(kyc_priv, addr_int(ident.app_address), KYC, data)
        c.call(ident, "add_claim", [KYC, 1, issuer.app_id, sig, data, ""], who)
        c.opt_in(who, asset)
        c.call(ir, "register_identity", [who.address, ident_id, country], agent)
        print(f"   {label}: ONCHAINID {ident_id}, verified = {c.view(ir, 'is_verified', [who.address])}")

    print("4. issuance and transfer")
    c.call(token, "unpause", [], agent)
    c.call(token, "mint", [alice.address, 1000], agent)
    c.call(token, "transfer", [bob.address, 250], alice)
    bal = lambda w: c.view(token, "balance_of", [w.address])  # noqa: E731
    print(f"   balances: alice {bal(alice)}, bob {bal(bob)}, supply {c.view(token, 'total_supply')}")

    print("5. negative checks")
    try:
        c.algorand.send.asset_transfer(au.AssetTransferParams(sender=alice.address, receiver=bob.address, asset_id=asset, amount=1))
        print("   UNEXPECTED: direct ASA transfer succeeded")
    except Exception as e:  # noqa: BLE001
        print(f"   direct ASA transfer refused by the network: {'frozen' in str(e)}")
    c.opt_in(stranger, asset)
    try:
        c.call(token, "transfer", [stranger.address, 1], alice)
    except TxError as e:
        print(f"   transfer to an unregistered wallet: {e}")
    claim_id = eth_ref.keccak256(encoding.decode_address(issuer.app_address) + KYC.to_bytes(32, "big"))
    bob_id = c.view(ir, "identity", [bob.address])
    c.call(issuer, "revoke_claim", [claim_id, bob_id], kyc)
    try:
        c.call(token, "transfer", [bob.address, 1], alice)
    except TxError as e:
        print(f"   Bob's claim revoked, transfer to Bob: {e}")
    print("demo OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
