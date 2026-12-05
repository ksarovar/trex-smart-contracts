"""Test fixture: deploys a complete suite on the local network with the same actors as the Hardhat test-bed.

  Alice (US), Bob (GB) : registered + valid KYC claim      -> verified
  Charlie (DE)         : registered, no claim               -> not verified
  David (FR)           : claim signed by a key later retired -> not verified
All data is dummy data; claim keys are real secp256k1 keys (scripts/eth_ref.py)."""
from dataclasses import dataclass, field

import eth_ref
from algosdk import encoding
from trex import KYC, Chain, addr_int  # noqa: F401

US, GB, DE, FR, JP = 840, 826, 276, 250, 392


def eth_key(eth_address: int) -> bytes:
    """ONCHAINID key of an Ethereum signer: keccak256(abi.encode(address))."""
    return eth_ref.keccak256(eth_address.to_bytes(32, "big"))


def account_key(address: str) -> bytes:
    """ONCHAINID key of an Algorand account: keccak256(abi.encode(32-byte public key))."""
    return eth_ref.keccak256(encoding.decode_address(address))


def claim_id(issuer_app_address: str, topic: int) -> bytes:
    return eth_ref.keccak256(encoding.decode_address(issuer_app_address) + topic.to_bytes(32, "big"))


@dataclass
class Suite:
    chain: Chain
    admin: object
    agent: object
    kyc: object
    alice: object
    bob: object
    charlie: object
    david: object
    attacker: object
    outsider: object
    token: object = None
    ir: object = None
    irs: object = None
    ctr: object = None
    tir: object = None
    mc: object = None
    test_module: object = None
    issuer: object = None
    asset: int = 0
    kyc_priv: int = 0
    retired_priv: int = 0
    ids: dict = field(default_factory=dict)

    # convenience
    def tx(self, client, method, args=None, sender=None, pads=None):
        return self.chain.call(client, method, args, sender or self.admin, pads=pads)

    def view(self, client, method, args=None):
        return self.chain.view(client, method, args)

    def balance(self, account) -> int:
        return self.view(self.token, "balance_of", [account.address])

    def verified(self, account) -> bool:
        return self.view(self.ir, "is_verified", [account.address])


def deploy_identity(chain: Chain, owner, oid_ia: int = 0, fund: float = 1.0):
    ident = chain.deploy("Identity", owner, [owner.address, False, oid_ia], fund=fund)
    chain.call(ident, "initialize", [], owner)
    return ident


def issue_claim(s: Suite, identity, holder, priv: int, topic: int = KYC, data: bytes = b"KYC=PASSED") -> bytes:
    sig = eth_ref.sign_claim(priv, addr_int(identity.app_address), topic, data)
    s.chain.call(identity, "add_claim", [topic, 1, s.issuer.app_id, sig, data, ""], holder)
    return sig


def deploy_infrastructure(chain: Chain | None = None) -> Suite:
    c = chain or Chain()
    acts = {n: c.account(200 if n in ("admin", "agent", "kyc") else 50) for n in
            ("admin", "agent", "kyc", "alice", "bob", "charlie", "david", "attacker", "outsider")}
    s = Suite(chain=c, **acts)
    admin = s.admin
    s.ctr = c.deploy("ClaimTopicsRegistry", admin, [admin.address, 0], fund=1)
    s.tir = c.deploy("TrustedIssuersRegistry", admin, [admin.address, 0], fund=1)
    s.irs = c.deploy("IdentityRegistryStorage", admin, [admin.address, 0], fund=1)
    s.ir = c.deploy("IdentityRegistry", admin, [admin.address, 0, s.tir.app_id, s.ctr.app_id, s.irs.app_id], fund=1)
    c.call(s.irs, "bind_identity_registry", [s.ir.app_id], admin)
    s.mc = c.deploy("ModularCompliance", admin, [admin.address, 0], fund=1)
    s.test_module = c.deploy("TestModule", admin, bare=True, fund=1)
    c.call(s.mc, "add_module", [s.test_module.app_id], admin)

    s.issuer = c.deploy("ClaimIssuer", s.kyc, [s.kyc.address], fund=1)
    c.call(s.issuer, "initialize", [], s.kyc)
    s.kyc_priv = eth_ref.keccak_int(b"python-trex/dummy-kyc-signing-key")
    s.retired_priv = eth_ref.keccak_int(b"python-trex/dummy-retired-kyc-signing-key")
    for priv in (s.kyc_priv, s.retired_priv):
        c.call(s.issuer, "add_key", [eth_key(eth_ref.eth_address(priv)), 3, 1], s.kyc)
    c.call(s.tir, "add_trusted_issuer", [s.issuer.app_id, [KYC]], admin)
    c.call(s.ctr, "add_claim_topic", [KYC], admin)

    token_id = deploy_identity(c, admin)
    s.token = c.deploy("Token", admin, [admin.address, 0, s.ir.app_id, s.mc.app_id, "Test Security Token", "TST", 0, token_id.app_id],
                       fund=1)
    s.asset = c.call(s.token, "bootstrap", [], admin)
    c.call(s.token, "add_agent", [s.agent.address], admin)
    c.call(s.ir, "add_agent", [s.agent.address], admin)
    c.call(s.ir, "add_agent", [s.token.app_address], admin)
    c.call(s.token, "unpause", [], s.agent)
    for a in (s.alice, s.bob, s.charlie, s.david, s.attacker, s.outsider):
        c.opt_in(a, s.asset)
    return s


def deploy_suite(chain: Chain | None = None) -> Suite:
    s = deploy_infrastructure(chain)
    c = s.chain
    for name in ("alice", "bob", "charlie", "david"):
        s.ids[name] = deploy_identity(c, getattr(s, name))
    issue_claim(s, s.ids["alice"], s.alice, s.kyc_priv, data=b"KYC=PASSED;ref=TEST-ALICE-0001")
    issue_claim(s, s.ids["bob"], s.bob, s.kyc_priv, data=b"KYC=PASSED;ref=TEST-BOB-0001")
    issue_claim(s, s.ids["david"], s.david, s.retired_priv, data=b"KYC=PASSED;ref=TEST-DAVID-0001")
    c.call(s.issuer, "remove_key", [eth_key(eth_ref.eth_address(s.retired_priv)), 3], s.kyc)
    c.call(s.ir, "batch_register_identity",
           [[s.alice.address, s.bob.address, s.charlie.address, s.david.address],
            [s.ids[n].app_id for n in ("alice", "bob", "charlie", "david")], [US, GB, DE, FR]], s.agent)
    return s


def deploy_funded(chain: Chain | None = None) -> Suite:
    s = deploy_suite(chain)
    s.tx(s.token, "mint", [s.alice.address, 1000], s.agent)
    s.tx(s.token, "mint", [s.bob.address, 500], s.agent)
    return s


def reverts(msg: str, fn, *args, **kwargs) -> None:
    """Assert that `fn(*args)` is rejected with a revert reason containing `msg`."""
    import pytest
    from trex import TxError

    with pytest.raises(TxError) as e:
        fn(*args, **kwargs)
    assert msg in str(e.value), f"expected {msg!r}, got: {str(e.value)[:400]}"


def new_investor(s: Suite, country: int = JP, claim: bool = True, opt_in: bool = True, algos: float = 50):
    """Fresh account with an ONCHAINID (+ KYC claim), registered by the agent."""
    acct = s.chain.account(algos)
    ident = deploy_identity(s.chain, acct)
    if claim:
        issue_claim(s, ident, acct, s.kyc_priv, data=b"KYC=PASSED;ref=NEW")
    s.tx(s.ir, "register_identity", [acct.address, ident.app_id, country], s.agent)
    if opt_in:
        s.chain.opt_in(acct, s.asset)
    return acct, ident


def time_travel(chain: Chain, seconds: int) -> None:
    """DevMode only: the next block is `seconds` later; afterwards blocks advance 1 s each
    (algod's timestamp offset is the gap between consecutive DevMode blocks)."""
    algod = chain.algorand.client.algod
    algod.set_timestamp_offset(seconds)
    chain.fund(chain.dispenser.address, 0)  # produce the block that jumps forward
    algod.set_timestamp_offset(1)


def reset_time(chain: Chain) -> None:
    chain.algorand.client.algod.set_timestamp_offset(0)
