//! Port of `legacy/features/SupplyLimit.sol` + its Test wrapper: total supply cap checked after a mint ("cannot mint more tokens").

#[starknet::contract]
pub mod SupplyLimitCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{StoragePointerReadAccess, StoragePointerWriteAccess};
    use crate::errors;
    use crate::interfaces::{ISupplyLimit, ITokenDispatcherTrait};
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
        supply_limit: u256,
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
        SupplyLimitSet: SupplyLimitSet,
    }

    #[derive(Drop, starknet::Event)]
    struct SupplyLimitSet { limit: u256 }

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
            self.basic.assert_only_token();
        }

        fn created(ref self: ContractState, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
            assert(self.basic.token().total_supply() <= self.supply_limit.read(), errors::CANNOT_MINT_MORE);
        }

        fn destroyed(ref self: ContractState, from: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn can_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) -> bool {
            self.compliance_check_on_supply_limit(from, to, amount)
        }
    }

    #[abi(embed_v0)]
    impl SupplyLimitImpl of ISupplyLimit<ContractState> {
        fn set_supply_limit(ref self: ContractState, limit: u256) {
            self.ownable.assert_only_owner();
            self.supply_limit.write(limit);
            self.emit(SupplyLimitSet { limit });
        }

        fn supply_limit(self: @ContractState) -> u256 {
            self.supply_limit.read()
        }

        fn compliance_check_on_supply_limit(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, value: u256) -> bool {
            true
        }
    }
}
