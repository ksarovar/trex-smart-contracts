//! Port of `legacy/features/CountryRestrictions.sol` + `legacy/test/CountryRestrictionsTest.sol`: blocks receivers from restricted countries.

#[starknet::contract]
pub mod CountryRestrictionsCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use crate::errors;
    use crate::interfaces::ICountryRestrictions;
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
        restricted_countries: Map<u16, bool>,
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
        AddedRestrictedCountry: AddedRestrictedCountry,
        RemovedRestrictedCountry: RemovedRestrictedCountry,
    }

    #[derive(Drop, starknet::Event)]
    struct AddedRestrictedCountry { country: u16 }
    #[derive(Drop, starknet::Event)]
    struct RemovedRestrictedCountry { country: u16 }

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
            self.compliance_check_on_country_restrictions(from, to, amount)
        }
    }

    #[abi(embed_v0)]
    impl CountryRestrictionsImpl of ICountryRestrictions<ContractState> {
        fn batch_restrict_countries(ref self: ContractState, countries: Array<u16>) {
            for c in countries.span() {
                self.add_country_restriction(*c);
            }
        }

        fn batch_unrestrict_countries(ref self: ContractState, countries: Array<u16>) {
            for c in countries.span() {
                self.remove_country_restriction(*c);
            }
        }

        fn add_country_restriction(ref self: ContractState, country: u16) {
            self.ownable.assert_only_owner();
            assert(!self.restricted_countries.read(country), errors::COUNTRY_RESTRICTED);
            self.restricted_countries.write(country, true);
            self.emit(AddedRestrictedCountry { country });
        }

        fn remove_country_restriction(ref self: ContractState, country: u16) {
            self.ownable.assert_only_owner();
            assert(self.restricted_countries.read(country), errors::COUNTRY_NOT_RESTRICTED);
            self.restricted_countries.write(country, false);
            self.emit(RemovedRestrictedCountry { country });
        }

        fn is_country_restricted(self: @ContractState, country: u16) -> bool {
            self.restricted_countries.read(country)
        }

        fn compliance_check_on_country_restrictions(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, value: u256) -> bool {
            !self.restricted_countries.read(self.basic.get_country(to))
        }
    }
}
