"""Port of Hardhat `test/e2e/lifecycle.test.ts`: one issuance lifecycle (dummy data)."""
from algosdk import abi
from fixture import KYC, account_key, claim_id, deploy_suite, issue_claim, reverts


def test_full_issuance_lifecycle():
    s = deploy_suite()
    t = s.token
    # 1. onboarding
    assert not s.verified(s.charlie)
    issue_claim(s, s.ids["charlie"], s.charlie, s.kyc_priv, data=b"KYC=PASSED;ref=C")
    assert s.verified(s.charlie)
    # 2. primary issuance
    s.tx(t, "batch_mint", [[s.alice.address, s.bob.address, s.charlie.address], [1000, 500, 250]], s.agent)
    assert s.view(t, "total_supply") == 1750
    # 3. secondary trading incl. allowance settlement
    s.tx(t, "transfer", [s.bob.address, 100], s.alice)
    s.tx(t, "approve", [s.alice.address, 50], s.charlie)
    s.tx(t, "transfer_from", [s.charlie.address, s.bob.address, 50], s.alice)
    assert s.balance(s.bob) == 650 and s.balance(s.charlie) == 200
    # 4. extra compliance module halts trading, then is removed
    m = s.chain.deploy("TestModule", s.admin, bare=True, fund=0.5)
    s.tx(s.mc, "add_module", [m.app_id])
    s.tx(s.mc, "call_module_function", [m.app_id, [abi.Method.from_signature("block_module(bool)void").get_selector(), b"\x80"]])
    reverts("Transfer not possible", s.tx, t, "transfer", [s.bob.address, 1], s.alice)
    s.tx(s.mc, "remove_module", [m.app_id])
    # 5. KYC revoked: Charlie keeps his tokens but cannot receive
    s.tx(s.issuer, "revoke_claim", [claim_id(s.issuer.app_address, KYC), s.ids["charlie"].app_id], s.kyc)
    reverts("Transfer not possible", s.tx, t, "transfer", [s.charlie.address, 1], s.alice)
    s.tx(t, "transfer", [s.alice.address, 100], s.charlie)
    # 6. regulator freeze + forced transfer
    s.tx(t, "set_address_frozen", [s.charlie.address, True], s.agent)
    reverts("wallet is frozen", s.tx, t, "transfer", [s.alice.address, 1], s.charlie)
    s.tx(t, "forced_transfer", [s.charlie.address, s.alice.address, 100], s.agent)
    assert s.balance(s.charlie) == 0
    # 7. Bob loses his wallet: recovery after he authorises the new one on his ONCHAINID
    new = s.chain.account(20)
    s.chain.opt_in(new, s.asset)
    s.tx(s.ids["bob"], "add_key", [account_key(new.address), 1, 1], s.bob)
    s.tx(t, "recovery_address", [s.bob.address, new.address, s.ids["bob"].app_id], s.agent)
    assert s.balance(new) == 650 and not s.view(s.ir, "contains", [s.bob.address]) and s.verified(new)
    # 8. maturity: pause and redeem everything
    s.tx(t, "pause", [], s.agent)
    s.tx(t, "batch_burn", [[s.alice.address, new.address], [s.balance(s.alice), 650]], s.agent)
    assert s.view(t, "total_supply") == 0
