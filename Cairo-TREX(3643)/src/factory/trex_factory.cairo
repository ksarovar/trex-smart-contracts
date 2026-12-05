//! Port of `factory/TREXFactory.sol` (T-REX 4.1.3): deploys and wires a complete suite in one transaction.
//! Contracts are deployed with `deploy_syscall` from the class hashes of the Implementation Authority, with a salt
//! derived from the suite salt (deterministic addresses, the Starknet analogue of CREATE2).

#[starknet::contract]
pub mod TREXFactory {
    use core::poseidon::poseidon_hash_span;
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::syscalls::deploy_syscall;
    use starknet::{ClassHash, ContractAddress, SyscallResultTrait, get_contract_address};
    use crate::components::authority::{KIND_CTR, KIND_IR, KIND_IRS, KIND_MC, KIND_TIR, KIND_TOKEN};
    use crate::errors;
    use crate::interfaces::{
        ClaimDetails, IAgentRoleDispatcher, IAgentRoleDispatcherTrait, IClaimTopicsRegistryDispatcher, IClaimTopicsRegistryDispatcherTrait,
        IIdFactoryDispatcher, IIdFactoryDispatcherTrait, IIdentityRegistryStorageDispatcher, IIdentityRegistryStorageDispatcherTrait,
        IModularComplianceDispatcher, IModularComplianceDispatcherTrait, IOwnableDispatcher, IOwnableDispatcherTrait, ITREXFactory,
        ITREXImplementationAuthorityDispatcher, ITREXImplementationAuthorityDispatcherTrait, ITokenDispatcher, ITokenDispatcherTrait,
        ITrustedIssuersRegistryDispatcher, ITrustedIssuersRegistryDispatcherTrait, TokenDetails,
    };
    use crate::utils::{hash_bytes, zero};

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        implementation_authority: ContractAddress,
        id_factory: ContractAddress,
        token_deployed: Map<felt252, ContractAddress>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        Deployed: Deployed,
        IdFactorySet: IdFactorySet,
        ImplementationAuthoritySet: ImplementationAuthoritySet,
        TREXSuiteDeployed: TREXSuiteDeployed,
    }

    #[derive(Drop, starknet::Event)]
    struct Deployed { #[key] addr: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct IdFactorySet { id_factory: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct ImplementationAuthoritySet { implementation_authority: ContractAddress }
    #[derive(Drop, starknet::Event)]
    struct TREXSuiteDeployed {
        #[key]
        token: ContractAddress,
        ir: ContractAddress,
        irs: ContractAddress,
        tir: ContractAddress,
        ctr: ContractAddress,
        mc: ContractAddress,
        #[key]
        salt: ByteArray,
    }

    #[constructor]
    fn constructor(ref self: ContractState, implementation_authority: ContractAddress, id_factory: ContractAddress, owner: ContractAddress) {
        self.ownable.initializer(owner);
        self.set_implementation_authority_internal(implementation_authority);
        self.set_id_factory_internal(id_factory);
    }

    #[generate_trait]
    impl Internal of InternalTrait {
        fn set_implementation_authority_internal(ref self: ContractState, implementation_authority: ContractAddress) {
            assert(implementation_authority != zero(), errors::ZERO_ADDRESS);
            let ia = ITREXImplementationAuthorityDispatcher { contract_address: implementation_authority };
            let none: ClassHash = 0.try_into().unwrap();
            assert(
                ia.get_token_implementation() != none && ia.get_ctr_implementation() != none && ia.get_ir_implementation() != none
                    && ia.get_irs_implementation() != none && ia.get_mc_implementation() != none && ia.get_tir_implementation() != none,
                errors::INVALID_IA,
            );
            self.implementation_authority.write(implementation_authority);
            self.emit(ImplementationAuthoritySet { implementation_authority });
        }

        fn set_id_factory_internal(ref self: ContractState, id_factory: ContractAddress) {
            assert(id_factory != zero(), errors::ZERO_ADDRESS);
            self.id_factory.write(id_factory);
            self.emit(IdFactorySet { id_factory });
        }

        fn deploy(ref self: ContractState, class_hash: ClassHash, salt_key: felt252, kind: felt252, calldata: Span<felt252>) -> ContractAddress {
            let salt = poseidon_hash_span(array![salt_key, kind].span());
            let (addr, _) = deploy_syscall(class_hash, salt, calldata, false).unwrap_syscall();
            self.emit(Deployed { addr });
            addr
        }
    }

    #[abi(embed_v0)]
    impl TREXFactoryImpl of ITREXFactory<ContractState> {
        fn set_implementation_authority(ref self: ContractState, implementation_authority: ContractAddress) {
            self.ownable.assert_only_owner();
            self.set_implementation_authority_internal(implementation_authority);
        }

        fn set_id_factory(ref self: ContractState, id_factory: ContractAddress) {
            self.ownable.assert_only_owner();
            self.set_id_factory_internal(id_factory);
        }

        fn deploy_trex_suite(ref self: ContractState, salt: ByteArray, token_details: TokenDetails, claim_details: ClaimDetails) {
            self.ownable.assert_only_owner();
            let key = hash_bytes(@salt);
            assert(self.token_deployed.read(key) == zero(), errors::TOKEN_DEPLOYED);
            assert(claim_details.issuers.len() == claim_details.issuer_claims.len(), errors::CLAIM_PATTERN);
            assert(claim_details.issuers.len() <= 5, errors::MAX_ISSUERS);
            assert(claim_details.claim_topics.len() <= 5, errors::MAX_TOPICS);
            assert(token_details.ir_agents.len() <= 5 && token_details.token_agents.len() <= 5, errors::MAX_AGENTS);
            assert(token_details.compliance_modules.len() <= 30, errors::MAX_MODULE_ACTIONS);
            assert(token_details.compliance_modules.len() >= token_details.compliance_settings.len(), errors::COMPLIANCE_PATTERN);

            let ia_addr = self.implementation_authority.read();
            let ia = ITREXImplementationAuthorityDispatcher { contract_address: ia_addr };
            let me = get_contract_address();
            let mut base: Array<felt252> = array![];
            me.serialize(ref base);
            ia_addr.serialize(ref base);

            let tir = self.deploy(ia.get_tir_implementation(), key, KIND_TIR, base.span());
            let ctr = self.deploy(ia.get_ctr_implementation(), key, KIND_CTR, base.span());
            let mc = self.deploy(ia.get_mc_implementation(), key, KIND_MC, base.span());
            let irs = if token_details.irs == zero() {
                self.deploy(ia.get_irs_implementation(), key, KIND_IRS, base.span())
            } else {
                token_details.irs
            };
            let mut ir_args = base.clone();
            tir.serialize(ref ir_args);
            ctr.serialize(ref ir_args);
            irs.serialize(ref ir_args);
            let ir = self.deploy(ia.get_ir_implementation(), key, KIND_IR, ir_args.span());
            let mut token_args = base.clone();
            ir.serialize(ref token_args);
            mc.serialize(ref token_args);
            token_details.name.serialize(ref token_args);
            token_details.symbol.serialize(ref token_args);
            token_details.decimals.serialize(ref token_args);
            token_details.onchain_id.serialize(ref token_args);
            let token = self.deploy(ia.get_token_implementation(), key, KIND_TOKEN, token_args.span());

            if token_details.onchain_id == zero() {
                let token_id = IIdFactoryDispatcher { contract_address: self.id_factory.read() }.create_token_identity(token, token_details.owner, salt.clone());
                ITokenDispatcher { contract_address: token }.set_onchain_id(token_id);
            }
            let ctr_d = IClaimTopicsRegistryDispatcher { contract_address: ctr };
            for t in claim_details.claim_topics.span() {
                ctr_d.add_claim_topic(*t);
            }
            let tir_d = ITrustedIssuersRegistryDispatcher { contract_address: tir };
            for i in 0..claim_details.issuers.len() {
                tir_d.add_trusted_issuer(*claim_details.issuers.at(i), claim_details.issuer_claims.at(i).clone());
            }
            IIdentityRegistryStorageDispatcher { contract_address: irs }.bind_identity_registry(ir);
            let ir_roles = IAgentRoleDispatcher { contract_address: ir };
            ir_roles.add_agent(token);
            for a in token_details.ir_agents.span() {
                ir_roles.add_agent(*a);
            }
            let token_roles = IAgentRoleDispatcher { contract_address: token };
            for a in token_details.token_agents.span() {
                token_roles.add_agent(*a);
            }
            let mc_d = IModularComplianceDispatcher { contract_address: mc };
            for i in 0..token_details.compliance_modules.len() {
                let module = *token_details.compliance_modules.at(i);
                if !mc_d.is_module_bound(module) {
                    mc_d.add_module(module);
                }
                if i < token_details.compliance_settings.len() {
                    let setting = token_details.compliance_settings.at(i);
                    mc_d.call_module_function(*setting.selector, setting.calldata.span(), module);
                }
            }
            self.token_deployed.write(key, token);
            for c in array![token, ir, tir, ctr, mc].span() {
                IOwnableDispatcher { contract_address: *c }.transfer_ownership(token_details.owner);
            }
            self.emit(TREXSuiteDeployed { token, ir, irs, tir, ctr, mc, salt });
        }

        fn recover_contract_ownership(ref self: ContractState, contract: ContractAddress, new_owner: ContractAddress) {
            self.ownable.assert_only_owner();
            IOwnableDispatcher { contract_address: contract }.transfer_ownership(new_owner);
        }

        fn get_implementation_authority(self: @ContractState) -> ContractAddress { self.implementation_authority.read() }
        fn get_id_factory(self: @ContractState) -> ContractAddress { self.id_factory.read() }
        fn get_token(self: @ContractState, salt: ByteArray) -> ContractAddress { self.token_deployed.read(hash_bytes(@salt)) }
    }
}
