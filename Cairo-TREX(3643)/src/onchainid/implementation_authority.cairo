//! ONCHAINID `ImplementationAuthority` (proxy/ImplementationAuthority.sol): holds the Identity class hash that
//! identities deployed by the IdFactory follow.

#[starknet::contract]
pub mod ImplementationAuthority {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ClassHash, ContractAddress};
    use crate::errors;
    use crate::interfaces::IOIDImplementationAuthority;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        implementation: ClassHash,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        UpdatedImplementation: UpdatedImplementation,
    }

    #[derive(Drop, starknet::Event)]
    struct UpdatedImplementation {
        new_address: ClassHash,
    }

    #[constructor]
    fn constructor(ref self: ContractState, implementation: ClassHash, owner: ContractAddress) {
        assert(implementation != 0.try_into().unwrap(), errors::ZERO_ADDRESS);
        self.ownable.initializer(owner);
        self.implementation.write(implementation);
        self.emit(UpdatedImplementation { new_address: implementation });
    }

    #[abi(embed_v0)]
    impl IAImpl of IOIDImplementationAuthority<ContractState> {
        fn update_implementation(ref self: ContractState, new_implementation: ClassHash) {
            self.ownable.assert_only_owner();
            assert(new_implementation != 0.try_into().unwrap(), errors::ZERO_ADDRESS);
            self.implementation.write(new_implementation);
            self.emit(UpdatedImplementation { new_address: new_implementation });
        }

        fn get_implementation(self: @ContractState) -> ClassHash {
            self.implementation.read()
        }
    }
}
