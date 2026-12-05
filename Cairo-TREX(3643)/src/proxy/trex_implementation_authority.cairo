//! Port of `proxy/authority/TREXImplementationAuthority.sol` (T-REX 4.1.3). Stores versions of the six T-REX
//! implementation **class hashes**. Suite contracts record their IA and upgrade in place to its current version
//! (`upgrade_to_authority_implementation`), which replaces the Solidity proxy `delegatecall`.

#[starknet::contract]
pub mod TREXImplementationAuthority {
    use core::poseidon::poseidon_hash_span;
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ClassHash, ContractAddress, get_caller_address, get_contract_address};
    use crate::errors;
    use crate::interfaces::{
        IIAFactoryDispatcher, IIAFactoryDispatcherTrait, IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait, IOwnableDispatcher,
        IOwnableDispatcherTrait, IProxyDispatcher, IProxyDispatcherTrait, ITREXFactoryDispatcher, ITREXFactoryDispatcherTrait,
        ITREXImplementationAuthority, ITREXImplementationAuthorityDispatcher, ITREXImplementationAuthorityDispatcherTrait, ITokenDispatcher,
        ITokenDispatcherTrait, TREXContracts, Version,
    };
    use crate::utils::zero;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        current_version: Version,
        contracts: Map<felt252, TREXContracts>,
        reference: bool,
        trex_factory: ContractAddress,
        ia_factory: ContractAddress,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        TREXVersionAdded: TREXVersionAdded,
        TREXVersionFetched: TREXVersionFetched,
        VersionUpdated: VersionUpdated,
        ImplementationAuthoritySet: ImplementationAuthoritySet,
        TREXFactorySet: TREXFactorySet,
        IAFactorySet: IAFactorySet,
        ImplementationAuthorityChanged: ImplementationAuthorityChanged,
    }

    #[derive(Drop, starknet::Event)]
    struct TREXVersionAdded { version: Version, trex: TREXContracts }
    #[derive(Drop, starknet::Event)]
    struct TREXVersionFetched { version: Version, trex: TREXContracts }
    #[derive(Drop, starknet::Event)]
    struct VersionUpdated { version: Version }
    #[derive(Drop, starknet::Event)]
    struct ImplementationAuthoritySet { reference_status: bool, trex_factory: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct TREXFactorySet { trex_factory: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IAFactorySet { ia_factory: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ImplementationAuthorityChanged { token: ContractAddress, new_implementation_authority: ContractAddress }

    #[constructor]
    fn constructor(ref self: ContractState, reference_status: bool, trex_factory: ContractAddress, ia_factory: ContractAddress, owner: ContractAddress) {
        self.ownable.initializer(owner);
        self.reference.write(reference_status);
        self.trex_factory.write(trex_factory);
        self.ia_factory.write(ia_factory);
        self.emit(ImplementationAuthoritySet { reference_status, trex_factory });
        self.emit(IAFactorySet { ia_factory });
    }

    fn version_key(v: Version) -> felt252 {
        poseidon_hash_span(array![v.major.into(), v.minor.into(), v.patch.into()].span())
    }

    fn none() -> ClassHash {
        0.try_into().unwrap()
    }

    #[abi(embed_v0)]
    impl IAImpl of ITREXImplementationAuthority<ContractState> {
        fn set_trex_factory(ref self: ContractState, trex_factory: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(
                self.reference.read()
                    && ITREXFactoryDispatcher { contract_address: trex_factory }.get_implementation_authority() == get_contract_address(),
                errors::ONLY_REFERENCE,
            );
            self.trex_factory.write(trex_factory);
            self.emit(TREXFactorySet { trex_factory });
        }

        fn set_ia_factory(ref self: ContractState, ia_factory: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(
                self.reference.read()
                    && ITREXFactoryDispatcher { contract_address: self.trex_factory.read() }.get_implementation_authority() == get_contract_address(),
                errors::ONLY_REFERENCE,
            );
            self.ia_factory.write(ia_factory);
            self.emit(IAFactorySet { ia_factory });
        }

        fn add_trex_version(ref self: ContractState, version: Version, trex: TREXContracts) {
            self.ownable.assert_only_owner();
            assert(self.reference.read(), errors::ONLY_REFERENCE_ADDS);
            assert(self.contracts.read(version_key(version)).token_implementation == none(), errors::VERSION_EXISTS);
            assert(
                trex.ctr_implementation != none()
                    && trex.ir_implementation != none()
                    && trex.irs_implementation != none()
                    && trex.mc_implementation != none()
                    && trex.tir_implementation != none()
                    && trex.token_implementation != none(),
                errors::ZERO_ADDRESS,
            );
            self.contracts.write(version_key(version), trex);
            self.emit(TREXVersionAdded { version, trex });
        }

        fn add_and_use_trex_version(ref self: ContractState, version: Version, trex: TREXContracts) {
            self.add_trex_version(version, trex);
            self.use_trex_version(version);
        }

        fn use_trex_version(ref self: ContractState, version: Version) {
            self.ownable.assert_only_owner();
            assert(version_key(version) != version_key(self.current_version.read()), errors::VERSION_IN_USE);
            assert(self.contracts.read(version_key(version)).token_implementation != none(), errors::VERSION_UNKNOWN);
            self.current_version.write(version);
            self.emit(VersionUpdated { version });
        }

        fn fetch_version(ref self: ContractState, version: Version) {
            assert(!self.reference.read(), errors::REFERENCE_CANNOT_FETCH);
            assert(self.contracts.read(version_key(version)).token_implementation == none(), errors::VERSION_FETCHED);
            let trex = ITREXImplementationAuthorityDispatcher { contract_address: self.get_reference_contract() }.get_contracts(version);
            self.contracts.write(version_key(version), trex);
            self.emit(TREXVersionFetched { version, trex });
        }

        fn change_implementation_authority(ref self: ContractState, token: ContractAddress, new_implementation_authority: ContractAddress) {
            assert(token != zero(), errors::ZERO_ADDRESS);
            let mut new_ia = new_implementation_authority;
            assert(!(new_ia == zero() && !self.reference.read()), errors::ONLY_REFERENCE_DEPLOYS);
            let t = ITokenDispatcher { contract_address: token };
            let ir = t.identity_registry();
            let mc = t.compliance();
            let ird = IIdentityRegistryDispatcher { contract_address: ir };
            let irs = ird.identity_storage();
            let ctr = ird.topics_registry();
            let tir = ird.issuers_registry();
            let caller = get_caller_address();
            let owner_of = |a: ContractAddress| IOwnableDispatcher { contract_address: a }.owner();
            assert(
                owner_of(token) == caller && owner_of(ir) == caller && owner_of(mc) == caller && owner_of(irs) == caller
                    && owner_of(ctr) == caller && owner_of(tir) == caller,
                errors::NOT_OWNER_OF_ALL,
            );
            if new_ia == zero() {
                new_ia = IIAFactoryDispatcher { contract_address: self.ia_factory.read() }.deploy_ia(token);
            } else {
                let other = ITREXImplementationAuthorityDispatcher { contract_address: new_ia };
                assert(version_key(other.get_current_version()) == version_key(self.current_version.read()), errors::IA_VERSION_MISMATCH);
                assert(!(other.is_reference_contract() && new_ia != self.get_reference_contract()), errors::IA_NOT_REFERENCE);
                assert(
                    IIAFactoryDispatcher { contract_address: self.ia_factory.read() }.deployed_by_factory(new_ia)
                        || new_ia == self.get_reference_contract(),
                    errors::IA_INVALID,
                );
            }
            IProxyDispatcher { contract_address: token }.set_implementation_authority(new_ia);
            IProxyDispatcher { contract_address: ir }.set_implementation_authority(new_ia);
            IProxyDispatcher { contract_address: mc }.set_implementation_authority(new_ia);
            IProxyDispatcher { contract_address: ctr }.set_implementation_authority(new_ia);
            IProxyDispatcher { contract_address: tir }.set_implementation_authority(new_ia);
            let irs_proxy = IProxyDispatcher { contract_address: irs };
            if irs_proxy.get_implementation_authority() == get_contract_address() {
                irs_proxy.set_implementation_authority(new_ia);
            }
            self.emit(ImplementationAuthorityChanged { token, new_implementation_authority: new_ia });
        }

        fn get_current_version(self: @ContractState) -> Version { self.current_version.read() }
        fn get_contracts(self: @ContractState, version: Version) -> TREXContracts { self.contracts.read(version_key(version)) }
        fn get_trex_factory(self: @ContractState) -> ContractAddress { self.trex_factory.read() }
        fn get_token_implementation(self: @ContractState) -> ClassHash { self.contracts.read(version_key(self.current_version.read())).token_implementation }
        fn get_ctr_implementation(self: @ContractState) -> ClassHash { self.contracts.read(version_key(self.current_version.read())).ctr_implementation }
        fn get_ir_implementation(self: @ContractState) -> ClassHash { self.contracts.read(version_key(self.current_version.read())).ir_implementation }
        fn get_irs_implementation(self: @ContractState) -> ClassHash { self.contracts.read(version_key(self.current_version.read())).irs_implementation }
        fn get_tir_implementation(self: @ContractState) -> ClassHash { self.contracts.read(version_key(self.current_version.read())).tir_implementation }
        fn get_mc_implementation(self: @ContractState) -> ClassHash { self.contracts.read(version_key(self.current_version.read())).mc_implementation }
        fn is_reference_contract(self: @ContractState) -> bool { self.reference.read() }

        fn get_reference_contract(self: @ContractState) -> ContractAddress {
            ITREXFactoryDispatcher { contract_address: self.trex_factory.read() }.get_implementation_authority()
        }
    }
}
