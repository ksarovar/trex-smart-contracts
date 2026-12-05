"""Port of Hardhat `test/unit/factory.test.ts` + `proxy.test.ts`: TREXFactory, TREX implementation authority versions,
in-place upgrades, private IAs (IAFactory) and the TREXGateway (deployers, public mode, fees, batch)."""
import algokit_utils as au
import eth_ref
import pytest
from algokit_utils import AlgoAmount
from algosdk import encoding
from fixture import KYC, US, account_key, deploy_identity, eth_key, reverts
from trex import Chain, claim_details, deploy_trex_infrastructure, token_details, trex_contracts

NOT_OWNER = "Ownable: caller is not the owner"


@pytest.fixture(scope="module")
def env():
    c = Chain()
    owner = c.account(2000)
    infra = deploy_trex_infrastructure(c, owner, factory_funding=200, id_factory_funding=50)
    agent, kyc = c.account(100), c.account(100)
    issuer = c.deploy("ClaimIssuer", kyc, [kyc.address], fund=1)
    c.call(issuer, "initialize", [], kyc)
    kyc_priv = eth_ref.keccak_int(b"factory-kyc-key")
    c.call(issuer, "add_key", [eth_key(eth_ref.eth_address(kyc_priv)), 3, 1], kyc)
    return dict(c=c, owner=owner, infra=infra, agent=agent, kyc=kyc, issuer=issuer, kyc_priv=kyc_priv, n=[0])


def salt(env) -> str:
    env["n"][0] += 1
    return f"suite-{env['n'][0]}"


def deploy_via_factory(env, owner=None, **kw):
    c, f = env["c"], env["infra"].factory
    owner = owner or env["owner"]
    s = salt(env)
    details = token_details(owner.address, ir_agents=[env["agent"].address], token_agents=[env["agent"].address], **kw)
    token = c.call(f, "deploy_trex_suite", [s, details, claim_details([KYC], [env["issuer"].app_id], [[KYC]])], env["owner"])
    return s, token


def suite_of(c: Chain, token_id: int) -> dict:
    t = c.client("Token", token_id)
    ir = c.client("IdentityRegistry", c.view(t, "identity_registry"))
    return dict(token=t, ir=ir, mc=c.client("ModularCompliance", c.view(t, "compliance")),
                irs=c.client("IdentityRegistryStorage", c.view(ir, "identity_storage")),
                ctr=c.client("ClaimTopicsRegistry", c.view(ir, "topics_registry")),
                tir=c.client("TrustedIssuersRegistry", c.view(ir, "issuers_registry")))


def test_factory_deploys_and_wires_full_suite(env):
    c, infra, owner, agent = env["c"], env["infra"], env["owner"], env["agent"]
    s, token = deploy_via_factory(env)
    assert c.view(infra.factory, "get_token", [s]) == token
    x = suite_of(c, token)
    t = x["token"]
    assert c.view(t, "name") == "Factory Token" and c.view(t, "paused") and c.view(t, "asset_id") != 0
    for k in ("token", "ir", "mc", "ctr", "tir"):
        assert c.view(x[k], "owner") == owner.address
    assert c.view(x["irs"], "owner") == infra.factory.app_address  # as upstream: IRS stays with the factory
    assert c.view(t, "is_agent", [agent.address]) and c.view(x["ir"], "is_agent", [agent.address])
    assert c.view(x["ir"], "is_agent", [t.app_address])
    assert c.view(x["ctr"], "get_claim_topics") == [KYC] and c.view(x["tir"], "is_trusted_issuer", [env["issuer"].app_id])
    assert c.view(x["mc"], "get_token_bound") == token
    tid = c.view(t, "onchain_id")
    assert c.view(infra.id_factory, "get_token", [tid]) == token
    assert c.view(c.client("Identity", tid), "key_has_purpose", [account_key(owner.address), 1])
    for k in ("token", "irs"):
        assert c.view(x[k], "get_implementation_authority") == infra.ia.app_id


def test_factory_suite_is_usable(env):
    c, agent = env["c"], env["agent"]
    _s, token = deploy_via_factory(env)
    x = suite_of(c, token)
    alice = c.account(20)
    ident = deploy_identity(c, alice)
    sig = eth_ref.sign_claim(env["kyc_priv"], int.from_bytes(encoding.decode_address(ident.app_address), "big"), KYC, b"KYC")
    c.call(ident, "add_claim", [KYC, 1, env["issuer"].app_id, sig, b"KYC", ""], alice)
    c.call(x["ir"], "register_identity", [alice.address, ident.app_id, US], agent)
    c.opt_in(alice, c.view(x["token"], "asset_id"))
    c.call(x["token"], "unpause", [], agent)
    c.call(x["token"], "mint", [alice.address, 100], agent)
    assert c.view(x["token"], "balance_of", [alice.address]) == 100


def test_factory_validation_and_access(env):
    c, f, owner, issuer = env["c"], env["infra"].factory, env["owner"], env["issuer"].app_id
    s, _ = deploy_via_factory(env)
    ok_claims = claim_details([KYC], [issuer], [[KYC]])
    reverts("token already deployed", c.call, f, "deploy_trex_suite", [s, token_details(owner.address), ok_claims], owner)
    reverts(NOT_OWNER, c.call, f, "deploy_trex_suite", ["x1", token_details(owner.address), ok_claims], env["agent"])
    reverts("claim pattern not valid", c.call, f, "deploy_trex_suite", ["x2", token_details(owner.address), claim_details([KYC], [issuer], [])], owner)
    reverts("max 5 claim topics at deployment", c.call, f, "deploy_trex_suite", ["x3", token_details(owner.address), claim_details([1, 2, 3, 4, 5, 6])], owner)
    many = [c.algorand.account.random().address for _ in range(6)]
    reverts("max 5 agents at deployment", c.call, f, "deploy_trex_suite", ["x4", token_details(owner.address, token_agents=many), ok_claims], owner)
    reverts("invalid compliance pattern", c.call, f, "deploy_trex_suite",
            ["x5", token_details(owner.address, settings=[[b"\x00\x00\x00\x00"]]), ok_claims], owner)
    reverts("invalid argument - zero address", c.call, f, "set_id_factory", [0], owner)
    empty_ia = c.deploy("TREXImplementationAuthority", owner, [True, 0, 0, owner.address], fund=0.3)
    reverts("invalid Implementation Authority", c.call, f, "set_implementation_authority", [empty_ia.app_id], owner)
    reverts(NOT_OWNER, c.call, f, "set_implementation_authority", [env["infra"].ia.app_id], env["agent"])
    assert c.view(f, "get_implementation_authority") == env["infra"].ia.app_id and c.view(f, "get_id_factory") == env["infra"].id_factory.app_id


def test_programs_must_match_their_digest(env):
    c, f, owner = env["c"], env["infra"].factory, env["owner"]
    program = c.program("TestModule")[0]
    fake = b"\x07" * 32
    c.call(f, "upload_program", [fake, 0, program, len(program), 0, 0], owner)
    reverts("program for this digest not uploaded", c.call, f, "seal_program", [fake], owner)
    assert c.view(f, "is_program_sealed", [c.digest("Token")])


def test_factory_recovers_contract_ownership(env):
    c = env["c"]
    _s, token = deploy_via_factory(env)
    irs = suite_of(c, token)["irs"]
    c.call(env["infra"].factory, "recover_contract_ownership", [irs.app_id, env["owner"].address], env["owner"])
    assert c.view(irs, "owner") == env["owner"].address


def test_ia_version_management(env):
    c, owner = env["c"], env["owner"]
    ia = c.deploy("TREXImplementationAuthority", owner, [True, 0, 0, owner.address], fund=0.5)
    v413, v420 = [4, 1, 3], [4, 2, 0]
    contracts = trex_contracts(c)
    c.call(ia, "add_and_use_trex_version", [v413, contracts], owner)
    assert c.view(ia, "get_current_version") == v413 and c.view(ia, "is_reference_contract")
    assert bytes(c.view(ia, "get_implementation", ["TOKEN"])) == c.digest("Token")
    for method, name in (("get_token_implementation", "Token"), ("get_ctr_implementation", "ClaimTopicsRegistry"),
                         ("get_ir_implementation", "IdentityRegistry"), ("get_irs_implementation", "IdentityRegistryStorage"),
                         ("get_tir_implementation", "TrustedIssuersRegistry"), ("get_mc_implementation", "ModularCompliance")):
        assert bytes(c.view(ia, method)) == c.digest(name)
    reverts("version already exists", c.call, ia, "add_trex_version", [v413, contracts], owner)
    reverts("version already in use", c.call, ia, "use_trex_version", [v413], owner)
    reverts("invalid version", c.call, ia, "use_trex_version", [[9, 9, 9]], owner)
    bad = list(contracts)
    bad[1] = b"\x00" * 32
    reverts("invalid argument - zero address", c.call, ia, "add_trex_version", [v420, bad], owner)
    reverts(NOT_OWNER, c.call, ia, "add_trex_version", [v420, contracts], env["agent"])
    c.call(ia, "add_trex_version", [v420, contracts], owner)
    c.call(ia, "use_trex_version", [v420], owner)
    assert c.view(ia, "get_current_version") == v420
    reverts("cannot call on reference contract", c.call, ia, "fetch_version", [v413], owner)
    reverts("only reference contract can call", c.call, ia, "set_trex_factory", [env["infra"].factory.app_id], owner)


def test_upgrade_path_replaces_program_and_keeps_storage(env):
    c, infra, owner, agent = env["c"], env["infra"], env["owner"], env["agent"]
    _s, token = deploy_via_factory(env)
    x = suite_of(c, token)
    alice = c.account(20)
    ident = deploy_identity(c, alice)
    sig = eth_ref.sign_claim(env["kyc_priv"], int.from_bytes(encoding.decode_address(ident.app_address), "big"), KYC, b"KYC")
    c.call(ident, "add_claim", [KYC, 1, env["issuer"].app_id, sig, b"KYC", ""], alice)
    c.call(x["ir"], "register_identity", [alice.address, ident.app_id, US], agent)
    c.opt_in(alice, c.view(x["token"], "asset_id"))
    c.call(x["token"], "mint", [alice.address, 777], agent)
    m = "upgrade_to_authority_implementation()void"
    probe = c.program("TokenUpgradeProbe")[0]
    reverts("program is not the implementation authority version", c.update_app, token, alice, probe, m, [infra.ia.app_id])
    reverts("only current implementationAuthority can call", c.call, x["token"], "set_implementation_authority", [123], alice)
    contracts = trex_contracts(c, {"TOKEN": "TokenUpgradeProbe"})
    c.call(infra.ia, "add_and_use_trex_version", [[4, 2, 0], contracts], owner)
    c.update_app(token, alice, probe, m, [infra.ia.app_id])  # anyone may install the authority's version
    upgraded = c.client("TokenUpgradeProbe", token)
    assert c.view(upgraded, "probe_version") == "probe-v2"
    assert c.view(upgraded, "balance_of", [alice.address]) == 777 and c.view(upgraded, "owner") == owner.address
    c.call(infra.ia, "use_trex_version", [[4, 1, 3]], owner)
    c.update_app(token, alice, c.program("Token")[0], m, [infra.ia.app_id])
    assert c.view(x["token"], "balance_of", [alice.address]) == 777 and c.view(x["token"], "name") == "Factory Token"


def test_change_implementation_authority_to_private_ia(env):
    c, infra, owner = env["c"], env["infra"], env["owner"]
    _s, token = deploy_via_factory(env)
    x = suite_of(c, token)
    reverts("caller NOT owner of all contracts impacted", c.call, infra.ia, "change_implementation_authority", [token, 0], owner)
    c.call(infra.factory, "recover_contract_ownership", [x["irs"].app_id, owner.address], owner)
    reverts("caller NOT owner of all contracts impacted", c.call, infra.ia, "change_implementation_authority", [token, 0], env["agent"])
    c.call(infra.ia, "change_implementation_authority", [token, 0], owner)
    new_ia_id = c.view(x["token"], "get_implementation_authority")
    assert new_ia_id != infra.ia.app_id and c.view(infra.ia_factory, "deployed_by_factory", [new_ia_id])
    new_ia = c.client("TREXImplementationAuthority", new_ia_id)
    assert c.view(new_ia, "owner") == owner.address and not c.view(new_ia, "is_reference_contract")
    assert c.view(new_ia, "get_current_version") == c.view(infra.ia, "get_current_version")
    for k in ("ir", "mc", "irs", "ctr", "tir"):
        assert c.view(x[k], "get_implementation_authority") == new_ia_id
    reverts("only reference IA can deploy", c.call, new_ia, "init_from_factory", [[4, 1, 3], trex_contracts(c)], owner)
    reverts("ONLY reference contract can add versions", c.call, new_ia, "add_trex_version", [[5, 0, 0], trex_contracts(c)], owner)
    rogue = c.deploy("TREXImplementationAuthority", owner, [False, infra.factory.app_id, infra.ia_factory.app_id, owner.address], fund=0.3)
    reverts("version of new IA has to be the same as current IA", c.call, new_ia, "change_implementation_authority", [token, rogue.app_id], owner)
    reverts("only reference contract can deploy new IAs", c.call, new_ia, "change_implementation_authority", [token, 0], owner)
    c.call(new_ia, "change_implementation_authority", [token, infra.ia.app_id], owner)
    assert c.view(x["token"], "get_implementation_authority") == infra.ia.app_id


def test_ia_factory_only_reference_deploys(env):
    c, infra = env["c"], env["infra"]
    _s, token = deploy_via_factory(env)
    reverts("only reference IA can deploy", c.call, infra.ia_factory, "deploy_ia", [token, [4, 1, 3], trex_contracts(c)], env["agent"])


# ------------------------------------------------------------------ TREXGateway

def gateway(env, public=False):
    c, owner = env["c"], env["owner"]
    gw = c.deploy("TREXGateway", owner, [env["infra"].factory.app_id, public, owner.address], fund=2)
    c.call(env["infra"].factory, "transfer_ownership", [gw.app_address], owner)
    return gw


def release(env, gw):
    env["c"].call(gw, "transfer_factory_ownership", [env["owner"].address], env["owner"])


def hex_salt(owner_addr: str, name: str) -> str:
    return "0x" + encoding.decode_address(owner_addr).hex() + name


def test_gateway_deployers_and_public_mode(env):
    c, owner, agent = env["c"], env["owner"], env["agent"]
    gw = gateway(env)
    try:
        bob, charlie, outsider = c.account(50), c.account(20), c.account(50)
        cl = claim_details([KYC], [env["issuer"].app_id], [[KYC]])
        assert c.view(gw, "get_factory") == env["infra"].factory.app_id and not c.view(gw, "get_public_deployment_status")
        reverts("PublicDeploymentsNotAllowed", c.call, gw, "deploy_trex_suite", [token_details(outsider.address, name="A"), cl], outsider)
        reverts("OnlyAdminCall", c.call, gw, "add_deployer", [bob.address], outsider)
        c.call(gw, "add_deployer", [bob.address], owner)
        reverts("DeployerAlreadyExists", c.call, gw, "add_deployer", [bob.address], owner)
        tok = c.call(gw, "deploy_trex_suite", [token_details(charlie.address, name="GW-B"), cl], bob)
        assert c.view(env["infra"].factory, "get_token", [hex_salt(charlie.address, "GW-B")]) == tok
        assert c.view(c.client("Token", tok), "owner") == charlie.address
        c.call(gw, "set_public_deployment_status", [True], owner)
        reverts("PublicDeploymentAlreadyEnabled", c.call, gw, "set_public_deployment_status", [True], owner)
        reverts("PublicCannotDeployOnBehalf", c.call, gw, "deploy_trex_suite", [token_details(charlie.address, name="GW-C"), cl], outsider)
        c.call(gw, "deploy_trex_suite", [token_details(outsider.address, name="GW-C"), cl], outsider)
        c.call(gw, "set_public_deployment_status", [False], owner)
        reverts("PublicDeploymentAlreadyDisabled", c.call, gw, "set_public_deployment_status", [False], owner)
        c.call(gw, "add_agent", [agent.address], owner)
        c.call(gw, "batch_add_deployer", [[charlie.address, outsider.address]], agent)
        c.call(gw, "batch_remove_deployer", [[charlie.address, outsider.address]], agent)
        c.call(gw, "remove_deployer", [bob.address], agent)
        reverts("DeployerDoesNotExist", c.call, gw, "remove_deployer", [bob.address], agent)
        reverts("BatchMaxLengthExceeded", c.call, gw, "batch_deploy_trex_suite",
                [[token_details(owner.address, name=f"b{i}") for i in range(6)], [cl] * 6], owner)
        reverts(NOT_OWNER, c.call, gw, "set_public_deployment_status", [True], agent)
    finally:
        release(env, gw)
    assert c.view(env["infra"].factory, "owner") == owner.address


def test_gateway_batch_deploy(env):
    c, owner = env["c"], env["owner"]
    gw = gateway(env)
    try:
        c.call(gw, "add_deployer", [owner.address], owner)
        cl = claim_details([KYC], [env["issuer"].app_id], [[KYC]])
        c.call(gw, "batch_deploy_trex_suite", [[token_details(owner.address, name="BATCH1"), token_details(owner.address, name="BATCH2")], [cl, cl]], owner)
        assert c.view(env["infra"].factory, "get_token", [hex_salt(owner.address, "BATCH1")]) != 0
        assert c.view(env["infra"].factory, "get_token", [hex_salt(owner.address, "BATCH2")]) != 0
    finally:
        release(env, gw)


def test_gateway_fees_and_discounts(env):
    c, owner = env["c"], env["owner"]
    gw = gateway(env, public=True)
    try:
        alice, collector = c.account(100), c.account(1)
        usd = c.algorand.send.asset_create(au.AssetCreateParams(sender=owner.address, total=10**12, decimals=0, unit_name="USDT")).asset_id
        for a in (alice, collector):
            c.opt_in(a, usd)
        c.algorand.send.asset_transfer(au.AssetTransferParams(sender=owner.address, receiver=alice.address, asset_id=usd, amount=1000))
        cl = claim_details([KYC], [env["issuer"].app_id], [[KYC]])
        reverts("invalid argument - zero address", c.call, gw, "set_deployment_fee",
                [100, usd, encoding.encode_address(b"\x00" * 32)], owner)
        c.call(gw, "set_deployment_fee", [100, usd, collector.address], owner)
        c.call(gw, "enable_deployment_fee", [True], owner)
        reverts("DeploymentFeesAlreadyEnabled", c.call, gw, "enable_deployment_fee", [True], owner)
        assert c.view(gw, "get_deployment_fee") == [100, usd, collector.address] and c.view(gw, "is_deployment_fee_enabled")
        pay = lambda amount: au.AssetTransferParams(sender=alice.address, receiver=collector.address, asset_id=usd, amount=amount)  # noqa: E731
        reverts("deployment fee payment missing", c.call, gw, "deploy_trex_suite", [token_details(alice.address, name="F0"), cl], alice)
        reverts("deployment fee payment missing", c.call, gw, "deploy_trex_suite", [token_details(alice.address, name="F0"), cl], alice,
                before=[pay(99)])
        c.call(gw, "deploy_trex_suite", [token_details(alice.address, name="F1"), cl], alice, before=[pay(100)])
        bal = lambda a: c.algorand.asset.get_account_information(a.address, usd).balance  # noqa: E731
        assert bal(collector) == 100 and bal(alice) == 900
        c.call(gw, "apply_fee_discount", [alice.address, 5000], owner)
        assert c.view(gw, "calculate_fee", [alice.address]) == 50
        c.call(gw, "deploy_trex_suite", [token_details(alice.address, name="F2"), cl], alice, before=[pay(50)])
        c.call(gw, "batch_apply_fee_discount", [[alice.address], [10_000]], owner)
        c.call(gw, "deploy_trex_suite", [token_details(alice.address, name="F3"), cl], alice)  # 100 % discount: no payment
        assert bal(collector) == 150
        reverts("DiscountOutOfRange", c.call, gw, "apply_fee_discount", [alice.address, 10_001], owner)
        c.call(gw, "set_deployment_fee", [2_000_000, 0, collector.address], owner)  # ALGO fees
        c.call(gw, "apply_fee_discount", [alice.address, 0], owner)
        algo_pay = au.PaymentParams(sender=alice.address, receiver=collector.address, amount=AlgoAmount.from_micro_algo(2_000_000))
        c.call(gw, "deploy_trex_suite", [token_details(alice.address, name="F4"), cl], alice, before=[algo_pay])
        c.call(gw, "enable_deployment_fee", [False], owner)
        reverts("DeploymentFeesAlreadyDisabled", c.call, gw, "enable_deployment_fee", [False], owner)
    finally:
        release(env, gw)
