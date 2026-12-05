"""Port of Hardhat `test/unit/compliance.test.ts` + `modules.test.ts`."""
from algosdk import abi
from fixture import deploy_funded, deploy_suite, issue_claim, reverts

NOT_OWNER = "Ownable: caller is not the owner"


def sel(sig: str) -> bytes:
    return abi.Method.from_signature(sig).get_selector()


def block(s, blocked: bool):
    s.tx(s.mc, "call_module_function", [s.test_module.app_id, [sel("block_module(bool)void"), b"\x80" if blocked else b"\x00"]])


def test_module_wiring():
    s = deploy_suite()
    m = s.test_module
    assert s.view(s.mc, "get_modules") == [m.app_id] and s.view(s.mc, "is_module_bound", [m.app_id])
    assert s.view(m, "is_compliance_bound", [s.mc.app_id]) and s.view(m, "is_plug_and_play") and s.view(m, "name") == "TestModule"


def test_blocking_module_stops_transfers_and_mints():
    s = deploy_funded()
    block(s, True)
    assert not s.view(s.mc, "can_transfer", [s.alice.address, s.bob.address, 1])
    reverts("Transfer not possible", s.tx, s.token, "transfer", [s.bob.address, 1], s.alice)
    reverts("Compliance not followed", s.tx, s.token, "mint", [s.alice.address, 1], s.agent)
    s.tx(s.token, "forced_transfer", [s.alice.address, s.bob.address, 1], s.agent)  # bypasses compliance checks
    block(s, False)
    s.tx(s.token, "transfer", [s.bob.address, 1], s.alice)


def test_module_management():
    s = deploy_suite()
    m = s.test_module.app_id
    reverts("module already bound", s.tx, s.mc, "add_module", [m])
    reverts(NOT_OWNER, s.tx, s.mc, "add_module", [123], s.agent)
    reverts("invalid argument - zero address", s.tx, s.mc, "add_module", [0])
    s.tx(s.mc, "remove_module", [m])
    assert s.view(s.mc, "get_modules") == [] and not s.view(s.test_module, "is_compliance_bound", [s.mc.app_id])
    reverts("module not bound", s.tx, s.mc, "remove_module", [m])
    reverts("call only on bound module", s.tx, s.mc, "call_module_function", [m, [sel("block_module(bool)void"), b"\x80"]])


def test_module_limit_25():
    s = deploy_suite()
    for _ in range(24):
        mod = s.chain.deploy("TestModule", s.admin, bare=True, fund=0.2)
        s.tx(s.mc, "add_module", [mod.app_id])
    assert len(s.view(s.mc, "get_modules")) == 25
    extra = s.chain.deploy("TestModule", s.admin, bare=True, fund=0.2)
    reverts("cannot add more than 25 modules", s.tx, s.mc, "add_module", [extra.app_id])


def test_hooks_only_from_bound_token():
    s = deploy_funded()
    msg = "error : this address is not a token bound to the compliance contract"
    reverts(msg, s.tx, s.mc, "transferred", [s.alice.address, s.attacker.address, 1], s.attacker)
    reverts(msg, s.tx, s.mc, "created", [s.attacker.address, 1], s.attacker)
    reverts(msg, s.tx, s.mc, "destroyed", [s.alice.address, 1], s.attacker)
    reverts("only owner or token can call", s.tx, s.mc, "bind_token", [123], s.attacker)
    reverts("only owner or token can call", s.tx, s.mc, "unbind_token", [s.token.app_id], s.attacker)


def test_module_calls_only_through_compliance():
    s = deploy_suite()
    reverts("only bound compliance can call", s.tx, s.test_module, "block_module", [True], s.attacker)
    reverts("only bound compliance can call", s.tx, s.test_module, "module_transfer_action", [s.alice.address, s.bob.address, 1], s.attacker)
    reverts("only compliance contract can call", s.tx, s.test_module, "bind_compliance", [s.mc.app_id + 1000], s.attacker)
    s.tx(s.mc, "call_module_function", [s.test_module.app_id, [sel("do_something(uint64)void"), (42).to_bytes(8, "big")]])
    assert s.view(s.test_module, "get_compliance_data", [s.mc.app_id]) == 42


def test_compliance_rebinding():
    s = deploy_funded()
    mc2 = s.chain.deploy("ModularCompliance", s.admin, [s.admin.address, 0], fund=0.5)
    s.tx(s.token, "set_compliance", [mc2.app_id])
    assert s.view(s.token, "compliance") == mc2.app_id and s.view(s.mc, "get_token_bound") == 0
    assert s.view(mc2, "get_token_bound") == s.token.app_id
    s.tx(s.token, "transfer", [s.bob.address, 1], s.alice)
    reverts(NOT_OWNER, s.tx, s.token, "set_compliance", [s.mc.app_id], s.agent)


def deploy_max_holders(s, limit: int):
    m = s.chain.deploy("ExampleMaxHoldersModule", s.admin, bare=True, fund=0.5)
    s.tx(s.mc, "add_module", [m.app_id])
    s.tx(s.mc, "call_module_function", [m.app_id, [sel("set_holder_limit(uint64)void"), limit.to_bytes(8, "big")]])
    return m


def test_max_holders_module():
    s = deploy_suite()
    m = deploy_max_holders(s, 2)
    assert s.view(m, "get_holder_limit", [s.mc.app_id]) == 2 and not s.view(m, "is_plug_and_play")
    s.tx(s.token, "mint", [s.alice.address, 100], s.agent)
    s.tx(s.token, "mint", [s.bob.address, 100], s.agent)
    assert s.view(m, "get_holder_count", [s.mc.app_id]) == 2
    issue_claim(s, s.ids["charlie"], s.charlie, s.kyc_priv, data=b"KYC=PASSED;ref=C")
    reverts("Compliance not followed", s.tx, s.token, "mint", [s.charlie.address, 1], s.agent)
    reverts("Transfer not possible", s.tx, s.token, "transfer", [s.charlie.address, 1], s.alice)
    s.tx(s.token, "transfer", [s.bob.address, 100], s.alice)
    assert s.view(m, "get_holder_count", [s.mc.app_id]) == 1
    s.tx(s.token, "transfer", [s.charlie.address, 10], s.bob)
    assert s.view(m, "get_holder_count", [s.mc.app_id]) == 2
    s.tx(s.token, "burn", [s.charlie.address, 10], s.agent)
    assert s.view(m, "get_holder_count", [s.mc.app_id]) == 1


def test_max_holders_cannot_bind_after_issuance():
    s = deploy_funded()
    m = s.chain.deploy("ExampleMaxHoldersModule", s.admin, bare=True, fund=0.5)
    assert not s.view(m, "can_compliance_bind", [s.mc.app_id])
    reverts("compliance is not suitable for binding to the module", s.tx, s.mc, "add_module", [m.app_id])
