"""Port of Hardhat `test/unit/identity.test.ts` + registries."""
from fixture import JP, DE, GB, KYC, US, claim_id, deploy_funded, deploy_identity, deploy_suite, eth_key, issue_claim, reverts  # noqa: F401
import eth_ref

NOT_AGENT = "AgentRole: caller does not have the Agent role"
NOT_OWNER = "Ownable: caller is not the owner"


def test_kyc_states():
    s = deploy_suite()
    assert s.verified(s.alice) and s.verified(s.bob)
    assert not s.verified(s.charlie) and not s.verified(s.david) and not s.verified(s.outsider)
    issue_claim(s, s.ids["charlie"], s.charlie, s.kyc_priv, data=b"KYC=PASSED;ref=CHARLIE")
    assert s.verified(s.charlie)


def test_registry_getters():
    s = deploy_suite()
    assert s.view(s.ir, "identity", [s.alice.address]) == s.ids["alice"].app_id
    assert s.view(s.ir, "investor_country", [s.bob.address]) == GB
    assert s.view(s.ir, "contains", [s.charlie.address]) and not s.view(s.ir, "contains", [s.outsider.address])
    assert (s.view(s.ir, "issuers_registry"), s.view(s.ir, "topics_registry"), s.view(s.ir, "identity_storage")) == (s.tir.app_id, s.ctr.app_id, s.irs.app_id)
    assert s.view(s.irs, "linked_identity_registries") == [s.ir.app_id]
    assert s.view(s.irs, "stored_identity", [s.david.address]) == s.ids["david"].app_id


def test_register_update_delete():
    s = deploy_suite()
    ident = deploy_identity(s.chain, s.outsider)
    s.tx(s.ir, "register_identity", [s.outsider.address, ident.app_id, JP], s.agent)
    reverts("address stored already", s.tx, s.ir, "register_identity", [s.outsider.address, ident.app_id, JP], s.agent)
    reverts("invalid argument - zero address", s.tx, s.ir, "register_identity", [s.attacker.address, 0, JP], s.agent)
    s.tx(s.ir, "update_country", [s.outsider.address, DE], s.agent)
    s.tx(s.ir, "update_identity", [s.outsider.address, s.ids["charlie"].app_id], s.agent)
    assert s.view(s.ir, "investor_country", [s.outsider.address]) == DE
    s.tx(s.ir, "delete_identity", [s.outsider.address], s.agent)
    assert not s.view(s.ir, "contains", [s.outsider.address])
    reverts("address not stored yet", s.tx, s.ir, "delete_identity", [s.outsider.address], s.agent)
    reverts(NOT_AGENT, s.tx, s.ir, "register_identity", [s.attacker.address, ident.app_id, US], s.alice)
    reverts("array lengths differ", s.tx, s.ir, "batch_register_identity", [[s.attacker.address], [ident.app_id, ident.app_id], [US]], s.agent)


def test_irs_only_bound_registries_write():
    s = deploy_suite()
    reverts(NOT_AGENT, s.tx, s.irs, "add_identity_to_storage", [s.outsider.address, s.ids["alice"].app_id, US], s.agent)
    reverts(NOT_OWNER, s.tx, s.irs, "bind_identity_registry", [123], s.agent)
    s.tx(s.irs, "unbind_identity_registry", [s.ir.app_id])
    assert s.view(s.irs, "linked_identity_registries") == []
    reverts("identity registry is not stored", s.tx, s.irs, "unbind_identity_registry", [s.ir.app_id])
    reverts(NOT_AGENT, s.tx, s.ir, "update_country", [s.alice.address, JP], s.agent)


def test_registry_wiring_setters_owner_only():
    s = deploy_suite()
    reverts(NOT_OWNER, s.tx, s.ir, "set_identity_registry_storage", [s.irs.app_id], s.agent)
    s.tx(s.ir, "set_claim_topics_registry", [s.ctr.app_id])
    s.tx(s.ir, "set_trusted_issuers_registry", [s.tir.app_id])
    s.tx(s.ir, "set_identity_registry_storage", [s.irs.app_id])


def test_claim_topics_registry():
    s = deploy_suite()
    reverts("claimTopic already exists", s.tx, s.ctr, "add_claim_topic", [KYC])
    reverts(NOT_OWNER, s.tx, s.ctr, "add_claim_topic", [2], s.agent)
    s.tx(s.ctr, "add_claim_topic", [2])
    assert s.view(s.ctr, "get_claim_topics") == [KYC, 2]
    assert not s.verified(s.alice)
    s.tx(s.ctr, "remove_claim_topic", [2])
    assert s.verified(s.alice)
    for t in range(100, 114):
        s.tx(s.ctr, "add_claim_topic", [t])
    reverts("cannot require more than 15 topics", s.tx, s.ctr, "add_claim_topic", [999])


def test_no_required_topics_means_registered_is_verified():
    s = deploy_suite()
    s.tx(s.ctr, "remove_claim_topic", [KYC])
    assert s.verified(s.charlie) and not s.verified(s.outsider)


def test_trusted_issuers_registry():
    s = deploy_suite()
    i = s.issuer.app_id
    assert s.view(s.tir, "is_trusted_issuer", [i]) and s.view(s.tir, "get_trusted_issuers") == [i]
    assert s.view(s.tir, "get_trusted_issuers_for_claim_topic", [KYC]) == [i]
    assert s.view(s.tir, "has_claim_topic", [i, KYC]) and not s.view(s.tir, "has_claim_topic", [i, 2])
    reverts("trusted Issuer already exists", s.tx, s.tir, "add_trusted_issuer", [i, [KYC]])
    issuer2 = s.chain.deploy("ClaimIssuer", s.kyc, [s.kyc.address], fund=1)
    reverts("trusted claim topics cannot be empty", s.tx, s.tir, "add_trusted_issuer", [issuer2.app_id, []])
    reverts(NOT_OWNER, s.tx, s.tir, "add_trusted_issuer", [issuer2.app_id, [KYC]], s.agent)
    s.tx(s.tir, "add_trusted_issuer", [issuer2.app_id, [KYC, 2]])
    assert len(s.view(s.tir, "get_trusted_issuers_for_claim_topic", [KYC])) == 2
    s.tx(s.tir, "update_issuer_claim_topics", [issuer2.app_id, [2]])
    assert s.view(s.tir, "get_trusted_issuer_claim_topics", [issuer2.app_id]) == [2]
    assert s.view(s.tir, "get_trusted_issuers_for_claim_topic", [KYC]) == [i]
    s.tx(s.tir, "update_issuer_claim_topics", [i, [2]])
    assert not s.verified(s.alice)
    s.tx(s.tir, "remove_trusted_issuer", [i])
    assert not s.view(s.tir, "is_trusted_issuer", [i])
    reverts("NOT a trusted issuer", s.tx, s.tir, "remove_trusted_issuer", [i])
    reverts("trusted Issuer doesn't exist", s.view, s.tir, "get_trusted_issuer_claim_topics", [i])


def test_revoked_claim_unverifies_holder():
    s = deploy_funded()
    cid = claim_id(s.issuer.app_address, KYC)
    s.tx(s.issuer, "revoke_claim", [cid, s.ids["alice"].app_id], s.kyc)
    assert not s.verified(s.alice)
    reverts("Transfer not possible", s.tx, s.token, "transfer", [s.alice.address, 1], s.bob)
    assert s.balance(s.alice) == 1000


def test_claim_removed_by_holder_unverifies():
    s = deploy_suite()
    s.tx(s.ids["bob"], "remove_claim", [claim_id(s.issuer.app_address, KYC)], s.bob)
    assert not s.verified(s.bob)


def test_claim_from_untrusted_issuer_does_not_verify():
    s = deploy_suite()
    rogue = s.chain.deploy("ClaimIssuer", s.attacker, [s.attacker.address], fund=1)
    s.tx(rogue, "initialize", [], s.attacker)
    k = eth_ref.keccak_int(b"rogue")
    s.tx(rogue, "add_key", [eth_key(eth_ref.eth_address(k)), 3, 1], s.attacker)
    sig = eth_ref.sign_claim(k, int.from_bytes(__import__("algosdk").encoding.decode_address(s.ids["charlie"].app_address), "big"), KYC, b"KYC")
    s.tx(s.ids["charlie"], "add_claim", [KYC, 1, rogue.app_id, sig, b"KYC", ""], s.charlie)
    assert not s.verified(s.charlie)
