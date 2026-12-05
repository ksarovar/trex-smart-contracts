/// Port of `token/Token.sol` (T-REX / ERC-3643 v4.1.3) on the Aptos Fungible Asset standard.
///
/// * The token is an FA `Metadata` object; balances live in primary fungible stores.
/// * Mint / burn / forced transfers / freezing use the FA `MintRef` / `BurnRef` / `TransferRef`.
/// * Dispatchable withdraw / deposit hooks make ordinary wallet transfers
///   (`0x1::primary_fungible_store::transfer`) go through the same checks as `transfer`:
///   paused, frozen wallet, partial freeze, receiver verified, compliance.
/// * The token object is an agent of its Identity Registry (recovery) and the bound token of its
///   compliance; it signs those calls with its own object signer (ExtendRef).
module trex::token {
    use std::option::{Self, Option};
    use std::signer;
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::function_info;
    use aptos_framework::dispatchable_fungible_asset;
    use aptos_framework::fungible_asset::{Self, Metadata, MintRef, TransferRef, BurnRef, MutateMetadataRef, FungibleAsset, FungibleStore};
    use aptos_framework::object::{Self, ConstructorRef, ExtendRef, Object};
    use aptos_framework::primary_fungible_store;
    use trex::roles;
    use trex::identity;
    use trex::identity_registry as ir;
    use trex::modular_compliance as mc;
    use trex::compliance_ctx as cx;

    // ------------------------------------------------------------------ errors (Solidity revert strings)

    /// Pausable: paused
    const E_PAUSED: u64 = 1;
    /// Pausable: not paused
    const E_NOT_PAUSED: u64 = 2;
    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 3;
    /// invalid argument - empty string
    const E_EMPTY_STRING: u64 = 4;
    /// decimals between 0 and 18
    const E_DECIMALS: u64 = 5;
    /// wallet is frozen
    const E_WALLET_FROZEN: u64 = 6;
    /// Insufficient Balance
    const E_INSUFFICIENT_BALANCE: u64 = 7;
    /// Transfer not possible
    const E_TRANSFER_NOT_POSSIBLE: u64 = 8;
    /// sender balance too low
    const E_SENDER_BALANCE_TOO_LOW: u64 = 9;
    /// Identity is not verified.
    const E_NOT_VERIFIED: u64 = 10;
    /// Compliance not followed
    const E_COMPLIANCE_NOT_FOLLOWED: u64 = 11;
    /// cannot burn more than balance
    const E_BURN_EXCEEDS_BALANCE: u64 = 12;
    /// Amount exceeds available balance
    const E_FREEZE_EXCEEDS_BALANCE: u64 = 13;
    /// Amount should be less than or equal to frozen tokens
    const E_UNFREEZE_EXCEEDS_FROZEN: u64 = 14;
    /// no tokens to recover
    const E_NO_TOKENS_TO_RECOVER: u64 = 15;
    /// Recovery not possible
    const E_RECOVERY_NOT_POSSIBLE: u64 = 16;
    /// transferFrom above allowance (Solidity: arithmetic panic 0x11)
    const E_INSUFFICIENT_ALLOWANCE: u64 = 17;
    /// decreaseAllowance below zero (Solidity: arithmetic panic 0x11)
    const E_ALLOWANCE_BELOW_ZERO: u64 = 18;
    /// ERC20: approve to the zero address
    const E_APPROVE_TO_ZERO: u64 = 19;
    /// batch arrays of different length (Solidity: array out-of-bounds panic 0x32)
    const E_LENGTH_MISMATCH: u64 = 20;
    /// address is not a T-REX token
    const E_NOT_TOKEN: u64 = 21;
    /// direct deposits are not allowed: tokens can only arrive through a checked transfer
    const E_DIRECT_DEPOSIT: u64 = 22;
    /// a wallet transfer is already in progress in this transaction
    const E_TRANSFER_IN_PROGRESS: u64 = 23;
    /// zero amount (Solidity: rejected by the compliance hooks)
    const E_ZERO_AMOUNT: u64 = 24;

    const VERSION: vector<u8> = b"4.1.3";
    const MAX_DECIMALS: u8 = 18;

    // ------------------------------------------------------------------ state

    struct AllowanceKey has copy, drop, store { owner: address, spender: address }

    struct PendingTransfer has copy, drop, store { from: address, amount: u64 }

    struct TokenRefs has key {
        mint_ref: MintRef,
        transfer_ref: TransferRef,
        burn_ref: BurnRef,
        mutate_ref: MutateMetadataRef,
        extend_ref: ExtendRef,
    }

    struct TokenState has key {
        identity_registry: address,
        compliance: address,
        onchain_id: address,
        paused: bool,
        frozen_tokens: Table<address, u64>,
        allowances: Table<AllowanceKey, u64>,
        pending: Option<PendingTransfer>,
    }

    // ------------------------------------------------------------------ events (IToken / IERC20)

    #[event]
    struct Transfer has drop, store { token: address, from: address, to: address, amount: u64 }
    #[event]
    struct Approval has drop, store { token: address, owner: address, spender: address, amount: u64 }
    #[event]
    struct UpdatedTokenInformation has drop, store { token: address, name: String, symbol: String, decimals: u8, version: String, onchain_id: address }
    #[event]
    struct IdentityRegistryAdded has drop, store { token: address, identity_registry: address }
    #[event]
    struct ComplianceAdded has drop, store { token: address, compliance: address }
    #[event]
    struct RecoverySuccess has drop, store { token: address, lost_wallet: address, new_wallet: address, investor_onchain_id: address }
    #[event]
    struct AddressFrozen has drop, store { token: address, user_address: address, is_frozen: bool, owner: address }
    #[event]
    struct TokensFrozen has drop, store { token: address, user_address: address, amount: u64 }
    #[event]
    struct TokensUnfrozen has drop, store { token: address, user_address: address, amount: u64 }
    #[event]
    struct Paused has drop, store { token: address, user_address: address }
    #[event]
    struct Unpaused has drop, store { token: address, user_address: address }

    // ------------------------------------------------------------------ creation (TokenProxy + init)

    /// Create a token owned by `owner`. The token starts PAUSED (Token.init).
    public fun create_token(
        _caller: &signer, owner: address, identity_registry: address, compliance: address,
        name: String, symbol: String, decimals: u8, onchain_id: address,
    ): address acquires TokenState, TokenRefs {
        let cref = object::create_sticky_object(owner);
        init_token(&cref, owner, identity_registry, compliance, name, symbol, decimals, onchain_id)
    }

    public entry fun create(
        caller: &signer, identity_registry: address, compliance: address,
        name: String, symbol: String, decimals: u8, onchain_id: address,
    ) acquires TokenState, TokenRefs {
        create_token(caller, signer::address_of(caller), identity_registry, compliance, name, symbol, decimals, onchain_id);
    }

    /// Initialise a token on a fresh non-deletable object (used by `create_token` and the TREXFactory).
    public(package) fun init_token(
        cref: &ConstructorRef, owner: address, identity_registry: address, compliance: address,
        name: String, symbol: String, decimals: u8, onchain_id: address,
    ): address acquires TokenState, TokenRefs {
        assert!(identity_registry != @0x0 && compliance != @0x0, E_ZERO_ADDRESS);
        assert!(!name.is_empty() && !symbol.is_empty(), E_EMPTY_STRING);
        assert!(decimals <= MAX_DECIMALS, E_DECIMALS);
        primary_fungible_store::create_primary_store_enabled_fungible_asset(
            cref, option::none(), name, symbol, decimals, string::utf8(b""), string::utf8(b""),
        );
        let withdraw = function_info::new_function_info_from_address(@trex, string::utf8(b"token"), string::utf8(b"withdraw_hook"));
        let deposit = function_info::new_function_info_from_address(@trex, string::utf8(b"token"), string::utf8(b"deposit_hook"));
        dispatchable_fungible_asset::register_dispatch_functions(cref, option::some(withdraw), option::some(deposit), option::none());

        let s = object::generate_signer(cref);
        let token = signer::address_of(&s);
        roles::init_ownable(&s, owner);
        roles::init_agent_role(&s);
        move_to(&s, TokenRefs {
            mint_ref: fungible_asset::generate_mint_ref(cref),
            transfer_ref: fungible_asset::generate_transfer_ref(cref),
            burn_ref: fungible_asset::generate_burn_ref(cref),
            mutate_ref: fungible_asset::generate_mutate_metadata_ref(cref),
            extend_ref: object::generate_extend_ref(cref),
        });
        move_to(&s, TokenState {
            identity_registry: @0x0,
            compliance: @0x0,
            onchain_id,
            paused: true,
            frozen_tokens: table::new(),
            allowances: table::new(),
            pending: option::none(),
        });
        set_identity_registry_internal(token, identity_registry);
        set_compliance_internal(token, compliance);
        emit_token_information(token);
        token
    }

    // ------------------------------------------------------------------ internal helpers

    fun assert_token(token: address) {
        assert!(exists<TokenState>(token), E_NOT_TOKEN);
    }

    fun metadata(token: address): Object<Metadata> {
        object::address_to_object<Metadata>(token)
    }

    fun token_signer(token: address): signer acquires TokenRefs {
        object::generate_signer_for_extending(&TokenRefs[token].extend_ref)
    }

    fun frozen_of(token: address, user: address): u64 acquires TokenState {
        let t = &TokenState[token].frozen_tokens;
        if (t.contains(user)) *t.borrow(user) else 0
    }

    fun set_frozen_of(token: address, user: address, amount: u64) acquires TokenState {
        TokenState[token].frozen_tokens.upsert(user, amount);
    }

    fun free_balance(token: address, user: address): u64 acquires TokenState {
        let bal = balance_of(token, user);
        let frozen = frozen_of(token, user);
        if (frozen >= bal) 0 else bal - frozen
    }

    fun supply_u64(token: address): u64 {
        let s = fungible_asset::supply(metadata(token));
        if (s.is_some()) (s.destroy_some() as u64) else 0
    }

    /// Build the compliance context. `from_balance_adjust` is added back to `from`'s balance for checks
    /// made after a wallet withdraw already happened (deposit hook).
    fun build_ctx(token: address, kind: u8, from: address, to: address, amount: u64, from_balance_adjust: u64): cx::TransferCtx acquires TokenState {
        let st = &TokenState[token];
        let reg = st.identity_registry;
        let from_identity = if (from == @0x0) @0x0 else ir::identity(reg, from);
        let to_identity = if (to == @0x0) @0x0 else ir::identity(reg, to);
        let from_country = if (from == @0x0) 0 else ir::investor_country(reg, from);
        let to_country = if (to == @0x0) 0 else ir::investor_country(reg, to);
        cx::new_transfer_ctx(
            token, st.compliance, kind, from, to, amount,
            from_identity, to_identity, from_country, to_country,
            balance_of(token, from) + from_balance_adjust, balance_of(token, to), supply_u64(token),
            from != @0x0 && mc::is_token_agent(st.compliance, from),
        )
    }

    fun is_verified_receiver(token: address, to: address): bool acquires TokenState {
        to != @0x0 && ir::is_verified(TokenState[token].identity_registry, to)
    }

    fun compliance_allows(token: address, kind: u8, from: address, to: address, amount: u64, adjust: u64): bool acquires TokenState {
        let ctx = build_ctx(token, kind, from, to, amount, adjust);
        mc::can_transfer(TokenState[token].compliance, ctx)
    }

    fun notify_transferred(token: address, from: address, to: address, amount: u64) acquires TokenState, TokenRefs {
        let ctx = build_ctx(token, cx::kind_transfer(), from, to, amount, 0);
        mc::transferred(&token_signer(token), TokenState[token].compliance, ctx);
    }

    fun emit_token_information(token: address) acquires TokenState {
        let m = metadata(token);
        event::emit(UpdatedTokenInformation {
            token, name: fungible_asset::name(m), symbol: fungible_asset::symbol(m), decimals: fungible_asset::decimals(m),
            version: string::utf8(VERSION), onchain_id: TokenState[token].onchain_id,
        });
    }

    // ------------------------------------------------------------------ ERC-20 allowances

    public entry fun approve(owner: &signer, token: address, spender: address, amount: u64) acquires TokenState {
        assert_token(token);
        approve_internal(token, signer::address_of(owner), spender, amount);
    }

    public entry fun increase_allowance(owner: &signer, token: address, spender: address, added_value: u64) acquires TokenState {
        assert_token(token);
        let o = signer::address_of(owner);
        approve_internal(token, o, spender, allowance(token, o, spender) + added_value);
    }

    public entry fun decrease_allowance(owner: &signer, token: address, spender: address, subtracted_value: u64) acquires TokenState {
        assert_token(token);
        let o = signer::address_of(owner);
        let current = allowance(token, o, spender);
        assert!(current >= subtracted_value, E_ALLOWANCE_BELOW_ZERO);
        approve_internal(token, o, spender, current - subtracted_value);
    }

    fun approve_internal(token: address, owner: address, spender: address, amount: u64) acquires TokenState {
        assert!(owner != @0x0, E_ZERO_ADDRESS);
        assert!(spender != @0x0, E_APPROVE_TO_ZERO);
        TokenState[token].allowances.upsert(AllowanceKey { owner, spender }, amount);
        event::emit(Approval { token, owner, spender, amount });
    }

    // ------------------------------------------------------------------ owner: token information & wiring

    public entry fun set_name(caller: &signer, token: address, name: String) acquires TokenState, TokenRefs {
        roles::assert_owner(caller, token);
        assert!(!name.is_empty(), E_EMPTY_STRING);
        fungible_asset::mutate_metadata(&TokenRefs[token].mutate_ref, option::some(name), option::none(), option::none(), option::none(), option::none());
        emit_token_information(token);
    }

    public entry fun set_symbol(caller: &signer, token: address, symbol: String) acquires TokenState, TokenRefs {
        roles::assert_owner(caller, token);
        assert!(!symbol.is_empty(), E_EMPTY_STRING);
        fungible_asset::mutate_metadata(&TokenRefs[token].mutate_ref, option::none(), option::some(symbol), option::none(), option::none(), option::none());
        emit_token_information(token);
    }

    public entry fun set_onchain_id(caller: &signer, token: address, onchain_id: address) acquires TokenState {
        roles::assert_owner(caller, token);
        TokenState[token].onchain_id = onchain_id;
        emit_token_information(token);
    }

    public entry fun set_identity_registry(caller: &signer, token: address, identity_registry: address) acquires TokenState {
        roles::assert_owner(caller, token);
        set_identity_registry_internal(token, identity_registry);
    }

    fun set_identity_registry_internal(token: address, identity_registry: address) acquires TokenState {
        TokenState[token].identity_registry = identity_registry;
        event::emit(IdentityRegistryAdded { token, identity_registry });
    }

    /// `setCompliance`: unbinds the current compliance (if any) and binds the new one.
    public entry fun set_compliance(caller: &signer, token: address, compliance: address) acquires TokenState, TokenRefs {
        roles::assert_owner(caller, token);
        set_compliance_internal(token, compliance);
    }

    fun set_compliance_internal(token: address, compliance: address) acquires TokenState, TokenRefs {
        let s = token_signer(token);
        let current = TokenState[token].compliance;
        if (current != @0x0) {
            mc::unbind_token(&s, current, token);
        };
        TokenState[token].compliance = compliance;
        mc::bind_token(&s, compliance, token);
        event::emit(ComplianceAdded { token, compliance });
    }

    // ------------------------------------------------------------------ agent: pause

    public entry fun pause(caller: &signer, token: address) acquires TokenState {
        roles::assert_agent(caller, token);
        let st = &mut TokenState[token];
        assert!(!st.paused, E_PAUSED);
        st.paused = true;
        event::emit(Paused { token, user_address: signer::address_of(caller) });
    }

    public entry fun unpause(caller: &signer, token: address) acquires TokenState {
        roles::assert_agent(caller, token);
        let st = &mut TokenState[token];
        assert!(st.paused, E_NOT_PAUSED);
        st.paused = false;
        event::emit(Unpaused { token, user_address: signer::address_of(caller) });
    }

    // ------------------------------------------------------------------ investor transfers

    /// ERC-20 `transfer` with ERC-3643 checks.
    public entry fun transfer(sender: &signer, token: address, to: address, amount: u64) acquires TokenState, TokenRefs {
        assert_token(token);
        transfer_internal(token, signer::address_of(sender), to, amount, option::none());
    }

    public entry fun batch_transfer(sender: &signer, token: address, to_list: vector<address>, amounts: vector<u64>) acquires TokenState, TokenRefs {
        assert!(to_list.length() == amounts.length(), E_LENGTH_MISMATCH);
        for (i in 0..to_list.length()) {
            transfer(sender, token, to_list[i], amounts[i]);
        }
    }

    /// ERC-20 `transferFrom` with ERC-3643 checks. The spender does not need to be verified.
    public entry fun transfer_from(spender: &signer, token: address, from: address, to: address, amount: u64) acquires TokenState, TokenRefs {
        assert_token(token);
        transfer_internal(token, from, to, amount, option::some(signer::address_of(spender)));
    }

    fun transfer_internal(token: address, from: address, to: address, amount: u64, spender: Option<address>) acquires TokenState, TokenRefs {
        assert!(!TokenState[token].paused, E_PAUSED);
        assert!(!is_frozen(token, to) && !is_frozen(token, from), E_WALLET_FROZEN);
        assert!(amount <= free_balance(token, from), E_INSUFFICIENT_BALANCE);
        assert!(
            is_verified_receiver(token, to) && compliance_allows(token, cx::kind_transfer(), from, to, amount, 0),
            E_TRANSFER_NOT_POSSIBLE,
        );
        if (spender.is_some()) {
            let key = AllowanceKey { owner: from, spender: spender.destroy_some() };
            let allowances = &mut TokenState[token].allowances;
            let current = if (allowances.contains(key)) *allowances.borrow(key) else 0;
            assert!(current >= amount, E_INSUFFICIENT_ALLOWANCE);
            allowances.upsert(key, current - amount);
            event::emit(Approval { token, owner: from, spender: key.spender, amount: current - amount });
        };
        primary_fungible_store::transfer_with_ref(&TokenRefs[token].transfer_ref, from, to, amount);
        notify_transferred(token, from, to, amount);
        event::emit(Transfer { token, from, to, amount });
    }

    // ------------------------------------------------------------------ agent: supply & forced transfers

    public entry fun mint(caller: &signer, token: address, to: address, amount: u64) acquires TokenState, TokenRefs {
        roles::assert_agent(caller, token);
        assert!(amount > 0, E_ZERO_AMOUNT);
        assert!(is_verified_receiver(token, to), E_NOT_VERIFIED);
        assert!(compliance_allows(token, cx::kind_mint(), @0x0, to, amount, 0), E_COMPLIANCE_NOT_FOLLOWED);
        let refs = &TokenRefs[token];
        let store = primary_fungible_store::ensure_primary_store_exists(to, metadata(token));
        fungible_asset::deposit_with_ref(&refs.transfer_ref, store, fungible_asset::mint(&refs.mint_ref, amount));
        let ctx = build_ctx(token, cx::kind_mint(), @0x0, to, amount, 0);
        mc::created(&token_signer(token), TokenState[token].compliance, ctx);
        event::emit(Transfer { token, from: @0x0, to, amount });
    }

    public entry fun batch_mint(caller: &signer, token: address, to_list: vector<address>, amounts: vector<u64>) acquires TokenState, TokenRefs {
        assert!(to_list.length() == amounts.length(), E_LENGTH_MISMATCH);
        for (i in 0..to_list.length()) {
            mint(caller, token, to_list[i], amounts[i]);
        }
    }

    public entry fun burn(caller: &signer, token: address, user_address: address, amount: u64) acquires TokenState, TokenRefs {
        roles::assert_agent(caller, token);
        assert!(user_address != @0x0, E_ZERO_ADDRESS);
        assert!(amount > 0, E_ZERO_AMOUNT);
        let bal = balance_of(token, user_address);
        assert!(bal >= amount, E_BURN_EXCEEDS_BALANCE);
        unfreeze_shortfall(token, user_address, amount);
        let store = primary_fungible_store::primary_store(user_address, metadata(token));
        fungible_asset::burn_from(&TokenRefs[token].burn_ref, store, amount);
        let ctx = build_ctx(token, cx::kind_burn(), user_address, @0x0, amount, 0);
        mc::destroyed(&token_signer(token), TokenState[token].compliance, ctx);
        event::emit(Transfer { token, from: user_address, to: @0x0, amount });
    }

    public entry fun batch_burn(caller: &signer, token: address, user_addresses: vector<address>, amounts: vector<u64>) acquires TokenState, TokenRefs {
        assert!(user_addresses.length() == amounts.length(), E_LENGTH_MISMATCH);
        for (i in 0..user_addresses.length()) {
            burn(caller, token, user_addresses[i], amounts[i]);
        }
    }

    /// If `amount` exceeds the free balance, unfreeze the shortfall (TokensUnfrozen).
    fun unfreeze_shortfall(token: address, user: address, amount: u64) acquires TokenState {
        let free = free_balance(token, user);
        if (amount > free) {
            let to_unfreeze = amount - free;
            set_frozen_of(token, user, frozen_of(token, user) - to_unfreeze);
            event::emit(TokensUnfrozen { token, user_address: user, amount: to_unfreeze });
        }
    }

    /// `forcedTransfer`: agent moves tokens without the holder's consent (ignores pause, frozen wallets
    /// and compliance checks; the receiver must still be verified).
    public entry fun forced_transfer(caller: &signer, token: address, from: address, to: address, amount: u64) acquires TokenState, TokenRefs {
        roles::assert_agent(caller, token);
        forced_transfer_internal(token, from, to, amount);
    }

    fun forced_transfer_internal(token: address, from: address, to: address, amount: u64) acquires TokenState, TokenRefs {
        assert!(balance_of(token, from) >= amount, E_SENDER_BALANCE_TOO_LOW);
        unfreeze_shortfall(token, from, amount);
        assert!(is_verified_receiver(token, to), E_TRANSFER_NOT_POSSIBLE);
        primary_fungible_store::transfer_with_ref(&TokenRefs[token].transfer_ref, from, to, amount);
        notify_transferred(token, from, to, amount);
        event::emit(Transfer { token, from, to, amount });
    }

    public entry fun batch_forced_transfer(caller: &signer, token: address, from_list: vector<address>, to_list: vector<address>, amounts: vector<u64>)
    acquires TokenState, TokenRefs {
        let n = from_list.length();
        assert!(to_list.length() == n && amounts.length() == n, E_LENGTH_MISMATCH);
        for (i in 0..n) {
            forced_transfer(caller, token, from_list[i], to_list[i], amounts[i]);
        }
    }

    // ------------------------------------------------------------------ agent: freezing

    public entry fun set_address_frozen(caller: &signer, token: address, user_address: address, freeze: bool) acquires TokenRefs {
        roles::assert_agent(caller, token);
        set_address_frozen_internal(token, user_address, freeze, signer::address_of(caller));
    }

    fun set_address_frozen_internal(token: address, user_address: address, freeze: bool, by: address) acquires TokenRefs {
        let store = primary_fungible_store::ensure_primary_store_exists(user_address, metadata(token));
        fungible_asset::set_frozen_flag(&TokenRefs[token].transfer_ref, store, freeze);
        event::emit(AddressFrozen { token, user_address, is_frozen: freeze, owner: by });
    }

    public entry fun batch_set_address_frozen(caller: &signer, token: address, user_addresses: vector<address>, freeze: vector<bool>) acquires TokenRefs {
        assert!(user_addresses.length() == freeze.length(), E_LENGTH_MISMATCH);
        for (i in 0..user_addresses.length()) {
            set_address_frozen(caller, token, user_addresses[i], freeze[i]);
        }
    }

    public entry fun freeze_partial_tokens(caller: &signer, token: address, user_address: address, amount: u64) acquires TokenState {
        roles::assert_agent(caller, token);
        freeze_partial_internal(token, user_address, amount);
    }

    fun freeze_partial_internal(token: address, user_address: address, amount: u64) acquires TokenState {
        let frozen = frozen_of(token, user_address);
        assert!(balance_of(token, user_address) >= frozen + amount, E_FREEZE_EXCEEDS_BALANCE);
        set_frozen_of(token, user_address, frozen + amount);
        event::emit(TokensFrozen { token, user_address, amount });
    }

    public entry fun unfreeze_partial_tokens(caller: &signer, token: address, user_address: address, amount: u64) acquires TokenState {
        roles::assert_agent(caller, token);
        let frozen = frozen_of(token, user_address);
        assert!(frozen >= amount, E_UNFREEZE_EXCEEDS_FROZEN);
        set_frozen_of(token, user_address, frozen - amount);
        event::emit(TokensUnfrozen { token, user_address, amount });
    }

    public entry fun batch_freeze_partial_tokens(caller: &signer, token: address, user_addresses: vector<address>, amounts: vector<u64>) acquires TokenState {
        assert!(user_addresses.length() == amounts.length(), E_LENGTH_MISMATCH);
        for (i in 0..user_addresses.length()) {
            freeze_partial_tokens(caller, token, user_addresses[i], amounts[i]);
        }
    }

    public entry fun batch_unfreeze_partial_tokens(caller: &signer, token: address, user_addresses: vector<address>, amounts: vector<u64>) acquires TokenState {
        assert!(user_addresses.length() == amounts.length(), E_LENGTH_MISMATCH);
        for (i in 0..user_addresses.length()) {
            unfreeze_partial_tokens(caller, token, user_addresses[i], amounts[i]);
        }
    }

    // ------------------------------------------------------------------ agent: recovery

    /// `recoveryAddress`: move everything (balance, frozen tokens, frozen flag, registration) from a lost
    /// wallet to a new wallet that is a MANAGEMENT key of the investor's ONCHAINID.
    public entry fun recovery_address(caller: &signer, token: address, lost_wallet: address, new_wallet: address, investor_onchain_id: address)
    acquires TokenState, TokenRefs {
        roles::assert_agent(caller, token);
        assert!(balance_of(token, lost_wallet) != 0, E_NO_TOKENS_TO_RECOVER);
        assert!(identity::key_has_purpose(investor_onchain_id, identity::address_key(new_wallet), identity::purpose_management()), E_RECOVERY_NOT_POSSIBLE);
        let investor_tokens = balance_of(token, lost_wallet);
        let frozen_tokens = frozen_of(token, lost_wallet);
        let was_frozen = is_frozen(token, lost_wallet);
        let reg = TokenState[token].identity_registry;
        let s = token_signer(token);
        ir::register_identity(&s, reg, new_wallet, investor_onchain_id, ir::investor_country(reg, lost_wallet));
        forced_transfer_internal(token, lost_wallet, new_wallet, investor_tokens);
        if (frozen_tokens > 0) {
            freeze_partial_internal(token, new_wallet, frozen_tokens);
        };
        if (was_frozen) {
            set_address_frozen_internal(token, new_wallet, true, signer::address_of(caller));
        };
        ir::delete_identity(&s, reg, lost_wallet);
        event::emit(RecoverySuccess { token, lost_wallet, new_wallet, investor_onchain_id });
    }

    // ------------------------------------------------------------------ dispatchable FA hooks (wallet transfers)

    /// Called by the framework for every withdraw from a store of this token
    /// (e.g. `primary_fungible_store::transfer`). Frozen stores are rejected by the framework first.
    public fun withdraw_hook<T: key>(store: Object<T>, amount: u64, transfer_ref: &TransferRef): FungibleAsset acquires TokenState {
        let token = object::object_address(&fungible_asset::transfer_ref_metadata(transfer_ref));
        let from = object::owner(store);
        assert!(!TokenState[token].paused, E_PAUSED);
        let bal = fungible_asset::balance(store);
        let frozen = frozen_of(token, from);
        assert!(frozen <= bal && amount <= bal - frozen, E_INSUFFICIENT_BALANCE);
        let st = &mut TokenState[token];
        assert!(st.pending.is_none(), E_TRANSFER_IN_PROGRESS);
        st.pending = option::some(PendingTransfer { from, amount });
        fungible_asset::withdraw_with_ref(transfer_ref, store, amount)
    }

    /// Called by the framework for every deposit into a store of this token. Only deposits that complete
    /// a hooked withdraw are accepted; they get the full ERC-3643 receiver + compliance checks.
    public fun deposit_hook<T: key>(store: Object<T>, fa: FungibleAsset, transfer_ref: &TransferRef) acquires TokenState, TokenRefs {
        let token = object::object_address(&fungible_asset::transfer_ref_metadata(transfer_ref));
        let to = object::owner(store);
        let amount = fungible_asset::amount(&fa);
        let pending = TokenState[token].pending;
        assert!(pending.is_some(), E_DIRECT_DEPOSIT);
        let PendingTransfer { from, amount: pending_amount } = pending.destroy_some();
        assert!(pending_amount == amount, E_DIRECT_DEPOSIT);
        TokenState[token].pending = option::none();
        assert!(!is_frozen(token, to), E_WALLET_FROZEN);
        assert!(
            is_verified_receiver(token, to) && compliance_allows(token, cx::kind_transfer(), from, to, amount, amount),
            E_TRANSFER_NOT_POSSIBLE,
        );
        fungible_asset::deposit_with_ref(transfer_ref, store, fa);
        notify_transferred(token, from, to, amount);
        event::emit(Transfer { token, from, to, amount });
    }

    // ------------------------------------------------------------------ views

    /// Address of `user`'s primary store (same derivation as `primary_fungible_store`). Reading balances and
    /// frozen flags through `fungible_asset` keeps these views usable inside the dispatch hooks, where
    /// `primary_fungible_store` is already on the call stack and cannot be re-entered.
    fun primary_store_addr(token: address, user: address): address {
        object::create_user_derived_object_address(user, token)
    }

    #[view]
    public fun balance_of(token: address, user: address): u64 {
        let a = primary_store_addr(token, user);
        if (fungible_asset::store_exists(a)) fungible_asset::balance(object::address_to_object<FungibleStore>(a)) else 0
    }

    #[view]
    public fun total_supply(token: address): u64 {
        supply_u64(token)
    }

    #[view]
    public fun allowance(token: address, owner: address, spender: address): u64 acquires TokenState {
        let t = &TokenState[token].allowances;
        let key = AllowanceKey { owner, spender };
        if (t.contains(key)) *t.borrow(key) else 0
    }

    #[view]
    public fun name(token: address): String { fungible_asset::name(metadata(token)) }

    #[view]
    public fun symbol(token: address): String { fungible_asset::symbol(metadata(token)) }

    #[view]
    public fun decimals(token: address): u8 { fungible_asset::decimals(metadata(token)) }

    #[view]
    public fun onchain_id(token: address): address acquires TokenState { TokenState[token].onchain_id }

    #[view]
    public fun version(): String { string::utf8(VERSION) }

    #[view]
    public fun identity_registry(token: address): address acquires TokenState { TokenState[token].identity_registry }

    #[view]
    public fun compliance(token: address): address acquires TokenState { TokenState[token].compliance }

    #[view]
    public fun paused(token: address): bool acquires TokenState { TokenState[token].paused }

    #[view]
    public fun is_frozen(token: address, user: address): bool {
        let a = primary_store_addr(token, user);
        fungible_asset::store_exists(a) && fungible_asset::is_frozen(object::address_to_object<FungibleStore>(a))
    }

    #[view]
    public fun get_frozen_tokens(token: address, user: address): u64 acquires TokenState { frozen_of(token, user) }

    #[view]
    public fun is_token(token: address): bool { exists<TokenState>(token) }

    #[view]
    /// Would a transfer `from -> to` of `amount` pass the identity + compliance checks right now?
    /// (pause, frozen and balance are checked separately by `transfer`.)
    public fun can_transfer(token: address, from: address, to: address, amount: u64): bool acquires TokenState {
        is_verified_receiver(token, to) && compliance_allows(token, cx::kind_transfer(), from, to, amount, 0)
    }
}
