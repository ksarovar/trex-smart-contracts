pub mod errors;
pub mod interfaces;
pub mod utils;
pub mod components {
    pub mod agent_role;
    pub mod authority;
}
pub mod onchainid {
    pub mod identity_component;
    pub mod identity;
    pub mod claim_issuer;
    pub mod implementation_authority;
    pub mod id_factory;
    pub mod gateway;
    pub mod verifier;
}
pub mod registry {
    pub mod claim_topics_registry;
    pub mod trusted_issuers_registry;
    pub mod identity_registry_storage;
    pub mod identity_registry;
}
pub mod compliance {
    pub mod modular {
        pub mod abstract_module;
        pub mod modular_compliance;
        pub mod test_module;
        pub mod max_holders_module;
    }
    pub mod legacy {
        pub mod basic_compliance;
        pub mod default_compliance;
        pub mod country_restrictions;
        pub mod country_whitelisting;
        pub mod max_balance;
        pub mod supply_limit;
        pub mod approve_transfer;
        pub mod day_month_limits;
        pub mod exchange_monthly_limits;
    }
}
pub mod token {
    pub mod token;
}
pub mod proxy {
    pub mod trex_implementation_authority;
    pub mod ia_factory;
}
pub mod factory {
    pub mod trex_factory;
    pub mod trex_gateway;
}

pub mod mocks {
    pub mod upgrade_probe;
}
