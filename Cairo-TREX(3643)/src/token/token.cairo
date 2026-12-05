//! Port of `token/Token.sol` (ERC-3643 / T-REX v4.1.3). Same storage model, same checks, same events,
//! `u256` amounts. The token starts paused (Token.init). camelCase ERC-20 entry points are also exposed for
//! Starknet wallets.

#[starknet::contract]
pub mod Token {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ContractAddress, get_caller_address, get_contract_address};
    use crate::components::agent_role::AgentRoleComponent;
    use crate::components::authority::{AuthorityComponent, KIND_TOKEN};
    use crate::errors;
    use crate::interfaces::{
        IComplianceDispatcher, IComplianceDispatcherTrait, IERC734Dispatcher, IERC734DispatcherTrait, IIdentityRegistryDispatcher,
        IIdentityRegistryDispatcherTrait, IToken, ITokenCamel,
    };
    use crate::utils::{contract_key, zero};

    const VERSION: felt252 = '4.1.3';

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AgentRoleComponent, storage: agent_role, event: AgentRoleEvent);
    component!(path: AuthorityComponent, storage: authority, event: AuthorityEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl AgentRoleImpl = AgentRoleComponent::AgentRoleImpl<ContractState>;
    impl AgentRoleInternalImpl = AgentRoleComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl ProxyImpl = AuthorityComponent::ProxyImpl<ContractState>;
    impl AuthorityInternalImpl = AuthorityComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        agent_role: AgentRoleComponent::Storage,
        #[substorage(v0)]
        authority: AuthorityComponent::Storage,
        balances: Map<ContractAddress, u256>,
        allowances: Map<(ContractAddress, ContractAddress), u256>,
        total_supply: u256,
        token_name: ByteArray,
        token_symbol: ByteArray,
        token_decimals: u8,
        token_onchain_id: ContractAddress,
        frozen: Map<ContractAddress, bool>,
        frozen_tokens: Map<ContractAddress, u256>,
        token_paused: bool,
        token_identity_registry: ContractAddress,
        token_compliance: ContractAddress,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AgentRoleEvent: AgentRoleComponent::Event,
        #[flat]
        AuthorityEvent: AuthorityComponent::Event,
        Transfer: Transfer,
        Approval: Approval,
        UpdatedTokenInformation: UpdatedTokenInformation,
        IdentityRegistryAdded: IdentityRegistryAdded,
        ComplianceAdded: ComplianceAdded,
        RecoverySuccess: RecoverySuccess,
        AddressFrozen: AddressFrozen,
        TokensFrozen: TokensFrozen,
        TokensUnfrozen: TokensUnfrozen,
        Paused: Paused,
        Unpaused: Unpaused,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Transfer { #[key] pub from: ContractAddress, #[key] pub to: ContractAddress, pub value: u256 }
    #[derive(Drop, starknet::Event)]
    pub struct Approval { #[key] pub owner: ContractAddress, #[key] pub spender: ContractAddress, pub value: u256 }
    #[derive(Drop, starknet::Event)]
    pub struct UpdatedTokenInformation { pub new_name: ByteArray, pub new_symbol: ByteArray, pub new_decimals: u8, pub new_version: felt252, pub new_onchain_id: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct IdentityRegistryAdded { #[key] pub identity_registry: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct ComplianceAdded { #[key] pub compliance: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct RecoverySuccess { #[key] pub lost_wallet: ContractAddress, #[key] pub new_wallet: ContractAddress, #[key] pub investor_onchain_id: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct AddressFrozen { #[key] pub user_address: ContractAddress, #[key] pub is_frozen: bool, #[key] pub owner: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct TokensFrozen { #[key] pub user_address: ContractAddress, pub amount: u256 }
    #[derive(Drop, starknet::Event)]
    pub struct TokensUnfrozen { #[key] pub user_address: ContractAddress, pub amount: u256 }
    #[derive(Drop, starknet::Event)]
    pub struct Paused { pub user_address: ContractAddress }
    #[derive(Drop, starknet::Event)]
    pub struct Unpaused { pub user_address: ContractAddress }

    /// TokenProxy + init(identityRegistry, compliance, name, symbol, decimals, onchainID)
    #[constructor]
    fn constructor(
        ref self: ContractState, owner: ContractAddress, implementation_authority: ContractAddress, identity_registry: ContractAddress,
        compliance: ContractAddress, name: ByteArray, symbol: ByteArray, decimals: u8, onchain_id: ContractAddress,
    ) {
        assert(identity_registry != zero() && compliance != zero(), errors::ZERO_ADDRESS);
        assert(name.len() != 0 && symbol.len() != 0, errors::EMPTY_STRING);
        assert(decimals <= 18, errors::DECIMALS);
        self.ownable.initializer(owner);
        self.authority.initializer(implementation_authority, KIND_TOKEN);
        self.token_name.write(name);
        self.token_symbol.write(symbol);
        self.token_decimals.write(decimals);
        self.token_onchain_id.write(onchain_id);
        self.token_paused.write(true);
        self.set_identity_registry_internal(identity_registry);
        self.set_compliance_internal(compliance);
        self.emit_information();
    }

    #[generate_trait]
    impl Internal of InternalTrait {
        fn ir(self: @ContractState) -> IIdentityRegistryDispatcher {
            IIdentityRegistryDispatcher { contract_address: self.token_identity_registry.read() }
        }

        fn mc(self: @ContractState) -> IComplianceDispatcher {
            IComplianceDispatcher { contract_address: self.token_compliance.read() }
        }

        fn assert_not_paused(self: @ContractState) {
            assert(!self.token_paused.read(), errors::PAUSED);
        }

        fn free_balance(self: @ContractState, user: ContractAddress) -> u256 {
            self.balances.read(user) - self.frozen_tokens.read(user)
        }

        fn emit_information(ref self: ContractState) {
            self.emit(UpdatedTokenInformation {
                new_name: self.token_name.read(), new_symbol: self.token_symbol.read(), new_decimals: self.token_decimals.read(),
                new_version: VERSION, new_onchain_id: self.token_onchain_id.read(),
            });
        }

        fn set_identity_registry_internal(ref self: ContractState, identity_registry: ContractAddress) {
            self.token_identity_registry.write(identity_registry);
            self.emit(IdentityRegistryAdded { identity_registry });
        }

        fn set_compliance_internal(ref self: ContractState, compliance: ContractAddress) {
            let current = self.token_compliance.read();
            if current != zero() {
                IComplianceDispatcher { contract_address: current }.unbind_token(get_contract_address());
            }
            self.token_compliance.write(compliance);
            IComplianceDispatcher { contract_address: compliance }.bind_token(get_contract_address());
            self.emit(ComplianceAdded { compliance });
        }

        fn transfer_internal(ref self: ContractState, from: ContractAddress, to: ContractAddress, amount: u256) {
            assert(from != zero(), errors::TRANSFER_FROM_ZERO);
            assert(to != zero(), errors::TRANSFER_TO_ZERO);
            self.balances.write(from, self.balances.read(from) - amount);
            self.balances.write(to, self.balances.read(to) + amount);
            self.emit(Transfer { from, to, value: amount });
        }

        fn mint_internal(ref self: ContractState, to: ContractAddress, amount: u256) {
            assert(to != zero(), errors::MINT_TO_ZERO);
            self.total_supply.write(self.total_supply.read() + amount);
            self.balances.write(to, self.balances.read(to) + amount);
            self.emit(Transfer { from: zero(), to, value: amount });
        }

        fn burn_internal(ref self: ContractState, from: ContractAddress, amount: u256) {
            assert(from != zero(), errors::BURN_FROM_ZERO);
            self.balances.write(from, self.balances.read(from) - amount);
            self.total_supply.write(self.total_supply.read() - amount);
            self.emit(Transfer { from, to: zero(), value: amount });
        }

        fn approve_internal(ref self: ContractState, owner: ContractAddress, spender: ContractAddress, amount: u256) {
            assert(owner != zero(), errors::APPROVE_FROM_ZERO);
            assert(spender != zero(), errors::APPROVE_TO_ZERO);
            self.allowances.write((owner, spender), amount);
            self.emit(Approval { owner, spender, value: amount });
        }

        fn unfreeze_shortfall(ref self: ContractState, user: ContractAddress, amount: u256) {
            let free = self.free_balance(user);
            if amount > free {
                let to_unfreeze = amount - free;
                self.frozen_tokens.write(user, self.frozen_tokens.read(user) - to_unfreeze);
                self.emit(TokensUnfrozen { user_address: user, amount: to_unfreeze });
            }
        }

        fn forced_transfer_internal(ref self: ContractState, from: ContractAddress, to: ContractAddress, amount: u256) {
            assert(self.balances.read(from) >= amount, errors::SENDER_BALANCE_TOO_LOW);
            self.unfreeze_shortfall(from, amount);
            assert(self.ir().is_verified(to), errors::TRANSFER_NOT_POSSIBLE);
            self.transfer_internal(from, to, amount);
            self.mc().transferred(from, to, amount);
        }

        fn freeze_partial_internal(ref self: ContractState, user: ContractAddress, amount: u256) {
            let balance = self.balances.read(user);
            assert(balance >= self.frozen_tokens.read(user) + amount, errors::FREEZE_EXCEEDS_BALANCE);
            self.frozen_tokens.write(user, self.frozen_tokens.read(user) + amount);
            self.emit(TokensFrozen { user_address: user, amount });
        }

        fn set_frozen_internal(ref self: ContractState, user: ContractAddress, freeze: bool) {
            self.frozen.write(user, freeze);
            self.emit(AddressFrozen { user_address: user, is_frozen: freeze, owner: get_caller_address() });
        }

        fn transfer_from_internal(ref self: ContractState, from: ContractAddress, to: ContractAddress, amount: u256) -> bool {
            self.assert_not_paused();
            assert(!self.frozen.read(to) && !self.frozen.read(from), errors::WALLET_FROZEN);
            assert(amount <= self.free_balance(from), errors::INSUFFICIENT_BALANCE);
            assert(self.ir().is_verified(to) && self.mc().can_transfer(from, to, amount), errors::TRANSFER_NOT_POSSIBLE);
            let spender = get_caller_address();
            let current = self.allowances.read((from, spender));
            assert(current >= amount, errors::INSUFFICIENT_ALLOWANCE);
            self.approve_internal(from, spender, current - amount);
            self.transfer_internal(from, to, amount);
            self.mc().transferred(from, to, amount);
            true
        }
    }

    #[abi(embed_v0)]
    impl TokenImpl of IToken<ContractState> {
        fn name(self: @ContractState) -> ByteArray { self.token_name.read() }
        fn symbol(self: @ContractState) -> ByteArray { self.token_symbol.read() }
        fn decimals(self: @ContractState) -> u8 { self.token_decimals.read() }
        fn total_supply(self: @ContractState) -> u256 { self.total_supply.read() }
        fn balance_of(self: @ContractState, account: ContractAddress) -> u256 { self.balances.read(account) }
        fn allowance(self: @ContractState, owner: ContractAddress, spender: ContractAddress) -> u256 { self.allowances.read((owner, spender)) }

        fn transfer(ref self: ContractState, to: ContractAddress, amount: u256) -> bool {
            self.assert_not_paused();
            let from = get_caller_address();
            assert(!self.frozen.read(to) && !self.frozen.read(from), errors::WALLET_FROZEN);
            assert(amount <= self.free_balance(from), errors::INSUFFICIENT_BALANCE);
            assert(self.ir().is_verified(to) && self.mc().can_transfer(from, to, amount), errors::TRANSFER_NOT_POSSIBLE);
            self.transfer_internal(from, to, amount);
            self.mc().transferred(from, to, amount);
            true
        }

        fn transfer_from(ref self: ContractState, from: ContractAddress, to: ContractAddress, amount: u256) -> bool {
            self.transfer_from_internal(from, to, amount)
        }

        fn approve(ref self: ContractState, spender: ContractAddress, amount: u256) -> bool {
            self.approve_internal(get_caller_address(), spender, amount);
            true
        }

        fn increase_allowance(ref self: ContractState, spender: ContractAddress, added_value: u256) -> bool {
            let owner = get_caller_address();
            self.approve_internal(owner, spender, self.allowances.read((owner, spender)) + added_value);
            true
        }

        fn decrease_allowance(ref self: ContractState, spender: ContractAddress, subtracted_value: u256) -> bool {
            let owner = get_caller_address();
            let current = self.allowances.read((owner, spender));
            assert(current >= subtracted_value, errors::ALLOWANCE_BELOW_ZERO);
            self.approve_internal(owner, spender, current - subtracted_value);
            true
        }

        fn onchain_id(self: @ContractState) -> ContractAddress { self.token_onchain_id.read() }
        fn version(self: @ContractState) -> ByteArray { "4.1.3" }
        fn identity_registry(self: @ContractState) -> ContractAddress { self.token_identity_registry.read() }
        fn compliance(self: @ContractState) -> ContractAddress { self.token_compliance.read() }
        fn paused(self: @ContractState) -> bool { self.token_paused.read() }
        fn is_frozen(self: @ContractState, user_address: ContractAddress) -> bool { self.frozen.read(user_address) }
        fn get_frozen_tokens(self: @ContractState, user_address: ContractAddress) -> u256 { self.frozen_tokens.read(user_address) }

        fn set_name(ref self: ContractState, name: ByteArray) {
            self.ownable.assert_only_owner();
            assert(name.len() != 0, errors::EMPTY_STRING);
            self.token_name.write(name);
            self.emit_information();
        }

        fn set_symbol(ref self: ContractState, symbol: ByteArray) {
            self.ownable.assert_only_owner();
            assert(symbol.len() != 0, errors::EMPTY_STRING);
            self.token_symbol.write(symbol);
            self.emit_information();
        }

        fn set_onchain_id(ref self: ContractState, onchain_id: ContractAddress) {
            self.ownable.assert_only_owner();
            self.token_onchain_id.write(onchain_id);
            self.emit_information();
        }

        fn set_identity_registry(ref self: ContractState, identity_registry: ContractAddress) {
            self.ownable.assert_only_owner();
            self.set_identity_registry_internal(identity_registry);
        }

        fn set_compliance(ref self: ContractState, compliance: ContractAddress) {
            self.ownable.assert_only_owner();
            self.set_compliance_internal(compliance);
        }

        fn pause(ref self: ContractState) {
            self.agent_role.assert_only_agent();
            self.assert_not_paused();
            self.token_paused.write(true);
            self.emit(Paused { user_address: get_caller_address() });
        }

        fn unpause(ref self: ContractState) {
            self.agent_role.assert_only_agent();
            assert(self.token_paused.read(), errors::NOT_PAUSED);
            self.token_paused.write(false);
            self.emit(Unpaused { user_address: get_caller_address() });
        }

        fn set_address_frozen(ref self: ContractState, user_address: ContractAddress, freeze: bool) {
            self.agent_role.assert_only_agent();
            self.set_frozen_internal(user_address, freeze);
        }

        fn freeze_partial_tokens(ref self: ContractState, user_address: ContractAddress, amount: u256) {
            self.agent_role.assert_only_agent();
            self.freeze_partial_internal(user_address, amount);
        }

        fn unfreeze_partial_tokens(ref self: ContractState, user_address: ContractAddress, amount: u256) {
            self.agent_role.assert_only_agent();
            let frozen = self.frozen_tokens.read(user_address);
            assert(frozen >= amount, errors::UNFREEZE_EXCEEDS_FROZEN);
            self.frozen_tokens.write(user_address, frozen - amount);
            self.emit(TokensUnfrozen { user_address, amount });
        }

        fn forced_transfer(ref self: ContractState, from: ContractAddress, to: ContractAddress, amount: u256) -> bool {
            self.agent_role.assert_only_agent();
            self.forced_transfer_internal(from, to, amount);
            true
        }

        fn mint(ref self: ContractState, to: ContractAddress, amount: u256) {
            self.agent_role.assert_only_agent();
            assert(self.ir().is_verified(to), errors::NOT_VERIFIED);
            assert(self.mc().can_transfer(zero(), to, amount), errors::COMPLIANCE_NOT_FOLLOWED);
            self.mint_internal(to, amount);
            self.mc().created(to, amount);
        }

        fn burn(ref self: ContractState, user_address: ContractAddress, amount: u256) {
            self.agent_role.assert_only_agent();
            assert(self.balances.read(user_address) >= amount, errors::BURN_EXCEEDS_BALANCE);
            self.unfreeze_shortfall(user_address, amount);
            self.burn_internal(user_address, amount);
            self.mc().destroyed(user_address, amount);
        }

        fn recovery_address(ref self: ContractState, lost_wallet: ContractAddress, new_wallet: ContractAddress, investor_onchain_id: ContractAddress) -> bool {
            self.agent_role.assert_only_agent();
            assert(self.balances.read(lost_wallet) != 0, errors::NO_TOKENS_TO_RECOVER);
            let has_key = IERC734Dispatcher { contract_address: investor_onchain_id }.key_has_purpose(contract_key(new_wallet), 1);
            assert(has_key, errors::RECOVERY_NOT_POSSIBLE);
            let investor_tokens = self.balances.read(lost_wallet);
            let frozen_tokens = self.frozen_tokens.read(lost_wallet);
            let ir = self.ir();
            ir.register_identity(new_wallet, investor_onchain_id, ir.investor_country(lost_wallet));
            self.forced_transfer_internal(lost_wallet, new_wallet, investor_tokens);
            if frozen_tokens > 0 {
                self.freeze_partial_internal(new_wallet, frozen_tokens);
            }
            if self.frozen.read(lost_wallet) {
                self.set_frozen_internal(new_wallet, true);
            }
            ir.delete_identity(lost_wallet);
            self.emit(RecoverySuccess { lost_wallet, new_wallet, investor_onchain_id });
            true
        }

        fn batch_transfer(ref self: ContractState, to_list: Array<ContractAddress>, amounts: Array<u256>) {
            assert(to_list.len() == amounts.len(), errors::LENGTH_MISMATCH);
            for i in 0..to_list.len() {
                self.transfer(*to_list.at(i), *amounts.at(i));
            }
        }

        fn batch_forced_transfer(ref self: ContractState, from_list: Array<ContractAddress>, to_list: Array<ContractAddress>, amounts: Array<u256>) {
            assert(to_list.len() == from_list.len() && amounts.len() == from_list.len(), errors::LENGTH_MISMATCH);
            for i in 0..from_list.len() {
                self.forced_transfer(*from_list.at(i), *to_list.at(i), *amounts.at(i));
            }
        }

        fn batch_mint(ref self: ContractState, to_list: Array<ContractAddress>, amounts: Array<u256>) {
            assert(to_list.len() == amounts.len(), errors::LENGTH_MISMATCH);
            for i in 0..to_list.len() {
                self.mint(*to_list.at(i), *amounts.at(i));
            }
        }

        fn batch_burn(ref self: ContractState, user_addresses: Array<ContractAddress>, amounts: Array<u256>) {
            assert(user_addresses.len() == amounts.len(), errors::LENGTH_MISMATCH);
            for i in 0..user_addresses.len() {
                self.burn(*user_addresses.at(i), *amounts.at(i));
            }
        }

        fn batch_set_address_frozen(ref self: ContractState, user_addresses: Array<ContractAddress>, freeze: Array<bool>) {
            assert(user_addresses.len() == freeze.len(), errors::LENGTH_MISMATCH);
            for i in 0..user_addresses.len() {
                self.set_address_frozen(*user_addresses.at(i), *freeze.at(i));
            }
        }

        fn batch_freeze_partial_tokens(ref self: ContractState, user_addresses: Array<ContractAddress>, amounts: Array<u256>) {
            assert(user_addresses.len() == amounts.len(), errors::LENGTH_MISMATCH);
            for i in 0..user_addresses.len() {
                self.freeze_partial_tokens(*user_addresses.at(i), *amounts.at(i));
            }
        }

        fn batch_unfreeze_partial_tokens(ref self: ContractState, user_addresses: Array<ContractAddress>, amounts: Array<u256>) {
            assert(user_addresses.len() == amounts.len(), errors::LENGTH_MISMATCH);
            for i in 0..user_addresses.len() {
                self.unfreeze_partial_tokens(*user_addresses.at(i), *amounts.at(i));
            }
        }
    }

    #[abi(embed_v0)]
    impl TokenCamelImpl of ITokenCamel<ContractState> {
        fn totalSupply(self: @ContractState) -> u256 { self.total_supply.read() }
        fn balanceOf(self: @ContractState, account: ContractAddress) -> u256 { self.balances.read(account) }
        fn transferFrom(ref self: ContractState, sender: ContractAddress, recipient: ContractAddress, amount: u256) -> bool {
            self.transfer_from_internal(sender, recipient, amount)
        }
    }
}
