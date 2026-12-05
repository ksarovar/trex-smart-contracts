"""Port of Hardhat `test/security/adversarial.test.ts` + property tests (randomised, fixed seed)."""
import random

import eth_ref
from algosdk import encoding
from fixture import KYC, US, account_key, claim_id, deploy_funded, deploy_identity, reverts


def test_unverified_wallets_cannot_receive_by_any_path():
    s = deploy_funded()
    x = s.attacker
    reverts("Transfer not possible", s.tx, s.token, "transfer", [x.address, 1], s.alice)
    s.tx(s.token, "approve", [x.address, 100], s.alice)
    reverts("Transfer not possible", s.tx, s.token, "transfer_from", [s.alice.address, x.address, 1], x)
    reverts("Transfer not possible", s.tx, s.token, "batch_transfer", [[s.bob.address, x.address], [1, 1]], s.alice)
    reverts("Transfer not possible", s.tx, s.token, "forced_transfer", [s.alice.address, x.address, 1], s.agent)
    reverts("Identity is not verified.", s.tx, s.token, "mint", [x.address, 1], s.agent)
    reverts("Transfer not possible", s.tx, s.token, "asset_transfer", [s.asset, 1, s.alice.address, x.address], s.alice)
    assert s.balance(x) == 0


def test_attacker_cannot_self_verify_or_replay_claims():
    s = deploy_funded()
    evil = deploy_identity(s.chain, s.attacker)
    s.tx(evil, "add_claim", [KYC, 1, evil.app_id, b"", b"KYC=PASSED", ""], s.attacker)  # self-issued: not trusted
    s.tx(s.ir, "register_identity", [s.attacker.address, evil.app_id, US], s.agent)
    assert not s.verified(s.attacker)
    _t, _s, _i, sig, data, _u = s.view(s.ids["alice"], "get_claim", [claim_id(s.issuer.app_address, KYC)])
    reverts("invalid claim", s.tx, evil, "add_claim", [KYC, 1, s.issuer.app_id, bytes(sig), bytes(data), ""], s.attacker)  # bound to Alice's identity
    reverts("Permissions: Sender does not have management key", s.tx, s.ids["alice"], "add_key", [account_key(s.attacker.address), 1, 1], s.attacker)


def test_spoofed_hooks_and_overdraw():
    s = deploy_funded()
    reverts("error : this address is not a token bound to the compliance contract", s.tx, s.mc, "transferred",
            [s.alice.address, s.attacker.address, 1000], s.attacker)
    s.tx(s.token, "approve", [s.charlie.address, 600], s.alice)
    s.tx(s.token, "transfer", [s.bob.address, 500], s.alice)
    reverts("Insufficient Balance", s.tx, s.token, "transfer_from", [s.alice.address, s.bob.address, 600], s.charlie)
    assert s.view(s.token, "total_supply") == 1500


def test_frozen_tokens_cannot_be_spent_via_allowance():
    s = deploy_funded()
    s.tx(s.token, "freeze_partial_tokens", [s.alice.address, 1000], s.agent)
    s.tx(s.token, "approve", [s.bob.address, 1000], s.alice)
    reverts("Insufficient Balance", s.tx, s.token, "transfer_from", [s.alice.address, s.bob.address, 1], s.bob)


def test_self_transfer_keeps_balance():
    s = deploy_funded()
    s.tx(s.token, "transfer", [s.alice.address, 400], s.alice)
    assert s.balance(s.alice) == 1000


def test_zero_value_transfer_rejected_by_compliance():
    s = deploy_funded()
    reverts("No transfer of value", s.tx, s.token, "transfer", [s.bob.address, 0], s.alice)


def test_recovery_cannot_hijack():
    s = deploy_funded()
    reverts("Recovery not possible", s.tx, s.token, "recovery_address", [s.alice.address, s.attacker.address, s.ids["alice"].app_id], s.agent)


def test_claims_signed_by_another_issuers_key_are_invalid():
    s = deploy_funded()
    stranger_key = eth_ref.keccak_int(b"stranger")
    a = s.ids["charlie"]
    sig = eth_ref.sign_claim(stranger_key, int.from_bytes(encoding.decode_address(a.app_address), "big"), KYC, b"KYC")
    reverts("invalid claim", s.tx, a, "add_claim", [KYC, 1, s.issuer.app_id, sig, b"KYC", ""], s.charlie)


def test_property_transfers_conserve_supply():
    s = deploy_funded()
    rng = random.Random(3643)
    for _ in range(12):
        x, y = rng.randint(1, s.balance(s.alice)), rng.randint(1, s.balance(s.bob))
        s.tx(s.token, "transfer", [s.bob.address, x], s.alice)
        s.tx(s.token, "transfer", [s.alice.address, y], s.bob)
        assert s.balance(s.alice) + s.balance(s.bob) == s.view(s.token, "total_supply") == 1500


def test_property_free_balance_bound():
    s = deploy_funded()
    rng = random.Random(42)
    for _ in range(8):
        frozen = s.view(s.token, "get_frozen_tokens", [s.alice.address])
        bal = s.balance(s.alice)
        extra = rng.randint(0, bal - frozen)
        if extra:
            s.tx(s.token, "freeze_partial_tokens", [s.alice.address, extra], s.agent)
        free = bal - frozen - extra
        amount = rng.randint(1, max(1, bal))
        if amount <= free:
            s.tx(s.token, "transfer", [s.bob.address, amount], s.alice)
            assert s.balance(s.alice) == bal - amount
        else:
            reverts("Insufficient Balance", s.tx, s.token, "transfer", [s.bob.address, amount], s.alice)
            assert s.balance(s.alice) == bal
        still = s.view(s.token, "get_frozen_tokens", [s.alice.address])
        if still:
            s.tx(s.token, "unfreeze_partial_tokens", [s.alice.address, still], s.agent)


def test_property_mint_burn_accounting():
    s = deploy_funded()
    rng = random.Random(7)
    supply, bob = 1500, 500
    for _ in range(10):
        m = rng.randint(1, 10_000)
        s.tx(s.token, "mint", [s.bob.address, m], s.agent)
        b = rng.randint(1, bob + m)
        s.tx(s.token, "burn", [s.bob.address, b], s.agent)
        supply, bob = supply + m - b, bob + m - b
        assert s.view(s.token, "total_supply") == supply and s.balance(s.bob) == bob
