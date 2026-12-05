//! Port of `compliance/modular/modules/TestModule.sol` (official test helper): a switchable block per compliance.

#[starknet::contract]
pub mod TestModule {
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use crate::compliance::modular::abstract_module::AbstractModuleComponent;
    use crate::errors;
    use crate::interfaces::{IModule, ITestModule};

    component!(path: AbstractModuleComponent, storage: module, event: ModuleEvent);
    impl ModuleInternalImpl = AbstractModuleComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        module: AbstractModuleComponent::Storage,
        initialized: bool,
        compliance_data: Map<ContractAddress, u256>,
        blocked_transfers: Map<ContractAddress, bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        ModuleEvent: AbstractModuleComponent::Event,
    }

    #[abi(embed_v0)]
    impl TestModuleImpl of ITestModule<ContractState> {
        fn initialize(ref self: ContractState) {
            assert(!self.initialized.read(), errors::ALREADY_INITIALIZED);
            self.initialized.write(true);
        }

        fn do_something(ref self: ContractState, value: u256) {
            self.module.assert_only_compliance_call();
            self.compliance_data.write(get_caller_address(), value);
        }

        fn block_module(ref self: ContractState, blocked: bool) {
            self.module.assert_only_compliance_call();
            self.blocked_transfers.write(get_caller_address(), blocked);
        }
    }

    #[abi(embed_v0)]
    impl ModuleImpl of IModule<ContractState> {
        fn bind_compliance(ref self: ContractState, compliance: ContractAddress) { self.module.bind_compliance(compliance); }
        fn unbind_compliance(ref self: ContractState, compliance: ContractAddress) { self.module.unbind_compliance(compliance); }
        fn module_transfer_action(ref self: ContractState, from: ContractAddress, to: ContractAddress, value: u256) { self.module.assert_only_compliance_call(); }
        fn module_mint_action(ref self: ContractState, to: ContractAddress, value: u256) { self.module.assert_only_compliance_call(); }
        fn module_burn_action(ref self: ContractState, from: ContractAddress, value: u256) { self.module.assert_only_compliance_call(); }
        fn module_check(self: @ContractState, from: ContractAddress, to: ContractAddress, value: u256, compliance: ContractAddress) -> bool {
            !self.blocked_transfers.read(compliance)
        }
        fn is_compliance_bound(self: @ContractState, compliance: ContractAddress) -> bool { self.module.is_compliance_bound(compliance) }
        fn can_compliance_bind(self: @ContractState, compliance: ContractAddress) -> bool { true }
        fn is_plug_and_play(self: @ContractState) -> bool { true }
        fn name(self: @ContractState) -> ByteArray { "TestModule" }
    }
}
