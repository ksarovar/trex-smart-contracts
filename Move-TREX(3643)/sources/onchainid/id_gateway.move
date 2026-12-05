/// Port of `onchainid/gateway/Gateway.sol` (v2.2.1): anyone can deploy an identity through the IdFactory
/// with an authorization signed by an approved signer. The gateway must own the IdFactory.
/// Signers are ed25519 public keys; a signature is `pubkey (32) || ed25519 signature (64)`.
module trex::id_gateway {
    use std::bcs;
    use std::hash;
    use std::signer;
    use std::string::String;
    use aptos_std::ed25519;
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::object::{Self, ExtendRef};
    use aptos_framework::timestamp;
    use trex::roles;
    use trex::id_factory;
    use trex::utils;

    /// ZeroAddress
    const E_ZERO_ADDRESS: u64 = 1;
    /// TooManySigners
    const E_TOO_MANY_SIGNERS: u64 = 2;
    /// SignerAlreadyApproved
    const E_SIGNER_ALREADY_APPROVED: u64 = 3;
    /// SignerAlreadyNotApproved
    const E_SIGNER_NOT_APPROVED: u64 = 4;
    /// ExpiredSignature
    const E_EXPIRED_SIGNATURE: u64 = 5;
    /// UnapprovedSigner
    const E_UNAPPROVED_SIGNER: u64 = 6;
    /// RevokedSignature
    const E_REVOKED_SIGNATURE: u64 = 7;
    /// SignatureAlreadyRevoked
    const E_SIGNATURE_ALREADY_REVOKED: u64 = 8;
    /// SignatureNotRevoked
    const E_SIGNATURE_NOT_REVOKED: u64 = 9;
    /// malformed signer key or signature
    const E_INVALID_SIGNATURE: u64 = 10;

    const MAX_SIGNERS: u64 = 10;

    struct Gateway has key {
        id_factory: address,
        approved_signers: Table<vector<u8>, bool>,
        revoked_signatures: Table<vector<u8>, bool>,
        extend_ref: ExtendRef,
    }

    #[event]
    struct SignerApproved has drop, store { gateway: address, signer_key: vector<u8> }
    #[event]
    struct SignerRevoked has drop, store { gateway: address, signer_key: vector<u8> }
    #[event]
    struct SignatureRevoked has drop, store { gateway: address, signature: vector<u8> }
    #[event]
    struct SignatureApproved has drop, store { gateway: address, signature: vector<u8> }

    public fun create_gateway(caller: &signer, id_factory_address: address, signers_to_approve: vector<vector<u8>>): address {
        assert!(id_factory_address != @0x0, E_ZERO_ADDRESS);
        assert!(signers_to_approve.length() <= MAX_SIGNERS, E_TOO_MANY_SIGNERS);
        let owner = signer::address_of(caller);
        let cref = object::create_object(owner);
        let s = object::generate_signer(&cref);
        roles::init_ownable(&s, owner);
        let approved = table::new();
        signers_to_approve.for_each(|k| { assert!(k.length() == 32, E_INVALID_SIGNATURE); approved.upsert(k, true); });
        move_to(&s, Gateway { id_factory: id_factory_address, approved_signers: approved, revoked_signatures: table::new(), extend_ref: object::generate_extend_ref(&cref) });
        signer::address_of(&s)
    }

    public entry fun create(caller: &signer, id_factory_address: address, signers_to_approve: vector<vector<u8>>) {
        create_gateway(caller, id_factory_address, signers_to_approve);
    }

    public entry fun approve_signer(caller: &signer, gateway: address, signer_key: vector<u8>) acquires Gateway {
        roles::assert_owner(caller, gateway);
        assert!(signer_key.length() == 32, E_ZERO_ADDRESS);
        let g = &mut Gateway[gateway];
        assert!(!(g.approved_signers.contains(signer_key) && *g.approved_signers.borrow(signer_key)), E_SIGNER_ALREADY_APPROVED);
        g.approved_signers.upsert(signer_key, true);
        event::emit(SignerApproved { gateway, signer_key });
    }

    public entry fun revoke_signer(caller: &signer, gateway: address, signer_key: vector<u8>) acquires Gateway {
        roles::assert_owner(caller, gateway);
        assert!(signer_key.length() == 32, E_ZERO_ADDRESS);
        let g = &mut Gateway[gateway];
        assert!(g.approved_signers.contains(signer_key) && *g.approved_signers.borrow(signer_key), E_SIGNER_NOT_APPROVED);
        g.approved_signers.remove(signer_key);
        event::emit(SignerRevoked { gateway, signer_key });
    }

    #[view]
    /// Bytes the approved signer signs for `deploy_identity_with_salt`.
    public fun deployment_digest(identity_owner: address, salt: String, signature_expiry: u64): vector<u8> {
        let b = b"Authorize ONCHAINID deployment";
        b.append(bcs::to_bytes(&identity_owner));
        b.append(bcs::to_bytes(&salt));
        b.append(bcs::to_bytes(&signature_expiry));
        hash::sha3_256(b)
    }

    #[view]
    /// Bytes the approved signer signs for `deploy_identity_with_salt_and_management_keys`.
    public fun deployment_with_keys_digest(identity_owner: address, salt: String, management_keys: vector<address>, signature_expiry: u64): vector<u8> {
        let b = b"Authorize ONCHAINID deployment";
        b.append(bcs::to_bytes(&identity_owner));
        b.append(bcs::to_bytes(&salt));
        b.append(bcs::to_bytes(&management_keys));
        b.append(bcs::to_bytes(&signature_expiry));
        hash::sha3_256(b)
    }

    fun check_authorization(gateway: address, digest: vector<u8>, signature_expiry: u64, signature: vector<u8>) acquires Gateway {
        assert!(signature_expiry == 0 || signature_expiry >= timestamp::now_seconds(), E_EXPIRED_SIGNATURE);
        assert!(signature.length() == 96, E_INVALID_SIGNATURE);
        let pk = signature.slice(0, 32);
        let g = &Gateway[gateway];
        assert!(g.approved_signers.contains(pk) && *g.approved_signers.borrow(pk), E_UNAPPROVED_SIGNER);
        let ok = ed25519::signature_verify_strict(
            &ed25519::new_signature_from_bytes(signature.slice(32, 96)),
            &ed25519::new_unvalidated_public_key_from_bytes(pk),
            digest,
        );
        assert!(ok, E_UNAPPROVED_SIGNER);
        assert!(!(g.revoked_signatures.contains(signature) && *g.revoked_signatures.borrow(signature)), E_REVOKED_SIGNATURE);
    }

    fun gateway_signer(gateway: address): signer acquires Gateway {
        object::generate_signer_for_extending(&Gateway[gateway].extend_ref)
    }

    public entry fun deploy_identity_with_salt(_caller: &signer, gateway: address, identity_owner: address, salt: String, signature_expiry: u64, signature: vector<u8>) acquires Gateway {
        assert!(identity_owner != @0x0, E_ZERO_ADDRESS);
        check_authorization(gateway, deployment_digest(identity_owner, salt, signature_expiry), signature_expiry, signature);
        id_factory::create_identity_for(&gateway_signer(gateway), Gateway[gateway].id_factory, identity_owner, salt);
    }

    public entry fun deploy_identity_with_salt_and_management_keys(
        _caller: &signer, gateway: address, identity_owner: address, salt: String,
        management_keys: vector<address>, signature_expiry: u64, signature: vector<u8>,
    ) acquires Gateway {
        assert!(identity_owner != @0x0, E_ZERO_ADDRESS);
        check_authorization(gateway, deployment_with_keys_digest(identity_owner, salt, management_keys, signature_expiry), signature_expiry, signature);
        id_factory::create_identity_with_management_keys_for(&gateway_signer(gateway), Gateway[gateway].id_factory, identity_owner, salt, management_keys);
    }

    /// `deployIdentityForWallet`: no signature needed; salt = hex string of the wallet.
    public entry fun deploy_identity_for_wallet(_caller: &signer, gateway: address, identity_owner: address) acquires Gateway {
        assert!(identity_owner != @0x0, E_ZERO_ADDRESS);
        id_factory::create_identity_for(&gateway_signer(gateway), Gateway[gateway].id_factory, identity_owner, utils::address_to_hex_string(identity_owner));
    }

    public entry fun revoke_signature(caller: &signer, gateway: address, signature: vector<u8>) acquires Gateway {
        roles::assert_owner(caller, gateway);
        let g = &mut Gateway[gateway];
        assert!(!(g.revoked_signatures.contains(signature) && *g.revoked_signatures.borrow(signature)), E_SIGNATURE_ALREADY_REVOKED);
        g.revoked_signatures.upsert(signature, true);
        event::emit(SignatureRevoked { gateway, signature });
    }

    public entry fun approve_signature(caller: &signer, gateway: address, signature: vector<u8>) acquires Gateway {
        roles::assert_owner(caller, gateway);
        let g = &mut Gateway[gateway];
        assert!(g.revoked_signatures.contains(signature) && *g.revoked_signatures.borrow(signature), E_SIGNATURE_NOT_REVOKED);
        g.revoked_signatures.remove(signature);
        event::emit(SignatureApproved { gateway, signature });
    }

    /// `transferFactoryOwnership` (owner)
    public entry fun transfer_factory_ownership(caller: &signer, gateway: address, new_owner: address) acquires Gateway {
        roles::assert_owner(caller, gateway);
        roles::transfer_ownership(&gateway_signer(gateway), Gateway[gateway].id_factory, new_owner);
    }

    /// `callFactory(bytes)`: run `f(gateway_signer, id_factory)` (owner only). Use from a Move script.
    public fun call_factory(caller: &signer, gateway: address, f: |&signer, address|) acquires Gateway {
        roles::assert_owner(caller, gateway);
        f(&gateway_signer(gateway), Gateway[gateway].id_factory);
    }

    #[view]
    public fun id_factory(gateway: address): address acquires Gateway { Gateway[gateway].id_factory }

    #[view]
    public fun approved_signers(gateway: address, signer_key: vector<u8>): bool acquires Gateway {
        let t = &Gateway[gateway].approved_signers;
        t.contains(signer_key) && *t.borrow(signer_key)
    }

    #[view]
    public fun revoked_signatures(gateway: address, signature: vector<u8>): bool acquires Gateway {
        let t = &Gateway[gateway].revoked_signatures;
        t.contains(signature) && *t.borrow(signature)
    }
}
