/// Port of `registry/implementation/IdentityRegistry.sol` (T-REX 4.1.3).
/// Agents register wallets; `is_verified` decides who may receive tokens.
/// The registry object is an agent of its storage and signs storage writes with its own object signer.
module trex::identity_registry {
    use std::signer;
    use std::string::{Self, String};
    use aptos_framework::event;
    use aptos_framework::object::{Self, ExtendRef};
    use trex::roles;
    use trex::identity;
    use trex::identity_registry_storage as irs;
    use trex::claim_topics_registry as ctr;
    use trex::trusted_issuers_registry as tir;

    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 1;
    /// array lengths differ in a batch call
    const E_LENGTH_MISMATCH: u64 = 2;
    /// address is not an IdentityRegistry
    const E_NOT_IR: u64 = 3;

    struct IdentityRegistry has key {
        trusted_issuers_registry: address,
        claim_topics_registry: address,
        identity_storage: address,
        extend_ref: ExtendRef,
    }

    #[event]
    struct ClaimTopicsRegistrySet has drop, store { registry: address, claim_topics_registry: address }
    #[event]
    struct IdentityStorageSet has drop, store { registry: address, identity_storage: address }
    #[event]
    struct TrustedIssuersRegistrySet has drop, store { registry: address, trusted_issuers_registry: address }
    #[event]
    struct IdentityRegistered has drop, store { registry: address, investor_address: address, identity: address }
    #[event]
    struct IdentityRemoved has drop, store { registry: address, investor_address: address, identity: address }
    #[event]
    struct IdentityUpdated has drop, store { registry: address, old_identity: address, new_identity: address }
    #[event]
    struct CountryUpdated has drop, store { registry: address, investor_address: address, country: u16 }

    /// IdentityRegistryProxy + init(tir, ctr, irs). Bind it to the storage separately (storage owner).
    public fun create_registry(_caller: &signer, owner: address, trusted_issuers_registry: address, claim_topics_registry: address, identity_storage: address): address {
        let cref = object::create_object(owner);
        init(&cref, owner, trusted_issuers_registry, claim_topics_registry, identity_storage)
    }

    public entry fun create(caller: &signer, trusted_issuers_registry: address, claim_topics_registry: address, identity_storage: address) {
        create_registry(caller, signer::address_of(caller), trusted_issuers_registry, claim_topics_registry, identity_storage);
    }

    public(package) fun init(cref: &object::ConstructorRef, owner: address, trusted_issuers_registry: address, claim_topics_registry: address, identity_storage: address): address {
        assert!(trusted_issuers_registry != @0x0 && claim_topics_registry != @0x0 && identity_storage != @0x0, E_ZERO_ADDRESS);
        let s = object::generate_signer(cref);
        let registry = signer::address_of(&s);
        roles::init_ownable(&s, owner);
        roles::init_agent_role(&s);
        move_to(&s, IdentityRegistry {
            trusted_issuers_registry, claim_topics_registry, identity_storage,
            extend_ref: object::generate_extend_ref(cref),
        });
        event::emit(ClaimTopicsRegistrySet { registry, claim_topics_registry });
        event::emit(TrustedIssuersRegistrySet { registry, trusted_issuers_registry });
        event::emit(IdentityStorageSet { registry, identity_storage });
        registry
    }

    fun registry_signer(registry: address): signer acquires IdentityRegistry {
        object::generate_signer_for_extending(&IdentityRegistry[registry].extend_ref)
    }

    fun storage(registry: address): address acquires IdentityRegistry {
        assert!(exists<IdentityRegistry>(registry), E_NOT_IR);
        IdentityRegistry[registry].identity_storage
    }

    // ------------------------------------------------------------------ agent functions

    public entry fun register_identity(caller: &signer, registry: address, user_address: address, identity_address: address, country: u16)
    acquires IdentityRegistry {
        roles::assert_agent(caller, registry);
        let st = storage(registry);
        irs::add_identity_to_storage(&registry_signer(registry), st, user_address, identity_address, country);
        event::emit(IdentityRegistered { registry, investor_address: user_address, identity: identity_address });
    }

    public entry fun batch_register_identity(caller: &signer, registry: address, user_addresses: vector<address>, identities: vector<address>, countries: vector<u16>)
    acquires IdentityRegistry {
        let n = user_addresses.length();
        assert!(identities.length() == n && countries.length() == n, E_LENGTH_MISMATCH);
        for (i in 0..n) {
            register_identity(caller, registry, user_addresses[i], identities[i], countries[i]);
        }
    }

    public entry fun update_identity(caller: &signer, registry: address, user_address: address, identity_address: address)
    acquires IdentityRegistry {
        roles::assert_agent(caller, registry);
        let st = storage(registry);
        let old_identity = irs::stored_identity(st, user_address);
        irs::modify_stored_identity(&registry_signer(registry), st, user_address, identity_address);
        event::emit(IdentityUpdated { registry, old_identity, new_identity: identity_address });
    }

    public entry fun update_country(caller: &signer, registry: address, user_address: address, country: u16)
    acquires IdentityRegistry {
        roles::assert_agent(caller, registry);
        let st = storage(registry);
        irs::modify_stored_investor_country(&registry_signer(registry), st, user_address, country);
        event::emit(CountryUpdated { registry, investor_address: user_address, country });
    }

    public entry fun delete_identity(caller: &signer, registry: address, user_address: address)
    acquires IdentityRegistry {
        roles::assert_agent(caller, registry);
        let st = storage(registry);
        let old = irs::stored_identity(st, user_address);
        irs::remove_identity_from_storage(&registry_signer(registry), st, user_address);
        event::emit(IdentityRemoved { registry, investor_address: user_address, identity: old });
    }

    // ------------------------------------------------------------------ owner functions

    public entry fun set_identity_registry_storage(caller: &signer, registry: address, identity_storage: address) acquires IdentityRegistry {
        roles::assert_owner(caller, registry);
        IdentityRegistry[registry].identity_storage = identity_storage;
        event::emit(IdentityStorageSet { registry, identity_storage });
    }

    public entry fun set_claim_topics_registry(caller: &signer, registry: address, claim_topics_registry: address) acquires IdentityRegistry {
        roles::assert_owner(caller, registry);
        IdentityRegistry[registry].claim_topics_registry = claim_topics_registry;
        event::emit(ClaimTopicsRegistrySet { registry, claim_topics_registry });
    }

    public entry fun set_trusted_issuers_registry(caller: &signer, registry: address, trusted_issuers_registry: address) acquires IdentityRegistry {
        roles::assert_owner(caller, registry);
        IdentityRegistry[registry].trusted_issuers_registry = trusted_issuers_registry;
        event::emit(TrustedIssuersRegistrySet { registry, trusted_issuers_registry });
    }

    // ------------------------------------------------------------------ views

    #[view]
    /// `isVerified`: registered, and for every required topic holds a valid claim from a trusted issuer.
    /// With zero required topics every registered wallet is verified (official behaviour).
    public fun is_verified(registry: address, user_address: address): bool acquires IdentityRegistry {
        if (!exists<IdentityRegistry>(registry)) return false;
        let r = &IdentityRegistry[registry];
        let id = irs::stored_identity(r.identity_storage, user_address);
        if (id == @0x0) return false;
        let topics = ctr::get_claim_topics(r.claim_topics_registry);
        let tir_addr = r.trusted_issuers_registry;
        topics.all(|topic| {
            let issuers = tir::get_trusted_issuers_for_claim_topic(tir_addr, *topic);
            !issuers.is_empty() && identity::has_valid_claim(id, *topic, &issuers)
        })
    }

    #[view]
    public fun investor_country(registry: address, user_address: address): u16 acquires IdentityRegistry {
        irs::stored_investor_country(storage(registry), user_address)
    }

    #[view]
    public fun identity(registry: address, user_address: address): address acquires IdentityRegistry {
        irs::stored_identity(storage(registry), user_address)
    }

    #[view]
    public fun contains(registry: address, user_address: address): bool acquires IdentityRegistry {
        identity(registry, user_address) != @0x0
    }

    #[view]
    public fun issuers_registry(registry: address): address acquires IdentityRegistry {
        IdentityRegistry[registry].trusted_issuers_registry
    }

    #[view]
    public fun topics_registry(registry: address): address acquires IdentityRegistry {
        IdentityRegistry[registry].claim_topics_registry
    }

    #[view]
    public fun identity_storage(registry: address): address acquires IdentityRegistry {
        storage(registry)
    }

    #[view]
    public fun is_registry(registry: address): bool {
        exists<IdentityRegistry>(registry)
    }

    #[view]
    public fun version(): String {
        string::utf8(b"4.1.3")
    }
}
