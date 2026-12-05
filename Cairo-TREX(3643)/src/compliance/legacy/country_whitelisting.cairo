//! Port of `legacy/features/CountryWhitelisting.sol` + its Test wrapper: only receivers from whitelisted countries.

#[starknet::contract]
pub mod CountryWhitelistingCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use crate::errors;
    use crate::interfaces::ICountryWhitelisting;
    use crate::compliance::legacy::basic_compliance::BasicComplianceComponent;
    use crate::components::agent_role::AgentRoleComponent;
    use crate::interfaces::ICompliance;

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    component!(path: AgentRoleComponent, storage: agent_role, event: AgentRoleEvent);
    component!(path: BasicComplianceComponent, storage: basic, event: BasicComplianceEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;
    #[abi(embed_v0)]
    impl AgentRoleImpl = AgentRoleComponent::AgentRoleImpl<ContractState>;
    #[abi(embed_v0)]
    impl BasicComplianceImpl = BasicComplianceComponent::BasicComplianceImpl<ContractState>;
    impl BasicInternalImpl = BasicComplianceComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        #[substorage(v0)]
        agent_role: AgentRoleComponent::Storage,
        #[substorage(v0)]
        basic: BasicComplianceComponent::Storage,
        whitelisted_countries: Map<u16, bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        #[flat]
        AgentRoleEvent: AgentRoleComponent::Event,
        #[flat]
        BasicComplianceEvent: BasicComplianceComponent::Event,
        WhitelistedCountry: WhitelistedCountry,
        UnWhitelistedCountry: UnWhitelistedCountry,
    }

    #[derive(Drop, starknet::Event)]
    struct WhitelistedCountry { country: u16 }
    #[derive(Drop, starknet::Event)]
    struct UnWhitelistedCountry { country: u16 }

    #[constructor]
    fn constructor(ref self: ContractState, owner: starknet::ContractAddress) {
        self.ownable.initializer(owner);
    }

    #[abi(embed_v0)]
    impl ComplianceImpl of ICompliance<ContractState> {
        fn bind_token(ref self: ContractState, token: starknet::ContractAddress) {
            let owner = self.ownable.owner();
            self.basic.bind_token(owner, token);
        }

        fn unbind_token(ref self: ContractState, token: starknet::ContractAddress) {
            let owner = self.ownable.owner();
            self.basic.unbind_token(owner, token);
        }

        fn transferred(ref self: ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn created(ref self: ContractState, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn destroyed(ref self: ContractState, from: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn can_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) -> bool {
            self.compliance_check_on_country_whitelisting(from, to, amount)
        }
    }

    #[abi(embed_v0)]
    impl CountryWhitelistingImpl of ICountryWhitelisting<ContractState> {
        fn batch_whitelist_countries(ref self: ContractState, countries: Array<u16>) {
            for c in countries.span() {
                self.whitelist_country(*c);
            }
        }

        fn batch_un_whitelist_countries(ref self: ContractState, countries: Array<u16>) {
            for c in countries.span() {
                self.un_whitelist_country(*c);
            }
        }

        fn whitelist_country(ref self: ContractState, country: u16) {
            self.ownable.assert_only_owner();
            assert(!self.whitelisted_countries.read(country), errors::COUNTRY_WHITELISTED);
            self.whitelisted_countries.write(country, true);
            self.emit(WhitelistedCountry { country });
        }

        fn un_whitelist_country(ref self: ContractState, country: u16) {
            self.ownable.assert_only_owner();
            assert(self.whitelisted_countries.read(country), errors::COUNTRY_NOT_WHITELISTED);
            self.whitelisted_countries.write(country, false);
            self.emit(UnWhitelistedCountry { country });
        }

        fn is_country_whitelisted(self: @ContractState, country: u16) -> bool {
            self.whitelisted_countries.read(country)
        }

        fn compliance_check_on_country_whitelisting(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, value: u256) -> bool {
            self.whitelisted_countries.read(self.basic.get_country(to))
        }
    }
}
