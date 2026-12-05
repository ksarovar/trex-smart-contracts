//! ONCHAINID `Identity` contract (Identity.sol + IdentityProxy.sol): keys, claims, execute/approve, and the
//! link to an ONCHAINID ImplementationAuthority (upgrade in place instead of a proxy).

#[starknet::contract]
pub mod Identity {
    use starknet::storage::{StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::syscalls::{get_class_hash_at_syscall, replace_class_syscall};
    use starknet::{ContractAddress, EthAddress, SyscallResultTrait, get_contract_address};
    use crate::interfaces::{IIdentity, IOIDImplementationAuthorityDispatcher, IOIDImplementationAuthorityDispatcherTrait};
    use crate::onchainid::identity_component::IdentityComponent;
    use crate::utils::zero;

    component!(path: IdentityComponent, storage: identity, event: IdentityEvent);

    #[abi(embed_v0)]
    impl ERC734Impl = IdentityComponent::ERC734Impl<ContractState>;
    #[abi(embed_v0)]
    impl ERC735Impl = IdentityComponent::ERC735Impl<ContractState>;
    impl IdentityInternalImpl = IdentityComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        identity: IdentityComponent::Storage,
        oid_implementation_authority: ContractAddress,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        IdentityEvent: IdentityComponent::Event,
        Upgraded: Upgraded,
    }

    #[derive(Drop, starknet::Event)]
    struct Upgraded {
        class_hash: starknet::ClassHash,
    }

    /// `constructor(initialManagementKey, isLibrary)` + IdentityProxy's implementation authority (zero = none).
    #[constructor]
    fn constructor(ref self: ContractState, initial_management_key: ContractAddress, is_library: bool, implementation_authority: ContractAddress) {
        self.identity.initializer(initial_management_key, is_library);
        self.oid_implementation_authority.write(implementation_authority);
    }

    #[abi(embed_v0)]
    impl IdentityImpl of IIdentity<ContractState> {
        fn is_claim_valid(self: @ContractState, identity: ContractAddress, claim_topic: u256, sig: ByteArray, data: ByteArray) -> bool {
            self.identity._is_claim_valid_by_keys(identity, claim_topic, @sig, @data)
        }

        fn get_recovered_address(self: @ContractState, sig: ByteArray, data_hash: u256) -> EthAddress {
            self.identity._recovered_address(@sig, data_hash)
        }

        fn version(self: @ContractState) -> ByteArray {
            "2.2.1"
        }

        fn implementation_authority(self: @ContractState) -> ContractAddress {
            self.oid_implementation_authority.read()
        }

        fn upgrade_to_authority_implementation(ref self: ContractState) {
            self.identity.assert_can_interact();
            self.identity.assert_manager();
            let ia = self.oid_implementation_authority.read();
            assert(ia != zero(), crate::errors::INVALID_IA);
            let target = IOIDImplementationAuthorityDispatcher { contract_address: ia }.get_implementation();
            if target != get_class_hash_at_syscall(get_contract_address()).unwrap_syscall() {
                replace_class_syscall(target).unwrap_syscall();
                self.emit(Upgraded { class_hash: target });
            }
        }
    }
}
