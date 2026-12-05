//! Port of `legacy/features/ApproveTransfer.sol` + its Test wrapper: every non-agent transfer (and mint) needs a single-use approval by an admin (owner or token agent).

#[starknet::contract]
pub mod ApproveTransferCompliance {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use crate::errors;
    use crate::interfaces::{IApproveTransfer, ITokenDispatcherTrait};
    use crate::utils::{AbiParam, abi_encode, address_to_u256, keccak_be};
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
        transfers_approved: Map<u256, bool>,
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
        TransferApproved: TransferApproved,
        ApprovalRemoved: ApprovalRemoved,
    }

    #[derive(Drop, starknet::Event)]
    struct TransferApproved { from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256, token: starknet::ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ApprovalRemoved { from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256, token: starknet::ContractAddress }

    /// `_calculateTransferID`: keccak256(abi.encode(from, to, amount, token))
    fn transfer_id(from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256, token: starknet::ContractAddress) -> u256 {
        let params = array![
            AbiParam::Word(address_to_u256(from)), AbiParam::Word(address_to_u256(to)), AbiParam::Word(amount), AbiParam::Word(address_to_u256(token)),
        ];
        keccak_be(@abi_encode(@params))
    }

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
            let token = self.basic.token().contract_address;
            let id = transfer_id(from, to, amount, token);
            if self.transfers_approved.read(id) {
                self.transfers_approved.write(id, false);
                self.emit(ApprovalRemoved { from, to, amount, token });
            }
        }

        fn created(ref self: ContractState, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn destroyed(ref self: ContractState, from: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_token();
        }

        fn can_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) -> bool {
            self.compliance_check_on_approve_transfer(from, to, amount)
        }
    }

    #[abi(embed_v0)]
    impl ApproveTransferImpl of IApproveTransfer<ContractState> {
        fn remove_approval(ref self: ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_admin(self.ownable.owner());
            let token = self.basic.token().contract_address;
            let id = transfer_id(from, to, amount, token);
            assert(self.transfers_approved.read(id), errors::TRANSFER_NOT_APPROVED);
            self.transfers_approved.write(id, false);
            self.emit(ApprovalRemoved { from, to, amount, token });
        }

        /// approve, then `transferFrom` with this compliance as spender (needs an allowance from `from`)
        fn approve_and_transfer(ref self: ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) {
            self.approve_transfer(from, to, amount);
            self.basic.token().transfer_from(from, to, amount);
        }

        fn approve_transfer(ref self: ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, amount: u256) {
            self.basic.assert_only_admin(self.ownable.owner());
            let token = self.basic.token().contract_address;
            let id = transfer_id(from, to, amount, token);
            assert(!self.transfers_approved.read(id), errors::TRANSFER_APPROVED);
            self.transfers_approved.write(id, true);
            self.emit(TransferApproved { from, to, amount, token });
        }

        fn compliance_check_on_approve_transfer(self: @ContractState, from: starknet::ContractAddress, to: starknet::ContractAddress, value: u256) -> bool {
            if self.basic._is_token_agent(from) {
                return true;
            }
            self.transfers_approved.read(transfer_id(from, to, value, self.basic.token().contract_address))
        }
    }
}
