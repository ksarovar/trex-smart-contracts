"""Port of `registry/implementation/IdentityRegistryStorage.sol`: wallet -> (ONCHAINID app, country), shareable by up
to 300 IdentityRegistries. Bound registries become agents (they are the only writers)."""
from algopy import Application, Box, BoxMap, Bytes, Global, UInt64, arc4, urange

from smart_contracts.common import errors as err
from smart_contracts.common.authority import Upgradable
from smart_contracts.common.roles import AgentRole

Apps = arc4.DynamicArray[arc4.UInt64]


class StoredIdentity(arc4.Struct):
    identity: arc4.UInt64
    country: arc4.UInt16


class IdentityRegistryStorage(AgentRole, Upgradable):
    def __init__(self) -> None:
        AgentRole.__init__(self)
        Upgradable.__init__(self)
        self.identities = BoxMap(arc4.Address, StoredIdentity, key_prefix=b"w")
        self.registries = Box(Apps, key=b"registries")

    def _concrete(self) -> None:
        pass

    @arc4.abimethod(create="require")
    def create(self, owner: arc4.Address, implementation_authority: UInt64) -> None:
        self._init_owner(owner.native)
        self._init_authority(implementation_authority, Bytes(b"IRS"))

    @arc4.abimethod
    def add_identity_to_storage(self, user_address: arc4.Address, identity: arc4.UInt64, country: arc4.UInt16) -> None:
        self.only_agent()
        assert user_address.native != Global.zero_address and identity.native != 0, err.ZERO_ADDRESS
        assert user_address not in self.identities, err.ALREADY_STORED
        self.identities[user_address] = StoredIdentity(identity=identity, country=country)
        arc4.emit("IdentityStored(address,uint64)", user_address, identity)

    @arc4.abimethod
    def modify_stored_identity(self, user_address: arc4.Address, identity: arc4.UInt64) -> None:
        self.only_agent()
        assert user_address.native != Global.zero_address and identity.native != 0, err.ZERO_ADDRESS
        assert user_address in self.identities, err.NOT_STORED
        old = self.identities[user_address].identity
        self.identities[user_address].identity = identity
        arc4.emit("IdentityModified(uint64,uint64)", old, identity)

    @arc4.abimethod
    def modify_stored_investor_country(self, user_address: arc4.Address, country: arc4.UInt16) -> None:
        self.only_agent()
        assert user_address.native != Global.zero_address, err.ZERO_ADDRESS
        assert user_address in self.identities, err.NOT_STORED
        self.identities[user_address].country = country
        arc4.emit("CountryModified(address,uint16)", user_address, country)

    @arc4.abimethod
    def remove_identity_from_storage(self, user_address: arc4.Address) -> None:
        self.only_agent()
        assert user_address.native != Global.zero_address, err.ZERO_ADDRESS
        assert user_address in self.identities, err.NOT_STORED
        old = self.identities[user_address].identity
        del self.identities[user_address]
        arc4.emit("IdentityUnstored(address,uint64)", user_address, old)

    @arc4.abimethod
    def bind_identity_registry(self, identity_registry: arc4.UInt64) -> None:
        self.only_owner()
        assert identity_registry.native != 0, err.ZERO_ADDRESS
        regs = self.registries.get(default=Apps()).copy()
        assert regs.length < 300, err.TOO_MANY_IR
        self._add_agent(Application(identity_registry.native).address)
        regs.append(identity_registry)
        if self.registries:
            del self.registries.value
        self.registries.value = regs.copy()
        arc4.emit("IdentityRegistryBound(uint64)", identity_registry)

    @arc4.abimethod
    def unbind_identity_registry(self, identity_registry: arc4.UInt64) -> None:
        self.only_owner()
        assert identity_registry.native != 0, err.ZERO_ADDRESS
        regs = self.registries.get(default=Apps()).copy()
        rest = Apps()
        for i in urange(regs.length):
            if regs[i] != identity_registry:
                rest.append(regs[i])
        assert rest.length != regs.length, err.IR_NOT_STORED
        del self.agents[Application(identity_registry.native).address]
        del self.registries.value
        if rest.length > 0:
            self.registries.value = rest.copy()
        arc4.emit("IdentityRegistryUnbound(uint64)", identity_registry)

    @arc4.abimethod(readonly=True)
    def linked_identity_registries(self) -> Apps:
        return self.registries.get(default=Apps()).copy()

    @arc4.abimethod(readonly=True)
    def stored_identity(self, user_address: arc4.Address) -> arc4.UInt64:
        if user_address in self.identities:
            return self.identities[user_address].identity
        return arc4.UInt64(0)

    @arc4.abimethod(readonly=True)
    def stored_investor_country(self, user_address: arc4.Address) -> arc4.UInt16:
        if user_address in self.identities:
            return self.identities[user_address].country
        return arc4.UInt16(0)
