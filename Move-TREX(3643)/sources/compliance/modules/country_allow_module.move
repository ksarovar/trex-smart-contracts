/// Port of `compliance/legacy/features/CountryWhitelisting.sol`: only receivers from whitelisted countries.
module trex::country_allow_module {
    use std::string::{Self, String};
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use trex::modular_compliance::{Self as mc, ModuleDescriptor};
    use trex::compliance_ctx::{Self as cx, TransferCtx, BindCtx, ComplianceCall};

    /// country already whitelisted
    const E_ALREADY_WHITELISTED: u64 = 1;
    /// country not whitelisted
    const E_NOT_WHITELISTED: u64 = 2;
    /// compliance already bound
    const E_ALREADY_BOUND: u64 = 3;

    const MODULE_ID: vector<u8> = b"trex::country_allow_module";

    struct State has key {
        bound: Table<address, bool>,
        whitelisted: Table<address, vector<u16>>,
    }

    #[event]
    struct WhitelistedCountry has drop, store { compliance: address, country: u16 }
    #[event]
    struct UnWhitelistedCountry has drop, store { compliance: address, country: u16 }

    fun init_module(publisher: &signer) {
        move_to(publisher, State { bound: table::new(), whitelisted: table::new() });
    }

    #[test_only]
    public fun init_for_test(publisher: &signer) { init_module(publisher) }

    public fun id(): String { string::utf8(MODULE_ID) }

    public fun descriptor(): ModuleDescriptor {
        mc::new_module_descriptor(id(), true, can_bind, check, on_transfer, on_mint, on_burn, on_bind, on_unbind)
    }

    // ------------------------------------------------------------------ configuration (compliance owner)

    public entry fun whitelist_country(caller: &signer, compliance: address, country: u16) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"whitelist_country"));
        add_internal(compliance, country);
    }

    public entry fun un_whitelist_country(caller: &signer, compliance: address, country: u16) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"un_whitelist_country"));
        remove_internal(compliance, country);
    }

    public entry fun batch_whitelist_countries(caller: &signer, compliance: address, countries: vector<u16>) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"batch_whitelist_countries"));
        countries.for_each(|c| add_internal(compliance, c));
    }

    public entry fun batch_un_whitelist_countries(caller: &signer, compliance: address, countries: vector<u16>) acquires State {
        mc::assert_module_admin(caller, compliance, id(), string::utf8(b"batch_un_whitelist_countries"));
        countries.for_each(|c| remove_internal(compliance, c));
    }

    fun add_internal(compliance: address, country: u16) acquires State {
        let s = &mut State[@trex];
        if (!s.whitelisted.contains(compliance)) { s.whitelisted.add(compliance, vector[]); };
        let list = s.whitelisted.borrow_mut(compliance);
        assert!(!list.contains(&country), E_ALREADY_WHITELISTED);
        list.push_back(country);
        event::emit(WhitelistedCountry { compliance, country });
    }

    fun remove_internal(compliance: address, country: u16) acquires State {
        let s = &mut State[@trex];
        assert!(s.whitelisted.contains(compliance), E_NOT_WHITELISTED);
        let list = s.whitelisted.borrow_mut(compliance);
        let (found, i) = list.index_of(&country);
        assert!(found, E_NOT_WHITELISTED);
        list.swap_remove(i);
        event::emit(UnWhitelistedCountry { compliance, country });
    }

    #[view]
    public fun is_country_whitelisted(compliance: address, country: u16): bool acquires State {
        let s = &State[@trex];
        s.whitelisted.contains(compliance) && s.whitelisted.borrow(compliance).contains(&country)
    }

    // ------------------------------------------------------------------ module hooks

    #[persistent]
    public fun can_bind(_ctx: BindCtx): bool { true }

    #[persistent]
    public fun check(ctx: TransferCtx): bool acquires State {
        is_country_whitelisted(cx::ctx_compliance(&ctx), cx::ctx_to_country(&ctx))
    }

    #[persistent]
    public fun on_transfer(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent]
    public fun on_mint(_call: ComplianceCall, _ctx: TransferCtx) {}
    #[persistent]
    public fun on_burn(_call: ComplianceCall, _ctx: TransferCtx) {}

    #[persistent]
    public fun on_bind(call: ComplianceCall) acquires State {
        let c = cx::call_compliance(&call);
        let s = &mut State[@trex];
        assert!(!(s.bound.contains(c) && *s.bound.borrow(c)), E_ALREADY_BOUND);
        s.bound.upsert(c, true);
    }

    #[persistent]
    public fun on_unbind(call: ComplianceCall) acquires State {
        State[@trex].bound.upsert(cx::call_compliance(&call), false);
    }

    #[view]
    public fun is_compliance_bound(compliance: address): bool acquires State {
        let s = &State[@trex];
        s.bound.contains(compliance) && *s.bound.borrow(compliance)
    }
}
