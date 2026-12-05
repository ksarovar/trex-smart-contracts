//! Port of `roles/AgentRole.sol` / `AgentRoleUpgradeable.sol` + `Roles` library.
//! Requires OpenZeppelin `OwnableComponent` in the same contract (owner manages agents).

#[starknet::component]
pub mod AgentRoleComponent {
    use openzeppelin_access::ownable::OwnableComponent;
    use openzeppelin_access::ownable::OwnableComponent::InternalTrait as OwnableInternalTrait;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use crate::errors;
    use crate::interfaces::IAgentRole;
    use crate::utils::zero;

    #[storage]
    pub struct Storage {
        pub AgentRole_agents: Map<ContractAddress, bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        AgentAdded: AgentAdded,
        AgentRemoved: AgentRemoved,
    }

    #[derive(Drop, starknet::Event)]
    pub struct AgentAdded {
        #[key]
        pub agent: ContractAddress,
    }

    #[derive(Drop, starknet::Event)]
    pub struct AgentRemoved {
        #[key]
        pub agent: ContractAddress,
    }

    #[embeddable_as(AgentRoleImpl)]
    impl AgentRole<
        TContractState,
        +HasComponent<TContractState>,
        impl Ownable: OwnableComponent::HasComponent<TContractState>,
        +Drop<TContractState>,
    > of IAgentRole<ComponentState<TContractState>> {
        fn add_agent(ref self: ComponentState<TContractState>, agent: ContractAddress) {
            let ownable = get_dep_component!(@self, Ownable);
            ownable.assert_only_owner();
            self._add_agent(agent);
        }

        fn remove_agent(ref self: ComponentState<TContractState>, agent: ContractAddress) {
            let ownable = get_dep_component!(@self, Ownable);
            ownable.assert_only_owner();
            self._remove_agent(agent);
        }

        fn is_agent(self: @ComponentState<TContractState>, agent: ContractAddress) -> bool {
            self.AgentRole_agents.read(agent)
        }
    }

    #[generate_trait]
    pub impl InternalImpl<TContractState, +HasComponent<TContractState>> of InternalTrait<TContractState> {
        fn assert_only_agent(self: @ComponentState<TContractState>) {
            assert(self.AgentRole_agents.read(get_caller_address()), errors::NOT_AGENT);
        }

        fn _is_agent(self: @ComponentState<TContractState>, account: ContractAddress) -> bool {
            self.AgentRole_agents.read(account)
        }

        fn _add_agent(ref self: ComponentState<TContractState>, agent: ContractAddress) {
            assert(agent != zero(), errors::ZERO_ADDRESS);
            assert(!self.AgentRole_agents.read(agent), errors::ALREADY_AGENT);
            self.AgentRole_agents.write(agent, true);
            self.emit(AgentAdded { agent });
        }

        fn _remove_agent(ref self: ComponentState<TContractState>, agent: ContractAddress) {
            assert(agent != zero(), errors::ZERO_ADDRESS);
            assert(self.AgentRole_agents.read(agent), errors::NOT_AN_AGENT);
            self.AgentRole_agents.write(agent, false);
            self.emit(AgentRemoved { agent });
        }
    }
}
