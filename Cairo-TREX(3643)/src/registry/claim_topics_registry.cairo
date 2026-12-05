//! Port of `registry/implementation/ClaimTopicsRegistry.sol` (T-REX 4.1.3).

#[starknet::contract]
pub mod ClaimTopicsRegistry {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::ContractAddress;
    use starknet::storage::{MutableVecTrait, StoragePointerReadAccess, StoragePointerWriteAccess, Vec, VecTrait};
    use crate::components::authority::{AuthorityComponent, KIND_CTR};
    use crate::errors;
    use crate::interfaces::IClaimTopicsRegistry;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AuthorityComponent, storage: authority, event: AuthorityEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl ProxyImpl = AuthorityComponent::ProxyImpl<ContractState>;
    impl AuthorityInternalImpl = AuthorityComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        authority: AuthorityComponent::Storage,
        claim_topics: Vec<u256>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AuthorityEvent: AuthorityComponent::Event,
        ClaimTopicAdded: ClaimTopicAdded,
        ClaimTopicRemoved: ClaimTopicRemoved,
    }

    #[derive(Drop, starknet::Event)]
    struct ClaimTopicAdded { #[key] claim_topic: u256 }
    #[derive(Drop, starknet::Event)]
    struct ClaimTopicRemoved { #[key] claim_topic: u256 }

    /// ClaimTopicsRegistryProxy + init(). `implementation_authority` may be zero (stand-alone).
    #[constructor]
    fn constructor(ref self: ContractState, owner: ContractAddress, implementation_authority: ContractAddress) {
        self.ownable.initializer(owner);
        self.authority.initializer(implementation_authority, KIND_CTR);
    }

    #[abi(embed_v0)]
    impl CTRImpl of IClaimTopicsRegistry<ContractState> {
        fn add_claim_topic(ref self: ContractState, claim_topic: u256) {
            self.ownable.assert_only_owner();
            let len = self.claim_topics.len();
            assert(len < 15, errors::TOO_MANY_TOPICS);
            for i in 0..len {
                assert(self.claim_topics.at(i).read() != claim_topic, errors::TOPIC_EXISTS);
            }
            self.claim_topics.push(claim_topic);
            self.emit(ClaimTopicAdded { claim_topic });
        }

        /// Removes the topic if present (no-op otherwise, like the Solidity loop).
        fn remove_claim_topic(ref self: ContractState, claim_topic: u256) {
            self.ownable.assert_only_owner();
            let len = self.claim_topics.len();
            for i in 0..len {
                if self.claim_topics.at(i).read() == claim_topic {
                    self.claim_topics.at(i).write(self.claim_topics.at(len - 1).read());
                    let _ = self.claim_topics.pop();
                    self.emit(ClaimTopicRemoved { claim_topic });
                    break;
                }
            }
        }

        fn get_claim_topics(self: @ContractState) -> Array<u256> {
            let mut out = array![];
            for i in 0..self.claim_topics.len() {
                out.append(self.claim_topics.at(i).read());
            }
            out
        }
    }
}
