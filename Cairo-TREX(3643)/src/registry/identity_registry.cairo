//! Port of `registry/implementation/IdentityRegistry.sol` (T-REX 4.1.3).

#[starknet::contract]
pub mod IdentityRegistry {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::ContractAddress;
    use starknet::storage::{StoragePointerReadAccess, StoragePointerWriteAccess};
    use crate::components::agent_role::AgentRoleComponent;
    use crate::components::authority::{AuthorityComponent, KIND_IR};
    use crate::errors;
    use crate::interfaces::{
        IClaimTopicsRegistryDispatcher, IClaimTopicsRegistryDispatcherTrait, IIdentityRegistry, IIdentityRegistryStorageDispatcher,
        IIdentityRegistryStorageDispatcherTrait, ITrustedIssuersRegistryDispatcher, ITrustedIssuersRegistryDispatcherTrait,
    };
    use crate::onchainid::identity_component::has_valid_claim;
    use crate::utils::zero;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AgentRoleComponent, storage: agent_role, event: AgentRoleEvent);
    component!(path: AuthorityComponent, storage: authority, event: AuthorityEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl AgentRoleImpl = AgentRoleComponent::AgentRoleImpl<ContractState>;
    impl AgentRoleInternalImpl = AgentRoleComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl ProxyImpl = AuthorityComponent::ProxyImpl<ContractState>;
    impl AuthorityInternalImpl = AuthorityComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        agent_role: AgentRoleComponent::Storage,
        #[substorage(v0)]
        authority: AuthorityComponent::Storage,
        token_topics_registry: ContractAddress,
        token_issuers_registry: ContractAddress,
        token_identity_storage: ContractAddress,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AgentRoleEvent: AgentRoleComponent::Event,
        #[flat]
        AuthorityEvent: AuthorityComponent::Event,
        ClaimTopicsRegistrySet: ClaimTopicsRegistrySet,
        IdentityStorageSet: IdentityStorageSet,
        TrustedIssuersRegistrySet: TrustedIssuersRegistrySet,
        IdentityRegistered: IdentityRegistered,
        IdentityRemoved: IdentityRemoved,
        IdentityUpdated: IdentityUpdated,
        CountryUpdated: CountryUpdated,
    }

    #[derive(Drop, starknet::Event)]
    struct ClaimTopicsRegistrySet { #[key] claim_topics_registry: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdentityStorageSet { #[key] identity_storage: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct TrustedIssuersRegistrySet { #[key] trusted_issuers_registry: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdentityRegistered { #[key] investor_address: ContractAddress, #[key] identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdentityRemoved { #[key] investor_address: ContractAddress, #[key] identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdentityUpdated { #[key] old_identity: ContractAddress, #[key] new_identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct CountryUpdated { #[key] investor_address: ContractAddress, #[key] country: u16 }

    /// IdentityRegistryProxy + init(tir, ctr, irs)
    #[constructor]
    fn constructor(
        ref self: ContractState, owner: ContractAddress, implementation_authority: ContractAddress,
        trusted_issuers_registry: ContractAddress, claim_topics_registry: ContractAddress, identity_storage: ContractAddress,
    ) {
        assert(trusted_issuers_registry != zero() && claim_topics_registry != zero() && identity_storage != zero(), errors::ZERO_ADDRESS);
        self.ownable.initializer(owner);
        self.authority.initializer(implementation_authority, KIND_IR);
        self.token_topics_registry.write(claim_topics_registry);
        self.token_issuers_registry.write(trusted_issuers_registry);
        self.token_identity_storage.write(identity_storage);
        self.emit(ClaimTopicsRegistrySet { claim_topics_registry });
        self.emit(TrustedIssuersRegistrySet { trusted_issuers_registry });
        self.emit(IdentityStorageSet { identity_storage });
    }

    fn irs(self: @ContractState) -> IIdentityRegistryStorageDispatcher {
        IIdentityRegistryStorageDispatcher { contract_address: self.token_identity_storage.read() }
    }

    #[abi(embed_v0)]
    impl IRImpl of IIdentityRegistry<ContractState> {
        fn register_identity(ref self: ContractState, user_address: ContractAddress, identity: ContractAddress, country: u16) {
            self.agent_role.assert_only_agent();
            irs(@self).add_identity_to_storage(user_address, identity, country);
            self.emit(IdentityRegistered { investor_address: user_address, identity });
        }

        fn batch_register_identity(ref self: ContractState, user_addresses: Array<ContractAddress>, identities: Array<ContractAddress>, countries: Array<u16>) {
            assert(identities.len() == user_addresses.len() && countries.len() == user_addresses.len(), errors::LENGTH_MISMATCH);
            for i in 0..user_addresses.len() {
                self.register_identity(*user_addresses.at(i), *identities.at(i), *countries.at(i));
            }
        }

        fn update_identity(ref self: ContractState, user_address: ContractAddress, identity: ContractAddress) {
            self.agent_role.assert_only_agent();
            let old_identity = self.identity(user_address);
            irs(@self).modify_stored_identity(user_address, identity);
            self.emit(IdentityUpdated { old_identity, new_identity: identity });
        }

        fn update_country(ref self: ContractState, user_address: ContractAddress, country: u16) {
            self.agent_role.assert_only_agent();
            irs(@self).modify_stored_investor_country(user_address, country);
            self.emit(CountryUpdated { investor_address: user_address, country });
        }

        fn delete_identity(ref self: ContractState, user_address: ContractAddress) {
            self.agent_role.assert_only_agent();
            let old_identity = self.identity(user_address);
            irs(@self).remove_identity_from_storage(user_address);
            self.emit(IdentityRemoved { investor_address: user_address, identity: old_identity });
        }

        fn set_identity_registry_storage(ref self: ContractState, identity_registry_storage: ContractAddress) {
            self.ownable.assert_only_owner();
            self.token_identity_storage.write(identity_registry_storage);
            self.emit(IdentityStorageSet { identity_storage: identity_registry_storage });
        }

        fn set_claim_topics_registry(ref self: ContractState, claim_topics_registry: ContractAddress) {
            self.ownable.assert_only_owner();
            self.token_topics_registry.write(claim_topics_registry);
            self.emit(ClaimTopicsRegistrySet { claim_topics_registry });
        }

        fn set_trusted_issuers_registry(ref self: ContractState, trusted_issuers_registry: ContractAddress) {
            self.ownable.assert_only_owner();
            self.token_issuers_registry.write(trusted_issuers_registry);
            self.emit(TrustedIssuersRegistrySet { trusted_issuers_registry });
        }

        /// registered, and a currently valid claim from a trusted issuer for every required topic
        /// (zero required topics: every registered wallet is verified, as in Solidity)
        fn is_verified(self: @ContractState, user_address: ContractAddress) -> bool {
            let identity = self.identity(user_address);
            if identity == zero() {
                return false;
            }
            let topics = IClaimTopicsRegistryDispatcher { contract_address: self.token_topics_registry.read() }.get_claim_topics();
            let tir = ITrustedIssuersRegistryDispatcher { contract_address: self.token_issuers_registry.read() };
            for topic in topics.span() {
                let issuers = tir.get_trusted_issuers_for_claim_topic(*topic);
                if issuers.len() == 0 || !has_valid_claim(identity, *topic, issuers.span()) {
                    return false;
                }
            }
            true
        }

        fn investor_country(self: @ContractState, user_address: ContractAddress) -> u16 {
            irs(self).stored_investor_country(user_address)
        }

        fn identity(self: @ContractState, user_address: ContractAddress) -> ContractAddress {
            irs(self).stored_identity(user_address)
        }

        fn contains(self: @ContractState, user_address: ContractAddress) -> bool {
            self.identity(user_address) != zero()
        }

        fn issuers_registry(self: @ContractState) -> ContractAddress {
            self.token_issuers_registry.read()
        }

        fn topics_registry(self: @ContractState) -> ContractAddress {
            self.token_topics_registry.read()
        }

        fn identity_storage(self: @ContractState) -> ContractAddress {
            self.token_identity_storage.read()
        }
    }
}
