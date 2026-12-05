/// ONCHAINID `ClaimIssuer`: an Identity that can revoke the claims it signed.
/// Port of `onchainid/ClaimIssuer.sol` (v2.2.1). Keys, claims and execute/approve are inherited from
/// `trex::identity` (a ClaimIssuer *is* an Identity, as in Solidity).
module trex::claim_issuer {
    use std::string::String;
    use trex::identity;

    /// Deploy a ClaimIssuer whose MANAGEMENT key is `management_key` (`new ClaimIssuer(initialManagementKey)`).
    public fun create_claim_issuer(caller: &signer, management_key: address): address {
        let issuer = identity::create_identity(caller, management_key);
        identity::enable_revocations(issuer);
        issuer
    }

    public entry fun create(caller: &signer, management_key: address) {
        create_claim_issuer(caller, management_key);
    }

    /// `revokeClaimBySignature` (management key only)
    public entry fun revoke_claim_by_signature(caller: &signer, issuer: address, signature: vector<u8>) {
        identity::assert_manager(caller, issuer);
        identity::revoke_signature(issuer, signature);
    }

    /// `revokeClaim(claimId, identity)`: revokes the signature of the claim stored on `identity` (management key only)
    public entry fun revoke_claim(caller: &signer, issuer: address, claim_id: vector<u8>, identity_address: address) {
        identity::assert_manager(caller, issuer);
        let (_, _, _, signature, _, _) = identity::get_claim(identity_address, claim_id);
        identity::revoke_signature(issuer, signature);
    }

    #[view]
    public fun is_claim_revoked(issuer: address, signature: vector<u8>): bool {
        identity::is_claim_revoked(issuer, signature)
    }

    #[view]
    public fun is_claim_valid(issuer: address, identity_address: address, topic: u256, signature: vector<u8>, data: vector<u8>): bool {
        identity::is_claim_valid(issuer, identity_address, topic, signature, data)
    }

    #[view]
    public fun version(): String {
        identity::version()
    }
}
