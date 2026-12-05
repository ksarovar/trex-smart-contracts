"""Port of ONCHAINID v2.2.1 `Identity.sol` (ERC-734 keys + ERC-735 claims + execute/approve) as a base contract shared
by `Identity` and `ClaimIssuer`.

Algorand specifics
  * key of an account (wallet or application account) = keccak256(abi.encode(address)) over its 32-byte public key;
    key of an Ethereum signer = keccak256(abi.encode(ethAddress)) - identical to EVM ONCHAINID
  * claims reference their issuer by application id; claim id = keccak256(abi.encode(issuerAppAddress, topic))
  * boxes need a funded app account, so the initial management key is written by `initialize()` (callable by anyone,
    right after funding; factories do create + fund + initialize atomically)
  * `execute` targets applications (`to` = app id, `app_args` = raw application arguments). A request targeting this
    identity itself (add/remove key or claim) is applied internally, because an app cannot call itself.
  * signature recovery costs ~2,200 opcode units: callers provide budget by adding app calls to the group (each
    adds 700; `scripts/trex.py` adds bare "pad" calls). There is no in-contract OpUp, so fee estimation by simulation
    stays exact.
  * a failing inner call aborts the whole transaction (Algorand has no try/catch for inner transactions), so
    `ExecutionFailed` never happens: the approval reverts and the request stays pending."""
import abc
import typing

from algopy import (
    Application, ARC4Contract, BoxMap, Bytes, Global, GlobalState, TransactionType, Txn, UInt64, arc4, op, subroutine,
    urange,
)

from smart_contracts.common import errors as err
from smart_contracts.common.crypto import address_key, claim_data_hash, claim_id, eth_signed_hash, recover_signer
from smart_contracts.common.interfaces import Bytes32, ClaimTuple, IIdentity

MANAGEMENT = 1
ACTION = 2
CLAIM = 3
ENCRYPTION = 4


class Claim(arc4.Struct):
    topic: arc4.UInt256
    scheme: arc4.UInt64
    issuer: arc4.UInt64
    signature: arc4.DynamicBytes
    data: arc4.DynamicBytes
    uri: arc4.String


class Execution(arc4.Struct):
    to: arc4.UInt64
    app_args: arc4.DynamicArray[arc4.DynamicBytes]
    approved: arc4.Bool
    executed: arc4.Bool


class IdentityBase(ARC4Contract, abc.ABC):

    @abc.abstractmethod
    def _concrete(self) -> None:
        """Marks this base as abstract for the compiler; every deployable contract implements it (empty)."""

    def __init__(self) -> None:
        self.pending_key = GlobalState(Bytes(), key="pending_key")
        self.can_interact = GlobalState(UInt64(1), key="interact")
        self.execution_nonce = GlobalState(UInt64(0), key="nonce")
        self.key_purposes = BoxMap(Bytes32, arc4.DynamicArray[arc4.UInt64], key_prefix=b"k")
        self.key_types = BoxMap(Bytes32, UInt64, key_prefix=b"t")
        self.keys_by_purpose = BoxMap(UInt64, arc4.DynamicArray[Bytes32], key_prefix=b"p")
        self.claims = BoxMap(Bytes32, Claim, key_prefix=b"c")
        self.claims_by_topic = BoxMap(arc4.UInt256, arc4.DynamicArray[Bytes32], key_prefix=b"s")
        self.executions = BoxMap(UInt64, Execution, key_prefix=b"x")

    # ------------------------------------------------------------------ initialisation

    @subroutine
    def _init_identity(self, initial_management_key: arc4.Address, is_library: bool) -> None:
        if is_library:
            self.can_interact.value = UInt64(0)
        else:
            assert initial_management_key.native != Global.zero_address, err.ZERO_ADDRESS
            self.pending_key.value = address_key(initial_management_key.bytes)

    @arc4.abimethod
    def initialize(self) -> None:
        """Write the initial MANAGEMENT key (after the app account has been funded for its boxes)."""
        assert self.pending_key.value.length == 32, err.ALREADY_INITIALIZED
        key = Bytes32.from_bytes(self.pending_key.value)
        self.pending_key.value = Bytes()
        self._store_key(key, UInt64(MANAGEMENT), UInt64(1))

    @arc4.baremethod(allow_actions=["NoOp"])
    def pad(self) -> None:
        """Empty NoOp: lets clients add this app to a transaction group to pool resource references and budget."""

    # ------------------------------------------------------------------ guards

    @subroutine
    def assert_can_interact(self) -> None:
        assert self.can_interact.value == 1, err.LIBRARY_FORBIDDEN

    @subroutine
    def sender_key(self) -> Bytes32:
        return Bytes32.from_bytes(address_key(Txn.sender.bytes))

    @subroutine
    def assert_manager(self) -> None:
        assert self._key_has_purpose(self.sender_key(), UInt64(MANAGEMENT)), err.NOT_MANAGER

    @subroutine
    def assert_claim_key(self) -> None:
        assert self._key_has_purpose(self.sender_key(), UInt64(CLAIM)), err.NOT_CLAIM_KEY

    # ------------------------------------------------------------------ ERC-734

    @subroutine
    def _key_has_purpose(self, key: Bytes32, purpose: UInt64) -> bool:
        if key not in self.key_purposes:
            return False
        for p in self.key_purposes[key]:
            if p.native == MANAGEMENT or p.native == purpose:
                return True
        return False

    @subroutine
    def _store_key(self, key: Bytes32, purpose: UInt64, key_type: UInt64) -> None:
        if key in self.key_purposes:
            purposes = self.key_purposes.get(key, default=arc4.DynamicArray[arc4.UInt64]()).copy()
            for p in purposes:
                assert p.native != purpose, err.KEY_HAS_PURPOSE
            purposes.append(arc4.UInt64(purpose))
            del self.key_purposes[key]
            self.key_purposes[key] = purposes.copy()
        else:
            self.key_purposes[key] = arc4.DynamicArray(arc4.UInt64(purpose))
            self.key_types[key] = key_type
        listed = self.keys_by_purpose.get(purpose, default=arc4.DynamicArray[Bytes32]()).copy()
        listed.append(key.copy())
        if purpose in self.keys_by_purpose:
            del self.keys_by_purpose[purpose]
        self.keys_by_purpose[purpose] = listed.copy()
        arc4.emit("KeyAdded(byte[32],uint64,uint64)", key, arc4.UInt64(purpose), arc4.UInt64(key_type))

    @subroutine
    def _remove_key(self, key: Bytes32, purpose: UInt64) -> None:
        assert key in self.key_purposes, err.KEY_NOT_REGISTERED
        purposes = self.key_purposes[key].copy()
        kept = arc4.DynamicArray[arc4.UInt64]()
        found = False
        for p in purposes:
            if p.native == purpose:
                found = True
            else:
                kept.append(p)
        assert found, err.KEY_NO_PURPOSE
        key_type = self.key_types.get(key, default=UInt64(0))
        del self.key_purposes[key]
        if kept.length == 0:
            del self.key_types[key]
        else:
            self.key_purposes[key] = kept.copy()
        listed = self.keys_by_purpose[purpose].copy()
        rest = arc4.DynamicArray[Bytes32]()
        for i in urange(listed.length):
            if listed[i] != key:
                rest.append(listed[i].copy())
        del self.keys_by_purpose[purpose]
        if rest.length > 0:
            self.keys_by_purpose[purpose] = rest.copy()
        arc4.emit("KeyRemoved(byte[32],uint64,uint64)", key, arc4.UInt64(purpose), arc4.UInt64(key_type))

    @arc4.abimethod
    def add_key(self, key: Bytes32, purpose: UInt64, key_type: UInt64) -> bool:
        self.assert_can_interact()
        self.assert_manager()
        self._store_key(key, purpose, key_type)
        return True

    @arc4.abimethod
    def remove_key(self, key: Bytes32, purpose: UInt64) -> bool:
        self.assert_can_interact()
        self.assert_manager()
        self._remove_key(key, purpose)
        return True

    @arc4.abimethod(readonly=True)
    def get_key(self, key: Bytes32) -> arc4.Tuple[arc4.DynamicArray[arc4.UInt64], arc4.UInt64, Bytes32]:
        purposes = self.key_purposes.get(key, default=arc4.DynamicArray[arc4.UInt64]()).copy()
        key_type = self.key_types.get(key, default=UInt64(0))
        stored = key.copy() if key in self.key_purposes else Bytes32.from_bytes(op.bzero(32))
        return arc4.Tuple((purposes.copy(), arc4.UInt64(key_type), stored.copy()))

    @arc4.abimethod(readonly=True)
    def get_key_purposes(self, key: Bytes32) -> arc4.DynamicArray[arc4.UInt64]:
        return self.key_purposes.get(key, default=arc4.DynamicArray[arc4.UInt64]()).copy()

    @arc4.abimethod(readonly=True)
    def get_keys_by_purpose(self, purpose: UInt64) -> arc4.DynamicArray[Bytes32]:
        return self.keys_by_purpose.get(purpose, default=arc4.DynamicArray[Bytes32]()).copy()

    @arc4.abimethod(readonly=True)
    def key_has_purpose(self, key: Bytes32, purpose: UInt64) -> bool:
        return self._key_has_purpose(key, purpose)

    # ------------------------------------------------------------------ ERC-735

    @subroutine
    def _store_claim(self, topic: arc4.UInt256, scheme: arc4.UInt64, issuer: arc4.UInt64, signature: arc4.DynamicBytes,
                     data: arc4.DynamicBytes, uri: arc4.String) -> Bytes32:
        if issuer.native != Global.current_application_id.id:
            valid, _t = arc4.abi_call(IIdentity.is_claim_valid, arc4.UInt64(Global.current_application_id.id), topic, signature,
                                      data, app_id=issuer.native, fee=0)
            assert valid.native, err.INVALID_CLAIM
        cid = Bytes32.from_bytes(claim_id(Application(issuer.native).address.bytes, topic.bytes))
        is_new = True
        if cid in self.claims:
            is_new = self.claims[cid].issuer != issuer
            del self.claims[cid]
        self.claims[cid] = Claim(topic=topic, scheme=scheme, issuer=issuer, signature=signature.copy(), data=data.copy(), uri=uri)
        if is_new:
            ids = self.claims_by_topic.get(topic, default=arc4.DynamicArray[Bytes32]()).copy()
            ids.append(cid.copy())
            if topic in self.claims_by_topic:
                del self.claims_by_topic[topic]
            self.claims_by_topic[topic] = ids.copy()
            arc4.emit("ClaimAdded(byte[32],uint256,uint64,uint64,byte[],byte[],string)", cid, topic, scheme, issuer, signature, data, uri)
        else:
            arc4.emit("ClaimChanged(byte[32],uint256,uint64,uint64,byte[],byte[],string)", cid, topic, scheme, issuer, signature, data, uri)
        return cid

    @subroutine
    def _remove_claim(self, cid: Bytes32) -> None:
        assert cid in self.claims, err.NO_SUCH_CLAIM
        claim = self.claims[cid].copy()
        ids = self.claims_by_topic[claim.topic].copy()
        rest = arc4.DynamicArray[Bytes32]()
        for j in urange(ids.length):
            if ids[j] != cid:
                rest.append(ids[j].copy())
        del self.claims_by_topic[claim.topic]
        if rest.length > 0:
            self.claims_by_topic[claim.topic] = rest.copy()
        arc4.emit("ClaimRemoved(byte[32],uint256,uint64,uint64,byte[],byte[],string)", cid, claim.topic, claim.scheme, claim.issuer,
                  claim.signature, claim.data, claim.uri)
        del self.claims[cid]

    @arc4.abimethod
    def add_claim(self, topic: arc4.UInt256, scheme: arc4.UInt64, issuer: arc4.UInt64, signature: arc4.DynamicBytes,
                  data: arc4.DynamicBytes, uri: arc4.String) -> Bytes32:
        self.assert_can_interact()
        self.assert_claim_key()
        return self._store_claim(topic, scheme, issuer, signature, data, uri)

    @arc4.abimethod
    def remove_claim(self, claim_id: Bytes32) -> bool:
        self.assert_can_interact()
        self.assert_claim_key()
        self._remove_claim(claim_id)
        return True

    @arc4.abimethod(readonly=True)
    def get_claim(self, claim_id: Bytes32) -> ClaimTuple:
        if claim_id in self.claims:
            c = self.claims[claim_id].copy()
            return ClaimTuple((c.topic, c.scheme, c.issuer, c.signature.copy(), c.data.copy(), c.uri))
        return ClaimTuple((arc4.UInt256(0), arc4.UInt64(0), arc4.UInt64(0), arc4.DynamicBytes(), arc4.DynamicBytes(), arc4.String("")))

    @arc4.abimethod(readonly=True)
    def get_claim_ids_by_topic(self, topic: arc4.UInt256) -> arc4.DynamicArray[Bytes32]:
        return self.claims_by_topic.get(topic, default=arc4.DynamicArray[Bytes32]()).copy()

    @subroutine
    def _recovered_signer_has_claim_key(self, identity: UInt64, topic: arc4.UInt256, sig: Bytes, data: Bytes) -> bool:
        h = claim_data_hash(Application(identity).address.bytes, topic.bytes, data)
        signer = recover_signer(sig, eth_signed_hash(h))
        if signer.length == 0:
            return False
        return self._key_has_purpose(Bytes32.from_bytes(address_key(signer)), UInt64(CLAIM))

    @arc4.abimethod(readonly=True)
    def get_recovered_address(self, sig: arc4.DynamicBytes, data_hash: Bytes32) -> arc4.StaticArray[arc4.Byte, typing.Literal[20]]:
        """`getRecoveredAddress(sig, dataHash)`: Ethereum address recovered from `sig` over `data_hash` (zero if malformed)."""
        signer = recover_signer(sig.native, data_hash.bytes)
        return arc4.StaticArray[arc4.Byte, typing.Literal[20]].from_bytes(signer if signer.length == 20 else op.bzero(20))

    # ------------------------------------------------------------------ execute / approve

    @arc4.abimethod
    def execute(self, to: UInt64, app_args: arc4.DynamicArray[arc4.DynamicBytes]) -> UInt64:
        self.assert_can_interact()
        nonce = self.execution_nonce.value
        self.executions[nonce] = Execution(to=arc4.UInt64(to), app_args=app_args.copy(), approved=arc4.Bool(False), executed=arc4.Bool(False))
        self.execution_nonce.value = nonce + 1
        arc4.emit("ExecutionRequested(uint64,uint64,byte[][])", arc4.UInt64(nonce), arc4.UInt64(to), app_args)
        key = self.sender_key()
        if self._key_has_purpose(key, UInt64(MANAGEMENT)):
            _done = self._approve(nonce, True)
        elif to != Global.current_application_id.id and self._key_has_purpose(key, UInt64(ACTION)):
            _done = self._approve(nonce, True)
        return nonce

    @arc4.abimethod
    def approve(self, id: UInt64, approve: bool) -> bool:
        self.assert_can_interact()
        return self._approve(id, approve)

    @subroutine
    def _approve(self, id: UInt64, approve: bool) -> bool:
        assert id < self.execution_nonce.value, err.NO_SUCH_EXECUTION
        ex = self.executions[id].copy()
        assert not ex.executed.native, err.ALREADY_EXECUTED
        key = self.sender_key()
        if ex.to.native == Global.current_application_id.id:
            assert self._key_has_purpose(key, UInt64(MANAGEMENT)), err.NO_MANAGEMENT_KEY
        else:
            assert self._key_has_purpose(key, UInt64(ACTION)), err.NOT_ACTION_KEY
        arc4.emit("Approved(uint64,bool)", arc4.UInt64(id), arc4.Bool(approve))
        self.executions[id].approved = arc4.Bool(approve)
        if approve:
            if ex.to.native == Global.current_application_id.id:
                self._execute_on_self(ex.app_args.copy())
            else:
                op.ITxnCreate.begin()
                op.ITxnCreate.set_type_enum(TransactionType.ApplicationCall)
                op.ITxnCreate.set_application_id(ex.to.native)
                for i in urange(ex.app_args.length):
                    op.ITxnCreate.set_application_args(ex.app_args[i].native)
                op.ITxnCreate.set_fee(0)
                op.ITxnCreate.submit()
            self.executions[id].executed = arc4.Bool(True)
            arc4.emit("Executed(uint64,uint64,byte[][])", arc4.UInt64(id), ex.to, ex.app_args)
        return approve

    @subroutine
    def _execute_on_self(self, args: arc4.DynamicArray[arc4.DynamicBytes]) -> None:
        selector = args[0].native
        if selector == arc4.arc4_signature("add_key(byte[32],uint64,uint64)bool"):
            self._store_key(Bytes32.from_bytes(args[1].native), arc4.UInt64.from_bytes(args[2].native).native,
                            arc4.UInt64.from_bytes(args[3].native).native)
        elif selector == arc4.arc4_signature("remove_key(byte[32],uint64)bool"):
            self._remove_key(Bytes32.from_bytes(args[1].native), arc4.UInt64.from_bytes(args[2].native).native)
        elif selector == arc4.arc4_signature("add_claim(uint256,uint64,uint64,byte[],byte[],string)byte[32]"):
            _cid = self._store_claim(arc4.UInt256.from_bytes(args[1].native), arc4.UInt64.from_bytes(args[2].native),
                              arc4.UInt64.from_bytes(args[3].native), arc4.DynamicBytes.from_bytes(args[4].native),
                              arc4.DynamicBytes.from_bytes(args[5].native), arc4.String.from_bytes(args[6].native))
        elif selector == arc4.arc4_signature("remove_claim(byte[32])bool"):
            self._remove_claim(Bytes32.from_bytes(args[1].native))
        else:
            assert False, "unsupported self execution"
