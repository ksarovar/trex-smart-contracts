"""Port of Hardhat `test/unit/token.test.ts`."""
from fixture import account_key, deploy_funded, deploy_identity, deploy_suite, issue_claim, new_investor, reverts

NOT_AGENT = "AgentRole: caller does not have the Agent role"
NOT_OWNER = "Ownable: caller is not the owner"


def test_metadata_and_wiring():
    s = deploy_suite()
    v = lambda m, a=None: s.view(s.token, m, a)  # noqa: E731
    assert v("name") == "Test Security Token" and v("symbol") == "TST" and v("decimals") == 0
    assert v("version") == "4.1.3" and v("total_supply") == 0 and not v("paused")
    assert v("identity_registry") == s.ir.app_id and v("compliance") == s.mc.app_id
    assert v("asset_id") == s.asset and v("onchain_id") != 0
    assert s.view(s.mc, "get_token_bound") == s.token.app_id


def test_owner_updates_token_information():
    s = deploy_suite()
    s.tx(s.token, "set_name", ["Renamed Test Token"])
    s.tx(s.token, "set_symbol", ["RTT"])
    s.tx(s.token, "set_onchain_id", [0])
    assert s.view(s.token, "name") == "Renamed Test Token" and s.view(s.token, "symbol") == "RTT"
    assert s.view(s.token, "onchain_id") == 0
    reverts(NOT_OWNER, s.tx, s.token, "set_name", ["x"], s.agent)
    reverts("invalid argument - empty string", s.tx, s.token, "set_symbol", [""])


def test_minting():
    s = deploy_suite()
    s.tx(s.token, "mint", [s.alice.address, 1000], s.agent)
    assert s.balance(s.alice) == 1000 and s.view(s.token, "total_supply") == 1000
    for who in (s.charlie, s.david, s.outsider):
        reverts("Identity is not verified.", s.tx, s.token, "mint", [who.address, 1], s.agent)
    for who in (s.admin, s.alice):
        reverts(NOT_AGENT, s.tx, s.token, "mint", [s.alice.address, 1], who)


def test_mint_requires_asa_opt_in():
    s = deploy_suite()
    acct, _ = new_investor(s, opt_in=False)
    reverts("receiver has not opted in to the asset", s.tx, s.token, "mint", [acct.address, 1], s.agent)
    s.chain.opt_in(acct, s.asset)
    s.tx(s.token, "mint", [acct.address, 5], s.agent)
    assert s.balance(acct) == 5


def test_batch_mint():
    s = deploy_suite()
    s.tx(s.token, "batch_mint", [[s.alice.address, s.bob.address], [10, 20]], s.agent)
    assert s.balance(s.alice) == 10 and s.balance(s.bob) == 20 and s.view(s.token, "total_supply") == 30


def test_burning():
    s = deploy_funded()
    s.tx(s.token, "burn", [s.alice.address, 100], s.agent)
    assert s.balance(s.alice) == 900 and s.view(s.token, "total_supply") == 1400
    reverts("cannot burn more than balance", s.tx, s.token, "burn", [s.bob.address, 501], s.agent)
    reverts(NOT_AGENT, s.tx, s.token, "burn", [s.bob.address, 1], s.alice)


def test_burning_into_frozen_tokens_unfreezes_shortfall():
    s = deploy_funded()
    s.tx(s.token, "freeze_partial_tokens", [s.alice.address, 900], s.agent)
    s.tx(s.token, "burn", [s.alice.address, 300], s.agent)
    assert s.view(s.token, "get_frozen_tokens", [s.alice.address]) == 700 and s.balance(s.alice) == 700


def test_transfers():
    s = deploy_funded()
    s.tx(s.token, "transfer", [s.bob.address, 300], s.alice)
    assert s.balance(s.alice) == 700 and s.balance(s.bob) == 800 and s.view(s.token, "total_supply") == 1500
    reverts("Insufficient Balance", s.tx, s.token, "transfer", [s.bob.address, 701], s.alice)
    s.tx(s.token, "batch_transfer", [[s.bob.address, s.bob.address], [100, 50]], s.alice)
    assert s.balance(s.bob) == 950


def test_approvals_and_transfer_from():
    s = deploy_funded()
    s.tx(s.token, "approve", [s.charlie.address, 100], s.alice)
    s.tx(s.token, "increase_allowance", [s.charlie.address, 50], s.alice)
    s.tx(s.token, "decrease_allowance", [s.charlie.address, 120], s.alice)
    assert s.view(s.token, "allowance", [s.alice.address, s.charlie.address]) == 30
    s.tx(s.token, "approve", [s.charlie.address, 400], s.alice)
    s.tx(s.token, "transfer_from", [s.alice.address, s.bob.address, 300], s.charlie)  # spender need not be verified
    assert s.view(s.token, "allowance", [s.alice.address, s.charlie.address]) == 100
    assert s.balance(s.alice) == 700 and s.balance(s.bob) == 800
    reverts("ERC20: insufficient allowance", s.tx, s.token, "transfer_from", [s.alice.address, s.bob.address, 101], s.charlie)
    reverts("Transfer not possible", s.tx, s.token, "transfer_from", [s.alice.address, s.charlie.address, 10], s.charlie)
    reverts("ERC20: decreased allowance below zero", s.tx, s.token, "decrease_allowance", [s.charlie.address, 101], s.alice)


def test_balances_sum_to_supply():
    s = deploy_funded()
    total = lambda: s.balance(s.alice) + s.balance(s.bob)  # noqa: E731
    s.tx(s.token, "transfer", [s.bob.address, 123], s.alice)
    s.tx(s.token, "burn", [s.bob.address, 23], s.agent)
    s.tx(s.token, "mint", [s.alice.address, 77], s.agent)
    assert total() == s.view(s.token, "total_supply") == 1554


def test_ownership_and_agents():
    s = deploy_suite()
    assert s.view(s.token, "owner") == s.admin.address
    assert s.view(s.token, "is_agent", [s.agent.address]) and not s.view(s.token, "is_agent", [s.admin.address])
    s.tx(s.token, "add_agent", [s.bob.address])
    assert s.view(s.token, "is_agent", [s.bob.address])
    reverts("Roles: account already has role", s.tx, s.token, "add_agent", [s.bob.address])
    s.tx(s.token, "remove_agent", [s.bob.address])
    reverts("Roles: account does not have role", s.tx, s.token, "remove_agent", [s.bob.address])
    reverts(NOT_OWNER, s.tx, s.token, "add_agent", [s.agent.address], s.agent)
    reverts(NOT_OWNER, s.tx, s.token, "transfer_ownership", [s.agent.address], s.agent)
    s.tx(s.token, "transfer_ownership", [s.bob.address])
    s.tx(s.token, "set_name", ["New Owner Name"], s.bob)
    assert s.view(s.token, "name") == "New Owner Name"
    reverts(NOT_OWNER, s.tx, s.token, "set_name", ["x"], s.admin)
