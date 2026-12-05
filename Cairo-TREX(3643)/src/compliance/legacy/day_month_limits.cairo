//! Port of `legacy/features/DayMonthLimits.sol` + its Test wrapper: daily and 30-day limits per sender ONCHAINID; token agents exempt.

#[starknet::contract]
pub mod DayMonthLimitsCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::get_block_timestamp;
    use crate::interfaces::IDayMonthLimits;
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
        daily_limit: u256,
        monthly_limit: u256,
        users_counters: Map<starknet::ContractAddress, TransferCounter>,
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
        DailyLimitUpdated: DailyLimitUpdated,
        MonthlyLimitUpdated: MonthlyLimitUpdated,
    }

    #[derive(Copy, Drop, Serde, starknet::Store)]
    struct TransferCounter { daily_count: u256, monthly_count: u256, daily_timer: u64, monthly_timer: u64 }

    #[derive(Drop, starknet::Event)]
    struct DailyLimitUpdated { new_daily_limit: u256 }
    #[derive(Drop, starknet::Event)]
    struct MonthlyLimitUpdated { new_monthly_limit: u256 }

    const DAY: u64 = 86400;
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
            // `_increaseCounters(from, value)`
            let identity = self.basic.get_identity(from);
            let now = get_block_timestamp();
            let mut c = self.users_counters.read(identity);
            if c.daily_timer <= now {
                c.daily_timer = now + DAY;
                c.daily_count = 0;
            }
            if c.monthly_timer <= now {
                c.monthly_timer = now + MONTH;
                c.monthly_count = 0;
            }
            if c.daily_count + amount <= self.daily_limit.read() {
                c.daily_count += amount;
            }
            if c.monthly_count + amount <= self.monthly_limit.read() {
                c.monthly_count += amount;
            }
            self.users_counters.write(identity, c);
        }

        fn created(ref self: ContractState, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn destroyed(ref self: ContractState, from: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn can_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) -> bool {
            self.compliance_check_on_day_month_limits(from, to, amount)
        }
    }

    #[abi(embed_v0)]
    impl DayMonthLimitsImpl of IDayMonthLimits<ContractState> {
        fn set_daily_limit(ref self: ContractState, new_daily_limit: u256) {
            self.ownable.assert_only_owner();
            self.daily_limit.write(new_daily_limit);
            self.emit(DailyLimitUpdated { new_daily_limit });
        }

        fn set_monthly_limit(ref self: ContractState, new_monthly_limit: u256) {
            self.ownable.assert_only_owner();
            self.monthly_limit.write(new_monthly_limit);
            self.emit(MonthlyLimitUpdated { new_monthly_limit });
        }

        fn daily_limit(self: @ContractState) -> u256 { self.daily_limit.read() }
        fn monthly_limit(self: @ContractState) -> u256 { self.monthly_limit.read() }

        fn users_counters(self: @ContractState, identity: starknet::ContractAddress) -> (u256, u256, u64, u64) {
            let c = self.users_counters.read(identity);
            (c.daily_count, c.monthly_count, c.daily_timer, c.monthly_timer)
        }

        fn compliance_check_on_day_month_limits(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, value: u256) -> bool {
            if self.basic._is_token_agent(from) {
                return true;
            }
            let daily = self.daily_limit.read();
            let monthly = self.monthly_limit.read();
            if value > daily {
                return false;
            }
            let c = self.users_counters.read(self.basic.get_identity(from));
            let now = get_block_timestamp();
            let day_finished = c.daily_timer <= now;
            let month_finished = c.monthly_timer <= now;
            if !day_finished && (c.daily_count + value > daily || c.monthly_count + value > monthly) {
                return false;
            }
            if day_finished && value + c.monthly_count > monthly {
                return month_finished;
            }
            true
        }
    }
}
