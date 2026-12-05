"""Port of Hardhat `test/unit/legacy-compliance.test.ts`: the 8 legacy compliance contracts bound with set_compliance."""
from fixture import DE, FR, GB, US, deploy_funded, deploy_suite, reset_time, reverts, time_travel

NOT_OWNER = "Ownable: caller is not the owner"
DAY, MONTH = 86_400, 2_592_000


def bind(s, name):
    c = s.chain.deploy(name, s.admin, [s.admin.address], fund=1)
    s.tx(s.token, "set_compliance", [c.app_id])
    return c


def test_default_compliance_and_basic_component():
    s = deploy_funded()
    c = bind(s, "DefaultCompliance")
    assert s.view(c, "token_bound") == s.token.app_id and s.view(c, "is_token_bound", [s.token.app_id])
    s.tx(s.token, "transfer", [s.bob.address, 10], s.alice)
    s.tx(c, "add_token_agent", [s.charlie.address])
    assert s.view(c, "is_token_agent", [s.charlie.address])
    reverts("This Agent is already registered", s.tx, c, "add_token_agent", [s.charlie.address])
    reverts(NOT_OWNER, s.tx, c, "add_token_agent", [s.alice.address], s.alice)
    s.tx(c, "remove_token_agent", [s.charlie.address])
    reverts("This Agent is not registered yet", s.tx, c, "remove_token_agent", [s.charlie.address])
    reverts("only owner or token can call", s.tx, c, "bind_token", [1], s.attacker)


def test_country_restrictions():
    s = deploy_funded()
    c = bind(s, "CountryRestrictionsCompliance")
    s.tx(c, "add_country_restriction", [GB])
    assert s.view(c, "is_country_restricted", [GB])
    assert not s.view(c, "compliance_check_on_country_restrictions", [s.alice.address, s.bob.address, 1])
    reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)
    reverts("country already restricted", s.tx, c, "add_country_restriction", [GB])
    reverts(NOT_OWNER, s.tx, c, "add_country_restriction", [US], s.agent)
    s.tx(c, "remove_country_restriction", [GB])
    reverts("country not restricted", s.tx, c, "remove_country_restriction", [GB])
    s.tx(s.token, "transfer", [s.bob.address, 1], s.alice)
    s.tx(c, "batch_restrict_countries", [[DE, FR]])
    assert s.view(c, "is_country_restricted", [FR])
    s.tx(c, "batch_unrestrict_countries", [[DE, FR]])
    assert not s.view(c, "is_country_restricted", [DE])
    reverts("error : this address is not a token bound to the compliance contract", s.tx, c, "created", [s.attacker.address, 1], s.attacker)


def test_country_whitelisting():
    s = deploy_funded()
    c = bind(s, "CountryWhitelistingCompliance")
    reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)
    s.tx(c, "whitelist_country", [GB])
    assert s.view(c, "compliance_check_on_country_whitelisting", [s.alice.address, s.bob.address, 1])
    s.tx(s.token, "transfer", [s.bob.address, 1], s.alice)
    reverts("country already whitelisted", s.tx, c, "whitelist_country", [GB])
    s.tx(c, "un_whitelist_country", [GB])
    reverts("country not whitelisted", s.tx, c, "un_whitelist_country", [GB])
    s.tx(c, "batch_whitelist_countries", [[US, GB]])
    s.tx(c, "batch_un_whitelist_countries", [[US]])
    assert not s.view(c, "is_country_whitelisted", [US]) and s.view(c, "is_country_whitelisted", [GB])


def test_max_balance():
    s = deploy_suite()
    c = bind(s, "MaxBalanceCompliance")
    s.tx(c, "set_max_balance", [1000])
    s.tx(s.token, "mint", [s.alice.address, 1000], s.agent)
    s.tx(s.token, "mint", [s.bob.address, 600], s.agent)
    assert s.view(c, "id_balance", [s.ids["alice"].app_id]) == 1000
    assert not s.view(c, "compliance_check_on_max_balance", [s.bob.address, s.alice.address, 1])
    reverts("Compliance not followed", s.tx, s.token, "mint", [s.alice.address, 1], s.agent)
    reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 401], s.alice)
    s.tx(s.token, "transfer", [s.bob.address, 400], s.alice)
    assert s.view(c, "id_balance", [s.ids["bob"].app_id]) == 1000
    s.tx(s.token, "burn", [s.bob.address, 100], s.agent)
    assert s.view(c, "id_balance", [s.ids["bob"].app_id]) == 900


def test_supply_limit():
    s = deploy_suite()
    c = bind(s, "SupplyLimitCompliance")
    s.tx(c, "set_supply_limit", [1500])
    assert s.view(c, "compliance_check_on_supply_limit", [s.alice.address, s.bob.address, 1])
    s.tx(s.token, "mint", [s.alice.address, 1000], s.agent)
    s.tx(s.token, "mint", [s.bob.address, 500], s.agent)
    reverts("cannot mint more tokens", s.tx, s.token, "mint", [s.alice.address, 1], s.agent)
    s.tx(s.token, "burn", [s.bob.address, 10], s.agent)
    s.tx(s.token, "mint", [s.alice.address, 10], s.agent)
    assert s.view(s.token, "total_supply") == 1500


def test_approve_transfer():
    s = deploy_funded()
    c = bind(s, "ApproveTransferCompliance")
    reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 100], s.alice)
    s.tx(c, "approve_transfer", [s.alice.address, s.bob.address, 100], s.agent)
    assert s.view(c, "compliance_check_on_approve_transfer", [s.alice.address, s.bob.address, 100])
    reverts("transfer already approved", s.tx, c, "approve_transfer", [s.alice.address, s.bob.address, 100])
    reverts("can be called only by Admin address", s.tx, c, "approve_transfer", [s.attacker.address, s.bob.address, 1], s.attacker)
    s.tx(s.token, "transfer", [s.bob.address, 100], s.alice)
    assert not s.view(c, "is_transfer_approved", [s.alice.address, s.bob.address, 100])
    s.tx(c, "approve_transfer", [s.bob.address, s.alice.address, 5])
    s.tx(c, "remove_approval", [s.bob.address, s.alice.address, 5])
    reverts("transfer not approved yet", s.tx, c, "remove_approval", [s.bob.address, s.alice.address, 5])
    # `approveAndTransfer` equivalent on Algorand: approval + transfer_from by an approved spender
    s.tx(s.token, "approve", [s.charlie.address, 50], s.bob)
    s.tx(c, "approve_transfer", [s.bob.address, s.alice.address, 50])
    s.tx(s.token, "transfer_from", [s.bob.address, s.alice.address, 50], s.charlie)
    assert s.balance(s.alice) == 950


def test_day_month_limits():
    s = deploy_funded()
    try:
        c = bind(s, "DayMonthLimitsCompliance")
        s.tx(c, "set_daily_limit", [100])
        s.tx(c, "set_monthly_limit", [250])
        reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 101], s.alice)
        assert not s.view(c, "compliance_check_on_day_month_limits", [s.alice.address, s.bob.address, 101])
        s.tx(s.token, "transfer", [s.bob.address, 60], s.alice)
        s.tx(s.token, "transfer", [s.bob.address, 40], s.alice)
        counters = s.view(c, "users_counters", [s.ids["alice"].app_id])
        assert counters[0] == 100 and counters[1] == 100
        reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)
        time_travel(s.chain, DAY + 60)
        s.tx(s.token, "transfer", [s.bob.address, 100], s.alice)
        reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)
        time_travel(s.chain, DAY + 60)
        s.tx(s.token, "transfer", [s.bob.address, 50], s.alice)
        reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)  # month cap reached
        time_travel(s.chain, MONTH)
        s.tx(s.token, "transfer", [s.bob.address, 100], s.alice)
        s.tx(s.token, "forced_transfer", [s.alice.address, s.bob.address, 300], s.agent)  # forced transfers skip checks
        s.tx(c, "add_token_agent", [s.alice.address])  # registered token agents are exempt
        s.tx(s.token, "transfer", [s.bob.address, 250], s.alice)
    finally:
        reset_time(s.chain)


def test_exchange_monthly_limits():
    s = deploy_funded()
    try:
        c = bind(s, "ExchangeMonthlyLimitsCompliance")
        bob_id, alice_id = s.ids["bob"].app_id, s.ids["alice"].app_id
        s.tx(c, "add_exchange_id", [bob_id])
        s.tx(c, "set_exchange_monthly_limit", [bob_id, 200])
        assert s.view(c, "is_exchange_id", [bob_id]) and s.view(c, "get_exchange_monthly_limit", [bob_id]) == 200
        reverts("ONCHAINID already tagged as exchange", s.tx, c, "add_exchange_id", [bob_id])
        reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 201], s.alice)
        assert not s.view(c, "compliance_check_on_exchange_monthly_limits", [s.alice.address, s.bob.address, 201])
        s.tx(s.token, "transfer", [s.bob.address, 150], s.alice)
        assert s.view(c, "get_monthly_counter", [bob_id, alice_id]) == 150  # keyed [exchange][investor]
        reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 51], s.alice)
        s.tx(s.token, "transfer", [s.alice.address, 600], s.bob)  # out of the exchange: unlimited
        time_travel(s.chain, MONTH + 60)
        s.tx(s.token, "transfer", [s.bob.address, 200], s.alice)
        s.tx(c, "remove_exchange_id", [bob_id])
        reverts("ONCHAINID not tagged as exchange", s.tx, c, "remove_exchange_id", [bob_id])
        s.tx(s.token, "transfer", [s.bob.address, 500], s.alice)
    finally:
        reset_time(s.chain)
