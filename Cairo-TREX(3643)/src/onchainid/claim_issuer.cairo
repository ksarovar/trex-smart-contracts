//! ONCHAINID `ClaimIssuer` (ClaimIssuer.sol): an Identity that can revoke the claims it signed.

#[starknet::contract]
pub mod ClaimIssuer {
    use starknet::storage::{Map, StorageMapReadAccess, StorageMapWriteAccess};
    use starknet::{ContractAddress, EthAddress};
    use crate::errors;
    use crate::interfaces::{IClaimIssuer, IERC735Dispatcher, IERC735DispatcherTrait, IIdentity};
    use crate::onchainid::identity_component::IdentityComponent;
    use crate::utils::{hash_bytes, zero};

    component!(path: IdentityComponent, storage: identity, event: IdentityEvent);

    #[abi(embed_v0)]
    impl ERC734Impl = IdentityComponent::ERC734Impl<ContractState>;
    #[abi(embed_v0)]
    impl ERC735Impl = IdentityComponent::ERC735Impl<ContractState>;
    impl IdentityInternalImpl = IdentityComponent::InternalImpl<ContractState>;

    #[storage]
    struct Storage {
        #[substorage(v0)]
        identity: IdentityComponent::Storage,
        /// `revokedClaims[signature]`, keyed by the hash of the signature bytes
        revoked_claims: Map<felt252, bool>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    enum Event {
        #[flat]
        IdentityEvent: IdentityComponent::Event,
        ClaimRevoked: ClaimRevoked,
    }

    #[derive(Drop, starknet::Event)]
    struct ClaimRevoked {
        signature: ByteArray,
    }

    #[constructor]
    fn constructor(ref self: ContractState, initial_management_key: ContractAddress) {
        self.identity.initializer(initial_management_key, false);
    }

    #[abi(embed_v0)]
    impl ClaimIssuerImpl of IClaimIssuer<ContractState> {
        fn revoke_claim_by_signature(ref self: ContractState, signature: ByteArray) {
            self.identity.assert_can_interact();
            self.identity.assert_manager();
            let k = hash_bytes(@signature);
            assert(!self.revoked_claims.read(k), errors::ALREADY_REVOKED);
            self.revoked_claims.write(k, true);
            self.emit(ClaimRevoked { signature });
        }

        fn revoke_claim(ref self: ContractState, claim_id: u256, identity: ContractAddress) -> bool {
            self.identity.assert_can_interact();
            self.identity.assert_manager();
            let (_, _, _, sig, _, _) = IERC735Dispatcher { contract_address: identity }.get_claim(claim_id);
            let k = hash_bytes(@sig);
            assert(!self.revoked_claims.read(k), errors::ALREADY_REVOKED);
            self.revoked_claims.write(k, true);
            self.emit(ClaimRevoked { signature: sig });
            true
        }

        fn is_claim_revoked(self: @ContractState, sig: ByteArray) -> bool {
            self.revoked_claims.read(hash_bytes(@sig))
        }
    }

    #[abi(embed_v0)]
    impl IdentityImpl of IIdentity<ContractState> {
        /// signer is a CLAIM key of this issuer AND the signature is not revoked
        fn is_claim_valid(self: @ContractState, identity: ContractAddress, claim_topic: u256, sig: ByteArray, data: ByteArray) -> bool {
            self.identity._is_claim_valid_by_keys(identity, claim_topic, @sig, @data) && !self.revoked_claims.read(hash_bytes(@sig))
        }

        fn get_recovered_address(self: @ContractState, sig: ByteArray, data_hash: u256) -> EthAddress {
            self.identity._recovered_address(@sig, data_hash)
        }

        fn version(self: @ContractState) -> ByteArray {
            "2.2.1"
        }

        fn implementation_authority(self: @ContractState) -> ContractAddress {
            zero()
        }

        fn upgrade_to_authority_implementation(ref self: ContractState) {
            panic!("ClaimIssuer is not deployed behind an authority");
        }
    }
}
