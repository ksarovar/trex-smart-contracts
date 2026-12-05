//! Port of `registry/implementation/IdentityRegistryStorage.sol` (T-REX 4.1.3).

#[starknet::contract]
pub mod IdentityRegistryStorage {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::ContractAddress;
    use starknet::storage::{Map, MutableVecTrait, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess, Vec, VecTrait};
    use crate::components::agent_role::AgentRoleComponent;
    use crate::components::authority::{AuthorityComponent, KIND_IRS};
    use crate::errors;
    use crate::interfaces::IIdentityRegistryStorage;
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
        identity_contract: Map<ContractAddress, ContractAddress>,
        investor_country: Map<ContractAddress, u16>,
        identity_registries: Vec<ContractAddress>,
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
        IdentityStored: IdentityStored,
        IdentityUnstored: IdentityUnstored,
        IdentityModified: IdentityModified,
        CountryModified: CountryModified,
        IdentityRegistryBound: IdentityRegistryBound,
        IdentityRegistryUnbound: IdentityRegistryUnbound,
    }

    #[derive(Drop, starknet::Event)]
    struct IdentityStored { #[key] investor_address: ContractAddress, #[key] identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdentityUnstored { #[key] investor_address: ContractAddress, #[key] identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdentityModified { #[key] old_identity: ContractAddress, #[key] new_identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct CountryModified { #[key] investor_address: ContractAddress, #[key] country: u16 }
    #[derive(Drop, starknet::Event)]
    struct IdentityRegistryBound { #[key] identity_registry: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdentityRegistryUnbound { #[key] identity_registry: ContractAddress }

    #[constructor]
    fn constructor(ref self: ContractState, owner: ContractAddress, implementation_authority: ContractAddress) {
        self.ownable.initializer(owner);
        self.authority.initializer(implementation_authority, KIND_IRS);
    }

    #[abi(embed_v0)]
    impl IRSImpl of IIdentityRegistryStorage<ContractState> {
        fn add_identity_to_storage(ref self: ContractState, user_address: ContractAddress, identity: ContractAddress, country: u16) {
            self.agent_role.assert_only_agent();
            assert(user_address != zero() && identity != zero(), errors::ZERO_ADDRESS);
            assert(self.identity_contract.read(user_address) == zero(), errors::ALREADY_STORED);
            self.identity_contract.write(user_address, identity);
            self.investor_country.write(user_address, country);
            self.emit(IdentityStored { investor_address: user_address, identity });
        }

        fn modify_stored_identity(ref self: ContractState, user_address: ContractAddress, identity: ContractAddress) {
            self.agent_role.assert_only_agent();
            assert(user_address != zero() && identity != zero(), errors::ZERO_ADDRESS);
            let old_identity = self.identity_contract.read(user_address);
            assert(old_identity != zero(), errors::NOT_STORED);
            self.identity_contract.write(user_address, identity);
            self.emit(IdentityModified { old_identity, new_identity: identity });
        }

        fn modify_stored_investor_country(ref self: ContractState, user_address: ContractAddress, country: u16) {
            self.agent_role.assert_only_agent();
            assert(user_address != zero(), errors::ZERO_ADDRESS);
            assert(self.identity_contract.read(user_address) != zero(), errors::NOT_STORED);
            self.investor_country.write(user_address, country);
            self.emit(CountryModified { investor_address: user_address, country });
        }

        fn remove_identity_from_storage(ref self: ContractState, user_address: ContractAddress) {
            self.agent_role.assert_only_agent();
            assert(user_address != zero(), errors::ZERO_ADDRESS);
            let old = self.identity_contract.read(user_address);
            assert(old != zero(), errors::NOT_STORED);
            self.identity_contract.write(user_address, zero());
            self.investor_country.write(user_address, 0);
            self.emit(IdentityUnstored { investor_address: user_address, identity: old });
        }

        /// owner only (it calls `addAgent`)
        fn bind_identity_registry(ref self: ContractState, identity_registry: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(identity_registry != zero(), errors::ZERO_ADDRESS);
            assert(self.identity_registries.len() < 300, errors::TOO_MANY_IR);
            self.agent_role._add_agent(identity_registry);
            self.identity_registries.push(identity_registry);
            self.emit(IdentityRegistryBound { identity_registry });
        }

        fn unbind_identity_registry(ref self: ContractState, identity_registry: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(identity_registry != zero(), errors::ZERO_ADDRESS);
            let len = self.identity_registries.len();
            assert(len > 0, errors::IR_NOT_STORED);
            let mut idx = len;
            for i in 0..len {
                if self.identity_registries.at(i).read() == identity_registry {
                    idx = i;
                    break;
                }
            }
            assert(idx < len, errors::IR_NOT_STORED);
            self.identity_registries.at(idx).write(self.identity_registries.at(len - 1).read());
            let _ = self.identity_registries.pop();
            self.agent_role._remove_agent(identity_registry);
            self.emit(IdentityRegistryUnbound { identity_registry });
        }

        fn linked_identity_registries(self: @ContractState) -> Array<ContractAddress> {
            let mut out = array![];
            for i in 0..self.identity_registries.len() {
                out.append(self.identity_registries.at(i).read());
            }
            out
        }

        fn stored_identity(self: @ContractState, user_address: ContractAddress) -> ContractAddress {
            self.identity_contract.read(user_address)
        }

        fn stored_investor_country(self: @ContractState, user_address: ContractAddress) -> u16 {
            self.investor_country.read(user_address)
        }
    }
}
