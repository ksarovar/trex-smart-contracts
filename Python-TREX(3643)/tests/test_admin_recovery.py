"""Port of Hardhat `test/unit/admin.test.ts` + `recovery.test.ts`."""
from fixture import account_key, deploy_funded, deploy_identity, reverts

NOT_AGENT = "AgentRole: caller does not have the Agent role"


def test_pause_blocks_transfers_not_agent_ops():
    s = deploy_funded()
    s.tx(s.token, "pause", [], s.agent)
    assert s.view(s.token, "paused")
    reverts("Pausable: paused", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)
    reverts("Pausable: paused", s.tx, s.token, "pause", [], s.agent)
    s.tx(s.token, "mint", [s.alice.address, 1], s.agent)
    s.tx(s.token, "forced_transfer", [s.alice.address, s.bob.address, 1], s.agent)
    reverts(NOT_AGENT, s.tx, s.token, "unpause", [], s.alice)
    s.tx(s.token, "unpause", [], s.agent)
    reverts("Pausable: not paused", s.tx, s.token, "unpause", [], s.agent)
    s.tx(s.token, "transfer", [s.bob.address, 1], s.alice)


def test_wallet_freeze():
    s = deploy_funded()
    s.tx(s.token, "set_address_frozen", [s.alice.address, True], s.agent)
    assert s.view(s.token, "is_frozen", [s.alice.address])
    reverts("wallet is frozen", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)
    reverts("wallet is frozen", s.tx, s.token, "transfer", [s.alice.address, 1], s.bob)
    s.tx(s.token, "set_address_frozen", [s.alice.address, False], s.agent)
    s.tx(s.token, "transfer", [s.bob.address, 1], s.alice)
    s.tx(s.token, "batch_set_address_frozen", [[s.alice.address, s.bob.address], [True, True]], s.agent)
    assert s.view(s.token, "is_frozen", [s.bob.address])
    reverts(NOT_AGENT, s.tx, s.token, "set_address_frozen", [s.bob.address, False], s.alice)


def test_partial_freeze():
    s = deploy_funded()
    s.tx(s.token, "freeze_partial_tokens", [s.alice.address, 600], s.agent)
    assert s.view(s.token, "get_frozen_tokens", [s.alice.address]) == 600
    reverts("Insufficient Balance", s.tx, s.token, "transfer", [s.bob.address, 401], s.alice)
    s.tx(s.token, "transfer", [s.bob.address, 400], s.alice)
    reverts("Amount exceeds available balance", s.tx, s.token, "freeze_partial_tokens", [s.alice.address, 1], s.agent)
    reverts("Amount should be less than or equal to frozen tokens", s.tx, s.token, "unfreeze_partial_tokens", [s.alice.address, 601], s.agent)
    s.tx(s.token, "unfreeze_partial_tokens", [s.alice.address, 600], s.agent)
    s.tx(s.token, "batch_freeze_partial_tokens", [[s.alice.address, s.bob.address], [10, 20]], s.agent)
    s.tx(s.token, "batch_unfreeze_partial_tokens", [[s.alice.address, s.bob.address], [5, 5]], s.agent)
    assert s.view(s.token, "get_frozen_tokens", [s.alice.address]) == 5 and s.view(s.token, "get_frozen_tokens", [s.bob.address]) == 15


def test_forced_transfer():
    s = deploy_funded()
    s.tx(s.token, "freeze_partial_tokens", [s.alice.address, 900], s.agent)
    s.tx(s.token, "forced_transfer", [s.alice.address, s.bob.address, 500], s.agent)
    assert s.balance(s.alice) == 500 and s.view(s.token, "get_frozen_tokens", [s.alice.address]) == 500
    reverts("Transfer not possible", s.tx, s.token, "forced_transfer", [s.alice.address, s.charlie.address, 1], s.agent)
    reverts("sender balance too low", s.tx, s.token, "forced_transfer", [s.alice.address, s.bob.address, 501], s.agent)
    reverts(NOT_AGENT, s.tx, s.token, "forced_transfer", [s.bob.address, s.alice.address, 1], s.alice)
    s.tx(s.token, "batch_forced_transfer", [[s.alice.address, s.bob.address], [s.bob.address, s.alice.address], [100, 100]], s.agent)
    assert s.balance(s.alice) == 500


def test_batch_length_mismatch():
    s = deploy_funded()
    reverts("array lengths differ", s.tx, s.token, "batch_mint", [[s.alice.address], [1, 2]], s.agent)
    reverts("array lengths differ", s.tx, s.token, "batch_forced_transfer", [[s.alice.address], [s.bob.address, s.bob.address], [1]], s.agent)
    reverts("array lengths differ", s.tx, s.token, "batch_transfer", [[s.bob.address], []], s.alice)


def test_wallet_recovery_moves_balance_freeze_and_identity():
    s = deploy_funded()
    new = s.chain.account(20)
    s.chain.opt_in(new, s.asset)
    s.tx(s.token, "freeze_partial_tokens", [s.alice.address, 200], s.agent)
    s.tx(s.token, "set_address_frozen", [s.alice.address, True], s.agent)
    s.tx(s.ids["alice"], "add_key", [account_key(new.address), 1, 1], s.alice)
    assert s.tx(s.token, "recovery_address", [s.alice.address, new.address, s.ids["alice"].app_id], s.agent)
    assert s.balance(s.alice) == 0 and s.balance(new) == 1000
    assert s.view(s.token, "get_frozen_tokens", [new.address]) == 200 and s.view(s.token, "is_frozen", [new.address])
    assert not s.view(s.ir, "contains", [s.alice.address]) and s.view(s.ir, "identity", [new.address]) == s.ids["alice"].app_id
    assert s.view(s.ir, "investor_country", [new.address]) == 840 and s.view(s.token, "total_supply") == 1500


def test_recovery_requires_key_and_balance():
    s = deploy_funded()
    new = s.chain.account(20)
    s.chain.opt_in(new, s.asset)
    reverts("Recovery not possible", s.tx, s.token, "recovery_address", [s.alice.address, new.address, s.ids["alice"].app_id], s.agent)
    reverts("no tokens to recover", s.tx, s.token, "recovery_address", [s.charlie.address, new.address, s.ids["charlie"].app_id], s.agent)
    s.tx(s.ids["alice"], "add_key", [account_key(new.address), 1, 1], s.alice)
    reverts(NOT_AGENT, s.tx, s.token, "recovery_address", [s.alice.address, new.address, s.ids["alice"].app_id], s.alice)
    evil = deploy_identity(s.chain, s.attacker)
    reverts("Recovery not possible", s.tx, s.token, "recovery_address", [s.alice.address, new.address, evil.app_id], s.agent)
