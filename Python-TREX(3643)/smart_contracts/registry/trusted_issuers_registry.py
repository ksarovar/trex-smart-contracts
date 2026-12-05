"""Port of `registry/implementation/TrustedIssuersRegistry.sol`: ClaimIssuer apps trusted per claim topic
(max 50 issuers, 15 topics each). Issuers are referenced by application id."""
from algopy import Box, BoxMap, Bytes, UInt64, arc4, urange

from smart_contracts.common import errors as err
from smart_contracts.common.authority import Upgradable
from smart_contracts.common.roles import Ownable

Topics = arc4.DynamicArray[arc4.UInt256]
Apps = arc4.DynamicArray[arc4.UInt64]


class TrustedIssuersRegistry(Ownable, Upgradable):
    def __init__(self) -> None:
        Ownable.__init__(self)
        Upgradable.__init__(self)
        self.issuers = Box(Apps, key=b"issuers")
        self.issuer_topics = BoxMap(arc4.UInt64, Topics, key_prefix=b"i")
        self.topic_issuers = BoxMap(arc4.UInt256, Apps, key_prefix=b"t")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address, implementation_authority: UInt64) -> None:
        self._init_owner(owner.native)
        self._init_authority(implementation_authority, Bytes(b"TIR"))

    # ------------------------------------------------------------------ internals

    def _link(self, issuer: arc4.UInt64, topics: Topics) -> None:
        for i in urange(topics.length):
            t = topics[i]
            listed = self.topic_issuers.get(t, default=Apps()).copy()
            listed.append(issuer)
            if t in self.topic_issuers:
                del self.topic_issuers[t]
            self.topic_issuers[t] = listed.copy()

    def _unlink(self, issuer: arc4.UInt64) -> None:
        topics = self.issuer_topics[issuer].copy()
        for i in urange(topics.length):
            t = topics[i]
            listed = self.topic_issuers[t].copy()
            rest = Apps()
            for j in urange(listed.length):
                if listed[j] != issuer:
                    rest.append(listed[j])
            del self.topic_issuers[t]
            if rest.length > 0:
                self.topic_issuers[t] = rest.copy()

    # ------------------------------------------------------------------ owner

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

    # ------------------------------------------------------------------ views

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
