"""ARC-20 Smart ASA behaviour: the T-REX token is a real ASA that only the token app can move."""
from fixture import deploy_funded, deploy_suite, reverts
import algokit_utils as au
import pytest

NOT_AGENT = "AgentRole: caller does not have the Agent role"


def test_asset_is_a_controlled_smart_asa():
    s = deploy_suite()
    params = s.chain.algorand.client.algod.asset_info(s.asset)["params"]
    app = s.token.app_address
    assert params["default-frozen"] is True
    assert params["manager"] == params["reserve"] == params["freeze"] == params["clawback"] == app
    assert params["unit-name"] == "TST" and params["name"] == "Test Security Token" and params["decimals"] == 0


def test_direct_wallet_transfer_is_impossible():
    s = deploy_funded()
    with pytest.raises(Exception, match="frozen"):
        s.chain.algorand.send.asset_transfer(au.AssetTransferParams(sender=s.alice.address, receiver=s.bob.address, asset_id=s.asset, amount=1))
    with pytest.raises(Exception):  # holders cannot unfreeze themselves
        s.chain.algorand.send.asset_freeze(au.AssetFreezeParams(sender=s.alice.address, asset_id=s.asset, account=s.alice.address, frozen=False))
    assert s.balance(s.alice) == 1000


def test_arc20_entry_points():
    s = deploy_funded()
    a = s.asset
    s.tx(s.token, "asset_transfer", [a, 100, s.alice.address, s.bob.address], s.alice)  # holder transfer
    assert s.balance(s.bob) == 600
    s.tx(s.token, "asset_transfer", [a, 50, s.token.app_address, s.alice.address], s.agent)  # mint from reserve
    s.tx(s.token, "asset_transfer", [a, 25, s.bob.address, s.token.app_address], s.agent)  # burn into reserve
    s.tx(s.token, "asset_transfer", [a, 5, s.bob.address, s.alice.address], s.agent)  # forced transfer
    assert s.balance(s.alice) == 955 and s.balance(s.bob) == 570
    assert s.view(s.token, "get_circulating_supply", [a]) == s.view(s.token, "total_supply") == 1525
    reverts(NOT_AGENT, s.tx, s.token, "asset_transfer", [a, 1, s.bob.address, s.alice.address], s.alice)
    s.tx(s.token, "account_freeze", [a, s.bob.address, True], s.agent)
    assert s.view(s.token, "get_account_is_frozen", [a, s.bob.address]) and s.view(s.token, "is_frozen", [s.bob.address])
    s.tx(s.token, "account_freeze", [a, s.bob.address, False], s.agent)
    s.tx(s.token, "asset_freeze", [a, True], s.agent)
    assert s.view(s.token, "get_asset_is_frozen", [a]) and s.view(s.token, "paused")
    reverts("Pausable: paused", s.tx, s.token, "asset_transfer", [a, 1, s.alice.address, s.bob.address], s.alice)
    s.tx(s.token, "asset_freeze", [a, False], s.agent)
    cfg = s.view(s.token, "get_asset_config", [a])
    assert cfg[2] is True and cfg[3] == "TST" and cfg[7] == s.token.app_address
    assert s.view(s.token, "get_optin_min_balance", [a]) == 100_000
