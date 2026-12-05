//! Port of `compliance/modular/modules/AbstractModule.sol` / `AbstractModuleUpgradeable.sol`:
//! compliance binding bookkeeping shared by every module (`bindCompliance`, `unbindCompliance`,
//! `isComplianceBound`, `onlyComplianceCall`, `onlyBoundCompliance`).

#[starknet::component]
pub mod AbstractModuleComponent {
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use crate::errors;
    use crate::utils::zero;

    #[storage]
    pub struct Storage {
        pub AbstractModule_compliance_bound: Map<ContractAddress, bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        ComplianceBound: ComplianceBound,
        ComplianceUnbound: ComplianceUnbound,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ComplianceBound { #[key] pub compliance: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct ComplianceUnbound { #[key] pub compliance: ContractAddress }

    #[generate_trait]
    pub impl InternalImpl<TContractState, +HasComponent<TContractState>> of InternalTrait<TContractState> {
        fn bind_compliance(ref self: ComponentState<TContractState>, compliance: ContractAddress) {
            assert(compliance != zero(), errors::ZERO_ADDRESS);
            assert(!self.AbstractModule_compliance_bound.read(compliance), errors::COMPLIANCE_ALREADY_BOUND);
            assert(get_caller_address() == compliance, errors::ONLY_COMPLIANCE);
            self.AbstractModule_compliance_bound.write(compliance, true);
            self.emit(ComplianceBound { compliance });
        }

        fn unbind_compliance(ref self: ComponentState<TContractState>, compliance: ContractAddress) {
            self.assert_only_compliance_call();
            assert(compliance != zero(), errors::ZERO_ADDRESS);
            assert(get_caller_address() == compliance, errors::ONLY_COMPLIANCE);
            self.AbstractModule_compliance_bound.write(compliance, false);
            self.emit(ComplianceUnbound { compliance });
        }

        fn is_compliance_bound(self: @ComponentState<TContractState>, compliance: ContractAddress) -> bool {
            self.AbstractModule_compliance_bound.read(compliance)
        }

        /// `onlyComplianceCall`
        fn assert_only_compliance_call(self: @ComponentState<TContractState>) {
            assert(self.AbstractModule_compliance_bound.read(get_caller_address()), errors::ONLY_BOUND_COMPLIANCE);
        }

        /// `onlyBoundCompliance(_compliance)`
        fn assert_only_bound_compliance(self: @ComponentState<TContractState>, compliance: ContractAddress) {
            assert(self.AbstractModule_compliance_bound.read(compliance), errors::COMPLIANCE_NOT_BOUND);
        }
    }
}
