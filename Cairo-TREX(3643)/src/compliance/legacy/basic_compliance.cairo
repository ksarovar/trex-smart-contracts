//! Port of `compliance/legacy/BasicCompliance.sol`: token binding, extra token agents, `onlyToken`,
//! `onlyAdmin`, identity / country lookups. Used by every legacy compliance contract.

#[starknet::component]
pub mod BasicComplianceComponent {
    use openzeppelin_access::ownable::OwnableComponent;
    use openzeppelin_access::ownable::OwnableComponent::InternalTrait as OwnableInternalTrait;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use crate::errors;
    use crate::interfaces::{
        IAgentRoleDispatcher, IAgentRoleDispatcherTrait, IBasicCompliance, IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait,
        ITokenDispatcher, ITokenDispatcherTrait,
    };
    use crate::utils::zero;

    #[storage]
    pub struct Storage {
        pub BasicCompliance_token_agents: Map<ContractAddress, bool>,
        pub BasicCompliance_token_bound: ContractAddress,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        TokenAgentAdded: TokenAgentAdded,
        TokenAgentRemoved: TokenAgentRemoved,
        TokenBound: TokenBound,
        TokenUnbound: TokenUnbound,
    }

    #[derive(Drop, starknet::Event)]
    pub struct TokenAgentAdded { pub agent_address: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct TokenAgentRemoved { pub agent_address: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct TokenBound { pub token: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct TokenUnbound { pub token: ContractAddress }

    #[embeddable_as(BasicComplianceImpl)]
    impl BasicCompliance<
        TContractState, +HasComponent<TContractState>, impl Ownable: OwnableComponent::HasComponent<TContractState>, +Drop<TContractState>,
    > of IBasicCompliance<ComponentState<TContractState>> {
        fn add_token_agent(ref self: ComponentState<TContractState>, agent_address: ContractAddress) {
            get_dep_component!(@self, Ownable).assert_only_owner();
            assert(!self.BasicCompliance_token_agents.read(agent_address), errors::AGENT_REGISTERED);
            self.BasicCompliance_token_agents.write(agent_address, true);
            self.emit(TokenAgentAdded { agent_address });
        }

        fn remove_token_agent(ref self: ComponentState<TContractState>, agent_address: ContractAddress) {
            get_dep_component!(@self, Ownable).assert_only_owner();
            assert(self.BasicCompliance_token_agents.read(agent_address), errors::AGENT_NOT_REGISTERED);
            self.BasicCompliance_token_agents.write(agent_address, false);
            self.emit(TokenAgentRemoved { agent_address });
        }

        fn is_token_agent(self: @ComponentState<TContractState>, agent_address: ContractAddress) -> bool {
            InternalImpl::_is_token_agent(self, agent_address)
        }

        fn is_token_bound(self: @ComponentState<TContractState>, token: ContractAddress) -> bool {
            token == self.BasicCompliance_token_bound.read()
        }

        fn token_bound(self: @ComponentState<TContractState>) -> ContractAddress {
            self.BasicCompliance_token_bound.read()
        }
    }

    #[generate_trait]
    pub impl InternalImpl<TContractState, +HasComponent<TContractState>> of InternalTrait<TContractState> {
        fn bind_token(ref self: ComponentState<TContractState>, owner: ContractAddress, token: ContractAddress) {
            let caller = get_caller_address();
            assert(owner == caller || (self.BasicCompliance_token_bound.read() == zero() && caller == token), errors::ONLY_OWNER_OR_TOKEN);
            self.BasicCompliance_token_bound.write(token);
            self.emit(TokenBound { token });
        }

        fn unbind_token(ref self: ComponentState<TContractState>, owner: ContractAddress, token: ContractAddress) {
            let caller = get_caller_address();
            assert(owner == caller || caller == token, errors::ONLY_OWNER_OR_TOKEN);
            assert(token == self.BasicCompliance_token_bound.read(), errors::TOKEN_NOT_BOUND);
            self.BasicCompliance_token_bound.write(zero());
            self.emit(TokenUnbound { token });
        }

        fn _is_token_agent(self: @ComponentState<TContractState>, agent: ContractAddress) -> bool {
            if self.BasicCompliance_token_agents.read(agent) {
                return true;
            }
            let token = self.BasicCompliance_token_bound.read();
            token != zero() && IAgentRoleDispatcher { contract_address: token }.is_agent(agent)
        }

        /// `onlyToken`
        fn assert_only_token(self: @ComponentState<TContractState>) {
            assert(get_caller_address() == self.BasicCompliance_token_bound.read(), errors::NOT_BOUND_TOKEN);
        }

        /// `onlyAdmin`: owner or an agent of the bound token
        fn assert_only_admin(self: @ComponentState<TContractState>, owner: ContractAddress) {
            let caller = get_caller_address();
            let token = self.BasicCompliance_token_bound.read();
            assert(owner == caller || (token != zero() && IAgentRoleDispatcher { contract_address: token }.is_agent(caller)), errors::NOT_ADMIN);
        }

        fn token(self: @ComponentState<TContractState>) -> ITokenDispatcher {
            ITokenDispatcher { contract_address: self.BasicCompliance_token_bound.read() }
        }

        fn get_identity(self: @ComponentState<TContractState>, user: ContractAddress) -> ContractAddress {
            IIdentityRegistryDispatcher { contract_address: self.token().identity_registry() }.identity(user)
        }

        fn get_country(self: @ComponentState<TContractState>, user: ContractAddress) -> u16 {
            IIdentityRegistryDispatcher { contract_address: self.token().identity_registry() }.investor_country(user)
        }
    }
}
