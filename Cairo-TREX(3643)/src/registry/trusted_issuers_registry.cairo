//! Port of `registry/implementation/TrustedIssuersRegistry.sol` (T-REX 4.1.3).

#[starknet::contract]
pub mod TrustedIssuersRegistry {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::ContractAddress;
    use starknet::storage::{Map, MutableVecTrait, StoragePathEntry, StoragePointerReadAccess, StoragePointerWriteAccess, Vec, VecTrait};
    use crate::components::authority::{AuthorityComponent, KIND_TIR};
    use crate::errors;
    use crate::interfaces::ITrustedIssuersRegistry;
    use crate::utils::zero;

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
        trusted_issuers: Vec<ContractAddress>,
        issuer_claim_topics: Map<ContractAddress, Vec<u256>>,
        claim_topic_to_issuers: Map<u256, Vec<ContractAddress>>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AuthorityEvent: AuthorityComponent::Event,
        TrustedIssuerAdded: TrustedIssuerAdded,
        TrustedIssuerRemoved: TrustedIssuerRemoved,
        ClaimTopicsUpdated: ClaimTopicsUpdated,
    }

    #[derive(Drop, starknet::Event)]
    struct TrustedIssuerAdded { #[key] trusted_issuer: ContractAddress, claim_topics: Span<u256> }
    #[derive(Drop, starknet::Event)]
    struct TrustedIssuerRemoved { #[key] trusted_issuer: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ClaimTopicsUpdated { #[key] trusted_issuer: ContractAddress, claim_topics: Span<u256> }

    #[constructor]
    fn constructor(ref self: ContractState, owner: ContractAddress, implementation_authority: ContractAddress) {
        self.ownable.initializer(owner);
        self.authority.initializer(implementation_authority, KIND_TIR);
    }

    #[generate_trait]
    impl Internal of InternalTrait {
        fn link_topics(ref self: ContractState, issuer: ContractAddress, topics: Span<u256>) {
            for t in topics {
                self.issuer_claim_topics.entry(issuer).push(*t);
                self.claim_topic_to_issuers.entry(*t).push(issuer);
            }
        }

        fn unlink_topics(ref self: ContractState, issuer: ContractAddress) {
            let topics = self.issuer_claim_topics.entry(issuer);
            let n = topics.len();
            for i in 0..n {
                let list = self.claim_topic_to_issuers.entry(topics.at(i).read());
                let len = list.len();
                for j in 0..len {
                    if list.at(j).read() == issuer {
                        list.at(j).write(list.at(len - 1).read());
                        let _ = list.pop();
                        break;
                    }
                }
            }
            for _ in 0..n {
                let _ = topics.pop();
            }
        }
    }

    #[abi(embed_v0)]
    impl TIRImpl of ITrustedIssuersRegistry<ContractState> {
        fn add_trusted_issuer(ref self: ContractState, trusted_issuer: ContractAddress, claim_topics: Array<u256>) {
            self.ownable.assert_only_owner();
            assert(trusted_issuer != zero(), errors::ZERO_ADDRESS);
            assert(self.issuer_claim_topics.entry(trusted_issuer).len() == 0, errors::ISSUER_EXISTS);
            assert(claim_topics.len() > 0, errors::EMPTY_TOPICS);
            assert(claim_topics.len() <= 15, errors::TOO_MANY_ISSUER_TOPICS);
            assert(self.trusted_issuers.len() < 50, errors::TOO_MANY_ISSUERS);
            self.trusted_issuers.push(trusted_issuer);
            self.link_topics(trusted_issuer, claim_topics.span());
            self.emit(TrustedIssuerAdded { trusted_issuer, claim_topics: claim_topics.span() });
        }

        fn remove_trusted_issuer(ref self: ContractState, trusted_issuer: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(trusted_issuer != zero(), errors::ZERO_ADDRESS);
            assert(self.issuer_claim_topics.entry(trusted_issuer).len() != 0, errors::NOT_TRUSTED);
            self.unlink_topics(trusted_issuer);
            let len = self.trusted_issuers.len();
            for i in 0..len {
                if self.trusted_issuers.at(i).read() == trusted_issuer {
                    self.trusted_issuers.at(i).write(self.trusted_issuers.at(len - 1).read());
                    let _ = self.trusted_issuers.pop();
                    break;
                }
            }
            self.emit(TrustedIssuerRemoved { trusted_issuer });
        }

        fn update_issuer_claim_topics(ref self: ContractState, trusted_issuer: ContractAddress, claim_topics: Array<u256>) {
            self.ownable.assert_only_owner();
            assert(trusted_issuer != zero(), errors::ZERO_ADDRESS);
            assert(self.issuer_claim_topics.entry(trusted_issuer).len() != 0, errors::NOT_TRUSTED);
            assert(claim_topics.len() <= 15, errors::TOO_MANY_ISSUER_TOPICS);
            assert(claim_topics.len() > 0, errors::EMPTY_TOPICS);
            self.unlink_topics(trusted_issuer);
            self.link_topics(trusted_issuer, claim_topics.span());
            self.emit(ClaimTopicsUpdated { trusted_issuer, claim_topics: claim_topics.span() });
        }

        fn get_trusted_issuers(self: @ContractState) -> Array<ContractAddress> {
            let mut out = array![];
            for i in 0..self.trusted_issuers.len() {
                out.append(self.trusted_issuers.at(i).read());
            }
            out
        }

        fn get_trusted_issuers_for_claim_topic(self: @ContractState, claim_topic: u256) -> Array<ContractAddress> {
            let v = self.claim_topic_to_issuers.entry(claim_topic);
            let mut out = array![];
            for i in 0..v.len() {
                out.append(v.at(i).read());
            }
            out
        }

        fn is_trusted_issuer(self: @ContractState, issuer: ContractAddress) -> bool {
            self.issuer_claim_topics.entry(issuer).len() != 0
        }

        fn get_trusted_issuer_claim_topics(self: @ContractState, trusted_issuer: ContractAddress) -> Array<u256> {
            let v = self.issuer_claim_topics.entry(trusted_issuer);
            assert(v.len() != 0, errors::ISSUER_DOES_NOT_EXIST);
            let mut out = array![];
            for i in 0..v.len() {
                out.append(v.at(i).read());
            }
            out
        }

        fn has_claim_topic(self: @ContractState, issuer: ContractAddress, claim_topic: u256) -> bool {
            let v = self.issuer_claim_topics.entry(issuer);
            for i in 0..v.len() {
                if v.at(i).read() == claim_topic {
                    return true;
                }
            }
            false
        }
    }
}
