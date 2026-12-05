//! ONCHAINID `IdFactory` (factory/IdFactory.sol): deterministic identity deployment (deploy_syscall with a salt,
//! the analogue of CREATE2) and wallet linking. Identities use the class of the ONCHAINID ImplementationAuthority.

#[starknet::contract]
pub mod IdFactory {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, MutableVecTrait, StorageMapReadAccess, StorageMapWriteAccess, StoragePathEntry, StoragePointerReadAccess, StoragePointerWriteAccess, Vec, VecTrait};
    use starknet::syscalls::deploy_syscall;
    use starknet::{ContractAddress, SyscallResultTrait, get_caller_address, get_contract_address};
    use crate::errors;
    use crate::interfaces::{IERC734Dispatcher, IERC734DispatcherTrait, IIdFactory, IOIDImplementationAuthorityDispatcher, IOIDImplementationAuthorityDispatcherTrait};
    use crate::onchainid::identity_component::MANAGEMENT;
    use crate::utils::{contract_key, hash_bytes, zero};

    const MAX_WALLETS: u64 = 101;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        implementation_authority: ContractAddress,
        token_factories: Map<ContractAddress, bool>,
        salt_taken: Map<felt252, bool>,
        user_identity: Map<ContractAddress, ContractAddress>,
        wallets: Map<ContractAddress, Vec<ContractAddress>>,
        token_identity: Map<ContractAddress, ContractAddress>,
        token_address: Map<ContractAddress, ContractAddress>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        Deployed: Deployed,
        WalletLinked: WalletLinked,
        WalletUnlinked: WalletUnlinked,
        TokenLinked: TokenLinked,
        TokenFactoryAdded: TokenFactoryAdded,
        TokenFactoryRemoved: TokenFactoryRemoved,
    }

    #[derive(Drop, starknet::Event)]
    struct Deployed { #[key] addr: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct WalletLinked { #[key] wallet: ContractAddress, #[key] identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct WalletUnlinked { #[key] wallet: ContractAddress, #[key] identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct TokenLinked { #[key] token: ContractAddress, #[key] identity: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct TokenFactoryAdded { #[key] factory: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct TokenFactoryRemoved { #[key] factory: ContractAddress }

    #[constructor]
    fn constructor(ref self: ContractState, implementation_authority: ContractAddress, owner: ContractAddress) {
        assert(implementation_authority != zero(), errors::ZERO_ADDRESS);
        self.ownable.initializer(owner);
        self.implementation_authority.write(implementation_authority);
    }

    #[generate_trait]
    impl Internal of InternalTrait {
        fn deploy_identity(ref self: ContractState, salt: @ByteArray, initial_key: ContractAddress) -> ContractAddress {
            let class_hash = IOIDImplementationAuthorityDispatcher { contract_address: self.implementation_authority.read() }.get_implementation();
            let mut calldata: Array<felt252> = array![];
            initial_key.serialize(ref calldata);
            false.serialize(ref calldata);
            self.implementation_authority.read().serialize(ref calldata);
            let (addr, _) = deploy_syscall(class_hash, hash_bytes(salt), calldata.span(), false).unwrap_syscall();
            self.emit(Deployed { addr });
            addr
        }

        fn prefixed(prefix: ByteArray, salt: @ByteArray) -> ByteArray {
            let mut s = prefix;
            s.append(salt);
            s
        }

        fn link(ref self: ContractState, oid_salt: @ByteArray, wallet: ContractAddress, identity: ContractAddress) {
            self.salt_taken.write(hash_bytes(oid_salt), true);
            self.user_identity.write(wallet, identity);
            self.wallets.entry(identity).push(wallet);
            self.emit(WalletLinked { wallet, identity });
        }
    }

    #[abi(embed_v0)]
    impl IdFactoryImpl of IIdFactory<ContractState> {
        fn create_identity(ref self: ContractState, wallet: ContractAddress, salt: ByteArray) -> ContractAddress {
            self.ownable.assert_only_owner();
            assert(wallet != zero(), errors::ZERO_ADDRESS);
            assert(salt.len() != 0, errors::EMPTY_STRING);
            let oid_salt = Internal::prefixed("OID", @salt);
            assert(!self.salt_taken.read(hash_bytes(@oid_salt)), errors::SALT_TAKEN);
            assert(self.user_identity.read(wallet) == zero(), errors::WALLET_LINKED);
            let identity = self.deploy_identity(@oid_salt, wallet);
            self.link(@oid_salt, wallet, identity);
            identity
        }

        fn create_identity_with_management_keys(ref self: ContractState, wallet: ContractAddress, salt: ByteArray, management_keys: Array<u256>) -> ContractAddress {
            self.ownable.assert_only_owner();
            assert(wallet != zero(), errors::ZERO_ADDRESS);
            assert(salt.len() != 0, errors::EMPTY_STRING);
            let oid_salt = Internal::prefixed("OID", @salt);
            assert(!self.salt_taken.read(hash_bytes(@oid_salt)), errors::SALT_TAKEN);
            assert(self.user_identity.read(wallet) == zero(), errors::WALLET_LINKED);
            assert(management_keys.len() > 0, errors::EMPTY_KEYS);
            // deployed with the factory as manager, keys added, factory key removed (as in Solidity)
            let identity = self.deploy_identity(@oid_salt, get_contract_address());
            let id = IERC734Dispatcher { contract_address: identity };
            let wallet_key = contract_key(wallet);
            for k in management_keys.span() {
                assert(*k != wallet_key, errors::WALLET_IN_KEYS);
                id.add_key(*k, MANAGEMENT, 1);
            }
            id.remove_key(contract_key(get_contract_address()), MANAGEMENT);
            self.link(@oid_salt, wallet, identity);
            identity
        }

        fn create_token_identity(ref self: ContractState, token: ContractAddress, token_owner: ContractAddress, salt: ByteArray) -> ContractAddress {
            let caller = get_caller_address();
            assert(self.token_factories.read(caller) || caller == self.ownable.owner(), errors::ONLY_FACTORY_OR_OWNER);
            assert(token != zero(), errors::ZERO_ADDRESS);
            assert(token_owner != zero(), errors::ZERO_ADDRESS);
            assert(salt.len() != 0, errors::EMPTY_STRING);
            let token_salt = Internal::prefixed("Token", @salt);
            assert(!self.salt_taken.read(hash_bytes(@token_salt)), errors::SALT_TAKEN);
            assert(self.token_identity.read(token) == zero(), errors::TOKEN_LINKED);
            let identity = self.deploy_identity(@token_salt, token_owner);
            self.salt_taken.write(hash_bytes(@token_salt), true);
            self.token_identity.write(token, identity);
            self.token_address.write(identity, token);
            self.emit(TokenLinked { token, identity });
            identity
        }

        fn link_wallet(ref self: ContractState, new_wallet: ContractAddress) {
            let caller = get_caller_address();
            assert(new_wallet != zero(), errors::ZERO_ADDRESS);
            let identity = self.user_identity.read(caller);
            assert(identity != zero(), errors::WALLET_NOT_LINKED);
            assert(self.user_identity.read(new_wallet) == zero(), errors::NEW_WALLET_LINKED);
            assert(self.token_identity.read(new_wallet) == zero(), errors::TOKEN_ADDRESS);
            assert(self.wallets.entry(identity).len() < MAX_WALLETS, errors::MAX_WALLETS);
            self.user_identity.write(new_wallet, identity);
            self.wallets.entry(identity).push(new_wallet);
            self.emit(WalletLinked { wallet: new_wallet, identity });
        }

        fn unlink_wallet(ref self: ContractState, old_wallet: ContractAddress) {
            let caller = get_caller_address();
            assert(old_wallet != zero(), errors::ZERO_ADDRESS);
            assert(old_wallet != caller, errors::UNLINK_SELF);
            assert(self.user_identity.read(caller) == self.user_identity.read(old_wallet), errors::ONLY_LINKED_UNLINK);
            let identity = self.user_identity.read(old_wallet);
            self.user_identity.write(old_wallet, zero());
            let list = self.wallets.entry(identity);
            let len = list.len();
            for i in 0..len {
                if list.at(i).read() == old_wallet {
                    list.at(i).write(list.at(len - 1).read());
                    let _ = list.pop();
                    break;
                }
            }
            self.emit(WalletUnlinked { wallet: old_wallet, identity });
        }

        fn add_token_factory(ref self: ContractState, factory: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(factory != zero(), errors::ZERO_ADDRESS);
            assert(!self.token_factories.read(factory), errors::ALREADY_FACTORY);
            self.token_factories.write(factory, true);
            self.emit(TokenFactoryAdded { factory });
        }

        fn remove_token_factory(ref self: ContractState, factory: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(factory != zero(), errors::ZERO_ADDRESS);
            assert(self.token_factories.read(factory), errors::NOT_FACTORY);
            self.token_factories.write(factory, false);
            self.emit(TokenFactoryRemoved { factory });
        }

        fn get_identity(self: @ContractState, wallet: ContractAddress) -> ContractAddress {
            let t = self.token_identity.read(wallet);
            if t != zero() { t } else { self.user_identity.read(wallet) }
        }

        fn get_wallets(self: @ContractState, identity: ContractAddress) -> Array<ContractAddress> {
            let list = self.wallets.entry(identity);
            let mut out = array![];
            for i in 0..list.len() {
                out.append(list.at(i).read());
            }
            out
        }

        fn get_token(self: @ContractState, identity: ContractAddress) -> ContractAddress {
            self.token_address.read(identity)
        }

        fn is_token_factory(self: @ContractState, factory: ContractAddress) -> bool {
            self.token_factories.read(factory)
        }

        fn is_salt_taken(self: @ContractState, salt: ByteArray) -> bool {
            self.salt_taken.read(hash_bytes(@salt))
        }

        fn implementation_authority(self: @ContractState) -> ContractAddress {
            self.implementation_authority.read()
        }
    }
}
