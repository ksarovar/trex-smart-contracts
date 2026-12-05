//! ONCHAINID `Verifier` (verifiers/Verifier.sol). Solidity has an abstract contract that others inherit; here it
//! is a component (embed it to get `assert_verified_sender`, the `onlyVerifiedSender` modifier) plus a ready
//! `Verifier` contract.

#[starknet::component]
pub mod VerifierComponent {
    use openzeppelin_access::ownable::OwnableComponent;
    use openzeppelin_access::ownable::OwnableComponent::InternalTrait as OwnableInternalTrait;
    use starknet::storage::{Map, MutableVecTrait, StoragePathEntry, Vec, VecTrait, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use crate::errors;
    use crate::interfaces::IVerifier;
    use crate::onchainid::identity_component::has_valid_claim;
    use crate::utils::zero;

    #[storage]
    pub struct Storage {
        pub Verifier_required_claim_topics: Vec<u256>,
        pub Verifier_trusted_issuers: Vec<ContractAddress>,
        pub Verifier_issuer_claim_topics: Map<ContractAddress, Vec<u256>>,
        pub Verifier_claim_topic_to_issuers: Map<u256, Vec<ContractAddress>>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        ClaimTopicAdded: ClaimTopicAdded,
        ClaimTopicRemoved: ClaimTopicRemoved,
        TrustedIssuerAdded: TrustedIssuerAdded,
        TrustedIssuerRemoved: TrustedIssuerRemoved,
        ClaimTopicsUpdated: ClaimTopicsUpdated,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ClaimTopicAdded { #[key] pub claim_topic: u256 }
    #[derive(Drop, starknet::Event)]
    pub struct ClaimTopicRemoved { #[key] pub claim_topic: u256 }
    #[derive(Drop, starknet::Event)]
    pub struct TrustedIssuerAdded { #[key] pub trusted_issuer: ContractAddress, pub claim_topics: Span<u256> }
    #[derive(Drop, starknet::Event)]
    pub struct TrustedIssuerRemoved { #[key] pub trusted_issuer: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct ClaimTopicsUpdated { #[key] pub trusted_issuer: ContractAddress, pub claim_topics: Span<u256> }

    #[embeddable_as(VerifierImpl)]
    impl Verifier<
        TContractState, +HasComponent<TContractState>, impl Ownable: OwnableComponent::HasComponent<TContractState>, +Drop<TContractState>,
    > of IVerifier<ComponentState<TContractState>> {
        fn add_claim_topic(ref self: ComponentState<TContractState>, claim_topic: u256) {
            get_dep_component!(@self, Ownable).assert_only_owner();
            let v = self.Verifier_required_claim_topics;
            assert(v.len() < 15, errors::TOO_MANY_TOPICS);
            for i in 0..v.len() {
                assert(v.at(i).read() != claim_topic, errors::TOPIC_EXISTS);
            }
            v.push(claim_topic);
            self.emit(ClaimTopicAdded { claim_topic });
        }

        fn remove_claim_topic(ref self: ComponentState<TContractState>, claim_topic: u256) {
            get_dep_component!(@self, Ownable).assert_only_owner();
            let v = self.Verifier_required_claim_topics;
            let len = v.len();
            for i in 0..len {
                if v.at(i).read() == claim_topic {
                    v.at(i).write(v.at(len - 1).read());
                    let _ = v.pop();
                    self.emit(ClaimTopicRemoved { claim_topic });
                    break;
                }
            }
        }

        fn add_trusted_issuer(ref self: ComponentState<TContractState>, trusted_issuer: ContractAddress, claim_topics: Array<u256>) {
            get_dep_component!(@self, Ownable).assert_only_owner();
            assert(trusted_issuer != zero(), errors::ZERO_ADDRESS);
            assert(self.Verifier_issuer_claim_topics.entry(trusted_issuer).len() == 0, errors::ISSUER_EXISTS);
            assert(claim_topics.len() > 0, errors::EMPTY_TOPICS);
            assert(claim_topics.len() <= 15, errors::TOO_MANY_ISSUER_TOPICS);
            assert(self.Verifier_trusted_issuers.len() < 50, errors::TOO_MANY_ISSUERS);
            self.Verifier_trusted_issuers.push(trusted_issuer);
            for t in claim_topics.span() {
                self.Verifier_issuer_claim_topics.entry(trusted_issuer).push(*t);
                self.Verifier_claim_topic_to_issuers.entry(*t).push(trusted_issuer);
            }
            self.emit(TrustedIssuerAdded { trusted_issuer, claim_topics: claim_topics.span() });
        }

        fn remove_trusted_issuer(ref self: ComponentState<TContractState>, trusted_issuer: ContractAddress) {
            get_dep_component!(@self, Ownable).assert_only_owner();
            assert(trusted_issuer != zero(), errors::ZERO_ADDRESS);
            let topics = self.Verifier_issuer_claim_topics.entry(trusted_issuer);
            assert(topics.len() != 0, errors::NOT_TRUSTED);
            InternalImpl::remove_issuer_from_topics(ref self, trusted_issuer);
            let list = self.Verifier_trusted_issuers;
            let len = list.len();
            for i in 0..len {
                if list.at(i).read() == trusted_issuer {
                    list.at(i).write(list.at(len - 1).read());
                    let _ = list.pop();
                    break;
                }
            }
            self.emit(TrustedIssuerRemoved { trusted_issuer });
        }

        fn update_issuer_claim_topics(ref self: ComponentState<TContractState>, trusted_issuer: ContractAddress, claim_topics: Array<u256>) {
            get_dep_component!(@self, Ownable).assert_only_owner();
            assert(trusted_issuer != zero(), errors::ZERO_ADDRESS);
            assert(self.Verifier_issuer_claim_topics.entry(trusted_issuer).len() != 0, errors::NOT_TRUSTED);
            assert(claim_topics.len() <= 15, errors::TOO_MANY_ISSUER_TOPICS);
            assert(claim_topics.len() > 0, errors::EMPTY_TOPICS);
            InternalImpl::remove_issuer_from_topics(ref self, trusted_issuer);
            for t in claim_topics.span() {
                self.Verifier_issuer_claim_topics.entry(trusted_issuer).push(*t);
                self.Verifier_claim_topic_to_issuers.entry(*t).push(trusted_issuer);
            }
            self.emit(ClaimTopicsUpdated { trusted_issuer, claim_topics: claim_topics.span() });
        }

        fn get_trusted_issuers(self: @ComponentState<TContractState>) -> Array<ContractAddress> {
            let v = self.Verifier_trusted_issuers;
            let mut out = array![];
            for i in 0..v.len() {
                out.append(v.at(i).read());
            }
            out
        }

        fn get_trusted_issuers_for_claim_topic(self: @ComponentState<TContractState>, claim_topic: u256) -> Array<ContractAddress> {
            let v = self.Verifier_claim_topic_to_issuers.entry(claim_topic);
            let mut out = array![];
            for i in 0..v.len() {
                out.append(v.at(i).read());
            }
            out
        }

        fn is_trusted_issuer(self: @ComponentState<TContractState>, issuer: ContractAddress) -> bool {
            self.Verifier_issuer_claim_topics.entry(issuer).len() != 0
        }

        fn get_trusted_issuer_claim_topics(self: @ComponentState<TContractState>, trusted_issuer: ContractAddress) -> Array<u256> {
            let v = self.Verifier_issuer_claim_topics.entry(trusted_issuer);
            assert(v.len() != 0, errors::ISSUER_DOES_NOT_EXIST);
            let mut out = array![];
            for i in 0..v.len() {
                out.append(v.at(i).read());
            }
            out
        }

        fn has_claim_topic(self: @ComponentState<TContractState>, issuer: ContractAddress, claim_topic: u256) -> bool {
            let v = self.Verifier_issuer_claim_topics.entry(issuer);
            for i in 0..v.len() {
                if v.at(i).read() == claim_topic {
                    return true;
                }
            }
            false
        }

        fn is_claim_topic_required(self: @ComponentState<TContractState>, claim_topic: u256) -> bool {
            let v = self.Verifier_required_claim_topics;
            for i in 0..v.len() {
                if v.at(i).read() == claim_topic {
                    return true;
                }
            }
            false
        }

        fn required_claim_topics(self: @ComponentState<TContractState>) -> Array<u256> {
            let v = self.Verifier_required_claim_topics;
            let mut out = array![];
            for i in 0..v.len() {
                out.append(v.at(i).read());
            }
            out
        }

        fn verify(self: @ComponentState<TContractState>, identity: ContractAddress) -> bool {
            InternalImpl::verify_internal(self, identity)
        }
    }

    #[generate_trait]
    pub impl InternalImpl<TContractState, +HasComponent<TContractState>> of InternalTrait<TContractState> {
        fn verify_internal(self: @ComponentState<TContractState>, identity: ContractAddress) -> bool {
            let topics = self.Verifier_required_claim_topics;
            for i in 0..topics.len() {
                let topic = topics.at(i).read();
                let iv = self.Verifier_claim_topic_to_issuers.entry(topic);
                let mut issuers: Array<ContractAddress> = array![];
                for j in 0..iv.len() {
                    issuers.append(iv.at(j).read());
                }
                if issuers.len() == 0 || !has_valid_claim(identity, topic, issuers.span()) {
                    return false;
                }
            }
            true
        }

        /// `onlyVerifiedSender`
        fn assert_verified_sender(self: @ComponentState<TContractState>) {
            assert(Self::verify_internal(self, get_caller_address()), errors::SENDER_NOT_VERIFIED);
        }

        fn remove_issuer_from_topics(ref self: ComponentState<TContractState>, issuer: ContractAddress) {
            let topics = self.Verifier_issuer_claim_topics.entry(issuer);
            let n = topics.len();
            for i in 0..n {
                let t = topics.at(i).read();
                let list = self.Verifier_claim_topic_to_issuers.entry(t);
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
}

#[starknet::contract]
pub mod Verifier {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::ContractAddress;
    use super::VerifierComponent;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: VerifierComponent, storage: verifier, event: VerifierEvent);

    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl VerifierImpl = VerifierComponent::VerifierImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        verifier: VerifierComponent::Storage,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        VerifierEvent: VerifierComponent::Event,
    }

    #[constructor]
    fn constructor(ref self: ContractState, owner: ContractAddress) {
        self.ownable.initializer(owner);
    }
}
