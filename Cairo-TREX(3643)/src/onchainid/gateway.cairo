//! ONCHAINID `Gateway` (gateway/Gateway.sol): anyone can deploy an identity through the IdFactory with an
//! authorization signed (secp256k1, Ethereum message format) by an approved signer. The gateway must own the
//! IdFactory.

#[starknet::contract]
pub mod Gateway {
    use openzeppelin_access::ownable::OwnableComponent;
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess, StoragePointerReadAccess, StoragePointerWriteAccess};
    use starknet::syscalls::call_contract_syscall;
    use starknet::{ContractAddress, EthAddress, get_block_timestamp};
    use crate::errors;
    use crate::interfaces::{IGateway, IIdFactoryDispatcher, IIdFactoryDispatcherTrait, IOwnableDispatcher, IOwnableDispatcherTrait};
    use crate::utils::{AbiParam, abi_encode, address_to_u256, eth_signed_hash, felt_to_hex, hash_bytes, keccak_be, recover_signer, zero};

    component!(path: OwnableComponent, storage: ownable, event: OwnableEvent);
    #[abi(embed_v0)]
    impl OwnableImpl = OwnableComponent::OwnableImpl<ContractState>;
    impl OwnableInternalImpl = OwnableComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        ownable: OwnableComponent::Storage,
        id_factory: ContractAddress,
        approved_signers: Map<EthAddress, bool>,
        revoked_signatures: Map<felt252, bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        OwnableEvent: OwnableComponent::Event,
        SignerApproved: SignerApproved,
        SignerRevoked: SignerRevoked,
        SignatureRevoked: SignatureRevoked,
        SignatureApproved: SignatureApproved,
    }

    #[derive(Drop, starknet::Event)]
    struct SignerApproved { #[key] signer: EthAddress }
    #[derive(Drop, starknet::Event)]
    struct SignerRevoked { #[key] signer: EthAddress }
    #[derive(Drop, starknet::Event)]
    struct SignatureRevoked { signature: ByteArray }
    #[derive(Drop, starknet::Event)]
    struct SignatureApproved { signature: ByteArray }

    #[constructor]
    fn constructor(ref self: ContractState, id_factory_address: ContractAddress, signers_to_approve: Array<EthAddress>, owner: ContractAddress) {
        assert(id_factory_address != zero(), errors::ZERO_ADDRESS);
        assert(signers_to_approve.len() <= 10, errors::TOO_MANY_SIGNERS);
        self.ownable.initializer(owner);
        for s in signers_to_approve.span() {
            self.approved_signers.write(*s, true);
        }
        self.id_factory.write(id_factory_address);
    }

    #[generate_trait]
    impl Internal of InternalTrait {
        fn check(self: @ContractState, digest: u256, signature_expiry: u256, signature: @ByteArray) {
            assert(signature_expiry == 0 || signature_expiry >= get_block_timestamp().into(), errors::EXPIRED_SIGNATURE);
            let signer = recover_signer(signature, eth_signed_hash(digest));
            assert(signer.is_some(), errors::UNAPPROVED_SIGNER);
            assert(self.approved_signers.read(signer.unwrap()), errors::UNAPPROVED_SIGNER);
            assert(!self.revoked_signatures.read(hash_bytes(signature)), errors::REVOKED_SIGNATURE);
        }
    }

    #[abi(embed_v0)]
    impl GatewayImpl of IGateway<ContractState> {
        fn approve_signer(ref self: ContractState, signer: EthAddress) {
            self.ownable.assert_only_owner();
            let z: EthAddress = 0_felt252.try_into().unwrap();
            assert(signer != z, errors::ZERO_ADDRESS);
            assert(!self.approved_signers.read(signer), errors::SIGNER_APPROVED);
            self.approved_signers.write(signer, true);
            self.emit(SignerApproved { signer });
        }

        fn revoke_signer(ref self: ContractState, signer: EthAddress) {
            self.ownable.assert_only_owner();
            let z: EthAddress = 0_felt252.try_into().unwrap();
            assert(signer != z, errors::ZERO_ADDRESS);
            assert(self.approved_signers.read(signer), errors::SIGNER_NOT_APPROVED);
            self.approved_signers.write(signer, false);
            self.emit(SignerRevoked { signer });
        }

        /// digest = keccak256(abi.encode("Authorize ONCHAINID deployment", identityOwner, salt, signatureExpiry))
        fn deploy_identity_with_salt(ref self: ContractState, identity_owner: ContractAddress, salt: ByteArray, signature_expiry: u256, signature: ByteArray) -> ContractAddress {
            assert(identity_owner != zero(), errors::ZERO_ADDRESS);
            let params = array![
                AbiParam::Bytes("Authorize ONCHAINID deployment"), AbiParam::Word(address_to_u256(identity_owner)),
                AbiParam::Bytes(salt.clone()), AbiParam::Word(signature_expiry),
            ];
            self.check(keccak_be(@abi_encode(@params)), signature_expiry, @signature);
            IIdFactoryDispatcher { contract_address: self.id_factory.read() }.create_identity(identity_owner, salt)
        }

        /// digest = keccak256(abi.encode("Authorize ONCHAINID deployment", identityOwner, salt, managementKeys, signatureExpiry))
        fn deploy_identity_with_salt_and_management_keys(
            ref self: ContractState, identity_owner: ContractAddress, salt: ByteArray, management_keys: Array<u256>,
            signature_expiry: u256, signature: ByteArray,
        ) -> ContractAddress {
            assert(identity_owner != zero(), errors::ZERO_ADDRESS);
            let params = array![
                AbiParam::Bytes("Authorize ONCHAINID deployment"), AbiParam::Word(address_to_u256(identity_owner)),
                AbiParam::Bytes(salt.clone()), AbiParam::Words(management_keys.clone()), AbiParam::Word(signature_expiry),
            ];
            self.check(keccak_be(@abi_encode(@params)), signature_expiry, @signature);
            IIdFactoryDispatcher { contract_address: self.id_factory.read() }
                .create_identity_with_management_keys(identity_owner, salt, management_keys)
        }

        fn deploy_identity_for_wallet(ref self: ContractState, identity_owner: ContractAddress) -> ContractAddress {
            assert(identity_owner != zero(), errors::ZERO_ADDRESS);
            IIdFactoryDispatcher { contract_address: self.id_factory.read() }.create_identity(identity_owner, felt_to_hex(identity_owner.into()))
        }

        fn revoke_signature(ref self: ContractState, signature: ByteArray) {
            self.ownable.assert_only_owner();
            let k = hash_bytes(@signature);
            assert(!self.revoked_signatures.read(k), errors::SIGNATURE_REVOKED);
            self.revoked_signatures.write(k, true);
            self.emit(SignatureRevoked { signature });
        }

        fn approve_signature(ref self: ContractState, signature: ByteArray) {
            self.ownable.assert_only_owner();
            let k = hash_bytes(@signature);
            assert(self.revoked_signatures.read(k), errors::SIGNATURE_NOT_REVOKED);
            self.revoked_signatures.write(k, false);
            self.emit(SignatureApproved { signature });
        }

        fn transfer_factory_ownership(ref self: ContractState, new_owner: ContractAddress) {
            self.ownable.assert_only_owner();
            IOwnableDispatcher { contract_address: self.id_factory.read() }.transfer_ownership(new_owner);
        }

        fn call_factory(ref self: ContractState, selector: felt252, calldata: Span<felt252>) {
            self.ownable.assert_only_owner();
            assert(call_contract_syscall(self.id_factory.read(), selector, calldata).is_ok(), errors::FACTORY_CALL_FAILED);
        }

        fn id_factory(self: @ContractState) -> ContractAddress {
            self.id_factory.read()
        }

        fn approved_signers(self: @ContractState, signer: EthAddress) -> bool {
            self.approved_signers.read(signer)
        }

        fn revoked_signatures(self: @ContractState, signature: ByteArray) -> bool {
            self.revoked_signatures.read(hash_bytes(@signature))
        }
    }
}
