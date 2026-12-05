"""Port of Hardhat `test/security/access-control.test.ts`: every privileged entry point rejects unprivileged callers."""
from fixture import KYC, US, deploy_funded, deploy_suite, reverts

NOT_AGENT = "AgentRole: caller does not have the Agent role"
NOT_OWNER = "Ownable: caller is not the owner"


def test_token_agent_functions_reject_non_agents():
    s = deploy_funded()
    a, b = s.alice.address, s.bob.address
    for who in (s.attacker, s.alice, s.admin):  # even the owner is not an agent
        w = who.address
        for method, args in (("mint", [w, 1]), ("burn", [a, 1]), ("pause", []), ("set_address_frozen", [a, True]),
                             ("freeze_partial_tokens", [a, 1]), ("unfreeze_partial_tokens", [a, 1]), ("forced_transfer", [a, b, 1]),
                             ("recovery_address", [a, w, s.ids["alice"].app_id]), ("batch_mint", [[w], [1]]), ("batch_burn", [[a], [1]]),
                             ("batch_forced_transfer", [[a], [b], [1]]), ("batch_set_address_frozen", [[a], [True]]),
                             ("batch_freeze_partial_tokens", [[a], [1]]), ("batch_unfreeze_partial_tokens", [[a], [1]])):
            reverts(NOT_AGENT, s.tx, s.token, method, args, who)


def test_token_owner_functions_reject_agents_and_strangers():
    s = deploy_funded()
    for who in (s.attacker, s.agent):
        w = who.address
        for method, args in (("set_name", ["x"]), ("set_symbol", ["x"]), ("set_onchain_id", [1]), ("set_identity_registry", [1]),
                             ("set_compliance", [1]), ("add_agent", [w]), ("remove_agent", [s.agent.address]), ("transfer_ownership", [w]),
                             ("renounce_ownership", []), ("bootstrap", [])):
            reverts(NOT_OWNER, s.tx, s.token, method, args, who)


def test_registry_functions_reject_strangers():
    s = deploy_suite()
    x, alice, aid = s.attacker, s.alice.address, s.ids["alice"].app_id
    for method, args in (("register_identity", [x.address, aid, US]), ("batch_register_identity", [[x.address], [aid], [US]]),
                         ("update_identity", [alice, aid]), ("update_country", [alice, 1]), ("delete_identity", [alice])):
        reverts(NOT_AGENT, s.tx, s.ir, method, args, x)
    for method in ("set_identity_registry_storage", "set_claim_topics_registry", "set_trusted_issuers_registry"):
        reverts(NOT_OWNER, s.tx, s.ir, method, [1], x)
    for method, args in (("add_identity_to_storage", [x.address, aid, US]), ("modify_stored_identity", [alice, aid]),
                         ("modify_stored_investor_country", [alice, 1]), ("remove_identity_from_storage", [alice])):
        reverts(NOT_AGENT, s.tx, s.irs, method, args, x)
    reverts(NOT_OWNER, s.tx, s.irs, "bind_identity_registry", [s.ir.app_id], x)
    reverts(NOT_OWNER, s.tx, s.irs, "unbind_identity_registry", [s.ir.app_id], x)
    reverts(NOT_OWNER, s.tx, s.ctr, "add_claim_topic", [7], x)
    reverts(NOT_OWNER, s.tx, s.ctr, "remove_claim_topic", [KYC], x)
    reverts(NOT_OWNER, s.tx, s.tir, "add_trusted_issuer", [123, [KYC]], x)
    reverts(NOT_OWNER, s.tx, s.tir, "remove_trusted_issuer", [s.issuer.app_id], x)
    reverts(NOT_OWNER, s.tx, s.tir, "update_issuer_claim_topics", [s.issuer.app_id, [7]], x)


def test_compliance_and_upgrade_paths_reject_strangers():
    s = deploy_suite()
    x = s.attacker
    reverts(NOT_OWNER, s.tx, s.mc, "add_module", [1], x)
    reverts(NOT_OWNER, s.tx, s.mc, "remove_module", [s.test_module.app_id], x)
    reverts(NOT_OWNER, s.tx, s.mc, "call_module_function", [s.test_module.app_id, [b"\x00\x00\x00\x00"]], x)
    for c in (s.token, s.ir, s.irs, s.ctr, s.tir, s.mc):
        reverts("only current implementationAuthority can call", s.tx, c, "set_implementation_authority", [1], x)
    # no implementation authority -> nobody can install a program (contracts deployed with ia = 0 are immutable)
    reverts("invalid Implementation Authority", s.chain.update_app, s.token.app_id, x, s.chain.program("Token")[0],
            "upgrade_to_authority_implementation()void")
