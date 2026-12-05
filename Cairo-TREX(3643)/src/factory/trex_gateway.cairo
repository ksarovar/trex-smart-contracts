//! Port of `factory/TREXGateway.sol` (T-REX 4.1.3): controlled (or public) suite deployment with optional fees
//! (any ERC-20 on Starknet) and per-deployer discounts. The gateway must own the TREXFactory.

#[starknet::contract]
pub mod TREXGateway {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::{ContractAddress, get_caller_address};
    use crate::components::agent_role::AgentRoleComponent;
    use crate::errors;
    use crate::interfaces::{
        ClaimDetails, Fee, IERC20MinimalDispatcher, IERC20MinimalDispatcherTrait, IOwnableDispatcher, IOwnableDispatcherTrait,
        ITREXFactoryDispatcher, ITREXFactoryDispatcherTrait, ITREXGateway, TokenDetails,
    };
    use crate::utils::{felt_to_hex, zero};

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AgentRoleComponent, storage: agent_role, event: AgentRoleEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl AgentRoleImpl = AgentRoleComponent::AgentRoleImpl<ContractState>;
    impl AgentRoleInternalImpl = AgentRoleComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        agent_role: AgentRoleComponent::Storage,
        factory: ContractAddress,
        public_deployment_status: bool,
        deployment_fee: Fee,
        deployment_fee_enabled: bool,
        deployers: Map<ContractAddress, bool>,
        fee_discount: Map<ContractAddress, u16>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AgentRoleEvent: AgentRoleComponent::Event,
        FactorySet: FactorySet,
        PublicDeploymentStatusSet: PublicDeploymentStatusSet,
        DeploymentFeeSet: DeploymentFeeSet,
        DeploymentFeeEnabled: DeploymentFeeEnabled,
        DeployerAdded: DeployerAdded,
        DeployerRemoved: DeployerRemoved,
        FeeDiscountApplied: FeeDiscountApplied,
        GatewaySuiteDeploymentProcessed: GatewaySuiteDeploymentProcessed,
    }

    #[derive(Drop, starknet::Event)]
    struct FactorySet { factory: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct PublicDeploymentStatusSet { public_deployment_status: bool }
    #[derive(Drop, starknet::Event)]
    struct DeploymentFeeSet { fee: u256, fee_token: ContractAddress, fee_collector: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct DeploymentFeeEnabled { is_enabled: bool }
    #[derive(Drop, starknet::Event)]
    struct DeployerAdded { #[key] deployer: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct DeployerRemoved { #[key] deployer: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct FeeDiscountApplied { #[key] deployer: ContractAddress, discount: u16 }
    #[derive(Drop, starknet::Event)]
    struct GatewaySuiteDeploymentProcessed { #[key] requester: ContractAddress, intended_owner: ContractAddress, fee_applied: u256 }

    #[constructor]
    fn constructor(ref self: ContractState, factory: ContractAddress, public_deployment_status: bool, owner: ContractAddress) {
        self.ownable.initializer(owner);
        self.factory.write(factory);
        self.public_deployment_status.write(public_deployment_status);
        self.emit(FactorySet { factory });
        self.emit(PublicDeploymentStatusSet { public_deployment_status });
    }

    #[generate_trait]
    impl Internal of InternalTrait {
        fn assert_admin(self: @ContractState) {
            let caller = get_caller_address();
            assert(self.agent_role._is_agent(caller) || caller == self.ownable.owner(), errors::ONLY_ADMIN);
        }

        fn add_deployer_internal(ref self: ContractState, deployer: ContractAddress) {
            assert(!self.deployers.read(deployer), errors::DEPLOYER_EXISTS);
            self.deployers.write(deployer, true);
            self.emit(DeployerAdded { deployer });
        }

        fn remove_deployer_internal(ref self: ContractState, deployer: ContractAddress) {
            assert(self.deployers.read(deployer), errors::DEPLOYER_NOT_EXISTS);
            self.deployers.write(deployer, false);
            self.emit(DeployerRemoved { deployer });
        }

        fn apply_discount_internal(ref self: ContractState, deployer: ContractAddress, discount: u16) {
            assert(discount <= 10000, errors::DISCOUNT_RANGE);
            self.fee_discount.write(deployer, discount);
            self.emit(FeeDiscountApplied { deployer, discount });
        }
    }

    #[abi(embed_v0)]
    impl TREXGatewayImpl of ITREXGateway<ContractState> {
        fn set_factory(ref self: ContractState, factory: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(factory != zero(), errors::ZERO_ADDRESS);
            self.factory.write(factory);
            self.emit(FactorySet { factory });
        }

        fn set_public_deployment_status(ref self: ContractState, is_enabled: bool) {
            self.ownable.assert_only_owner();
            let current = self.public_deployment_status.read();
            assert(!(is_enabled == current && is_enabled), errors::PUBLIC_ENABLED);
            assert(!(is_enabled == current && !is_enabled), errors::PUBLIC_DISABLED);
            self.public_deployment_status.write(is_enabled);
            self.emit(PublicDeploymentStatusSet { public_deployment_status: is_enabled });
        }

        fn transfer_factory_ownership(ref self: ContractState, new_owner: ContractAddress) {
            self.ownable.assert_only_owner();
            IOwnableDispatcher { contract_address: self.factory.read() }.transfer_ownership(new_owner);
        }

        fn enable_deployment_fee(ref self: ContractState, is_enabled: bool) {
            self.ownable.assert_only_owner();
            let current = self.deployment_fee_enabled.read();
            assert(!(is_enabled == current && is_enabled), errors::FEES_ENABLED);
            assert(!(is_enabled == current && !is_enabled), errors::FEES_DISABLED);
            self.deployment_fee_enabled.write(is_enabled);
            self.emit(DeploymentFeeEnabled { is_enabled });
        }

        fn set_deployment_fee(ref self: ContractState, fee: u256, fee_token: ContractAddress, fee_collector: ContractAddress) {
            self.ownable.assert_only_owner();
            assert(fee_token != zero() && fee_collector != zero(), errors::ZERO_ADDRESS);
            self.deployment_fee.write(Fee { fee, fee_token, fee_collector });
            self.emit(DeploymentFeeSet { fee, fee_token, fee_collector });
        }

        fn add_deployer(ref self: ContractState, deployer: ContractAddress) {
            self.assert_admin();
            self.add_deployer_internal(deployer);
        }

        fn batch_add_deployer(ref self: ContractState, deployers: Array<ContractAddress>) {
            self.assert_admin();
            assert(deployers.len() <= 500, errors::BATCH_MAX);
            for d in deployers.span() {
                self.add_deployer_internal(*d);
            }
        }

        fn remove_deployer(ref self: ContractState, deployer: ContractAddress) {
            self.assert_admin();
            self.remove_deployer_internal(deployer);
        }

        fn batch_remove_deployer(ref self: ContractState, deployers: Array<ContractAddress>) {
            self.assert_admin();
            assert(deployers.len() <= 500, errors::BATCH_MAX);
            for d in deployers.span() {
                self.remove_deployer_internal(*d);
            }
        }

        fn apply_fee_discount(ref self: ContractState, deployer: ContractAddress, discount: u16) {
            self.assert_admin();
            self.apply_discount_internal(deployer, discount);
        }

        fn batch_apply_fee_discount(ref self: ContractState, deployers: Array<ContractAddress>, discounts: Array<u16>) {
            self.assert_admin();
            assert(deployers.len() <= 500, errors::BATCH_MAX);
            assert(deployers.len() == discounts.len(), errors::LENGTH_MISMATCH);
            for i in 0..deployers.len() {
                self.apply_discount_internal(*deployers.at(i), *discounts.at(i));
            }
        }

        fn deploy_trex_suite(ref self: ContractState, token_details: TokenDetails, claim_details: ClaimDetails) {
            let caller = get_caller_address();
            let public_status = self.public_deployment_status.read();
            assert(public_status || self.deployers.read(caller), errors::PUBLIC_NOT_ALLOWED);
            assert(!public_status || caller == token_details.owner || self.deployers.read(caller), errors::CANNOT_DEPLOY_ON_BEHALF);
            let mut fee_applied: u256 = 0;
            let fee = self.deployment_fee.read();
            if self.deployment_fee_enabled.read() && fee.fee > 0 && self.fee_discount.read(caller) < 10000 {
                fee_applied = self.calculate_fee(caller);
                let ok = IERC20MinimalDispatcher { contract_address: fee.fee_token }.transfer_from(caller, fee.fee_collector, fee_applied);
                assert(ok, errors::FEE_TRANSFER_FAILED);
            }
            let mut salt = felt_to_hex(token_details.owner.into());
            salt.append(@token_details.name);
            let owner = token_details.owner;
            ITREXFactoryDispatcher { contract_address: self.factory.read() }.deploy_trex_suite(salt, token_details, claim_details);
            self.emit(GatewaySuiteDeploymentProcessed { requester: caller, intended_owner: owner, fee_applied });
        }

        fn batch_deploy_trex_suite(ref self: ContractState, token_details: Array<TokenDetails>, claim_details: Array<ClaimDetails>) {
            assert(token_details.len() <= 5, errors::BATCH_MAX);
            assert(token_details.len() == claim_details.len(), errors::LENGTH_MISMATCH);
            for i in 0..token_details.len() {
                self.deploy_trex_suite(token_details.at(i).clone(), claim_details.at(i).clone());
            }
        }

        fn get_public_deployment_status(self: @ContractState) -> bool { self.public_deployment_status.read() }
        fn get_factory(self: @ContractState) -> ContractAddress { self.factory.read() }
        fn get_deployment_fee(self: @ContractState) -> Fee { self.deployment_fee.read() }
        fn is_deployment_fee_enabled(self: @ContractState) -> bool { self.deployment_fee_enabled.read() }
        fn is_deployer(self: @ContractState, deployer: ContractAddress) -> bool { self.deployers.read(deployer) }

        fn calculate_fee(self: @ContractState, deployer: ContractAddress) -> u256 {
            let fee = self.deployment_fee.read().fee;
            let discount: u256 = self.fee_discount.read(deployer).into();
            fee - (discount * fee) / 10000
        }
    }
}
