/// Port of `compliance/modular/ModularCompliance.sol` + `IModule` / `AbstractModule` (T-REX 4.1.3).
///
/// Solidity stores module *addresses* and calls them. On Aptos a module is plugged in as a
/// `ModuleDescriptor`: a set of function values (Move closures) pointing at `#[persistent]` functions of
/// any published module (this package's built-in modules or a third party's).
///
///  * `check(ctx)`                      = IModule.moduleCheck
///  * `on_transfer/on_mint/on_burn`     = moduleTransferAction / moduleMintAction / moduleBurnAction
///  * `on_bind/on_unbind`               = bindCompliance / unbindCompliance
///  * `can_bind`, `plug_and_play`       = canComplianceBind / isPlugAndPlay
///
/// Action hooks receive a `ComplianceCall` witness that only this module can create, which replaces
/// `onlyComplianceCall`. Hooks receive every value they need in `TransferCtx` (balances, countries,
/// identities...) because Aptos forbids calling back into a module that is already on the call stack.
/// `callModuleFunction(bytes)` is replaced by each module's own configuration entry functions, which call
/// `assert_module_admin` (compliance owner + module bound) and emit `ModuleInteraction`.
module trex::modular_compliance {
    use std::signer;
    use std::string::String;
    use aptos_framework::event;
    use aptos_framework::object;
    use trex::roles;
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};

    /// only owner or token can call
    const E_ONLY_OWNER_OR_TOKEN: u64 = 1;
    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 2;
    /// This token is not bound
    const E_TOKEN_NOT_BOUND: u64 = 3;
    /// module already bound
    const E_MODULE_ALREADY_BOUND: u64 = 4;
    /// cannot add more than 25 modules
    const E_TOO_MANY_MODULES: u64 = 5;
    /// compliance is not suitable for binding to the module
    const E_CANNOT_BIND: u64 = 6;
    /// module not bound
    const E_MODULE_NOT_BOUND: u64 = 7;
    /// error : this address is not a token bound to the compliance contract
    const E_NOT_BOUND_TOKEN: u64 = 8;
    /// invalid argument - no value transfer
    const E_NO_VALUE_TRANSFER: u64 = 9;
    /// invalid argument - no value mint
    const E_NO_VALUE_MINT: u64 = 10;
    /// invalid argument - no value burn
    const E_NO_VALUE_BURN: u64 = 11;
    /// address is not a ModularCompliance
    const E_NOT_COMPLIANCE: u64 = 12;
    /// Ownable: caller is not the owner (module configuration)
    const E_NOT_COMPLIANCE_OWNER: u64 = 13;
    /// This Agent is already registered
    const E_AGENT_ALREADY_REGISTERED: u64 = 14;
    /// This Agent is not registered yet
    const E_AGENT_NOT_REGISTERED: u64 = 15;

    const MAX_MODULES: u64 = 25;

    struct ModuleDescriptor has copy, drop, store {
        id: String,
        plug_and_play: bool,
        can_bind: |BindCtx| bool has copy + drop + store,
        check: |TransferCtx| bool has copy + drop + store,
        on_transfer: |ComplianceCall, TransferCtx| has copy + drop + store,
        on_mint: |ComplianceCall, TransferCtx| has copy + drop + store,
        on_burn: |ComplianceCall, TransferCtx| has copy + drop + store,
        on_bind: |ComplianceCall| has copy + drop + store,
        on_unbind: |ComplianceCall| has copy + drop + store,
    }

    struct ModularCompliance has key {
        token_bound: address,
        modules: vector<ModuleDescriptor>,
        /// Legacy `BasicCompliance` token-agent list (addTokenAgent / removeTokenAgent).
        token_agents: vector<address>,
    }

    #[event]
    struct TokenBound has drop, store { compliance: address, token: address }
    #[event]
    struct TokenUnbound has drop, store { compliance: address, token: address }
    #[event]
    struct ModuleAdded has drop, store { compliance: address, module_id: String }
    #[event]
    struct ModuleRemoved has drop, store { compliance: address, module_id: String }
    #[event]
    struct ModuleInteraction has drop, store { compliance: address, module_id: String, function_name: String }
    #[event]
    struct TokenAgentAdded has drop, store { compliance: address, agent: address }
    #[event]
    struct TokenAgentRemoved has drop, store { compliance: address, agent: address }

    // ------------------------------------------------------------------ construction helpers

    public fun new_module_descriptor(
        id: String,
        plug_and_play: bool,
        can_bind: |BindCtx| bool has copy + drop + store,
        check: |TransferCtx| bool has copy + drop + store,
        on_transfer: |ComplianceCall, TransferCtx| has copy + drop + store,
        on_mint: |ComplianceCall, TransferCtx| has copy + drop + store,
        on_burn: |ComplianceCall, TransferCtx| has copy + drop + store,
        on_bind: |ComplianceCall| has copy + drop + store,
        on_unbind: |ComplianceCall| has copy + drop + store,
    ): ModuleDescriptor {
        ModuleDescriptor { id, plug_and_play, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind }
    }

    // ------------------------------------------------------------------ accessors

    public fun descriptor_id(d: &ModuleDescriptor): String { d.id }

    // ------------------------------------------------------------------ lifecycle

    /// ModularComplianceProxy + init
    public fun create_compliance(_caller: &signer, owner: address): address {
        let cref = object::create_object(owner);
        init(&object::generate_signer(&cref), owner)
    }

    public entry fun create(caller: &signer) {
        create_compliance(caller, signer::address_of(caller));
    }

    public(package) fun init(object_signer: &signer, owner: address): address {
        roles::init_ownable(object_signer, owner);
        move_to(object_signer, ModularCompliance { token_bound: @0x0, modules: vector[], token_agents: vector[] });
        signer::address_of(object_signer)
    }

    fun assert_compliance(compliance: address) {
        assert!(exists<ModularCompliance>(compliance), E_NOT_COMPLIANCE);
    }

    /// `bindToken`: owner, or the token itself while no token is bound.
    public entry fun bind_token(caller: &signer, compliance: address, token: address) acquires ModularCompliance {
        assert_compliance(compliance);
        let sender = signer::address_of(caller);
        let mc = &mut ModularCompliance[compliance];
        assert!(roles::is_owner(compliance, sender) || (mc.token_bound == @0x0 && sender == token), E_ONLY_OWNER_OR_TOKEN);
        assert!(token != @0x0, E_ZERO_ADDRESS);
        mc.token_bound = token;
        event::emit(TokenBound { compliance, token });
    }

    /// `unbindToken`: owner or the token itself.
    public entry fun unbind_token(caller: &signer, compliance: address, token: address) acquires ModularCompliance {
        assert_compliance(compliance);
        let sender = signer::address_of(caller);
        assert!(roles::is_owner(compliance, sender) || sender == token, E_ONLY_OWNER_OR_TOKEN);
        let mc = &mut ModularCompliance[compliance];
        assert!(token == mc.token_bound, E_TOKEN_NOT_BOUND);
        assert!(token != @0x0, E_ZERO_ADDRESS);
        mc.token_bound = @0x0;
        event::emit(TokenUnbound { compliance, token });
    }

    /// `addModule` (owner). Not an entry function: function values cannot be transaction arguments.
    /// Built-in modules provide `add_to_compliance` entry functions; third-party modules can be added
    /// from a Move script or another module.
    public fun add_module(caller: &signer, compliance: address, descriptor: ModuleDescriptor) acquires ModularCompliance {
        assert_compliance(compliance);
        roles::assert_owner(caller, compliance);
        let token = ModularCompliance[compliance].token_bound;
        {
            let mc = &ModularCompliance[compliance];
            assert!(!mc.modules.any(|m| m.id == descriptor.id), E_MODULE_ALREADY_BOUND);
            assert!(mc.modules.length() < MAX_MODULES, E_TOO_MANY_MODULES);
        };
        if (!descriptor.plug_and_play) {
            assert!((descriptor.can_bind)(cx::new_bind_ctx(compliance, token)), E_CANNOT_BIND);
        };
        (descriptor.on_bind)(cx::new_call(compliance));
        let id = descriptor.id;
        ModularCompliance[compliance].modules.push_back(descriptor);
        event::emit(ModuleAdded { compliance, module_id: id });
    }

    /// `removeModule` (owner)
    public entry fun remove_module(caller: &signer, compliance: address, module_id: String) acquires ModularCompliance {
        assert_compliance(compliance);
        roles::assert_owner(caller, compliance);
        let mc = &mut ModularCompliance[compliance];
        let (found, i) = mc.modules.find(|m| m.id == module_id);
        assert!(found, E_MODULE_NOT_BOUND);
        let m = mc.modules.swap_remove(i);
        (m.on_unbind)(cx::new_call(compliance));
        event::emit(ModuleRemoved { compliance, module_id });
    }

    /// Guard for module configuration functions (replaces `callModuleFunction`: onlyOwner + bound module).
    public fun assert_module_admin(caller: &signer, compliance: address, module_id: String, function_name: String) acquires ModularCompliance {
        assert_compliance(compliance);
        assert!(roles::is_owner(compliance, signer::address_of(caller)), E_NOT_COMPLIANCE_OWNER);
        assert!(ModularCompliance[compliance].modules.any(|m| m.id == module_id), E_MODULE_NOT_BOUND);
        event::emit(ModuleInteraction { compliance, module_id, function_name });
    }

    // ------------------------------------------------------------------ legacy BasicCompliance token agents

    /// `addTokenAgent` (owner): extra addresses treated as token agents by agent-exempt modules.
    public entry fun add_token_agent(caller: &signer, compliance: address, agent: address) acquires ModularCompliance {
        assert_compliance(compliance);
        roles::assert_owner(caller, compliance);
        let mc = &mut ModularCompliance[compliance];
        assert!(!mc.token_agents.contains(&agent), E_AGENT_ALREADY_REGISTERED);
        mc.token_agents.push_back(agent);
        event::emit(TokenAgentAdded { compliance, agent });
    }

    /// `removeTokenAgent` (owner)
    public entry fun remove_token_agent(caller: &signer, compliance: address, agent: address) acquires ModularCompliance {
        assert_compliance(compliance);
        roles::assert_owner(caller, compliance);
        let mc = &mut ModularCompliance[compliance];
        let (found, i) = mc.token_agents.index_of(&agent);
        assert!(found, E_AGENT_NOT_REGISTERED);
        mc.token_agents.swap_remove(i);
        event::emit(TokenAgentRemoved { compliance, agent });
    }

    #[view]
    /// `isTokenAgent`: listed on this compliance, or an agent of the bound token.
    public fun is_token_agent(compliance: address, agent: address): bool acquires ModularCompliance {
        if (!exists<ModularCompliance>(compliance)) return false;
        let mc = &ModularCompliance[compliance];
        mc.token_agents.contains(&agent) || (mc.token_bound != @0x0 && roles::is_agent(mc.token_bound, agent))
    }

    #[view]
    /// `isTokenBound`
    public fun is_token_bound(compliance: address, token: address): bool acquires ModularCompliance {
        exists<ModularCompliance>(compliance) && ModularCompliance[compliance].token_bound == token
    }

    // ------------------------------------------------------------------ token hooks

    fun assert_token(caller: &signer, compliance: address) acquires ModularCompliance {
        assert_compliance(compliance);
        assert!(signer::address_of(caller) == ModularCompliance[compliance].token_bound, E_NOT_BOUND_TOKEN);
    }

    /// `transferred` (bound token only)
    public fun transferred(token_signer: &signer, compliance: address, ctx: TransferCtx) acquires ModularCompliance {
        assert_token(token_signer, compliance);
        assert!(cx::ctx_from(&ctx) != @0x0 && cx::ctx_to(&ctx) != @0x0, E_ZERO_ADDRESS);
        assert!(cx::ctx_amount(&ctx) > 0, E_NO_VALUE_TRANSFER);
        let modules = ModularCompliance[compliance].modules;
        modules.for_each(|m| (m.on_transfer)(cx::new_call(compliance), ctx));
    }

    /// `created` (bound token only)
    public fun created(token_signer: &signer, compliance: address, ctx: TransferCtx) acquires ModularCompliance {
        assert_token(token_signer, compliance);
        assert!(cx::ctx_to(&ctx) != @0x0, E_ZERO_ADDRESS);
        assert!(cx::ctx_amount(&ctx) > 0, E_NO_VALUE_MINT);
        let modules = ModularCompliance[compliance].modules;
        modules.for_each(|m| (m.on_mint)(cx::new_call(compliance), ctx));
    }

    /// `destroyed` (bound token only)
    public fun destroyed(token_signer: &signer, compliance: address, ctx: TransferCtx) acquires ModularCompliance {
        assert_token(token_signer, compliance);
        assert!(cx::ctx_from(&ctx) != @0x0, E_ZERO_ADDRESS);
        assert!(cx::ctx_amount(&ctx) > 0, E_NO_VALUE_BURN);
        let modules = ModularCompliance[compliance].modules;
        modules.for_each(|m| (m.on_burn)(cx::new_call(compliance), ctx));
    }

    /// `canTransfer`: true only if every module's check passes.
    public fun can_transfer(compliance: address, ctx: TransferCtx): bool acquires ModularCompliance {
        assert_compliance(compliance);
        let modules = ModularCompliance[compliance].modules;
        modules.all(|m| (m.check)(ctx))
    }

    // ------------------------------------------------------------------ views

    #[view]
    public fun get_modules(compliance: address): vector<String> acquires ModularCompliance {
        assert_compliance(compliance);
        ModularCompliance[compliance].modules.map_ref(|m| m.id)
    }

    #[view]
    public fun is_module_bound(compliance: address, module_id: String): bool acquires ModularCompliance {
        exists<ModularCompliance>(compliance) && ModularCompliance[compliance].modules.any(|m| m.id == module_id)
    }

    #[view]
    public fun get_token_bound(compliance: address): address acquires ModularCompliance {
        assert_compliance(compliance);
        ModularCompliance[compliance].token_bound
    }

    #[view]
    public fun is_compliance(compliance: address): bool {
        exists<ModularCompliance>(compliance)
    }
}
