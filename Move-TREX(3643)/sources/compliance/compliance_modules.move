/// Entry points to plug the built-in modules into a ModularCompliance (compliance owner).
/// They live here, not in each module, because the compliance engine calls back into the module
/// (`on_bind`) and Aptos forbids re-entering a module that is already executing.
/// Remove a module with `modular_compliance::remove_module(compliance, <module>::id())`.
module trex::compliance_modules {
    use trex::modular_compliance as mc;
    use trex::country_restrict_module;
    use trex::country_allow_module;
    use trex::max_balance_module;
    use trex::max_holders_module;
    use trex::supply_limit_module;
    use trex::transfer_approval_module;
    use trex::time_transfer_limits_module;
    use trex::exchange_monthly_limits_module;

    public entry fun add_country_restrict_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, country_restrict_module::descriptor());
    }
    public entry fun add_country_allow_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, country_allow_module::descriptor());
    }
    public entry fun add_max_balance_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, max_balance_module::descriptor());
    }
    public entry fun add_max_holders_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, max_holders_module::descriptor());
    }
    public entry fun add_supply_limit_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, supply_limit_module::descriptor());
    }
    public entry fun add_transfer_approval_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, transfer_approval_module::descriptor());
    }
    public entry fun add_time_transfer_limits_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, time_transfer_limits_module::descriptor());
    }
    public entry fun add_exchange_monthly_limits_module(caller: &signer, compliance: address) {
        mc::add_module(caller, compliance, exchange_monthly_limits_module::descriptor());
    }
}
