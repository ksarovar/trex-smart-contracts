"""Port of ONCHAINID v2.2.1 behaviour (Hardhat `test/unit/onchainid.test.ts`)."""
import eth_ref
from algosdk import abi, encoding
from fixture import KYC, account_key, claim_id, deploy_identity, deploy_suite, eth_key, issue_claim, reverts
from trex import Chain, addr_int, upload_identity_program

MANAGEMENT, ACTION, CLAIM = 1, 2, 3
NOT_MANAGER = "Permissions: Sender does not have management key"


def sel(sig: str) -> bytes:
    return abi.Method.from_signature(sig).get_selector()


def u256(v: int) -> bytes:
    return v.to_bytes(32, "big")


def u64(v: int) -> bytes:
    return v.to_bytes(8, "big")


# ------------------------------------------------------------------ keys

def test_initial_management_key_and_key_management():
    c = Chain()
    alice, bob, attacker = c.account(20), c.account(20), c.account(20)
    ident = deploy_identity(c, alice)
    ak, bk = account_key(alice.address), account_key(bob.address)
    assert c.view(ident, "key_has_purpose", [ak, MANAGEMENT]) and c.view(ident, "key_has_purpose", [ak, CLAIM])
    assert [bytes(k) for k in c.view(ident, "get_keys_by_purpose", [MANAGEMENT])] == [ak]
    purposes, key_type, key = c.view(ident, "get_key", [ak])
    assert purposes == [MANAGEMENT] and key_type == 1 and bytes(key) == ak
    assert c.view(ident, "version") == "2.2.1"
    c.call(ident, "add_key", [bk, ACTION, 1], alice)
    c.call(ident, "add_key", [bk, CLAIM, 1], alice)
    assert c.view(ident, "get_key_purposes", [bk]) == [ACTION, CLAIM]
    reverts("Conflict: Key already has purpose", c.call, ident, "add_key", [bk, ACTION, 1], alice)
    reverts(NOT_MANAGER, c.call, ident, "add_key", [account_key(attacker.address), MANAGEMENT, 1], bob)
    c.call(ident, "remove_key", [bk, ACTION], alice)
    assert c.view(ident, "get_key_purposes", [bk]) == [CLAIM]
    reverts("NonExisting: Key doesn't have such purpose", c.call, ident, "remove_key", [bk, ACTION], alice)
    reverts("NonExisting: Key isn't registered", c.call, ident, "remove_key", [account_key(attacker.address), CLAIM], alice)
    c.call(ident, "remove_key", [bk, CLAIM], alice)
    assert c.view(ident, "get_key_purposes", [bk]) == []
    reverts("already initialized", c.call, ident, "initialize", [], alice)


def test_library_identity_is_frozen():
    c = Chain()
    alice = c.account(20)
    lib = c.deploy("Identity", alice, [alice.address, True, 0], fund=0.5)
    reverts("Interacting with the library contract is forbidden.", c.call, lib, "add_key", [account_key(alice.address), ACTION, 1], alice)


# ------------------------------------------------------------------ execute / approve

def target_registry(c: Chain, owner_address: str, sender):
    return c.deploy("ClaimTopicsRegistry", sender, [owner_address, 0], fund=0.5)


def test_execute_by_management_key_runs_immediately():
    c = Chain()
    alice = c.account(20)
    ident = deploy_identity(c, alice)
    reg = target_registry(c, ident.app_address, alice)
    assert c.call(ident, "execute", [reg.app_id, [sel("add_claim_topic(uint256)void"), u256(7)]], alice) == 0
    assert c.view(reg, "get_claim_topics") == [7]
    reverts("Request already executed", c.call, ident, "approve", [0, True], alice)
    reverts("Cannot approve a non-existing execution", c.call, ident, "approve", [5, True], alice)


def test_execute_by_action_key_and_pending_requests():
    c = Chain()
    alice, bob, outsider = c.account(20), c.account(20), c.account(20)
    ident = deploy_identity(c, alice)
    reg = target_registry(c, ident.app_address, alice)
    c.call(ident, "add_key", [account_key(bob.address), ACTION, 1], alice)
    c.call(ident, "execute", [reg.app_id, [sel("add_claim_topic(uint256)void"), u256(1)]], bob)  # action key: runs
    new_key = account_key(outsider.address)
    pending = c.call(ident, "execute", [ident.app_id, [sel("add_key(byte[32],uint64,uint64)bool"), new_key, u64(ACTION), u64(1)]], bob)
    assert not c.view(ident, "key_has_purpose", [new_key, ACTION])  # on the identity itself: needs a management key
    reverts("Sender does not have management key", c.call, ident, "approve", [pending, True], bob)
    assert c.call(ident, "approve", [pending, True], alice)
    assert c.view(ident, "key_has_purpose", [new_key, ACTION])
    stranger = c.account(10)
    req = c.call(ident, "execute", [reg.app_id, [sel("add_claim_topic(uint256)void"), u256(2)]], stranger)
    assert c.view(reg, "get_claim_topics") == [1]
    reverts("Sender does not have action key", c.call, ident, "approve", [req, True], stranger)
    assert not c.call(ident, "approve", [req, False], bob)
    assert c.call(ident, "approve", [req, True], bob)
    assert c.view(reg, "get_claim_topics") == [1, 2]


def test_failing_execution_reverts_and_stays_pending():
    """Algorand difference: an inner call that fails aborts the approval (no ExecutionFailed); it can be retried."""
    c = Chain()
    alice, stranger = c.account(20), c.account(10)
    ident = deploy_identity(c, alice)
    reg = target_registry(c, ident.app_address, alice)
    c.call(ident, "execute", [reg.app_id, [sel("add_claim_topic(uint256)void"), u256(3)]], alice)
    req = c.call(ident, "execute", [reg.app_id, [sel("add_claim_topic(uint256)void"), u256(3)]], stranger)
    reverts("claimTopic already exists", c.call, ident, "approve", [req, True], alice)
    reverts("claimTopic already exists", c.call, ident, "approve", [req, True], alice)  # still pending, retryable


# ------------------------------------------------------------------ claims + ClaimIssuer

def test_claims_lifecycle():
    s = deploy_suite()
    a = s.ids["alice"]
    ids = s.view(a, "get_claim_ids_by_topic", [KYC])
    assert len(ids) == 1 and bytes(ids[0]) == claim_id(s.issuer.app_address, KYC)
    topic, scheme, issuer, sig, data, uri = s.view(a, "get_claim", [bytes(ids[0])])
    assert (topic, scheme, issuer, uri) == (KYC, 1, s.issuer.app_id, "") and bytes(data) == b"KYC=PASSED;ref=TEST-ALICE-0001"
    assert s.view(s.issuer, "is_claim_valid", [a.app_id, KYC, bytes(sig), bytes(data)])
    assert not s.view(s.issuer, "is_claim_valid", [s.ids["bob"].app_id, KYC, bytes(sig), bytes(data)])
    assert not s.view(s.issuer, "is_claim_valid", [a.app_id, 2, bytes(sig), bytes(data)])
    h = eth_ref.eth_signed_hash(eth_ref.claim_data_hash(addr_int(a.app_address), KYC, bytes(data))).to_bytes(32, "big")
    assert bytes(s.view(s.issuer, "get_recovered_address", [bytes(sig), h])) == eth_ref.eth_address(s.kyc_priv).to_bytes(20, "big")
    issue_claim(s, a, s.alice, s.kyc_priv, data=b"KYC=PASSED;ref=RENEWED")
    assert len(s.view(a, "get_claim_ids_by_topic", [KYC])) == 1
    forged = eth_ref.sign_claim(s.kyc_priv, addr_int(a.app_address), KYC, b"other data")
    reverts("invalid claim", s.tx, a, "add_claim", [KYC, 1, s.issuer.app_id, forged, b"KYC=PASSED;forged", ""], s.alice)
    reverts("Permissions: Sender does not have claim signer key", s.tx, a, "add_claim", [KYC, 1, a.app_id, b"", b"", ""], s.attacker)
    reverts("NonExisting: There is no claim with this ID", s.tx, a, "remove_claim", [b"\x01" * 32], s.alice)
    s.tx(a, "add_claim", [99, 1, a.app_id, b"", b"self", ""], s.alice)  # self-issued: no signature check
    assert len(s.view(a, "get_claim_ids_by_topic", [99])) == 1


def test_claim_issuer_revocation():
    s = deploy_suite()
    sig = issue_claim(s, s.ids["charlie"], s.charlie, s.kyc_priv, data=b"KYC=PASSED;C")
    assert s.verified(s.charlie) and not s.view(s.issuer, "is_claim_revoked", [sig])
    reverts(NOT_MANAGER, s.tx, s.issuer, "revoke_claim_by_signature", [sig], s.attacker)
    s.tx(s.issuer, "revoke_claim_by_signature", [sig], s.kyc)
    assert s.view(s.issuer, "is_claim_revoked", [sig]) and not s.verified(s.charlie)
    reverts("Conflict: Claim already revoked", s.tx, s.issuer, "revoke_claim_by_signature", [sig], s.kyc)
    cid = claim_id(s.issuer.app_address, KYC)
    s.tx(s.issuer, "revoke_claim", [cid, s.ids["bob"].app_id], s.kyc)
    reverts("Conflict: Claim already revoked", s.tx, s.issuer, "revoke_claim", [cid, s.ids["bob"].app_id], s.kyc)
    assert not s.verified(s.bob)


def test_retiring_signing_key_invalidates_its_claims():
    s = deploy_suite()
    assert not s.verified(s.david)
    s.tx(s.issuer, "add_key", [eth_key(eth_ref.eth_address(s.retired_priv)), CLAIM, 1], s.kyc)
    assert s.verified(s.david)


# ------------------------------------------------------------------ ONCHAINID implementation authority + upgrade

def test_oid_implementation_authority_and_upgrade():
    c = Chain()
    admin, alice, attacker = c.account(50), c.account(20), c.account(20)
    oid_ia = c.deploy("ImplementationAuthority", admin, [c.digest("Identity"), admin.address], fund=0.2)
    assert bytes(c.view(oid_ia, "get_implementation")) == c.digest("Identity")
    ident = c.deploy("Identity", alice, [alice.address, False, oid_ia.app_id], fund=1)
    c.call(ident, "initialize", [], alice)
    assert c.view(ident, "implementation_authority") == oid_ia.app_id
    new_program = c.program("ClaimIssuer")[0]
    reverts("Ownable: caller is not the owner", c.call, oid_ia, "update_implementation", [c.digest("ClaimIssuer")], attacker)
    m = "upgrade_to_authority_implementation()void"
    key_box = lambda who: b"k" + account_key(who.address)  # noqa: E731 - the manager check reads the caller's key box
    reverts("program is not the implementation authority version", c.update_app, ident.app_id, alice, new_program, m,
            [oid_ia.app_id], [key_box(alice)])
    c.call(oid_ia, "update_implementation", [c.digest("ClaimIssuer")], admin)
    reverts(NOT_MANAGER, c.update_app, ident.app_id, attacker, new_program, m, [oid_ia.app_id], [key_box(attacker)])
    c.update_app(ident.app_id, alice, new_program, m, [oid_ia.app_id], [key_box(alice)])
    upgraded = c.client("ClaimIssuer", ident.app_id)
    assert c.view(upgraded, "key_has_purpose", [account_key(alice.address), MANAGEMENT])  # storage kept
    assert not c.view(upgraded, "is_claim_revoked", [b"x"])  # new entry point


# ------------------------------------------------------------------ IdFactory

def oid_infra(c: Chain, owner):
    oid_ia = c.deploy("ImplementationAuthority", owner, [c.digest("Identity"), owner.address], fund=0.2)
    f = c.deploy("IdFactory", owner, [oid_ia.app_id, owner.address], fund=10)
    upload_identity_program(c, f, owner)
    return oid_ia, f


def test_id_factory_create_and_link():
    c = Chain()
    admin, alice, alice2, bob, outsider, attacker = (c.account(30) for _ in range(6))
    oid_ia, f = oid_infra(c, admin)
    assert c.view(f, "implementation_authority") == oid_ia.app_id
    ident = c.call(f, "create_identity", [alice.address, "alice-salt"], admin)
    assert c.view(f, "get_identity", [alice.address]) == ident and c.view(f, "get_wallets", [ident]) == [alice.address]
    assert c.view(f, "is_salt_taken", ["OIDalice-salt"])
    assert c.view(c.client("Identity", ident), "key_has_purpose", [account_key(alice.address), MANAGEMENT])
    reverts("salt already taken", c.call, f, "create_identity", [bob.address, "alice-salt"], admin)
    reverts("wallet already linked to an identity", c.call, f, "create_identity", [alice.address, "other"], admin)
    reverts("Ownable: caller is not the owner", c.call, f, "create_identity", [attacker.address, "x"], attacker)
    reverts("invalid argument - empty string", c.call, f, "create_identity", [bob.address, ""], admin)
    c.call(f, "link_wallet", [alice2.address], alice)
    assert c.view(f, "get_identity", [alice2.address]) == ident
    reverts("new wallet already linked", c.call, f, "link_wallet", [alice2.address], alice)
    reverts("wallet not linked to an identity contract", c.call, f, "link_wallet", [bob.address], outsider)
    reverts("cannot be called on sender address", c.call, f, "unlink_wallet", [alice.address], alice)
    reverts("only a linked wallet can unlink", c.call, f, "unlink_wallet", [alice.address], outsider)
    c.call(f, "unlink_wallet", [alice.address], alice2)
    assert c.view(f, "get_identity", [alice.address]) == 0 and c.view(f, "get_wallets", [ident]) == [alice2.address]


def test_id_factory_management_keys_and_token_identities():
    c = Chain()
    admin, bob, charlie, david, tf = (c.account(30) for _ in range(5))
    _oid, f = oid_infra(c, admin)
    ident = c.call(f, "create_identity_with_management_keys", [bob.address, "bob", [account_key(charlie.address), account_key(david.address)]], admin)
    idc = c.client("Identity", ident)
    assert c.view(idc, "key_has_purpose", [account_key(charlie.address), MANAGEMENT])
    assert not c.view(idc, "key_has_purpose", [account_key(f.app_address), MANAGEMENT])  # factory key removed
    reverts("empty list of managements keys", c.call, f, "create_identity_with_management_keys", [charlie.address, "c", []], admin)
    reverts("wallet is also listed in management keys", c.call, f, "create_identity_with_management_keys",
            [charlie.address, "c", [account_key(charlie.address)]], admin)
    reverts("only Factory or owner can call", c.call, f, "create_token_identity", [777, admin.address, "T"], tf)
    c.call(f, "add_token_factory", [tf.address], admin)
    assert c.view(f, "is_token_factory", [tf.address])
    reverts("already a factory", c.call, f, "add_token_factory", [tf.address], admin)
    tid = c.call(f, "create_token_identity", [777, admin.address, "T"], tf)
    assert c.view(f, "get_token", [tid]) == 777 and c.view(f, "get_token_identity", [777]) == tid
    reverts("token already linked to an identity", c.call, f, "create_token_identity", [777, admin.address, "T2"], tf)
    c.call(f, "remove_token_factory", [tf.address], admin)
    reverts("not a factory", c.call, f, "remove_token_factory", [tf.address], admin)


# ------------------------------------------------------------------ Gateway

def gw_digest(owner: str, salt: str, expiry: int, keys: list[bytes] | None = None) -> int:
    params = [("bytes", b"Authorize ONCHAINID deployment"), ("word", addr_int(owner)), ("bytes", salt.encode())]
    if keys is not None:
        params.append(("words", [int.from_bytes(k, "big") for k in keys]))
    params.append(("word", expiry))
    return eth_ref.keccak_int(eth_ref.abi_encode(params))


def gateway_env(c: Chain):
    admin = c.account(60)
    _oid, f = oid_infra(c, admin)
    gw = c.deploy("Gateway", admin, [f.app_id, admin.address], fund=1)
    c.call(f, "transfer_ownership", [gw.app_address], admin)
    signer = eth_ref.keccak_int(b"gateway-signer")
    c.call(gw, "approve_signer", [eth_ref.eth_address(signer).to_bytes(20, "big")], admin)
    return admin, f, gw, signer


def test_gateway_signed_deployments():
    c = Chain()
    admin, f, gw, signer = gateway_env(c)
    alice, bob, charlie, outsider = (c.account(10) for _ in range(4))
    far = 4_000_000_000
    sig = eth_ref.sign_hash(signer, eth_ref.eth_signed_hash(gw_digest(alice.address, "s1", far)))
    ident = c.call(gw, "deploy_identity_with_salt", [alice.address, "s1", far, sig], outsider)
    assert c.view(f, "get_identity", [alice.address]) == ident
    sig_b = eth_ref.sign_hash(signer, eth_ref.eth_signed_hash(gw_digest(bob.address, "s2", far)))
    reverts("UnapprovedSigner", c.call, gw, "deploy_identity_with_salt", [bob.address, "s2-other", far, sig_b], outsider)
    old = eth_ref.sign_hash(signer, eth_ref.eth_signed_hash(gw_digest(bob.address, "s3", 1)))
    reverts("ExpiredSignature", c.call, gw, "deploy_identity_with_salt", [bob.address, "s3", 1, old], outsider)
    c.call(gw, "revoke_signature", [sig_b], admin)
    assert c.view(gw, "revoked_signatures", [sig_b])
    reverts("RevokedSignature", c.call, gw, "deploy_identity_with_salt", [bob.address, "s2", far, sig_b], outsider)
    reverts("SignatureAlreadyRevoked", c.call, gw, "revoke_signature", [sig_b], admin)
    c.call(gw, "approve_signature", [sig_b], admin)
    reverts("SignatureNotRevoked", c.call, gw, "approve_signature", [sig_b], admin)
    c.call(gw, "deploy_identity_with_salt", [bob.address, "s2", far, sig_b], outsider)
    rogue = eth_ref.keccak_int(b"rogue-signer")
    rsig = eth_ref.sign_hash(rogue, eth_ref.eth_signed_hash(gw_digest(charlie.address, "s4", 0)))
    reverts("UnapprovedSigner", c.call, gw, "deploy_identity_with_salt", [charlie.address, "s4", 0, rsig], outsider)
    raddr = eth_ref.eth_address(rogue).to_bytes(20, "big")
    c.call(gw, "approve_signer", [raddr], admin)
    reverts("SignerAlreadyApproved", c.call, gw, "approve_signer", [raddr], admin)
    c.call(gw, "deploy_identity_with_salt", [charlie.address, "s4", 0, rsig], outsider)  # expiry 0 = never
    c.call(gw, "revoke_signer", [raddr], admin)
    reverts("SignerAlreadyNotApproved", c.call, gw, "revoke_signer", [raddr], admin)
    reverts("Ownable: caller is not the owner", c.call, gw, "approve_signer", [raddr], outsider)


def test_gateway_management_keys_wallet_deploy_and_factory_calls():
    c = Chain()
    admin, f, gw, signer = gateway_env(c)
    bob, charlie, david, outsider = (c.account(10) for _ in range(4))
    keys = [account_key(charlie.address)]
    sig = eth_ref.sign_hash(signer, eth_ref.eth_signed_hash(gw_digest(bob.address, "mk", 0, keys)))
    ident = c.call(gw, "deploy_identity_with_salt_and_management_keys", [bob.address, "mk", keys, 0, sig], outsider)
    assert c.view(c.client("Identity", ident), "key_has_purpose", [keys[0], MANAGEMENT])
    ident2 = c.call(gw, "deploy_identity_for_wallet", [david.address], david)
    assert c.view(f, "get_identity", [david.address]) == ident2
    assert c.view(f, "is_salt_taken", ["OID0x" + encoding.decode_address(david.address).hex()])
    args = [sel("add_token_factory(address)void"), encoding.decode_address(outsider.address)]
    c.call(gw, "call_factory", [args], admin)
    assert c.view(f, "is_token_factory", [outsider.address])
    reverts("already a factory", c.call, gw, "call_factory", [args], admin)
    reverts("Ownable: caller is not the owner", c.call, gw, "call_factory", [args], outsider)
    c.call(gw, "transfer_factory_ownership", [admin.address], admin)
    assert c.view(f, "owner") == admin.address


# ------------------------------------------------------------------ Verifier

def test_verifier_contract():
    s = deploy_suite()
    v = s.chain.deploy("Verifier", s.admin, [s.admin.address], fund=1)
    assert s.view(v, "verify", [s.ids["charlie"].app_id])  # nothing required
    s.tx(v, "add_claim_topic", [KYC])
    assert s.view(v, "is_claim_topic_required", [KYC]) and s.view(v, "required_claim_topics") == [KYC]
    assert not s.view(v, "verify", [s.ids["alice"].app_id])  # no trusted issuer yet
    s.tx(v, "add_trusted_issuer", [s.issuer.app_id, [KYC]])
    assert s.view(v, "is_trusted_issuer", [s.issuer.app_id]) and s.view(v, "has_claim_topic", [s.issuer.app_id, KYC])
    assert s.view(v, "verify", [s.ids["alice"].app_id]) and s.view(v, "verify", [s.ids["bob"].app_id])
    assert not s.view(v, "verify", [s.ids["charlie"].app_id]) and not s.view(v, "verify", [s.ids["david"].app_id])
    s.tx(v, "update_issuer_claim_topics", [s.issuer.app_id, [2]])
    assert not s.view(v, "verify", [s.ids["alice"].app_id])
    s.tx(v, "remove_trusted_issuer", [s.issuer.app_id])
    s.tx(v, "remove_claim_topic", [KYC])
    assert s.view(v, "verify", [s.ids["charlie"].app_id])
