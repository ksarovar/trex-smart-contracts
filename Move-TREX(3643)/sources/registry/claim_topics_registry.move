/// Port of `registry/implementation/ClaimTopicsRegistry.sol` (T-REX 4.1.3): the claim topics an investor must hold.
module trex::claim_topics_registry {
    use std::signer;
    use aptos_framework::event;
    use aptos_framework::object;
    use trex::roles;

    /// cannot require more than 15 topics
    const E_TOO_MANY_TOPICS: u64 = 1;
    /// claimTopic already exists
    const E_TOPIC_EXISTS: u64 = 2;
    /// address is not a ClaimTopicsRegistry
    const E_NOT_CTR: u64 = 3;

    const MAX_TOPICS: u64 = 15;

    struct ClaimTopicsRegistry has key {
        claim_topics: vector<u256>,
    }

    #[event]
    struct ClaimTopicAdded has drop, store { registry: address, claim_topic: u256 }
    #[event]
    struct ClaimTopicRemoved has drop, store { registry: address, claim_topic: u256 }

    /// Deploy a registry owned by `owner` (ClaimTopicsRegistryProxy + init).
    public fun create_registry(_caller: &signer, owner: address): address {
        let cref = object::create_object(owner);
        init(&object::generate_signer(&cref), owner)
    }

    public entry fun create(caller: &signer) {
        create_registry(caller, signer::address_of(caller));
    }

    public(package) fun init(object_signer: &signer, owner: address): address {
        roles::init_ownable(object_signer, owner);
        move_to(object_signer, ClaimTopicsRegistry { claim_topics: vector[] });
        signer::address_of(object_signer)
    }

    public entry fun add_claim_topic(caller: &signer, registry: address, claim_topic: u256) acquires ClaimTopicsRegistry {
        roles::assert_owner(caller, registry);
        let r = &mut ClaimTopicsRegistry[registry];
        assert!(r.claim_topics.length() < MAX_TOPICS, E_TOO_MANY_TOPICS);
        assert!(!r.claim_topics.contains(&claim_topic), E_TOPIC_EXISTS);
        r.claim_topics.push_back(claim_topic);
        event::emit(ClaimTopicAdded { registry, claim_topic });
    }

    /// Removes the topic if present (silently does nothing otherwise, like the Solidity loop).
    public entry fun remove_claim_topic(caller: &signer, registry: address, claim_topic: u256) acquires ClaimTopicsRegistry {
        roles::assert_owner(caller, registry);
        let r = &mut ClaimTopicsRegistry[registry];
        let (found, i) = r.claim_topics.index_of(&claim_topic);
        if (found) {
            r.claim_topics.swap_remove(i);
            event::emit(ClaimTopicRemoved { registry, claim_topic });
        }
    }

    #[view]
    public fun get_claim_topics(registry: address): vector<u256> acquires ClaimTopicsRegistry {
        assert!(exists<ClaimTopicsRegistry>(registry), E_NOT_CTR);
        ClaimTopicsRegistry[registry].claim_topics
    }

    #[view]
    public fun is_registry(registry: address): bool {
        exists<ClaimTopicsRegistry>(registry)
    }
}
