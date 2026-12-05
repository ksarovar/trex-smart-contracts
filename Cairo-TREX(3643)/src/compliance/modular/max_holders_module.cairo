//! Port of the project's `ExampleMaxHoldersModule.sol` (NOT part of the official package): caps the number of
//! holders. Must be bound before any supply exists. Forced transfers skip `module_check`.

#[starknet::contract]
pub mod ExampleMaxHoldersModule {
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use crate::compliance::modular::abstract_module::AbstractModuleComponent;
    use crate::interfaces::{IMaxHoldersModule, IModule, IModularComplianceDispatcher, IModularComplianceDispatcherTrait, ITokenDispatcher, ITokenDispatcherTrait};
    use crate::utils::zero;

    component!(path: AbstractModuleComponent, storage: module, event: ModuleEvent);
    impl ModuleInternalImpl = AbstractModuleComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        module: AbstractModuleComponent::Storage,
        holder_limit: Map<ContractAddress, u256>,
        holder_count: Map<ContractAddress, u256>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        ModuleEvent: AbstractModuleComponent::Event,
        HolderLimitSet: HolderLimitSet,
    }

    #[derive(Drop, starknet::Event)]
    struct HolderLimitSet { #[key] compliance: ContractAddress, limit: u256 }

    fn token_of(compliance: ContractAddress) -> ITokenDispatcher {
        ITokenDispatcher { contract_address: IModularComplianceDispatcher { contract_address: compliance }.get_token_bound() }
    }

    #[abi(embed_v0)]
    impl MaxHoldersImpl of IMaxHoldersModule<ContractState> {
        fn set_holder_limit(ref self: ContractState, limit: u256) {
            self.module.assert_only_compliance_call();
            self.holder_limit.write(get_caller_address(), limit);
            self.emit(HolderLimitSet { compliance: get_caller_address(), limit });
        }
        fn get_holder_limit(self: @ContractState, compliance: ContractAddress) -> u256 { self.holder_limit.read(compliance) }
        fn get_holder_count(self: @ContractState, compliance: ContractAddress) -> u256 { self.holder_count.read(compliance) }
    }

    #[abi(embed_v0)]
    impl ModuleImpl of IModule<ContractState> {
        fn bind_compliance(ref self: ContractState, compliance: ContractAddress) { self.module.bind_compliance(compliance); }
        fn unbind_compliance(ref self: ContractState, compliance: ContractAddress) { self.module.unbind_compliance(compliance); }

        /// hooks run AFTER balances are updated by the token
        fn module_transfer_action(ref self: ContractState, from: ContractAddress, to: ContractAddress, value: u256) {
            self.module.assert_only_compliance_call();
            if from == to {
                return;
            }
            let c = get_caller_address();
            let token = token_of(c);
            if token.balance_of(to) == value {
                self.holder_count.write(c, self.holder_count.read(c) + 1);
            }
            if token.balance_of(from) == 0 {
                self.holder_count.write(c, self.holder_count.read(c) - 1);
            }
        }

        fn module_mint_action(ref self: ContractState, to: ContractAddress, value: u256) {
            self.module.assert_only_compliance_call();
            let c = get_caller_address();
            if token_of(c).balance_of(to) == value {
                self.holder_count.write(c, self.holder_count.read(c) + 1);
            }
        }

        fn module_burn_action(ref self: ContractState, from: ContractAddress, value: u256) {
            self.module.assert_only_compliance_call();
            let c = get_caller_address();
            if token_of(c).balance_of(from) == 0 {
                self.holder_count.write(c, self.holder_count.read(c) - 1);
            }
        }

        fn module_check(self: @ContractState, from: ContractAddress, to: ContractAddress, value: u256, compliance: ContractAddress) -> bool {
            if from == to {
                return true;
            }
            if token_of(compliance).balance_of(to) > 0 {
                return true;
            }
            self.holder_count.read(compliance) < self.holder_limit.read(compliance)
        }

        fn is_compliance_bound(self: @ContractState, compliance: ContractAddress) -> bool { self.module.is_compliance_bound(compliance) }

        fn can_compliance_bind(self: @ContractState, compliance: ContractAddress) -> bool {
            let token = IModularComplianceDispatcher { contract_address: compliance }.get_token_bound();
            token == zero() || ITokenDispatcher { contract_address: token }.total_supply() == 0
        }

        fn is_plug_and_play(self: @ContractState) -> bool { false }
        fn name(self: @ContractState) -> ByteArray { "ExampleMaxHoldersModule" }
    }
}
