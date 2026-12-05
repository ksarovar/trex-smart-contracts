/// Port of `onchainid/factory/IdFactory.sol` (v2.2.1): deterministic identity deployment and wallet linking.
/// Identities are named objects of the factory (seed = "OID"+salt / "Token"+salt), the Aptos analogue of CREATE2.
module trex::id_factory {
    use std::signer;
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::object::{Self, ExtendRef};
    use trex::roles;
    use trex::identity;
    use trex::utils;

    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 1;
    /// already a factory
    const E_ALREADY_FACTORY: u64 = 2;
    /// not a factory
    const E_NOT_FACTORY: u64 = 3;
    /// invalid argument - empty string
    const E_EMPTY_STRING: u64 = 4;
    /// salt already taken
    const E_SALT_TAKEN: u64 = 5;
    /// wallet already linked to an identity
    const E_WALLET_ALREADY_LINKED: u64 = 6;
    /// invalid argument - empty list of keys
    const E_EMPTY_KEYS: u64 = 7;
    /// invalid argument - wallet is also listed in management keys
    const E_WALLET_IN_KEYS: u64 = 8;
    /// only Factory or owner can call
    const E_ONLY_FACTORY_OR_OWNER: u64 = 9;
    /// token already linked to an identity
    const E_TOKEN_ALREADY_LINKED: u64 = 10;
    /// wallet not linked to an identity contract
    const E_WALLET_NOT_LINKED: u64 = 11;
    /// new wallet already linked
    const E_NEW_WALLET_LINKED: u64 = 12;
    /// invalid argument - token address
    const E_TOKEN_ADDRESS: u64 = 13;
    /// max amount of wallets per ID exceeded
    const E_MAX_WALLETS: u64 = 14;
    /// cannot be called on sender address
    const E_UNLINK_SELF: u64 = 15;
    /// only a linked wallet can unlink
    const E_ONLY_LINKED_CAN_UNLINK: u64 = 16;
    /// address is not an IdFactory
    const E_NOT_ID_FACTORY: u64 = 17;

    const MAX_WALLETS: u64 = 101;

    struct IdFactory has key {
        token_factories: Table<address, bool>,
        salt_taken: Table<String, bool>,
        user_identity: Table<address, address>,
        wallets: Table<address, vector<address>>,
        token_identity: Table<address, address>,
        token_address: Table<address, address>,
        extend_ref: ExtendRef,
    }

    #[event]
    struct Deployed has drop, store { factory: address, addr: address }
    #[event]
    struct WalletLinked has drop, store { factory: address, wallet: address, identity: address }
    #[event]
    struct WalletUnlinked has drop, store { factory: address, wallet: address, identity: address }
    #[event]
    struct TokenLinked has drop, store { factory: address, token: address, identity: address }
    #[event]
    struct TokenFactoryAdded has drop, store { factory: address, token_factory: address }
    #[event]
    struct TokenFactoryRemoved has drop, store { factory: address, token_factory: address }

    public fun create_factory(_caller: &signer, owner: address): address {
        let cref = object::create_object(owner);
        init_factory(&cref, owner)
    }

    /// Deterministic deployment: address = `named_address(creator, seed)`. Used by the deploy script.
    public entry fun create_named(caller: &signer, seed: vector<u8>) {
        let cref = object::create_named_object(caller, seed);
        init_factory(&cref, signer::address_of(caller));
    }

    #[view]
    public fun named_address(creator: address, seed: vector<u8>): address {
        object::create_object_address(&creator, seed)
    }

    fun init_factory(cref: &object::ConstructorRef, owner: address): address {
        let s = object::generate_signer(cref);
        roles::init_ownable(&s, owner);
        move_to(&s, IdFactory {
            token_factories: table::new(), salt_taken: table::new(), user_identity: table::new(),
            wallets: table::new(), token_identity: table::new(), token_address: table::new(),
            extend_ref: object::generate_extend_ref(cref),
        });
        signer::address_of(&s)
    }

    public entry fun create(caller: &signer) {
        create_factory(caller, signer::address_of(caller));
    }

    fun assert_factory(factory: address) {
        assert!(exists<IdFactory>(factory), E_NOT_ID_FACTORY);
    }

    public entry fun add_token_factory(caller: &signer, factory: address, token_factory: address) acquires IdFactory {
        roles::assert_owner(caller, factory);
        assert!(token_factory != @0x0, E_ZERO_ADDRESS);
        assert!(!is_token_factory(factory, token_factory), E_ALREADY_FACTORY);
        IdFactory[factory].token_factories.upsert(token_factory, true);
        event::emit(TokenFactoryAdded { factory, token_factory });
    }

    public entry fun remove_token_factory(caller: &signer, factory: address, token_factory: address) acquires IdFactory {
        roles::assert_owner(caller, factory);
        assert!(token_factory != @0x0, E_ZERO_ADDRESS);
        assert!(is_token_factory(factory, token_factory), E_NOT_FACTORY);
        IdFactory[factory].token_factories.upsert(token_factory, false);
        event::emit(TokenFactoryRemoved { factory, token_factory });
    }

    fun deploy_identity(factory: address, salt: String, management_keys: vector<address>): address acquires IdFactory {
        let fs = object::generate_signer_for_extending(&IdFactory[factory].extend_ref);
        let cref = object::create_named_object(&fs, *salt.bytes());
        identity::init_identity(&cref, management_keys);
        let addr = object::address_from_constructor_ref(&cref);
        event::emit(Deployed { factory, addr });
        addr
    }

    /// `createIdentity` (owner): identity whose MANAGEMENT key is `wallet`, linked to `wallet`.
    public fun create_identity_for(caller: &signer, factory: address, wallet: address, salt: String): address acquires IdFactory {
        roles::assert_owner(caller, factory);
        assert!(wallet != @0x0, E_ZERO_ADDRESS);
        assert!(!salt.is_empty(), E_EMPTY_STRING);
        let oid_salt = utils::concat(string::utf8(b"OID"), salt);
        let f = &IdFactory[factory];
        assert!(!f.salt_taken.contains(oid_salt), E_SALT_TAKEN);
        assert!(!f.user_identity.contains(wallet), E_WALLET_ALREADY_LINKED);
        let id = deploy_identity(factory, oid_salt, vector[wallet]);
        link(factory, oid_salt, wallet, id);
        id
    }

    public entry fun create_identity(caller: &signer, factory: address, wallet: address, salt: String) acquires IdFactory {
        create_identity_for(caller, factory, wallet, salt);
    }

    /// `createIdentityWithManagementKeys` (owner): MANAGEMENT keys are `management_keys` (not the wallet).
    public fun create_identity_with_management_keys_for(caller: &signer, factory: address, wallet: address, salt: String, management_keys: vector<address>): address acquires IdFactory {
        roles::assert_owner(caller, factory);
        assert!(wallet != @0x0, E_ZERO_ADDRESS);
        assert!(!salt.is_empty(), E_EMPTY_STRING);
        let oid_salt = utils::concat(string::utf8(b"OID"), salt);
        let f = &IdFactory[factory];
        assert!(!f.salt_taken.contains(oid_salt), E_SALT_TAKEN);
        assert!(!f.user_identity.contains(wallet), E_WALLET_ALREADY_LINKED);
        assert!(!management_keys.is_empty(), E_EMPTY_KEYS);
        assert!(!management_keys.contains(&wallet), E_WALLET_IN_KEYS);
        let id = deploy_identity(factory, oid_salt, management_keys);
        link(factory, oid_salt, wallet, id);
        id
    }

    public entry fun create_identity_with_management_keys(caller: &signer, factory: address, wallet: address, salt: String, management_keys: vector<address>) acquires IdFactory {
        create_identity_with_management_keys_for(caller, factory, wallet, salt, management_keys);
    }

    fun link(factory: address, oid_salt: String, wallet: address, id: address) acquires IdFactory {
        let f = &mut IdFactory[factory];
        f.salt_taken.add(oid_salt, true);
        f.user_identity.add(wallet, id);
        f.wallets.add(id, vector[wallet]);
        event::emit(WalletLinked { factory, wallet, identity: id });
    }

    /// `createTokenIdentity` (a registered token factory or the owner): identity owned by `token_owner`.
    public fun create_token_identity_for(caller: &signer, factory: address, token: address, token_owner: address, salt: String): address acquires IdFactory {
        let sender = signer::address_of(caller);
        assert!(is_token_factory(factory, sender) || roles::is_owner(factory, sender), E_ONLY_FACTORY_OR_OWNER);
        assert!(token != @0x0 && token_owner != @0x0, E_ZERO_ADDRESS);
        assert!(!salt.is_empty(), E_EMPTY_STRING);
        let token_salt = utils::concat(string::utf8(b"Token"), salt);
        let f = &IdFactory[factory];
        assert!(!f.salt_taken.contains(token_salt), E_SALT_TAKEN);
        assert!(!f.token_identity.contains(token), E_TOKEN_ALREADY_LINKED);
        let id = deploy_identity(factory, token_salt, vector[token_owner]);
        let f = &mut IdFactory[factory];
        f.salt_taken.add(token_salt, true);
        f.token_identity.add(token, id);
        f.token_address.add(id, token);
        event::emit(TokenLinked { factory, token, identity: id });
        id
    }

    public entry fun create_token_identity(caller: &signer, factory: address, token: address, token_owner: address, salt: String) acquires IdFactory {
        create_token_identity_for(caller, factory, token, token_owner, salt);
    }

    /// `linkWallet`: a wallet already linked to an identity links another wallet to it.
    public entry fun link_wallet(caller: &signer, factory: address, new_wallet: address) acquires IdFactory {
        assert_factory(factory);
        let sender = signer::address_of(caller);
        assert!(new_wallet != @0x0, E_ZERO_ADDRESS);
        let f = &mut IdFactory[factory];
        assert!(f.user_identity.contains(sender), E_WALLET_NOT_LINKED);
        assert!(!f.user_identity.contains(new_wallet), E_NEW_WALLET_LINKED);
        assert!(!f.token_identity.contains(new_wallet), E_TOKEN_ADDRESS);
        let id = *f.user_identity.borrow(sender);
        assert!(f.wallets.borrow(id).length() < MAX_WALLETS, E_MAX_WALLETS);
        f.user_identity.add(new_wallet, id);
        f.wallets.borrow_mut(id).push_back(new_wallet);
        event::emit(WalletLinked { factory, wallet: new_wallet, identity: id });
    }

    /// `unlinkWallet`: a linked wallet unlinks another wallet of the same identity.
    public entry fun unlink_wallet(caller: &signer, factory: address, old_wallet: address) acquires IdFactory {
        assert_factory(factory);
        let sender = signer::address_of(caller);
        assert!(old_wallet != @0x0, E_ZERO_ADDRESS);
        assert!(old_wallet != sender, E_UNLINK_SELF);
        let f = &mut IdFactory[factory];
        let sender_id = if (f.user_identity.contains(sender)) *f.user_identity.borrow(sender) else @0x0;
        let old_id = if (f.user_identity.contains(old_wallet)) *f.user_identity.borrow(old_wallet) else @0x0;
        assert!(sender_id == old_id, E_ONLY_LINKED_CAN_UNLINK);
        f.user_identity.remove(old_wallet);
        let list = f.wallets.borrow_mut(old_id);
        let (found, i) = list.index_of(&old_wallet);
        if (found) { list.swap_remove(i); };
        event::emit(WalletUnlinked { factory, wallet: old_wallet, identity: old_id });
    }

    #[view]
    /// Token identity if `wallet` is a token, else the identity linked to the wallet (or @0x0).
    public fun get_identity(factory: address, wallet: address): address acquires IdFactory {
        let f = &IdFactory[factory];
        if (f.token_identity.contains(wallet)) return *f.token_identity.borrow(wallet);
        if (f.user_identity.contains(wallet)) *f.user_identity.borrow(wallet) else @0x0
    }

    #[view]
    public fun is_salt_taken(factory: address, salt: String): bool acquires IdFactory {
        IdFactory[factory].salt_taken.contains(salt)
    }

    #[view]
    public fun get_wallets(factory: address, identity_address: address): vector<address> acquires IdFactory {
        let f = &IdFactory[factory];
        if (f.wallets.contains(identity_address)) *f.wallets.borrow(identity_address) else vector[]
    }

    #[view]
    public fun get_token(factory: address, identity_address: address): address acquires IdFactory {
        let f = &IdFactory[factory];
        if (f.token_address.contains(identity_address)) *f.token_address.borrow(identity_address) else @0x0
    }

    #[view]
    public fun is_token_factory(factory: address, token_factory: address): bool acquires IdFactory {
        assert_factory(factory);
        let t = &IdFactory[factory].token_factories;
        t.contains(token_factory) && *t.borrow(token_factory)
    }

    #[view]
    /// Deterministic identity address for a salt (like predicting a CREATE2 address).
    public fun predict_identity_address(factory: address, salt: String): address {
        object::create_object_address(&factory, *utils::concat(string::utf8(b"OID"), salt).bytes())
    }
}
