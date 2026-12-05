"""Port of ONCHAINID `verifiers/Verifier.sol`: required claim topics + trusted issuers, and `verify(identity)`.

`VerifierBase` is embeddable (subclass it) and offers `assert_verified_sender()` (`onlyVerifiedSender`): the calling
application (an identity executing a call) must hold valid claims for every required topic."""
import abc

from algopy import Application, Box, BoxMap, Global, UInt64, arc4, subroutine, urange

from smart_contracts.common import errors as err
from smart_contracts.common.crypto import claim_id
from smart_contracts.common.interfaces import Bytes32, IIdentity
from smart_contracts.common.roles import Ownable

Topics = arc4.DynamicArray[arc4.UInt256]
Apps = arc4.DynamicArray[arc4.UInt64]


class VerifierBase(Ownable, abc.ABC):
    def __init__(self) -> None:
        super().__init__()
        self.required_topics = Box(Topics, key=b"topics")
        self.issuers = Box(Apps, key=b"issuers")
        self.issuer_topics = BoxMap(arc4.UInt64, Topics, key_prefix=b"i")
        self.topic_issuers = BoxMap(arc4.UInt256, Apps, key_prefix=b"t")

    @subroutine
    def _set_topic_issuers(self, topic: arc4.UInt256, issuers: Apps) -> None:
        if topic in self.topic_issuers:
            del self.topic_issuers[topic]
        if issuers.length > 0:
            self.topic_issuers[topic] = issuers.copy()

    @subroutine
    def _link(self, issuer: arc4.UInt64, topics: Topics) -> None:
        for i in urange(topics.length):
            listed = self.topic_issuers.get(topics[i], default=Apps()).copy()
            listed.append(issuer)
            self._set_topic_issuers(topics[i], listed)

    @subroutine
    def _unlink(self, issuer: arc4.UInt64) -> None:
        topics = self.issuer_topics[issuer].copy()
        for i in urange(topics.length):
            listed = self.topic_issuers[topics[i]].copy()
            rest = Apps()
            for j in urange(listed.length):
                if listed[j] != issuer:
                    rest.append(listed[j])
            self._set_topic_issuers(topics[i], rest)

    @arc4.abimethod
    def add_claim_topic(self, claim_topic: arc4.UInt256) -> None:
        self.only_owner()
        topics = self.required_topics.get(default=Topics()).copy()
        for i in urange(topics.length):
            assert topics[i] != claim_topic, err.TOPIC_EXISTS
        topics.append(claim_topic)
        if self.required_topics:
            del self.required_topics.value
        self.required_topics.value = topics.copy()
        arc4.emit("ClaimTopicAdded(uint256)", claim_topic)

    @arc4.abimethod
    def remove_claim_topic(self, claim_topic: arc4.UInt256) -> None:
        self.only_owner()
        topics = self.required_topics.get(default=Topics()).copy()
        rest = Topics()
        for i in urange(topics.length):
            if topics[i] != claim_topic:
                rest.append(topics[i])
        if self.required_topics:
            del self.required_topics.value
        if rest.length > 0:
            self.required_topics.value = rest.copy()
        arc4.emit("ClaimTopicRemoved(uint256)", claim_topic)

    @arc4.abimethod
    def add_trusted_issuer(self, trusted_issuer: arc4.UInt64, claim_topics: Topics) -> None:
        self.only_owner()
        assert trusted_issuer.native != 0, err.ZERO_ADDRESS
        assert trusted_issuer not in self.issuer_topics, err.ISSUER_EXISTS
        assert claim_topics.length > 0, err.EMPTY_TOPICS
        assert claim_topics.length <= 15, err.TOO_MANY_ISSUER_TOPICS
        issuers = self.issuers.get(default=Apps()).copy()
        assert issuers.length < 50, err.TOO_MANY_ISSUERS
        issuers.append(trusted_issuer)
        if self.issuers:
            del self.issuers.value
        self.issuers.value = issuers.copy()
        self.issuer_topics[trusted_issuer] = claim_topics.copy()
        self._link(trusted_issuer, claim_topics)
        arc4.emit("TrustedIssuerAdded(uint64,uint256[])", trusted_issuer, claim_topics)

    @arc4.abimethod
    def remove_trusted_issuer(self, trusted_issuer: arc4.UInt64) -> None:
        self.only_owner()
        assert trusted_issuer.native != 0, err.ZERO_ADDRESS
        assert trusted_issuer in self.issuer_topics, err.NOT_TRUSTED
        self._unlink(trusted_issuer)
        del self.issuer_topics[trusted_issuer]
        issuers = self.issuers.value.copy()
        rest = Apps()
        for i in urange(issuers.length):
            if issuers[i] != trusted_issuer:
                rest.append(issuers[i])
        del self.issuers.value
        if rest.length > 0:
            self.issuers.value = rest.copy()
        arc4.emit("TrustedIssuerRemoved(uint64)", trusted_issuer)

    @arc4.abimethod
    def update_issuer_claim_topics(self, trusted_issuer: arc4.UInt64, claim_topics: Topics) -> None:
        self.only_owner()
        assert trusted_issuer.native != 0, err.ZERO_ADDRESS
        assert trusted_issuer in self.issuer_topics, err.NOT_TRUSTED
        assert claim_topics.length <= 15, err.TOO_MANY_ISSUER_TOPICS
        assert claim_topics.length > 0, err.EMPTY_TOPICS
        self._unlink(trusted_issuer)
        del self.issuer_topics[trusted_issuer]
        self.issuer_topics[trusted_issuer] = claim_topics.copy()
        self._link(trusted_issuer, claim_topics)
        arc4.emit("ClaimTopicsUpdated(uint64,uint256[])", trusted_issuer, claim_topics)

    @arc4.abimethod(readonly=True)
    def get_trusted_issuers(self) -> Apps:
        return self.issuers.get(default=Apps()).copy()

    @arc4.abimethod(readonly=True)
    def get_trusted_issuers_for_claim_topic(self, claim_topic: arc4.UInt256) -> Apps:
        return self.topic_issuers.get(claim_topic, default=Apps()).copy()

    @arc4.abimethod(readonly=True)
    def is_trusted_issuer(self, issuer: arc4.UInt64) -> bool:
        return issuer in self.issuer_topics

    @arc4.abimethod(readonly=True)
    def get_trusted_issuer_claim_topics(self, trusted_issuer: arc4.UInt64) -> Topics:
        assert trusted_issuer in self.issuer_topics, err.ISSUER_DOES_NOT_EXIST
        return self.issuer_topics[trusted_issuer].copy()

    @arc4.abimethod(readonly=True)
    def has_claim_topic(self, issuer: arc4.UInt64, claim_topic: arc4.UInt256) -> bool:
        topics = self.issuer_topics.get(issuer, default=Topics()).copy()
        for i in urange(topics.length):
            if topics[i] == claim_topic:
                return True
        return False

    @arc4.abimethod(readonly=True)
    def is_claim_topic_required(self, claim_topic: arc4.UInt256) -> bool:
        topics = self.required_topics.get(default=Topics()).copy()
        for i in urange(topics.length):
            if topics[i] == claim_topic:
                return True
        return False

    @arc4.abimethod(readonly=True)
    def required_claim_topics(self) -> Topics:
        return self.required_topics.get(default=Topics()).copy()

    @subroutine
    def _verify(self, identity: UInt64) -> bool:
        topics = self.required_topics.get(default=Topics()).copy()
        for i in urange(topics.length):
            topic = topics[i]
            issuers = self.topic_issuers.get(topic, default=Apps()).copy()
            found = False
            for j in urange(issuers.length):
                if not found:
                    issuer = issuers[j].native
                    cid = Bytes32.from_bytes(claim_id(Application(issuer).address.bytes, topic.bytes))
                    claim, _t = arc4.abi_call(IIdentity.get_claim, cid, app_id=identity, fee=0)
                    if claim[2].native == issuer:
                        valid, _t2 = arc4.abi_call(IIdentity.is_claim_valid, arc4.UInt64(identity), topic, claim[3].copy(),
                                                   claim[4].copy(), app_id=issuer, fee=0)
                        found = valid.native
            if not found:
                return False
        return True

    @arc4.abimethod(readonly=True)
    def verify(self, identity: UInt64) -> bool:
        return self._verify(identity)

    @subroutine
    def assert_verified_sender(self) -> None:
        """`onlyVerifiedSender`: the calling application (an identity) must be verified."""
        assert Global.caller_application_id != 0 and self._verify(Global.caller_application_id), err.SENDER_NOT_VERIFIED


class Verifier(VerifierBase):
    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address) -> None:
        self._init_owner(owner.native)
