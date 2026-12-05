//! TEST-ONLY class (do not declare on a public network). A minimal "next version" used by the test-suite to prove
//! the Implementation Authority upgrade path: a suite contract replaces its class with this one, keeps its storage
//! (owner, authority, balances), exposes a new entry point, and can upgrade back to the IA's version.
#[starknet::interface]
pub trait IUpgradeProbe<TState> {
    fn probe_version(self: @TState) -> felt252;
    fn probe_balance(self: @TState, account: starknet::ContractAddress) -> u256;
}

#[starknet::contract]
pub mod UpgradeProbe {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::ContractAddress;
    use starknet::storage::{Map, StorageMapReadAccess};
    use crate::components::authority::AuthorityComponent;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AuthorityComponent, storage: authority, event: AuthorityEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    #[abi(embed_v0)]
    impl ProxyImpl = AuthorityComponent::ProxyImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        authority: AuthorityComponent::Storage,
        balances: Map<ContractAddress, u256>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AuthorityEvent: AuthorityComponent::Event,
    }

    #[abi(embed_v0)]
    impl ProbeImpl of super::IUpgradeProbe<ContractState> {
        fn probe_version(self: @ContractState) -> felt252 { 'probe-v2' }
        fn probe_balance(self: @ContractState, account: ContractAddress) -> u256 { self.balances.read(account) }
    }
}
