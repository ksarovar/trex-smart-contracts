//! Port of `proxy/AbstractProxy.sol` for Starknet.
//!
//! Solidity: each suite contract is a proxy that `delegatecall`s the implementation listed in the
//! TREXImplementationAuthority (IA) for its kind. Starknet: the contract keeps its own storage, records its IA,
//! and replaces its own class with the IA's current implementation (`replace_class_syscall`).
//! `set_implementation_authority` keeps the Solidity rule: only the current IA may change it.

pub const KIND_TOKEN: felt252 = 'TOKEN';
pub const KIND_CTR: felt252 = 'CTR';
pub const KIND_IR: felt252 = 'IR';
pub const KIND_IRS: felt252 = 'IRS';
pub const KIND_TIR: felt252 = 'TIR';
pub const KIND_MC: felt252 = 'MC';

#[starknet::component]
pub mod AuthorityComponent {
    use starknet::storage::{StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::syscalls::{get_class_hash_at_syscall, replace_class_syscall};
    use starknet::{ClassHash, ContractAddress, SyscallResultTrait, get_caller_address, get_contract_address};
    use crate::errors;
    use crate::interfaces::{IProxy, ITREXImplementationAuthorityDispatcher, ITREXImplementationAuthorityDispatcherTrait};
    use crate::utils::zero;

    #[storage]
    pub struct Storage {
        pub Authority_ia: ContractAddress,
        pub Authority_kind: felt252,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        ImplementationAuthoritySet: ImplementationAuthoritySet,
        Upgraded: Upgraded,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ImplementationAuthoritySet {
        pub implementation_authority: ContractAddress,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Upgraded {
        pub class_hash: ClassHash,
    }

    fn implementation_for(ia: ContractAddress, kind: felt252) -> ClassHash {
        let d = ITREXImplementationAuthorityDispatcher { contract_address: ia };
        if kind == super::KIND_TOKEN {
            d.get_token_implementation()
        } else if kind == super::KIND_CTR {
            d.get_ctr_implementation()
        } else if kind == super::KIND_IR {
            d.get_ir_implementation()
        } else if kind == super::KIND_IRS {
            d.get_irs_implementation()
        } else if kind == super::KIND_TIR {
            d.get_tir_implementation()
        } else {
            d.get_mc_implementation()
        }
    }

    fn assert_complete_authority(ia: ContractAddress) {
        let d = ITREXImplementationAuthorityDispatcher { contract_address: ia };
        let none: ClassHash = 0.try_into().unwrap();
        assert(
            d.get_token_implementation() != none
                && d.get_ctr_implementation() != none
                && d.get_ir_implementation() != none
                && d.get_irs_implementation() != none
                && d.get_mc_implementation() != none
                && d.get_tir_implementation() != none,
            errors::INVALID_IA,
        );
    }

    #[embeddable_as(ProxyImpl)]
    impl Proxy<TContractState, +HasComponent<TContractState>> of IProxy<ComponentState<TContractState>> {
        fn set_implementation_authority(ref self: ComponentState<TContractState>, new_implementation_authority: ContractAddress) {
            assert(get_caller_address() == self.Authority_ia.read(), errors::ONLY_CURRENT_IA);
            assert(new_implementation_authority != zero(), errors::ZERO_ADDRESS);
            assert_complete_authority(new_implementation_authority);
            self.Authority_ia.write(new_implementation_authority);
            self.emit(ImplementationAuthoritySet { implementation_authority: new_implementation_authority });
        }

        fn get_implementation_authority(self: @ComponentState<TContractState>) -> ContractAddress {
            self.Authority_ia.read()
        }

        fn upgrade_to_authority_implementation(ref self: ComponentState<TContractState>) {
            let ia = self.Authority_ia.read();
            assert(ia != zero(), errors::INVALID_IA);
            let target = implementation_for(ia, self.Authority_kind.read());
            assert(target != 0.try_into().unwrap(), errors::NO_IMPLEMENTATION);
            let current = get_class_hash_at_syscall(get_contract_address()).unwrap_syscall();
            if target != current {
                replace_class_syscall(target).unwrap_syscall();
                self.emit(Upgraded { class_hash: target });
            }
        }
    }

    #[generate_trait]
    pub impl InternalImpl<TContractState, +HasComponent<TContractState>> of InternalTrait<TContractState> {
        /// Constructor hook. `ia` may be zero for stand-alone deployments (no authority).
        fn initializer(ref self: ComponentState<TContractState>, ia: ContractAddress, kind: felt252) {
            self.Authority_ia.write(ia);
            self.Authority_kind.write(kind);
            if ia != zero() {
                self.emit(ImplementationAuthoritySet { implementation_authority: ia });
            }
        }
    }
}
