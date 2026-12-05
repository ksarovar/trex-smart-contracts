//! Port of `proxy/authority/IAFactory.sol`: the reference IA deploys a private, non-reference IA for one token
//! (pinned to the current version, owned by the token owner).

#[starknet::contract]
pub mod IAFactory {
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::syscalls::deploy_syscall;
    use starknet::{ClassHash, ContractAddress, SyscallResultTrait, get_caller_address, get_contract_address};
    use crate::errors;
    use crate::interfaces::{
        IIAFactory, IOwnableDispatcher, IOwnableDispatcherTrait, ITREXFactoryDispatcher, ITREXFactoryDispatcherTrait,
        ITREXImplementationAuthorityDispatcher, ITREXImplementationAuthorityDispatcherTrait,
    };

    #[storage]
    struct Storage {
        trex_factory: ContractAddress,
        ia_class_hash: ClassHash,
        deployed_by_factory: Map<ContractAddress, bool>,
        nonce: felt252,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        ImplementationAuthorityDeployed: ImplementationAuthorityDeployed,
    }

    #[derive(Drop, starknet::Event)]
    struct ImplementationAuthorityDeployed { #[key] ia: ContractAddress }

    #[constructor]
    fn constructor(ref self: ContractState, trex_factory: ContractAddress, ia_class_hash: ClassHash) {
        self.trex_factory.write(trex_factory);
        self.ia_class_hash.write(ia_class_hash);
    }

    #[abi(embed_v0)]
    impl IAFactoryImpl of IIAFactory<ContractState> {
        fn deploy_ia(ref self: ContractState, token: ContractAddress) -> ContractAddress {
            let reference = get_caller_address();
            assert(ITREXFactoryDispatcher { contract_address: self.trex_factory.read() }.get_implementation_authority() == reference, errors::ONLY_REFERENCE_IA_DEPLOYS);
            let ref_ia = ITREXImplementationAuthorityDispatcher { contract_address: reference };
            let mut calldata: Array<felt252> = array![];
            false.serialize(ref calldata);
            ref_ia.get_trex_factory().serialize(ref calldata);
            get_contract_address().serialize(ref calldata);
            get_contract_address().serialize(ref calldata); // temporary owner
            let nonce = self.nonce.read();
            self.nonce.write(nonce + 1);
            let (new_ia, _) = deploy_syscall(self.ia_class_hash.read(), nonce, calldata.span(), false).unwrap_syscall();
            let d = ITREXImplementationAuthorityDispatcher { contract_address: new_ia };
            let version = ref_ia.get_current_version();
            d.fetch_version(version);
            d.use_trex_version(version);
            IOwnableDispatcher { contract_address: new_ia }.transfer_ownership(IOwnableDispatcher { contract_address: token }.owner());
            self.deployed_by_factory.write(new_ia, true);
            self.emit(ImplementationAuthorityDeployed { ia: new_ia });
            new_ia
        }

        fn deployed_by_factory(self: @ContractState, ia: ContractAddress) -> bool {
            self.deployed_by_factory.read(ia)
        }
    }
}
