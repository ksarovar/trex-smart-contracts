/// Port of `factory/TREXFactory.sol` (T-REX 4.1.3): deploys and wires a complete suite in one transaction.
/// Components are named objects of the factory (seed derived from the salt), the analogue of CREATE2.
/// Implementation Authority / proxies are not needed: Aptos packages are upgradeable in place.
module trex::trex_factory {
    use std::signer;
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::object::{Self, ExtendRef};
    use trex::roles;
    use trex::id_factory;
    use trex::token;
    use trex::identity_registry as ir;
    use trex::identity_registry_storage as irs;
    use trex::claim_topics_registry as ctr;
    use trex::trusted_issuers_registry as tir;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};

    /// token already deployed
    const E_TOKEN_ALREADY_DEPLOYED: u64 = 1;
    /// claim pattern not valid
    const E_CLAIM_PATTERN: u64 = 2;
    /// max 5 claim issuers at deployment
    const E_MAX_ISSUERS: u64 = 3;
    /// max 5 claim topics at deployment
    const E_MAX_TOPICS: u64 = 4;
    /// max 5 agents at deployment
    const E_MAX_AGENTS: u64 = 5;
    /// max 30 module actions at deployment
    const E_MAX_MODULES: u64 = 6;
    /// invalid compliance pattern
    const E_COMPLIANCE_PATTERN: u64 = 7;
    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 8;
    /// address is not a TREXFactory
    const E_NOT_FACTORY: u64 = 9;

    /// `ITREXFactory.TokenDetails` + `ClaimDetails`
    struct SuiteDetails has copy, drop, store {
        owner: address,
        name: String,
        symbol: String,
        decimals: u8,
        /// existing IdentityRegistryStorage (owned by this factory) or @0x0 to deploy a new one
        irs: address,
        /// existing token ONCHAINID or @0x0 to create one through the IdFactory
        onchain_id: address,
        ir_agents: vector<address>,
        token_agents: vector<address>,
        claim_topics: vector<u256>,
        issuers: vector<address>,
        issuer_claims: vector<vector<u256>>,
    }

    struct TREXFactory has key {
        id_factory: address,
        token_deployed: Table<String, address>,
        extend_ref: ExtendRef,
    }

    #[event]
    struct TREXSuiteDeployed has drop, store {
        factory: address, token: address, ir: address, irs: address, tir: address, ctr: address, mc: address, salt: String,
    }
    #[event]
    struct IdFactorySet has drop, store { factory: address, id_factory: address }
    #[event]
    struct Deployed has drop, store { factory: address, addr: address }

    public fun new_suite_details(
        owner: address, name: String, symbol: String, decimals: u8, irs: address, onchain_id: address,
        ir_agents: vector<address>, token_agents: vector<address>,
        claim_topics: vector<u256>, issuers: vector<address>, issuer_claims: vector<vector<u256>>,
    ): SuiteDetails {
        SuiteDetails { owner, name, symbol, decimals, irs, onchain_id, ir_agents, token_agents, claim_topics, issuers, issuer_claims }
    }

    public fun suite_owner(d: &SuiteDetails): address { d.owner }
    public fun suite_name(d: &SuiteDetails): String { d.name }

    public fun create_factory(caller: &signer, id_factory_address: address): address {
        let owner = signer::address_of(caller);
        let cref = object::create_object(owner);
        init_factory(&cref, owner, id_factory_address)
    }

    /// Deterministic deployment: address = `named_address(creator, seed)`. Used by the deploy script.
    public entry fun create_named(caller: &signer, id_factory_address: address, seed: vector<u8>) {
        let cref = object::create_named_object(caller, seed);
        init_factory(&cref, signer::address_of(caller), id_factory_address);
    }

    #[view]
    public fun named_address(creator: address, seed: vector<u8>): address {
        object::create_object_address(&creator, seed)
    }

    fun init_factory(cref: &object::ConstructorRef, owner: address, id_factory_address: address): address {
        assert!(id_factory_address != @0x0, E_ZERO_ADDRESS);
        let s = object::generate_signer(cref);
        roles::init_ownable(&s, owner);
        move_to(&s, TREXFactory { id_factory: id_factory_address, token_deployed: table::new(), extend_ref: object::generate_extend_ref(cref) });
        let factory = signer::address_of(&s);
        event::emit(IdFactorySet { factory, id_factory: id_factory_address });
        factory
    }

    public entry fun create(caller: &signer, id_factory_address: address) {
        create_factory(caller, id_factory_address);
    }

    fun factory_signer(factory: address): signer acquires TREXFactory {
        object::generate_signer_for_extending(&TREXFactory[factory].extend_ref)
    }

    fun seed(salt: &String, kind: vector<u8>): vector<u8> {
        let b = b"TREX::";
        b.append(*salt.bytes());
        b.append(b"::");
        b.append(kind);
        b
    }

    /// `deployTREXSuite` without compliance modules (entry: all arguments are plain values).
    public entry fun deploy_trex_suite(
        caller: &signer, factory: address, salt: String,
        owner: address, name: String, symbol: String, decimals: u8, irs_address: address, onchain_id: address,
        ir_agents: vector<address>, token_agents: vector<address>,
        claim_topics: vector<u256>, issuers: vector<address>, issuer_claims: vector<vector<u256>>,
    ) acquires TREXFactory {
        let d = new_suite_details(owner, name, symbol, decimals, irs_address, onchain_id, ir_agents, token_agents, claim_topics, issuers, issuer_claims);
        deploy_suite(caller, factory, salt, d, vector[], vector[]);
    }

    /// Full `deployTREXSuite`: `modules` are added to the compliance, then `settings[i]` (closures receiving
    /// the factory signer and the compliance address) configure them, like `complianceSettings` calldata.
    public fun deploy_suite(
        caller: &signer, factory: address, salt: String, d: SuiteDetails,
        modules: vector<ModuleDescriptor>, settings: vector<|&signer, address|>,
    ): address acquires TREXFactory {
        assert!(exists<TREXFactory>(factory), E_NOT_FACTORY);
        roles::assert_owner(caller, factory);
        assert!(!TREXFactory[factory].token_deployed.contains(salt), E_TOKEN_ALREADY_DEPLOYED);
        assert!(d.issuers.length() == d.issuer_claims.length(), E_CLAIM_PATTERN);
        assert!(d.issuers.length() <= 5, E_MAX_ISSUERS);
        assert!(d.claim_topics.length() <= 5, E_MAX_TOPICS);
        assert!(d.ir_agents.length() <= 5 && d.token_agents.length() <= 5, E_MAX_AGENTS);
        assert!(modules.length() <= 30, E_MAX_MODULES);
        assert!(modules.length() >= settings.length(), E_COMPLIANCE_PATTERN);

        let fs = factory_signer(factory);
        let me = factory;

        let tir_ref = object::create_named_object(&fs, seed(&salt, b"TIR"));
        let tir_addr = tir::init(&object::generate_signer(&tir_ref), me);
        let ctr_ref = object::create_named_object(&fs, seed(&salt, b"CTR"));
        let ctr_addr = ctr::init(&object::generate_signer(&ctr_ref), me);
        let mc_ref = object::create_named_object(&fs, seed(&salt, b"MC"));
        let mc_addr = mc::init(&object::generate_signer(&mc_ref), me);
        let irs_addr = if (d.irs == @0x0) {
            let irs_ref = object::create_named_object(&fs, seed(&salt, b"IRS"));
            irs::init(&object::generate_signer(&irs_ref), me)
        } else d.irs;
        let ir_ref = object::create_named_object(&fs, seed(&salt, b"IR"));
        let ir_addr = ir::init(&ir_ref, me, tir_addr, ctr_addr, irs_addr);
        let token_ref = object::create_named_object(&fs, seed(&salt, b"TOKEN"));
        let token_addr = token::init_token(&token_ref, me, ir_addr, mc_addr, d.name, d.symbol, d.decimals, d.onchain_id);
        vector[tir_addr, ctr_addr, mc_addr, ir_addr, token_addr].for_each(|a| event::emit(Deployed { factory, addr: a }));
        if (d.irs == @0x0) event::emit(Deployed { factory, addr: irs_addr });

        if (d.onchain_id == @0x0) {
            let token_id = id_factory::create_token_identity_for(&fs, TREXFactory[factory].id_factory, token_addr, d.owner, salt);
            token::set_onchain_id(&fs, token_addr, token_id);
        };
        d.claim_topics.for_each(|t| ctr::add_claim_topic(&fs, ctr_addr, t));
        for (i in 0..d.issuers.length()) {
            tir::add_trusted_issuer(&fs, tir_addr, d.issuers[i], d.issuer_claims[i]);
        };
        irs::bind_identity_registry(&fs, irs_addr, ir_addr);
        roles::add_agent(&fs, ir_addr, token_addr);
        d.ir_agents.for_each(|a| roles::add_agent(&fs, ir_addr, a));
        d.token_agents.for_each(|a| roles::add_agent(&fs, token_addr, a));
        modules.for_each(|m| {
            if (!mc::is_module_bound(mc_addr, mc::descriptor_id(&m))) mc::add_module(&fs, mc_addr, m);
        });
        settings.for_each(|f| f(&fs, mc_addr));

        TREXFactory[factory].token_deployed.add(salt, token_addr);
        vector[token_addr, ir_addr, tir_addr, ctr_addr, mc_addr].for_each(|a| roles::transfer_ownership(&fs, a, d.owner));
        event::emit(TREXSuiteDeployed { factory, token: token_addr, ir: ir_addr, irs: irs_addr, tir: tir_addr, ctr: ctr_addr, mc: mc_addr, salt });
        token_addr
    }

    /// `recoverContractOwnership` (owner): hand a contract owned by the factory (e.g. the IRS) to `new_owner`.
    public entry fun recover_contract_ownership(caller: &signer, factory: address, contract: address, new_owner: address) acquires TREXFactory {
        roles::assert_owner(caller, factory);
        roles::transfer_ownership(&factory_signer(factory), contract, new_owner);
    }

    public entry fun set_id_factory(caller: &signer, factory: address, id_factory_address: address) acquires TREXFactory {
        roles::assert_owner(caller, factory);
        assert!(id_factory_address != @0x0, E_ZERO_ADDRESS);
        TREXFactory[factory].id_factory = id_factory_address;
        event::emit(IdFactorySet { factory, id_factory: id_factory_address });
    }

    #[view]
    public fun get_id_factory(factory: address): address acquires TREXFactory { TREXFactory[factory].id_factory }

    #[view]
    public fun get_token(factory: address, salt: String): address acquires TREXFactory {
        let t = &TREXFactory[factory].token_deployed;
        if (t.contains(salt)) *t.borrow(salt) else @0x0
    }

    #[view]
    /// Address the suite component `kind` ("TOKEN", "IR", "IRS", "TIR", "CTR", "MC") will have for `salt`.
    public fun predict_address(factory: address, salt: String, kind: String): address {
        object::create_object_address(&factory, seed(&salt, *kind.bytes()))
    }

    #[view]
    public fun version(): String { string::utf8(b"4.1.3") }
}
