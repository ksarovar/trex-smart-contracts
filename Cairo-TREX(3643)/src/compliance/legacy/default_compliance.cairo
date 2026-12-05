//! Port of `compliance/legacy/DefaultCompliance.sol`: allows everything (hooks are no-ops, no onlyToken, as in Solidity).

#[starknet::contract]
pub mod DefaultCompliance {
    use openzeppelin_access::ownable::OwnableComponent;

    use crate::compliance::legacy::basic_compliance::BasicComplianceComponent;
    use crate::components::agent_role::AgentRoleComponent;
    use crate::interfaces::ICompliance;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AgentRoleComponent, storage: agent_role, event: AgentRoleEvent);
    component!(path: BasicComplianceComponent, storage: basic, event: BasicComplianceEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl AgentRoleImpl = AgentRoleComponent::AgentRoleImpl<ContractState>;
    #[abi(embed_v0)]
    impl BasicComplianceImpl = BasicComplianceComponent::BasicComplianceImpl<ContractState>;
    impl BasicInternalImpl = BasicComplianceComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        agent_role: AgentRoleComponent::Storage,
        #[substorage(v0)]
        basic: BasicComplianceComponent::Storage,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AgentRoleEvent: AgentRoleComponent::Event,
        #[flat]
        BasicComplianceEvent: BasicComplianceComponent::Event,
    }

    #[constructor]
    fn constructor(ref self: ContractState, owner: starknet::ContractAddress) {
        self.ownable.initializer(owner);
    }

    #[abi(embed_v0)]
    impl ComplianceImpl of ICompliance<ContractState> {
        fn bind_token(ref self: ContractState, token: starknet::ContractAddress) {
            let owner = self.ownable.owner();
            self.basic.bind_token(owner, token);
        }

        fn unbind_token(ref self: ContractState, token: starknet::ContractAddress) {
            let owner = self.ownable.owner();
            self.basic.unbind_token(owner, token);
        }

        fn transferred(ref self: ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) {

        }

        fn created(ref self: ContractState, to: starknet::ContractAddress, amount: u256) {

        }

        fn destroyed(ref self: ContractState, from: starknet::ContractAddress, amount: u256) {

        }

        fn can_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) -> bool {
            true
        }
    }
}
