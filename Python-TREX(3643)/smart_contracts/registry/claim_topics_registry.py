"""Port of `registry/implementation/ClaimTopicsRegistry.sol`: claim topics every investor must hold (max 15)."""
from algopy import Box, Bytes, UInt64, arc4, urange

from smart_contracts.common import errors as err
from smart_contracts.common.authority import Upgradable
from smart_contracts.common.roles import Ownable

Topics = arc4.DynamicArray[arc4.UInt256]


class ClaimTopicsRegistry(Ownable, Upgradable):
    def __init__(self) -> None:
        Ownable.__init__(self)
        Upgradable.__init__(self)
        self.topics = Box(Topics, key=b"topics")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address, implementation_authority: UInt64) -> None:
        self._init_owner(owner.native)
        self._init_authority(implementation_authority, Bytes(b"CTR"))

    @arc4.abimethod
    def add_claim_topic(self, claim_topic: arc4.UInt256) -> None:
        self.only_owner()
        topics = self.topics.get(default=Topics()).copy()
        assert topics.length < 15, err.TOO_MANY_TOPICS
        for i in urange(topics.length):
            assert topics[i] != claim_topic, err.TOPIC_EXISTS
        topics.append(claim_topic)
        if self.topics:
            del self.topics.value
        self.topics.value = topics.copy()
        arc4.emit("ClaimTopicAdded(uint256)", claim_topic)

    @arc4.abimethod
    def remove_claim_topic(self, claim_topic: arc4.UInt256) -> None:
        self.only_owner()
        topics = self.topics.get(default=Topics()).copy()
        rest = Topics()
        for i in urange(topics.length):
            if topics[i] != claim_topic:
                rest.append(topics[i])
        if rest.length != topics.length:
            del self.topics.value
            if rest.length > 0:
                self.topics.value = rest.copy()
            arc4.emit("ClaimTopicRemoved(uint256)", claim_topic)

    @arc4.abimethod(readonly=True)
    def get_claim_topics(self) -> Topics:
        return self.topics.get(default=Topics()).copy()
