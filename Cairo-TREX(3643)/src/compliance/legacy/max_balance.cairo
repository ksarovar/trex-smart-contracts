//! Port of `legacy/features/MaxBalance.sol` + its Test wrapper: maximum balance per investor ONCHAINID.

#[starknet::contract]
pub mod MaxBalanceCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use crate::errors;
    use crate::interfaces::IMaxBalance;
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
        max_balance: u256,
        id_balance: Map<starknet::ContractAddress, u256>,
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
        MaxBalanceSet: MaxBalanceSet,
    }

    #[derive(Drop, starknet::Event)]
    struct MaxBalanceSet { max_balance: u256 }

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
            let id_from = self.basic.get_identity(from);
            let id_to = self.basic.get_identity(to);
            self.id_balance.write(id_to, self.id_balance.read(id_to) + amount);
            self.id_balance.write(id_from, self.id_balance.read(id_from) - amount);
            assert(self.id_balance.read(id_to) <= self.max_balance.read(), errors::POST_TRANSFER_TOO_HIGH);
        }

        fn created(ref self: ContractState, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
            let id_to = self.basic.get_identity(to);
            self.id_balance.write(id_to, self.id_balance.read(id_to) + amount);
            assert(self.id_balance.read(id_to) <= self.max_balance.read(), errors::POST_MINT_TOO_HIGH);
        }

        fn destroyed(ref self: ContractState, from: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
            let id_from = self.basic.get_identity(from);
            self.id_balance.write(id_from, self.id_balance.read(id_from) - amount);
        }

        fn can_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) -> bool {
            self.compliance_check_on_max_balance(from, to, amount)
        }
    }

    #[abi(embed_v0)]
    impl MaxBalanceImpl of IMaxBalance<ContractState> {
        fn set_max_balance(ref self: ContractState, max: u256) {
            self.ownable.assert_only_owner();
            self.max_balance.write(max);
            self.emit(MaxBalanceSet { max_balance: max });
        }

        fn max_balance(self: @ContractState) -> u256 {
            self.max_balance.read()
        }

        /// `IDBalance(identity)`
        fn id_balance(self: @ContractState, identity: starknet::ContractAddress) -> u256 {
            self.id_balance.read(identity)
        }

        fn compliance_check_on_max_balance(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, value: u256) -> bool {
            let max = self.max_balance.read();
            if value > max {
                return false;
            }
            self.id_balance.read(self.basic.get_identity(to)) + value <= max
        }
    }
}
