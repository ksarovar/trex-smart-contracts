//! Port of `legacy/features/ExchangeMonthlyLimits.sol` + its Test wrapper: limits how much an investor can send to a
//! tagged exchange ONCHAINID per 30 days.
//!
//! DELIBERATE FIX: the Solidity code calls `_increaseExchangeCounters(senderIdentity, receiverIdentity, v)` although the
//! parameters are `(exchangeID, investorID)`, so its 30-day counter never accumulates (proved by the Hardhat test-bed).
//! This port records the counter under [exchange][investor], so both caps work.

#[starknet::contract]
pub mod ExchangeMonthlyLimitsCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use starknet::get_block_timestamp;
    use crate::errors;
    use crate::interfaces::IExchangeMonthlyLimits;
    use crate::utils::zero;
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
        exchange_monthly_limit: Map<starknet::ContractAddress, u256>,
        exchange_counters: Map<(starknet::ContractAddress, starknet::ContractAddress), ExchangeTransferCounter>,
        exchange_ids: Map<starknet::ContractAddress, bool>,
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
        ExchangeMonthlyLimitUpdated: ExchangeMonthlyLimitUpdated,
        ExchangeIDAdded: ExchangeIDAdded,
        ExchangeIDRemoved: ExchangeIDRemoved,
    }

    #[derive(Copy, Drop, Serde, starknet::Store)]
    struct ExchangeTransferCounter { monthly_count: u256, monthly_timer: u64 }

    #[derive(Drop, starknet::Event)]
    struct ExchangeMonthlyLimitUpdated { exchange_id: starknet::ContractAddress, new_exchange_monthly_limit: u256 }
    #[derive(Drop, starknet::Event)]
    struct ExchangeIDAdded { new_exchange_id: starknet::ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ExchangeIDRemoved { exchange_id: starknet::ContractAddress }

    const MONTH: u64 = 2592000;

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
            let sender_id = self.basic.get_identity(from);
            let receiver_id = self.basic.get_identity(to);
            if self.exchange_ids.read(receiver_id) && !self.basic._is_token_agent(from) {
                // counter keyed [exchange][investor] (fixed argument order)
                let now = get_block_timestamp();
                let mut c = self.exchange_counters.read((receiver_id, sender_id));
                if c.monthly_timer <= now {
                    c.monthly_timer = now + MONTH;
                    c.monthly_count = 0;
                }
                if c.monthly_count + amount <= self.exchange_monthly_limit.read(receiver_id) {
                    c.monthly_count += amount;
                }
                self.exchange_counters.write((receiver_id, sender_id), c);
            }
        }

        fn created(ref self: ContractState, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn destroyed(ref self: ContractState, from: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn can_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) -> bool {
            self.compliance_check_on_exchange_monthly_limits(from, to, amount)
        }
    }

    #[abi(embed_v0)]
    impl ExchangeMonthlyLimitsImpl of IExchangeMonthlyLimits<ContractState> {
        fn set_exchange_monthly_limit(ref self: ContractState, exchange_id: starknet::ContractAddress, new_exchange_monthly_limit: u256) {
            self.ownable.assert_only_owner();
            self.exchange_monthly_limit.write(exchange_id, new_exchange_monthly_limit);
            self.emit(ExchangeMonthlyLimitUpdated { exchange_id, new_exchange_monthly_limit });
        }

        fn add_exchange_id(ref self: ContractState, exchange_id: starknet::ContractAddress) {
            self.ownable.assert_only_owner();
            assert(!self.exchange_ids.read(exchange_id), errors::ALREADY_EXCHANGE);
            self.exchange_ids.write(exchange_id, true);
            self.emit(ExchangeIDAdded { new_exchange_id: exchange_id });
        }

        fn remove_exchange_id(ref self: ContractState, exchange_id: starknet::ContractAddress) {
            self.ownable.assert_only_owner();
            assert(self.exchange_ids.read(exchange_id), errors::NOT_EXCHANGE);
            self.exchange_ids.write(exchange_id, false);
            self.emit(ExchangeIDRemoved { exchange_id });
        }

        fn is_exchange_id(self: @ContractState, exchange_id: starknet::ContractAddress) -> bool {
            self.exchange_ids.read(exchange_id)
        }

        fn get_monthly_counter(self: @ContractState, exchange_id: starknet::ContractAddress, investor_id: starknet::ContractAddress) -> u256 {
            self.exchange_counters.read((exchange_id, investor_id)).monthly_count
        }

        fn get_monthly_timer(self: @ContractState, exchange_id: starknet::ContractAddress, investor_id: starknet::ContractAddress) -> u64 {
            self.exchange_counters.read((exchange_id, investor_id)).monthly_timer
        }

        fn get_exchange_monthly_limit(self: @ContractState, exchange_id: starknet::ContractAddress) -> u256 {
            self.exchange_monthly_limit.read(exchange_id)
        }

        fn compliance_check_on_exchange_monthly_limits(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, value: u256) -> bool {
            if self.basic._is_token_agent(from) || from == zero() {
                return true;
            }
            let receiver_id = self.basic.get_identity(to);
            if !self.exchange_ids.read(receiver_id) {
                return true;
            }
            let limit = self.exchange_monthly_limit.read(receiver_id);
            if value > limit {
                return false;
            }
            let c = self.exchange_counters.read((receiver_id, self.basic.get_identity(from)));
            let month_finished = c.monthly_timer <= get_block_timestamp();
            !(!month_finished && c.monthly_count + value > limit)
        }
    }
}
