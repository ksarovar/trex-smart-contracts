/// Port of `registry/implementation/IdentityRegistryStorage.sol` (T-REX 4.1.3):
/// wallet -> (ONCHAINID, country). Writable only by bound Identity Registries (its agents).
module trex::identity_registry_storage {
    use std::signer;
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::object;
    use trex::roles;

    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 1;
    /// address stored already
    const E_ALREADY_STORED: u64 = 2;
    /// address not stored yet
    const E_NOT_STORED: u64 = 3;
    /// cannot bind more than 300 IR to 1 IRS
    const E_TOO_MANY_IR: u64 = 4;
    /// identity registry is not stored
    const E_NO_IR: u64 = 5;
    /// address is not an IdentityRegistryStorage
    const E_NOT_IRS: u64 = 6;

    const MAX_IR: u64 = 300;

    struct StoredIdentity has copy, drop, store {
        identity_contract: address,
        investor_country: u16,
    }

    struct IdentityRegistryStorage has key {
        identities: Table<address, StoredIdentity>,
        identity_registries: vector<address>,
    }

    #[event]
    struct IdentityStored has drop, store { storage: address, investor_address: address, identity: address }
    #[event]
    struct IdentityUnstored has drop, store { storage: address, investor_address: address, identity: address }
    #[event]
    struct IdentityModified has drop, store { storage: address, old_identity: address, new_identity: address }
    #[event]
    struct CountryModified has drop, store { storage: address, investor_address: address, country: u16 }
    #[event]
    struct IdentityRegistryBound has drop, store { storage: address, identity_registry: address }
    #[event]
    struct IdentityRegistryUnbound has drop, store { storage: address, identity_registry: address }

    public fun create_storage(_caller: &signer, owner: address): address {
        let cref = object::create_object(owner);
        init(&object::generate_signer(&cref), owner)
    }

    public entry fun create(caller: &signer) {
        create_storage(caller, signer::address_of(caller));
    }

    public(package) fun init(object_signer: &signer, owner: address): address {
        roles::init_ownable(object_signer, owner);
        roles::init_agent_role(object_signer);
        move_to(object_signer, IdentityRegistryStorage { identities: table::new(), identity_registries: vector[] });
        signer::address_of(object_signer)
    }

    public entry fun add_identity_to_storage(caller: &signer, storage: address, user_address: address, identity: address, country: u16)
    acquires IdentityRegistryStorage {
        roles::assert_agent(caller, storage);
        assert!(user_address != @0x0 && identity != @0x0, E_ZERO_ADDRESS);
        let s = &mut IdentityRegistryStorage[storage];
        assert!(!s.identities.contains(user_address), E_ALREADY_STORED);
        s.identities.add(user_address, StoredIdentity { identity_contract: identity, investor_country: country });
        event::emit(IdentityStored { storage, investor_address: user_address, identity });
    }

    public entry fun modify_stored_identity(caller: &signer, storage: address, user_address: address, identity: address)
    acquires IdentityRegistryStorage {
        roles::assert_agent(caller, storage);
        assert!(user_address != @0x0 && identity != @0x0, E_ZERO_ADDRESS);
        let s = &mut IdentityRegistryStorage[storage];
        assert!(s.identities.contains(user_address), E_NOT_STORED);
        let entry = s.identities.borrow_mut(user_address);
        let old_identity = entry.identity_contract;
        entry.identity_contract = identity;
        event::emit(IdentityModified { storage, old_identity, new_identity: identity });
    }

    public entry fun modify_stored_investor_country(caller: &signer, storage: address, user_address: address, country: u16)
    acquires IdentityRegistryStorage {
        roles::assert_agent(caller, storage);
        assert!(user_address != @0x0, E_ZERO_ADDRESS);
        let s = &mut IdentityRegistryStorage[storage];
        assert!(s.identities.contains(user_address), E_NOT_STORED);
        s.identities.borrow_mut(user_address).investor_country = country;
        event::emit(CountryModified { storage, investor_address: user_address, country });
    }

    public entry fun remove_identity_from_storage(caller: &signer, storage: address, user_address: address)
    acquires IdentityRegistryStorage {
        roles::assert_agent(caller, storage);
        assert!(user_address != @0x0, E_ZERO_ADDRESS);
        let s = &mut IdentityRegistryStorage[storage];
        assert!(s.identities.contains(user_address), E_NOT_STORED);
        let old = s.identities.remove(user_address);
        event::emit(IdentityUnstored { storage, investor_address: user_address, identity: old.identity_contract });
    }

    /// `bindIdentityRegistry`: makes the IR an agent of this storage. Owner only (it calls `addAgent`).
    public entry fun bind_identity_registry(caller: &signer, storage: address, identity_registry: address)
    acquires IdentityRegistryStorage {
        roles::assert_owner(caller, storage);
        assert!(identity_registry != @0x0, E_ZERO_ADDRESS);
        let s = &mut IdentityRegistryStorage[storage];
        assert!(s.identity_registries.length() < MAX_IR, E_TOO_MANY_IR);
        roles::add_agent_internal(storage, identity_registry);
        s.identity_registries.push_back(identity_registry);
        event::emit(IdentityRegistryBound { storage, identity_registry });
    }

    public entry fun unbind_identity_registry(caller: &signer, storage: address, identity_registry: address)
    acquires IdentityRegistryStorage {
        roles::assert_owner(caller, storage);
        assert!(identity_registry != @0x0, E_ZERO_ADDRESS);
        let s = &mut IdentityRegistryStorage[storage];
        assert!(!s.identity_registries.is_empty(), E_NO_IR);
        let (found, i) = s.identity_registries.index_of(&identity_registry);
        assert!(found, E_NO_IR);
        s.identity_registries.swap_remove(i);
        roles::remove_agent_internal(storage, identity_registry);
        event::emit(IdentityRegistryUnbound { storage, identity_registry });
    }

    #[view]
    public fun linked_identity_registries(storage: address): vector<address> acquires IdentityRegistryStorage {
        assert!(exists<IdentityRegistryStorage>(storage), E_NOT_IRS);
        IdentityRegistryStorage[storage].identity_registries
    }

    #[view]
    /// ONCHAINID of `user_address`, or @0x0 if not stored.
    public fun stored_identity(storage: address, user_address: address): address acquires IdentityRegistryStorage {
        let s = &IdentityRegistryStorage[storage];
        if (!s.identities.contains(user_address)) return @0x0;
        s.identities.borrow(user_address).identity_contract
    }

    #[view]
    /// Country code of `user_address`, or 0 if not stored.
    public fun stored_investor_country(storage: address, user_address: address): u16 acquires IdentityRegistryStorage {
        let s = &IdentityRegistryStorage[storage];
        if (!s.identities.contains(user_address)) return 0;
        s.identities.borrow(user_address).investor_country
    }

    #[view]
    public fun is_storage(storage: address): bool {
        exists<IdentityRegistryStorage>(storage)
    }
}
