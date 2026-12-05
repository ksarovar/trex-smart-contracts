//! Port of `compliance/modular/ModularCompliance.sol` (T-REX 4.1.3). Modules are contracts implementing
//! `IModule`; `call_module_function(selector, calldata, module)` replaces `callModuleFunction(bytes, module)`.

#[starknet::contract]
pub mod ModularCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, MutableVecTrait, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess, Vec, VecTrait};
    use starknet::syscalls::call_contract_syscall;
    use starknet::{ContractAddress, SyscallResultTrait, get_caller_address, get_contract_address};
    use crate::components::authority::{AuthorityComponent, KIND_MC};
    use crate::errors;
    use crate::interfaces::{ICompliance, IModularCompliance, IModuleDispatcher, IModuleDispatcherTrait};
    use crate::utils::zero;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AuthorityComponent, storage: authority, event: AuthorityEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl ProxyImpl = AuthorityComponent::ProxyImpl<ContractState>;
    impl AuthorityInternalImpl = AuthorityComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        authority: AuthorityComponent::Storage,
        token_bound: ContractAddress,
        modules: Vec<ContractAddress>,
        module_bound: Map<ContractAddress, bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AuthorityEvent: AuthorityComponent::Event,
        TokenBound: TokenBound,
        TokenUnbound: TokenUnbound,
        ModuleAdded: ModuleAdded,
        ModuleRemoved: ModuleRemoved,
        ModuleInteraction: ModuleInteraction,
    }

    #[derive(Drop, starknet::Event)]
    struct TokenBound { token: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct TokenUnbound { token: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ModuleAdded { #[key] module: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ModuleRemoved { #[key] module: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ModuleInteraction { #[key] target: ContractAddress, selector: felt252 }

    #[constructor]
    fn constructor(ref self: ContractState, owner: ContractAddress, implementation_authority: ContractAddress) {
        self.ownable.initializer(owner);
        self.authority.initializer(implementation_authority, KIND_MC);
    }

    fn assert_only_token(self: @ContractState) {
        assert(get_caller_address() == self.token_bound.read(), errors::NOT_BOUND_TOKEN);
    }

    #[abi(embed_v0)]
    impl ComplianceImpl of ICompliance<ContractState> {
        fn bind_token(ref self: ContractState, token: ContractAddress) {
            let caller = get_caller_address();
            assert(self.ownable.owner() == caller || (self.token_bound.read() == zero() && caller == token), errors::ONLY_OWNER_OR_TOKEN);
            assert(token != zero(), errors::ZERO_ADDRESS);
            self.token_bound.write(token);
            self.emit(TokenBound { token });
        }

        fn unbind_token(ref self: ContractState, token: ContractAddress) {
            let caller = get_caller_address();
            assert(self.ownable.owner() == caller || caller == token, errors::ONLY_OWNER_OR_TOKEN);
            assert(token == self.token_bound.read(), errors::TOKEN_NOT_BOUND);
            assert(token != zero(), errors::ZERO_ADDRESS);
            self.token_bound.write(zero());
            self.emit(TokenUnbound { token });
        }

        fn transferred(ref self: ContractState, from: ContractAddress, to: ContractAddress, amount: u256) {
            assert_only_token(@self);
            assert(from != zero() && to != zero(), errors::ZERO_ADDRESS);
            assert(amount > 0, errors::NO_VALUE_TRANSFER);
            for i in 0..self.modules.len() {
                IModuleDispatcher { contract_address: self.modules.at(i).read() }.module_transfer_action(from, to, amount);
            }
        }

        fn created(ref self: ContractState, to: ContractAddress, amount: u256) {
            assert_only_token(@self);
            assert(to != zero(), errors::ZERO_ADDRESS);
            assert(amount > 0, errors::NO_VALUE_MINT);
            for i in 0..self.modules.len() {
                IModuleDispatcher { contract_address: self.modules.at(i).read() }.module_mint_action(to, amount);
            }
        }

        fn destroyed(ref self: ContractState, from: ContractAddress, amount: u256) {
            assert_only_token(@self);
            assert(from != zero(), errors::ZERO_ADDRESS);
            assert(amount > 0, errors::NO_VALUE_BURN);
            for i in 0..self.modules.len() {
                IModuleDispatcher { contract_address: self.modules.at(i).read() }.module_burn_action(from, amount);
            }
        }

        fn can_transfer(self: @ContractState, from: ContractAddress, to: ContractAddress, amount: u256) -> bool {
            let me = get_contract_address();
            for i in 0..self.modules.len() {
                let m = IModuleDispatcher { contract_address: self.modules.at(i).read() };
                if !m.module_check(from, to, amount, me) {
                    return false;
                }
            }
            true
        }
    }

    #[abi(embed_v0)]
    impl ModularComplianceImpl of IModularCompliance<ContractState> {
        fn add_module(ref self: ContractState, module: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(module != zero(), errors::ZERO_ADDRESS);
            assert(!self.module_bound.read(module), errors::MODULE_ALREADY_BOUND);
            assert(self.modules.len() <= 24, errors::TOO_MANY_MODULES);
            let m = IModuleDispatcher { contract_address: module };
            if !m.is_plug_and_play() {
                assert(m.can_compliance_bind(get_contract_address()), errors::CANNOT_BIND);
            }
            m.bind_compliance(get_contract_address());
            self.modules.push(module);
            self.module_bound.write(module, true);
            self.emit(ModuleAdded { module });
        }

        fn remove_module(ref self: ContractState, module: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(module != zero(), errors::ZERO_ADDRESS);
            assert(self.module_bound.read(module), errors::MODULE_NOT_BOUND);
            let len = self.modules.len();
            for i in 0..len {
                if self.modules.at(i).read() == module {
                    IModuleDispatcher { contract_address: module }.unbind_compliance(get_contract_address());
                    self.modules.at(i).write(self.modules.at(len - 1).read());
                    let _ = self.modules.pop();
                    self.module_bound.write(module, false);
                    self.emit(ModuleRemoved { module });
                    break;
                }
            }
        }

        /// owner calls any function of a bound module, with this compliance as caller
        fn call_module_function(ref self: ContractState, selector: felt252, calldata: Span<felt252>, module: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(self.module_bound.read(module), errors::CALL_ONLY_BOUND_MODULE);
            call_contract_syscall(module, selector, calldata).unwrap_syscall();
            self.emit(ModuleInteraction { target: module, selector });
        }

        fn is_module_bound(self: @ContractState, module: ContractAddress) -> bool {
            self.module_bound.read(module)
        }

        fn get_modules(self: @ContractState) -> Array<ContractAddress> {
            let mut out = array![];
            for i in 0..self.modules.len() {
                out.append(self.modules.at(i).read());
            }
            out
        }

        fn get_token_bound(self: @ContractState) -> ContractAddress {
            self.token_bound.read()
        }
    }
}
