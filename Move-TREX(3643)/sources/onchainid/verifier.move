/// Port of `onchainid/verifiers/Verifier.sol` (v2.2.1): a standalone verifier with its own required claim
/// topics and trusted issuers. `verify(identity)` and `assert_verified_sender` (onlyVerifiedSender).
module trex::verifier {
    use std::signer;
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::object;
    use trex::roles;
    use trex::identity;

    /// cannot require more than 15 topics
    const E_TOO_MANY_TOPICS: u64 = 1;
    /// claimTopic already exists
    const E_TOPIC_EXISTS: u64 = 2;
    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 3;
    /// trusted Issuer already exists
    const E_ISSUER_EXISTS: u64 = 4;
    /// trusted claim topics cannot be empty
    const E_EMPTY_TOPICS: u64 = 5;
    /// cannot have more than 15 claim topics
    const E_TOO_MANY_ISSUER_TOPICS: u64 = 6;
    /// cannot have more than 50 trusted issuers
    const E_TOO_MANY_ISSUERS: u64 = 7;
    /// NOT a trusted issuer
    const E_NOT_TRUSTED: u64 = 8;
    /// trusted Issuer doesn't exist
    const E_ISSUER_DOES_NOT_EXIST: u64 = 9;
    /// sender is not verified
    const E_SENDER_NOT_VERIFIED: u64 = 10;

    struct Verifier has key {
        required_claim_topics: vector<u256>,
        trusted_issuers: vector<address>,
        issuer_claim_topics: Table<address, vector<u256>>,
        claim_topic_to_issuers: Table<u256, vector<address>>,
    }

    #[event]
    struct ClaimTopicAdded has drop, store { verifier: address, claim_topic: u256 }
    #[event]
    struct ClaimTopicRemoved has drop, store { verifier: address, claim_topic: u256 }
    #[event]
    struct TrustedIssuerAdded has drop, store { verifier: address, trusted_issuer: address, claim_topics: vector<u256> }
    #[event]
    struct TrustedIssuerRemoved has drop, store { verifier: address, trusted_issuer: address }
    #[event]
    struct ClaimTopicsUpdated has drop, store { verifier: address, trusted_issuer: address, claim_topics: vector<u256> }

    public fun create_verifier(caller: &signer): address {
        let owner = signer::address_of(caller);
        let cref = object::create_object(owner);
        let s = object::generate_signer(&cref);
        roles::init_ownable(&s, owner);
        move_to(&s, Verifier { required_claim_topics: vector[], trusted_issuers: vector[], issuer_claim_topics: table::new(), claim_topic_to_issuers: table::new() });
        signer::address_of(&s)
    }

    public entry fun create(caller: &signer) { create_verifier(caller); }

    public entry fun add_claim_topic(caller: &signer, verifier: address, claim_topic: u256) acquires Verifier {
        roles::assert_owner(caller, verifier);
        let v = &mut Verifier[verifier];
        assert!(v.required_claim_topics.length() < 15, E_TOO_MANY_TOPICS);
        assert!(!v.required_claim_topics.contains(&claim_topic), E_TOPIC_EXISTS);
        v.required_claim_topics.push_back(claim_topic);
        event::emit(ClaimTopicAdded { verifier, claim_topic });
    }

    public entry fun remove_claim_topic(caller: &signer, verifier: address, claim_topic: u256) acquires Verifier {
        roles::assert_owner(caller, verifier);
        let v = &mut Verifier[verifier];
        let (found, i) = v.required_claim_topics.index_of(&claim_topic);
        if (found) {
            v.required_claim_topics.swap_remove(i);
            event::emit(ClaimTopicRemoved { verifier, claim_topic });
        }
    }

    public entry fun add_trusted_issuer(caller: &signer, verifier: address, trusted_issuer: address, claim_topics: vector<u256>) acquires Verifier {
        roles::assert_owner(caller, verifier);
        assert!(trusted_issuer != @0x0, E_ZERO_ADDRESS);
        let v = &mut Verifier[verifier];
        assert!(!v.issuer_claim_topics.contains(trusted_issuer), E_ISSUER_EXISTS);
        assert!(!claim_topics.is_empty(), E_EMPTY_TOPICS);
        assert!(claim_topics.length() <= 15, E_TOO_MANY_ISSUER_TOPICS);
        assert!(v.trusted_issuers.length() < 50, E_TOO_MANY_ISSUERS);
        v.trusted_issuers.push_back(trusted_issuer);
        v.issuer_claim_topics.add(trusted_issuer, claim_topics);
        claim_topics.for_each_ref(|t| add_to_topic(v, *t, trusted_issuer));
        event::emit(TrustedIssuerAdded { verifier, trusted_issuer, claim_topics });
    }

    public entry fun remove_trusted_issuer(caller: &signer, verifier: address, trusted_issuer: address) acquires Verifier {
        roles::assert_owner(caller, verifier);
        assert!(trusted_issuer != @0x0, E_ZERO_ADDRESS);
        let v = &mut Verifier[verifier];
        assert!(v.issuer_claim_topics.contains(trusted_issuer), E_NOT_TRUSTED);
        let topics = v.issuer_claim_topics.remove(trusted_issuer);
        topics.for_each_ref(|t| remove_from_topic(v, *t, trusted_issuer));
        let (_, i) = v.trusted_issuers.index_of(&trusted_issuer);
        v.trusted_issuers.swap_remove(i);
        event::emit(TrustedIssuerRemoved { verifier, trusted_issuer });
    }

    public entry fun update_issuer_claim_topics(caller: &signer, verifier: address, trusted_issuer: address, claim_topics: vector<u256>) acquires Verifier {
        roles::assert_owner(caller, verifier);
        assert!(trusted_issuer != @0x0, E_ZERO_ADDRESS);
        let v = &mut Verifier[verifier];
        assert!(v.issuer_claim_topics.contains(trusted_issuer), E_NOT_TRUSTED);
        assert!(claim_topics.length() <= 15, E_TOO_MANY_ISSUER_TOPICS);
        assert!(!claim_topics.is_empty(), E_EMPTY_TOPICS);
        let old = *v.issuer_claim_topics.borrow(trusted_issuer);
        old.for_each_ref(|t| remove_from_topic(v, *t, trusted_issuer));
        *v.issuer_claim_topics.borrow_mut(trusted_issuer) = claim_topics;
        claim_topics.for_each_ref(|t| add_to_topic(v, *t, trusted_issuer));
        event::emit(ClaimTopicsUpdated { verifier, trusted_issuer, claim_topics });
    }

    fun add_to_topic(v: &mut Verifier, topic: u256, issuer: address) {
        if (!v.claim_topic_to_issuers.contains(topic)) { v.claim_topic_to_issuers.add(topic, vector[]); };
        v.claim_topic_to_issuers.borrow_mut(topic).push_back(issuer);
    }

    fun remove_from_topic(v: &mut Verifier, topic: u256, issuer: address) {
        if (!v.claim_topic_to_issuers.contains(topic)) return;
        let list = v.claim_topic_to_issuers.borrow_mut(topic);
        let (found, i) = list.index_of(&issuer);
        if (found) { list.swap_remove(i); };
    }

    #[view]
    public fun required_claim_topics(verifier: address): vector<u256> acquires Verifier { Verifier[verifier].required_claim_topics }

    #[view]
    public fun get_trusted_issuers(verifier: address): vector<address> acquires Verifier { Verifier[verifier].trusted_issuers }

    #[view]
    public fun get_trusted_issuers_for_claim_topic(verifier: address, claim_topic: u256): vector<address> acquires Verifier {
        let v = &Verifier[verifier];
        if (v.claim_topic_to_issuers.contains(claim_topic)) *v.claim_topic_to_issuers.borrow(claim_topic) else vector[]
    }

    #[view]
    public fun is_trusted_issuer(verifier: address, issuer: address): bool acquires Verifier {
        Verifier[verifier].issuer_claim_topics.contains(issuer)
    }

    #[view]
    public fun get_trusted_issuer_claim_topics(verifier: address, trusted_issuer: address): vector<u256> acquires Verifier {
        let v = &Verifier[verifier];
        assert!(v.issuer_claim_topics.contains(trusted_issuer), E_ISSUER_DOES_NOT_EXIST);
        *v.issuer_claim_topics.borrow(trusted_issuer)
    }

    #[view]
    public fun has_claim_topic(verifier: address, issuer: address, claim_topic: u256): bool acquires Verifier {
        let v = &Verifier[verifier];
        v.issuer_claim_topics.contains(issuer) && v.issuer_claim_topics.borrow(issuer).contains(&claim_topic)
    }

    #[view]
    public fun is_claim_topic_required(verifier: address, claim_topic: u256): bool acquires Verifier {
        Verifier[verifier].required_claim_topics.contains(&claim_topic)
    }

    #[view]
    /// `verify(identity)`: valid claim from a trusted issuer for every required topic.
    public fun verify(verifier: address, identity_address: address): bool acquires Verifier {
        let topics = Verifier[verifier].required_claim_topics;
        topics.all(|t| {
            let issuers = get_trusted_issuers_for_claim_topic(verifier, *t);
            !issuers.is_empty() && identity::has_valid_claim(identity_address, *t, &issuers)
        })
    }

    /// `onlyVerifiedSender`: abort unless `sender_identity` passes `verify`.
    public fun assert_verified_sender(verifier: address, sender_identity: address) acquires Verifier {
        assert!(verify(verifier, sender_identity), E_SENDER_NOT_VERIFIED);
    }
}
