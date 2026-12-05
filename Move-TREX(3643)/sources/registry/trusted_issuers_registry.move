/// Port of `registry/implementation/TrustedIssuersRegistry.sol` (T-REX 4.1.3).
module trex::trusted_issuers_registry {
    use std::signer;
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::object;
    use trex::roles;

    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 1;
    /// trusted Issuer already exists
    const E_ISSUER_EXISTS: u64 = 2;
    /// trusted claim topics cannot be empty
    const E_EMPTY_TOPICS: u64 = 3;
    /// cannot have more than 15 claim topics
    const E_TOO_MANY_TOPICS: u64 = 4;
    /// cannot have more than 50 trusted issuers
    const E_TOO_MANY_ISSUERS: u64 = 5;
    /// NOT a trusted issuer
    const E_NOT_TRUSTED: u64 = 6;
    /// trusted Issuer doesn't exist
    const E_ISSUER_DOES_NOT_EXIST: u64 = 7;
    /// address is not a TrustedIssuersRegistry
    const E_NOT_TIR: u64 = 8;

    const MAX_TOPICS: u64 = 15;
    const MAX_ISSUERS: u64 = 50;

    struct TrustedIssuersRegistry has key {
        trusted_issuers: vector<address>,
        issuer_claim_topics: Table<address, vector<u256>>,
        claim_topic_to_issuers: Table<u256, vector<address>>,
    }

    #[event]
    struct TrustedIssuerAdded has drop, store { registry: address, trusted_issuer: address, claim_topics: vector<u256> }
    #[event]
    struct TrustedIssuerRemoved has drop, store { registry: address, trusted_issuer: address }
    #[event]
    struct ClaimTopicsUpdated has drop, store { registry: address, trusted_issuer: address, claim_topics: vector<u256> }

    public fun create_registry(_caller: &signer, owner: address): address {
        let cref = object::create_object(owner);
        init(&object::generate_signer(&cref), owner)
    }

    public entry fun create(caller: &signer) {
        create_registry(caller, signer::address_of(caller));
    }

    public(package) fun init(object_signer: &signer, owner: address): address {
        roles::init_ownable(object_signer, owner);
        move_to(object_signer, TrustedIssuersRegistry {
            trusted_issuers: vector[],
            issuer_claim_topics: table::new(),
            claim_topic_to_issuers: table::new(),
        });
        signer::address_of(object_signer)
    }

    public entry fun add_trusted_issuer(caller: &signer, registry: address, trusted_issuer: address, claim_topics: vector<u256>)
    acquires TrustedIssuersRegistry {
        roles::assert_owner(caller, registry);
        assert!(trusted_issuer != @0x0, E_ZERO_ADDRESS);
        let r = &mut TrustedIssuersRegistry[registry];
        assert!(!r.issuer_claim_topics.contains(trusted_issuer), E_ISSUER_EXISTS);
        assert!(!claim_topics.is_empty(), E_EMPTY_TOPICS);
        assert!(claim_topics.length() <= MAX_TOPICS, E_TOO_MANY_TOPICS);
        assert!(r.trusted_issuers.length() < MAX_ISSUERS, E_TOO_MANY_ISSUERS);
        r.trusted_issuers.push_back(trusted_issuer);
        r.issuer_claim_topics.add(trusted_issuer, claim_topics);
        claim_topics.for_each_ref(|t| add_to_topic(r, *t, trusted_issuer));
        event::emit(TrustedIssuerAdded { registry, trusted_issuer, claim_topics });
    }

    public entry fun remove_trusted_issuer(caller: &signer, registry: address, trusted_issuer: address) acquires TrustedIssuersRegistry {
        roles::assert_owner(caller, registry);
        assert!(trusted_issuer != @0x0, E_ZERO_ADDRESS);
        let r = &mut TrustedIssuersRegistry[registry];
        assert!(r.issuer_claim_topics.contains(trusted_issuer), E_NOT_TRUSTED);
        let topics = r.issuer_claim_topics.remove(trusted_issuer);
        topics.for_each_ref(|t| remove_from_topic(r, *t, trusted_issuer));
        let (_, i) = r.trusted_issuers.index_of(&trusted_issuer);
        r.trusted_issuers.swap_remove(i);
        event::emit(TrustedIssuerRemoved { registry, trusted_issuer });
    }

    public entry fun update_issuer_claim_topics(caller: &signer, registry: address, trusted_issuer: address, claim_topics: vector<u256>)
    acquires TrustedIssuersRegistry {
        roles::assert_owner(caller, registry);
        assert!(trusted_issuer != @0x0, E_ZERO_ADDRESS);
        let r = &mut TrustedIssuersRegistry[registry];
        assert!(r.issuer_claim_topics.contains(trusted_issuer), E_NOT_TRUSTED);
        assert!(claim_topics.length() <= MAX_TOPICS, E_TOO_MANY_TOPICS);
        assert!(!claim_topics.is_empty(), E_EMPTY_TOPICS);
        let old = *r.issuer_claim_topics.borrow(trusted_issuer);
        old.for_each_ref(|t| remove_from_topic(r, *t, trusted_issuer));
        *r.issuer_claim_topics.borrow_mut(trusted_issuer) = claim_topics;
        claim_topics.for_each_ref(|t| add_to_topic(r, *t, trusted_issuer));
        event::emit(ClaimTopicsUpdated { registry, trusted_issuer, claim_topics });
    }

    fun add_to_topic(r: &mut TrustedIssuersRegistry, topic: u256, issuer: address) {
        if (!r.claim_topic_to_issuers.contains(topic)) { r.claim_topic_to_issuers.add(topic, vector[]); };
        r.claim_topic_to_issuers.borrow_mut(topic).push_back(issuer);
    }

    fun remove_from_topic(r: &mut TrustedIssuersRegistry, topic: u256, issuer: address) {
        if (!r.claim_topic_to_issuers.contains(topic)) return;
        let list = r.claim_topic_to_issuers.borrow_mut(topic);
        let (found, i) = list.index_of(&issuer);
        if (found) { list.swap_remove(i); };
    }

    #[view]
    public fun get_trusted_issuers(registry: address): vector<address> acquires TrustedIssuersRegistry {
        assert!(exists<TrustedIssuersRegistry>(registry), E_NOT_TIR);
        TrustedIssuersRegistry[registry].trusted_issuers
    }

    #[view]
    public fun get_trusted_issuers_for_claim_topic(registry: address, claim_topic: u256): vector<address> acquires TrustedIssuersRegistry {
        assert!(exists<TrustedIssuersRegistry>(registry), E_NOT_TIR);
        let r = &TrustedIssuersRegistry[registry];
        if (!r.claim_topic_to_issuers.contains(claim_topic)) return vector[];
        *r.claim_topic_to_issuers.borrow(claim_topic)
    }

    #[view]
    public fun is_trusted_issuer(registry: address, issuer: address): bool acquires TrustedIssuersRegistry {
        exists<TrustedIssuersRegistry>(registry) && TrustedIssuersRegistry[registry].issuer_claim_topics.contains(issuer)
    }

    #[view]
    public fun get_trusted_issuer_claim_topics(registry: address, trusted_issuer: address): vector<u256> acquires TrustedIssuersRegistry {
        let r = &TrustedIssuersRegistry[registry];
        assert!(r.issuer_claim_topics.contains(trusted_issuer), E_ISSUER_DOES_NOT_EXIST);
        *r.issuer_claim_topics.borrow(trusted_issuer)
    }

    #[view]
    public fun has_claim_topic(registry: address, issuer: address, claim_topic: u256): bool acquires TrustedIssuersRegistry {
        let r = &TrustedIssuersRegistry[registry];
        r.issuer_claim_topics.contains(issuer) && r.issuer_claim_topics.borrow(issuer).contains(&claim_topic)
    }
}
