/// Port of `factory/TREXGateway.sol` (T-REX 4.1.3): controlled (or public) suite deployment with optional
/// deployment fees and per-deployer discounts. The gateway must own the TREXFactory.
/// The fee is paid in any Aptos fungible asset (Solidity: any ERC-20).
module trex::trex_gateway {
    use std::signer;
    use std::string::String;
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::fungible_asset::Metadata;
    use aptos_framework::object::{Self, ExtendRef};
    use aptos_framework::primary_fungible_store;
    use trex::roles;
    use trex::trex_factory::{Self, SuiteDetails};
    use trex::utils;

    /// ZeroAddress
    const E_ZERO_ADDRESS: u64 = 1;
    /// PublicDeploymentAlreadyEnabled
    const E_PUBLIC_ALREADY_ENABLED: u64 = 2;
    /// PublicDeploymentAlreadyDisabled
    const E_PUBLIC_ALREADY_DISABLED: u64 = 3;
    /// DeploymentFeesAlreadyEnabled
    const E_FEES_ALREADY_ENABLED: u64 = 4;
    /// DeploymentFeesAlreadyDisabled
    const E_FEES_ALREADY_DISABLED: u64 = 5;
    /// OnlyAdminCall
    const E_ONLY_ADMIN: u64 = 6;
    /// BatchMaxLengthExceeded
    const E_BATCH_MAX_LENGTH: u64 = 7;
    /// DeployerAlreadyExists
    const E_DEPLOYER_EXISTS: u64 = 8;
    /// DeployerDoesNotExist
    const E_DEPLOYER_DOES_NOT_EXIST: u64 = 9;
    /// DiscountOutOfRange
    const E_DISCOUNT_OUT_OF_RANGE: u64 = 10;
    /// PublicDeploymentsNotAllowed
    const E_PUBLIC_NOT_ALLOWED: u64 = 11;
    /// PublicCannotDeployOnBehalf
    const E_CANNOT_DEPLOY_ON_BEHALF: u64 = 12;
    /// array lengths differ
    const E_LENGTH_MISMATCH: u64 = 13;

    struct Fee has copy, drop, store { fee: u64, fee_token: address, fee_collector: address }

    struct TREXGateway has key {
        factory: address,
        public_deployment_status: bool,
        deployment_fee: Fee,
        deployment_fee_enabled: bool,
        deployers: Table<address, bool>,
        fee_discount: Table<address, u16>,
        extend_ref: ExtendRef,
    }

    #[event]
    struct FactorySet has drop, store { gateway: address, factory: address }
    #[event]
    struct PublicDeploymentStatusSet has drop, store { gateway: address, public_deployment_status: bool }
    #[event]
    struct DeploymentFeeSet has drop, store { gateway: address, fee: u64, fee_token: address, fee_collector: address }
    #[event]
    struct DeploymentFeeEnabled has drop, store { gateway: address, is_enabled: bool }
    #[event]
    struct DeployerAdded has drop, store { gateway: address, deployer: address }
    #[event]
    struct DeployerRemoved has drop, store { gateway: address, deployer: address }
    #[event]
    struct FeeDiscountApplied has drop, store { gateway: address, deployer: address, discount: u16 }
    #[event]
    struct GatewaySuiteDeploymentProcessed has drop, store { gateway: address, requester: address, intended_owner: address, fee_applied: u64 }

    public fun create_gateway(caller: &signer, factory: address, public_deployment_status: bool): address {
        let owner = signer::address_of(caller);
        let cref = object::create_object(owner);
        init_gateway(&cref, owner, factory, public_deployment_status)
    }

    /// Deterministic deployment: address = `named_address(creator, seed)`.
    public entry fun create_named(caller: &signer, factory: address, public_deployment_status: bool, seed: vector<u8>) {
        let cref = object::create_named_object(caller, seed);
        init_gateway(&cref, signer::address_of(caller), factory, public_deployment_status);
    }

    #[view]
    public fun named_address(creator: address, seed: vector<u8>): address {
        object::create_object_address(&creator, seed)
    }

    fun init_gateway(cref: &object::ConstructorRef, owner: address, factory: address, public_deployment_status: bool): address {
        let s = object::generate_signer(cref);
        roles::init_ownable(&s, owner);
        roles::init_agent_role(&s);
        move_to(&s, TREXGateway {
            factory, public_deployment_status,
            deployment_fee: Fee { fee: 0, fee_token: @0x0, fee_collector: @0x0 },
            deployment_fee_enabled: false,
            deployers: table::new(), fee_discount: table::new(),
            extend_ref: object::generate_extend_ref(cref),
        });
        let gateway = signer::address_of(&s);
        event::emit(FactorySet { gateway, factory });
        event::emit(PublicDeploymentStatusSet { gateway, public_deployment_status });
        gateway
    }

    public entry fun create(caller: &signer, factory: address, public_deployment_status: bool) {
        create_gateway(caller, factory, public_deployment_status);
    }

    fun assert_admin(caller: &signer, gateway: address) {
        let who = signer::address_of(caller);
        assert!(roles::is_agent(gateway, who) || roles::is_owner(gateway, who), E_ONLY_ADMIN);
    }

    public entry fun set_factory(caller: &signer, gateway: address, factory: address) acquires TREXGateway {
        roles::assert_owner(caller, gateway);
        assert!(factory != @0x0, E_ZERO_ADDRESS);
        TREXGateway[gateway].factory = factory;
        event::emit(FactorySet { gateway, factory });
    }

    public entry fun set_public_deployment_status(caller: &signer, gateway: address, is_enabled: bool) acquires TREXGateway {
        roles::assert_owner(caller, gateway);
        let g = &mut TREXGateway[gateway];
        assert!(!(is_enabled && g.public_deployment_status), E_PUBLIC_ALREADY_ENABLED);
        assert!(!(!is_enabled && !g.public_deployment_status), E_PUBLIC_ALREADY_DISABLED);
        g.public_deployment_status = is_enabled;
        event::emit(PublicDeploymentStatusSet { gateway, public_deployment_status: is_enabled });
    }

    public entry fun transfer_factory_ownership(caller: &signer, gateway: address, new_owner: address) acquires TREXGateway {
        roles::assert_owner(caller, gateway);
        let s = object::generate_signer_for_extending(&TREXGateway[gateway].extend_ref);
        roles::transfer_ownership(&s, TREXGateway[gateway].factory, new_owner);
    }

    public entry fun enable_deployment_fee(caller: &signer, gateway: address, is_enabled: bool) acquires TREXGateway {
        roles::assert_owner(caller, gateway);
        let g = &mut TREXGateway[gateway];
        assert!(!(is_enabled && g.deployment_fee_enabled), E_FEES_ALREADY_ENABLED);
        assert!(!(!is_enabled && !g.deployment_fee_enabled), E_FEES_ALREADY_DISABLED);
        g.deployment_fee_enabled = is_enabled;
        event::emit(DeploymentFeeEnabled { gateway, is_enabled });
    }

    /// `fee_token` is the address of a fungible asset Metadata object.
    public entry fun set_deployment_fee(caller: &signer, gateway: address, fee: u64, fee_token: address, fee_collector: address) acquires TREXGateway {
        roles::assert_owner(caller, gateway);
        assert!(fee_token != @0x0 && fee_collector != @0x0, E_ZERO_ADDRESS);
        TREXGateway[gateway].deployment_fee = Fee { fee, fee_token, fee_collector };
        event::emit(DeploymentFeeSet { gateway, fee, fee_token, fee_collector });
    }

    public entry fun add_deployer(caller: &signer, gateway: address, deployer: address) acquires TREXGateway {
        assert_admin(caller, gateway);
        assert!(!is_deployer(gateway, deployer), E_DEPLOYER_EXISTS);
        TREXGateway[gateway].deployers.upsert(deployer, true);
        event::emit(DeployerAdded { gateway, deployer });
    }

    public entry fun batch_add_deployer(caller: &signer, gateway: address, deployers: vector<address>) acquires TREXGateway {
        assert_admin(caller, gateway);
        assert!(deployers.length() <= 500, E_BATCH_MAX_LENGTH);
        deployers.for_each(|d| {
            assert!(!is_deployer(gateway, d), E_DEPLOYER_EXISTS);
            TREXGateway[gateway].deployers.upsert(d, true);
            event::emit(DeployerAdded { gateway, deployer: d });
        });
    }

    public entry fun remove_deployer(caller: &signer, gateway: address, deployer: address) acquires TREXGateway {
        assert_admin(caller, gateway);
        assert!(is_deployer(gateway, deployer), E_DEPLOYER_DOES_NOT_EXIST);
        TREXGateway[gateway].deployers.remove(deployer);
        event::emit(DeployerRemoved { gateway, deployer });
    }

    public entry fun batch_remove_deployer(caller: &signer, gateway: address, deployers: vector<address>) acquires TREXGateway {
        assert_admin(caller, gateway);
        assert!(deployers.length() <= 500, E_BATCH_MAX_LENGTH);
        deployers.for_each(|d| {
            assert!(is_deployer(gateway, d), E_DEPLOYER_DOES_NOT_EXIST);
            TREXGateway[gateway].deployers.remove(d);
            event::emit(DeployerRemoved { gateway, deployer: d });
        });
    }

    /// Discount in basis points of 1/10000 (10000 = free).
    public entry fun apply_fee_discount(caller: &signer, gateway: address, deployer: address, discount: u16) acquires TREXGateway {
        assert_admin(caller, gateway);
        assert!(discount <= 10000, E_DISCOUNT_OUT_OF_RANGE);
        TREXGateway[gateway].fee_discount.upsert(deployer, discount);
        event::emit(FeeDiscountApplied { gateway, deployer, discount });
    }

    public entry fun batch_apply_fee_discount(caller: &signer, gateway: address, deployers: vector<address>, discounts: vector<u16>) acquires TREXGateway {
        assert_admin(caller, gateway);
        assert!(deployers.length() <= 500, E_BATCH_MAX_LENGTH);
        assert!(deployers.length() == discounts.length(), E_LENGTH_MISMATCH);
        for (i in 0..deployers.length()) {
            assert!(discounts[i] <= 10000, E_DISCOUNT_OUT_OF_RANGE);
            TREXGateway[gateway].fee_discount.upsert(deployers[i], discounts[i]);
            event::emit(FeeDiscountApplied { gateway, deployer: deployers[i], discount: discounts[i] });
        }
    }

    /// `deployTREXSuite` through the gateway (entry: plain arguments, no compliance modules).
    public entry fun deploy_trex_suite(
        caller: &signer, gateway: address,
        owner: address, name: String, symbol: String, decimals: u8, irs_address: address, onchain_id: address,
        ir_agents: vector<address>, token_agents: vector<address>,
        claim_topics: vector<u256>, issuers: vector<address>, issuer_claims: vector<vector<u256>>,
    ) acquires TREXGateway {
        let d = trex_factory::new_suite_details(owner, name, symbol, decimals, irs_address, onchain_id, ir_agents, token_agents, claim_topics, issuers, issuer_claims);
        deploy_suite(caller, gateway, d);
    }

    public fun deploy_suite(caller: &signer, gateway: address, d: SuiteDetails): address acquires TREXGateway {
        let sender = signer::address_of(caller);
        let (public_status, fee_enabled, fee) = {
            let g = &TREXGateway[gateway];
            (g.public_deployment_status, g.deployment_fee_enabled, g.deployment_fee)
        };
        let owner = trex_factory::suite_owner(&d);
        assert!(public_status || is_deployer(gateway, sender), E_PUBLIC_NOT_ALLOWED);
        assert!(!public_status || sender == owner || is_deployer(gateway, sender), E_CANNOT_DEPLOY_ON_BEHALF);
        let fee_applied = 0;
        if (fee_enabled && fee.fee > 0 && discount_of(gateway, sender) < 10000) {
            fee_applied = calculate_fee(gateway, sender);
            primary_fungible_store::transfer(caller, object::address_to_object<Metadata>(fee.fee_token), fee.fee_collector, fee_applied);
        };
        let salt = utils::concat(utils::address_to_hex_string(owner), trex_factory::suite_name(&d));
        let s = object::generate_signer_for_extending(&TREXGateway[gateway].extend_ref);
        let token = trex_factory::deploy_suite(&s, TREXGateway[gateway].factory, salt, d, vector[], vector[]);
        event::emit(GatewaySuiteDeploymentProcessed { gateway, requester: sender, intended_owner: owner, fee_applied });
        token
    }

    /// `batchDeployTREXSuite` (max 5)
    public fun batch_deploy_suite(caller: &signer, gateway: address, details: vector<SuiteDetails>) acquires TREXGateway {
        assert!(details.length() <= 5, E_BATCH_MAX_LENGTH);
        details.for_each(|d| { deploy_suite(caller, gateway, d); });
    }

    fun discount_of(gateway: address, deployer: address): u16 acquires TREXGateway {
        let t = &TREXGateway[gateway].fee_discount;
        if (t.contains(deployer)) *t.borrow(deployer) else 0
    }

    #[view]
    public fun calculate_fee(gateway: address, deployer: address): u64 acquires TREXGateway {
        let fee = TREXGateway[gateway].deployment_fee.fee;
        fee - (((discount_of(gateway, deployer) as u128) * (fee as u128) / 10000) as u64)
    }

    #[view]
    public fun is_deployer(gateway: address, deployer: address): bool acquires TREXGateway {
        let t = &TREXGateway[gateway].deployers;
        t.contains(deployer) && *t.borrow(deployer)
    }

    #[view]
    public fun get_public_deployment_status(gateway: address): bool acquires TREXGateway { TREXGateway[gateway].public_deployment_status }

    #[view]
    public fun get_factory(gateway: address): address acquires TREXGateway { TREXGateway[gateway].factory }

    #[view]
    /// (fee, fee_token, fee_collector)
    public fun get_deployment_fee(gateway: address): (u64, address, address) acquires TREXGateway {
        let f = TREXGateway[gateway].deployment_fee;
        (f.fee, f.fee_token, f.fee_collector)
    }

    #[view]
    public fun is_deployment_fee_enabled(gateway: address): bool acquires TREXGateway { TREXGateway[gateway].deployment_fee_enabled }
}
