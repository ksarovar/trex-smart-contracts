"""Port of `registry/implementation/IdentityRegistry.sol`.

`is_verified(wallet)`: the wallet's ONCHAINID (from the storage) must hold, for every required topic (CTR), a claim
from an issuer trusted for that topic (TIR) that the issuer still validates (`is_claim_valid`). Every hop is an inner
app call; callers cover the inner fees (algokit-utils: `cover_app_call_inner_transaction_fees`)."""
from algopy import Application, Bytes, Global, GlobalState, UInt64, arc4, urange

from smart_contracts.common import errors as err
from smart_contracts.common.authority import Upgradable
from smart_contracts.common.crypto import claim_id
from smart_contracts.common.interfaces import (
    Bytes32, IClaimTopicsRegistry, IIdentity, IIdentityRegistryStorage, ITrustedIssuersRegistry,
)
from smart_contracts.common.roles import AgentRole


class IdentityRegistry(AgentRole, Upgradable):
    def __init__(self) -> None:
        AgentRole.__init__(self)
        Upgradable.__init__(self)
        self.identity_storage_app = GlobalState(UInt64(0), key="irs")
        self.topics_registry_app = GlobalState(UInt64(0), key="ctr")
        self.issuers_registry_app = GlobalState(UInt64(0), key="tir")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address, implementation_authority: UInt64, trusted_issuers_registry: UInt64,
               claim_topics_registry: UInt64, identity_storage: UInt64) -> None:
        assert trusted_issuers_registry != 0 and claim_topics_registry != 0 and identity_storage != 0, err.ZERO_ADDRESS
        self._init_owner(owner.native)
        self._init_authority(implementation_authority, Bytes(b"IR"))
        self.issuers_registry_app.value = trusted_issuers_registry
        self.topics_registry_app.value = claim_topics_registry
        self.identity_storage_app.value = identity_storage

    # ------------------------------------------------------------------ agent

    @arc4.abimethod
    def register_identity(self, user_address: arc4.Address, identity: arc4.UInt64, country: arc4.UInt16) -> None:
        self.only_agent()
        arc4.abi_call(IIdentityRegistryStorage.add_identity_to_storage, user_address, identity, country,
                      app_id=self.identity_storage_app.value, fee=0)
        arc4.emit("IdentityRegistered(address,uint64)", user_address, identity)

    @arc4.abimethod
    def batch_register_identity(self, user_addresses: arc4.DynamicArray[arc4.Address], identities: arc4.DynamicArray[arc4.UInt64],
                                countries: arc4.DynamicArray[arc4.UInt16]) -> None:
        self.only_agent()
        assert user_addresses.length == identities.length and identities.length == countries.length, err.LENGTH_MISMATCH
        for i in urange(user_addresses.length):
            arc4.abi_call(IIdentityRegistryStorage.add_identity_to_storage, user_addresses[i], identities[i], countries[i],
                          app_id=self.identity_storage_app.value, fee=0)
            arc4.emit("IdentityRegistered(address,uint64)", user_addresses[i], identities[i])

    @arc4.abimethod
    def update_identity(self, user_address: arc4.Address, identity: arc4.UInt64) -> None:
        self.only_agent()
        old = self._stored_identity(user_address)
        arc4.abi_call(IIdentityRegistryStorage.modify_stored_identity, user_address, identity, app_id=self.identity_storage_app.value, fee=0)
        arc4.emit("IdentityUpdated(uint64,uint64)", arc4.UInt64(old), identity)

    @arc4.abimethod
    def update_country(self, user_address: arc4.Address, country: arc4.UInt16) -> None:
        self.only_agent()
        arc4.abi_call(IIdentityRegistryStorage.modify_stored_investor_country, user_address, country,
                      app_id=self.identity_storage_app.value, fee=0)
        arc4.emit("CountryUpdated(address,uint16)", user_address, country)

    @arc4.abimethod
    def delete_identity(self, user_address: arc4.Address) -> None:
        self.only_agent()
        old = self._stored_identity(user_address)
        arc4.abi_call(IIdentityRegistryStorage.remove_identity_from_storage, user_address, app_id=self.identity_storage_app.value, fee=0)
        arc4.emit("IdentityRemoved(address,uint64)", user_address, arc4.UInt64(old))

    # ------------------------------------------------------------------ owner

    @arc4.abimethod
    def set_identity_registry_storage(self, identity_registry_storage: UInt64) -> None:
        self.only_owner()
        self.identity_storage_app.value = identity_registry_storage
        arc4.emit("IdentityStorageSet(uint64)", arc4.UInt64(identity_registry_storage))

    @arc4.abimethod
    def set_claim_topics_registry(self, claim_topics_registry: UInt64) -> None:
        self.only_owner()
        self.topics_registry_app.value = claim_topics_registry
        arc4.emit("ClaimTopicsRegistrySet(uint64)", arc4.UInt64(claim_topics_registry))

    @arc4.abimethod
    def set_trusted_issuers_registry(self, trusted_issuers_registry: UInt64) -> None:
        self.only_owner()
        self.issuers_registry_app.value = trusted_issuers_registry
        arc4.emit("TrustedIssuersRegistrySet(uint64)", arc4.UInt64(trusted_issuers_registry))

    # ------------------------------------------------------------------ views

    def _stored_identity(self, user_address: arc4.Address) -> UInt64:
        res, _t = arc4.abi_call(IIdentityRegistryStorage.stored_identity, user_address, app_id=self.identity_storage_app.value, fee=0)
        return res.native

    @arc4.abimethod(readonly=True)
    def is_verified(self, user_address: arc4.Address) -> bool:
        identity = self._stored_identity(user_address)
        if identity == 0:
            return False
        topics, _t1 = arc4.abi_call(IClaimTopicsRegistry.get_claim_topics, app_id=self.topics_registry_app.value, fee=0)
        for i in urange(topics.length):
            topic = topics[i]
            issuers, _t2 = arc4.abi_call(ITrustedIssuersRegistry.get_trusted_issuers_for_claim_topic, topic,
                                         app_id=self.issuers_registry_app.value, fee=0)
            found = False
            for j in urange(issuers.length):
                if not found:
                    issuer = issuers[j].native
                    cid = Bytes32.from_bytes(claim_id(Application(issuer).address.bytes, topic.bytes))
                    claim, _t3 = arc4.abi_call(IIdentity.get_claim, cid, app_id=identity, fee=0)
                    if claim[2].native == issuer:
                        valid, _t4 = arc4.abi_call(IIdentity.is_claim_valid, arc4.UInt64(identity), topic, claim[3].copy(),
                                                   claim[4].copy(), app_id=issuer, fee=0)
                        found = valid.native
            if not found:
                return False
        return True

    @arc4.abimethod(readonly=True)
    def identity(self, user_address: arc4.Address) -> UInt64:
        return self._stored_identity(user_address)

    @arc4.abimethod(readonly=True)
    def investor_country(self, user_address: arc4.Address) -> arc4.UInt16:
        res, _t = arc4.abi_call(IIdentityRegistryStorage.stored_investor_country, user_address, app_id=self.identity_storage_app.value, fee=0)
        return res

    @arc4.abimethod(readonly=True)
    def contains(self, user_address: arc4.Address) -> bool:
        return self._stored_identity(user_address) != 0

    @arc4.abimethod(readonly=True)
    def identity_storage(self) -> UInt64:
        return self.identity_storage_app.value

    @arc4.abimethod(readonly=True)
    def topics_registry(self) -> UInt64:
        return self.topics_registry_app.value

    @arc4.abimethod(readonly=True)
    def issuers_registry(self) -> UInt64:
        return self.issuers_registry_app.value
