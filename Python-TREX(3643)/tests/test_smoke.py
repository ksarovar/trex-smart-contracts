from fixture import deploy_funded


def test_suite_deploys_and_transfers():
    s = deploy_funded()
    assert s.verified(s.alice) and s.verified(s.bob)
    assert not s.verified(s.charlie) and not s.verified(s.david)
    assert s.balance(s.alice) == 1000 and s.balance(s.bob) == 500
    assert s.view(s.token, "total_supply") == 1500
    s.tx(s.token, "transfer", [s.bob.address, 300], s.alice, pads=3)
    assert s.balance(s.alice) == 700 and s.balance(s.bob) == 800
