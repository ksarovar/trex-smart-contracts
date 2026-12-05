/// ONCHAINID `Identity` (ERC-734 keys + ERC-735 claims) and the claim-validity logic of `ClaimIssuer`.
///
/// Port of `onchainid/Identity.sol` (v2.2.1). Differences forced by Aptos (see Docs/PARITY.md):
///  * Keys are `vector<u8>`. An account key is `bcs(address)` (key type 1); a claim-signing key is an
///    ed25519 public key (key type 2). Solidity uses `keccak256(abi.encode(address))` and ECDSA.
///  * Claim signature = `ed25519_public_key (32 bytes) || ed25519_signature (64 bytes)` over
///    `claim_digest(identity, topic, data)`. ed25519 cannot "recover" a signer like ECDSA, so the
///    public key travels with the signature and must be a CLAIM key of the issuer.
///  * `execute`/`approve`: self-administration actions, or an external `Call` closure that receives the
///    identity's signer (the Move equivalent of `to.call(data)` from the identity contract).
///    A failing action aborts the whole transaction (no `ExecutionFailed` / `false` return).
///  * Proxy / library / `initialize` are replaced by object creation (Aptos packages are upgradeable).
module trex::identity {
    use std::bcs;
    use std::hash;
    use std::signer;
    use std::string::{Self, String};
    use aptos_std::ed25519;
    use aptos_std::table::{Self, Table};
    use aptos_framework::event;
    use aptos_framework::object::{Self, ConstructorRef, ExtendRef};

    // ------------------------------------------------------------------ constants

    const MANAGEMENT: u64 = 1;
    const ACTION: u64 = 2;
    const CLAIM: u64 = 3;
    const ENCRYPTION: u64 = 4;

    const KEY_TYPE_ADDRESS: u64 = 1;
    const KEY_TYPE_ED25519: u64 = 2;

    const ED25519_PK_LEN: u64 = 32;
    const CLAIM_SIGNATURE_LEN: u64 = 96;

    /// Permissions: Sender does not have management key
    const E_NOT_MANAGER: u64 = 1;
    /// Permissions: Sender does not have claim signer key
    const E_NOT_CLAIM_KEY: u64 = 2;
    /// Conflict: Key already has purpose
    const E_KEY_ALREADY_HAS_PURPOSE: u64 = 3;
    /// NonExisting: Key isn't registered
    const E_KEY_NOT_REGISTERED: u64 = 4;
    /// NonExisting: Key doesn't have such purpose
    const E_KEY_NO_SUCH_PURPOSE: u64 = 5;
    /// invalid claim
    const E_INVALID_CLAIM: u64 = 6;
    /// NonExisting: There is no claim with this ID
    const E_NO_SUCH_CLAIM: u64 = 7;
    /// Cannot approve a non-existing execution
    const E_NO_SUCH_EXECUTION: u64 = 8;
    /// Request already executed
    const E_ALREADY_EXECUTED: u64 = 9;
    /// Sender does not have action key
    const E_NOT_ACTION_KEY: u64 = 10;
    /// Address is not an ONCHAINID identity
    const E_NOT_AN_IDENTITY: u64 = 11;
    /// Conflict: Claim already revoked
    const E_ALREADY_REVOKED: u64 = 12;
    /// Identity is not a ClaimIssuer (no revocation list)
    const E_NOT_CLAIM_ISSUER: u64 = 13;
    /// invalid argument - zero address
    const E_ZERO_ADDRESS: u64 = 14;
    /// invalid argument - empty list of keys
    const E_EMPTY_KEYS: u64 = 15;

    // ------------------------------------------------------------------ types

    struct Key has copy, drop, store {
        purposes: vector<u64>,
        key_type: u64,
        key: vector<u8>,
    }

    struct Claim has copy, drop, store {
        topic: u256,
        scheme: u64,
        issuer: address,
        signature: vector<u8>,
        data: vector<u8>,
        uri: String,
    }

    /// What an execution request does once approved.
    enum ExecutionAction has copy, drop, store {
        AddKey { key: vector<u8>, purpose: u64, key_type: u64 },
        RemoveKey { key: vector<u8>, purpose: u64 },
        AddClaim { topic: u256, scheme: u64, issuer: address, signature: vector<u8>, data: vector<u8>, uri: String },
        RemoveClaim { claim_id: vector<u8> },
        /// External call made with the identity's signer (`to != address(this)` in Solidity).
        Call { f: |&signer| has copy + drop + store },
    }

    struct Execution has copy, drop, store {
        action: ExecutionAction,
        approved: bool,
        executed: bool,
    }

    struct Identity has key {
        keys: Table<vector<u8>, Key>,
        keys_by_purpose: Table<u64, vector<vector<u8>>>,
        claims: Table<vector<u8>, Claim>,
        claims_by_topic: Table<u256, vector<vector<u8>>>,
        executions: Table<u64, Execution>,
        execution_nonce: u64,
        extend_ref: ExtendRef,
    }

    /// Present only on ClaimIssuer identities (`ClaimIssuer.revokedClaims`).
    struct RevocationList has key {
        revoked: Table<vector<u8>, bool>,
    }

    // ------------------------------------------------------------------ events (ERC-734 / ERC-735 / IClaimIssuer)

    #[event]
    struct KeyAdded has drop, store { identity: address, key: vector<u8>, purpose: u64, key_type: u64 }
    #[event]
    struct KeyRemoved has drop, store { identity: address, key: vector<u8>, purpose: u64, key_type: u64 }
    #[event]
    struct ClaimAdded has drop, store {
        identity: address, claim_id: vector<u8>, topic: u256, scheme: u64, issuer: address,
        signature: vector<u8>, data: vector<u8>, uri: String,
    }
    #[event]
    struct ClaimChanged has drop, store {
        identity: address, claim_id: vector<u8>, topic: u256, scheme: u64, issuer: address,
        signature: vector<u8>, data: vector<u8>, uri: String,
    }
    #[event]
    struct ClaimRemoved has drop, store {
        identity: address, claim_id: vector<u8>, topic: u256, scheme: u64, issuer: address,
        signature: vector<u8>, data: vector<u8>, uri: String,
    }
    #[event]
    struct ExecutionRequested has drop, store { identity: address, execution_id: u64, to_self: bool }
    #[event]
    struct Approved has drop, store { identity: address, execution_id: u64, approved: bool }
    #[event]
    struct Executed has drop, store { identity: address, execution_id: u64 }
    #[event]
    struct ClaimRevoked has drop, store { issuer: address, signature: vector<u8> }

    // ------------------------------------------------------------------ creation

    /// Deploy an identity whose single MANAGEMENT key is `management_key` (IdentityProxy + initialize).
    public fun create_identity(_caller: &signer, management_key: address): address acquires Identity {
        assert!(management_key != @0x0, E_ZERO_ADDRESS);
        let cref = object::create_object(management_key);
        init_identity(&cref, vector[management_key]);
        object::address_from_constructor_ref(&cref)
    }

    public entry fun create(caller: &signer, management_key: address) acquires Identity {
        create_identity(caller, management_key);
    }

    /// Initialise an identity on a freshly created object with one or more MANAGEMENT keys.
    public(package) fun init_identity(cref: &ConstructorRef, management_keys: vector<address>) acquires Identity {
        assert!(!management_keys.is_empty(), E_EMPTY_KEYS);
        let s = object::generate_signer(cref);
        move_to(&s, Identity {
            keys: table::new(),
            keys_by_purpose: table::new(),
            claims: table::new(),
            claims_by_topic: table::new(),
            executions: table::new(),
            execution_nonce: 0,
            extend_ref: object::generate_extend_ref(cref),
        });
        let id = signer::address_of(&s);
        management_keys.for_each(|k| {
            assert!(k != @0x0, E_ZERO_ADDRESS);
            add_key_internal(id, address_key(k), MANAGEMENT, KEY_TYPE_ADDRESS);
        });
    }

    /// Turn an identity into a ClaimIssuer (adds the revocation list).
    public(package) fun enable_revocations(identity: address) acquires Identity {
        assert_identity(identity);
        let s = object::generate_signer_for_extending(&Identity[identity].extend_ref);
        move_to(&s, RevocationList { revoked: table::new() });
    }

    // ------------------------------------------------------------------ helpers

    #[view]
    /// The ERC-734 key of an Aptos account: `bcs(address)`.
    public fun address_key(account: address): vector<u8> {
        bcs::to_bytes(&account)
    }

    #[view]
    /// Claim id: `sha3_256(bcs(issuer) || bcs(topic))` (ONCHAINID: keccak256(abi.encode(issuer, topic))).
    public fun claim_id(issuer: address, topic: u256): vector<u8> {
        let b = bcs::to_bytes(&issuer);
        b.append(bcs::to_bytes(&topic));
        hash::sha3_256(b)
    }

    #[view]
    /// Bytes a claim issuer signs with an ed25519 CLAIM key.
    public fun claim_digest(identity: address, topic: u256, data: vector<u8>): vector<u8> {
        let b = b"ONCHAINID_CLAIM::";
        b.append(bcs::to_bytes(&identity));
        b.append(bcs::to_bytes(&topic));
        b.append(bcs::to_bytes(&data));
        hash::sha3_256(b)
    }

    #[view]
    public fun is_identity(account: address): bool {
        exists<Identity>(account)
    }

    public fun assert_identity(account: address) {
        assert!(exists<Identity>(account), E_NOT_AN_IDENTITY);
    }

    public fun assert_manager(caller: &signer, identity: address) acquires Identity {
        assert_identity(identity);
        assert!(key_has_purpose(identity, address_key(signer::address_of(caller)), MANAGEMENT), E_NOT_MANAGER);
    }

    fun assert_claim_key(caller: &signer, identity: address) acquires Identity {
        assert_identity(identity);
        assert!(key_has_purpose(identity, address_key(signer::address_of(caller)), CLAIM), E_NOT_CLAIM_KEY);
    }

    // ------------------------------------------------------------------ ERC-734 keys

    public entry fun add_key(caller: &signer, identity: address, key: vector<u8>, purpose: u64, key_type: u64) acquires Identity {
        assert_manager(caller, identity);
        add_key_internal(identity, key, purpose, key_type);
    }

    public entry fun remove_key(caller: &signer, identity: address, key: vector<u8>, purpose: u64) acquires Identity {
        assert_manager(caller, identity);
        remove_key_internal(identity, key, purpose);
    }

    fun add_key_internal(identity: address, key: vector<u8>, purpose: u64, key_type: u64) acquires Identity {
        let id = &mut Identity[identity];
        if (id.keys.contains(key)) {
            let k = id.keys.borrow_mut(key);
            assert!(!k.purposes.contains(&purpose), E_KEY_ALREADY_HAS_PURPOSE);
            k.purposes.push_back(purpose);
        } else {
            id.keys.add(key, Key { purposes: vector[purpose], key_type, key });
        };
        if (!id.keys_by_purpose.contains(purpose)) {
            id.keys_by_purpose.add(purpose, vector[]);
        };
        id.keys_by_purpose.borrow_mut(purpose).push_back(key);
        event::emit(KeyAdded { identity, key, purpose, key_type });
    }

    fun remove_key_internal(identity: address, key: vector<u8>, purpose: u64) acquires Identity {
        let id = &mut Identity[identity];
        assert!(id.keys.contains(key), E_KEY_NOT_REGISTERED);
        let k = id.keys.borrow_mut(key);
        let (found, idx) = k.purposes.index_of(&purpose);
        assert!(found, E_KEY_NO_SUCH_PURPOSE);
        k.purposes.swap_remove(idx);
        let key_type = k.key_type;
        let now_empty = k.purposes.is_empty();
        let by = id.keys_by_purpose.borrow_mut(purpose);
        let (f2, i2) = by.index_of(&key);
        if (f2) { by.swap_remove(i2); };
        if (now_empty) { id.keys.remove(key); };
        event::emit(KeyRemoved { identity, key, purpose, key_type });
    }

    #[view]
    /// `keyHasPurpose`: a MANAGEMENT key satisfies every purpose (ONCHAINID behaviour).
    public fun key_has_purpose(identity: address, key: vector<u8>, purpose: u64): bool acquires Identity {
        if (!exists<Identity>(identity)) return false;
        let id = &Identity[identity];
        if (!id.keys.contains(key)) return false;
        let k = id.keys.borrow(key);
        k.purposes.any(|p| *p == MANAGEMENT || *p == purpose)
    }

    #[view]
    /// `getKey`: (purposes, key type, key). Empty values when the key is unknown.
    public fun get_key(identity: address, key: vector<u8>): (vector<u64>, u64, vector<u8>) acquires Identity {
        let id = &Identity[identity];
        if (!id.keys.contains(key)) return (vector[], 0, vector[]);
        let k = id.keys.borrow(key);
        (k.purposes, k.key_type, k.key)
    }

    #[view]
    public fun get_key_purposes(identity: address, key: vector<u8>): vector<u64> acquires Identity {
        let id = &Identity[identity];
        if (!id.keys.contains(key)) return vector[];
        id.keys.borrow(key).purposes
    }

    #[view]
    public fun get_keys_by_purpose(identity: address, purpose: u64): vector<vector<u8>> acquires Identity {
        let id = &Identity[identity];
        if (!id.keys_by_purpose.contains(purpose)) return vector[];
        *id.keys_by_purpose.borrow(purpose)
    }

    // ------------------------------------------------------------------ ERC-735 claims

    /// `addClaim`: caller needs a CLAIM (or MANAGEMENT) key. Claims from another issuer must be valid now.
    public entry fun add_claim(
        caller: &signer, identity: address, topic: u256, scheme: u64, issuer: address,
        signature: vector<u8>, data: vector<u8>, uri: String,
    ) acquires Identity, RevocationList {
        assert_claim_key(caller, identity);
        add_claim_internal(identity, topic, scheme, issuer, signature, data, uri);
    }

    fun add_claim_internal(
        identity: address, topic: u256, scheme: u64, issuer: address,
        signature: vector<u8>, data: vector<u8>, uri: String,
    ) acquires Identity, RevocationList {
        if (issuer != identity) {
            assert!(is_claim_valid(issuer, identity, topic, signature, data), E_INVALID_CLAIM);
        };
        let cid = claim_id(issuer, topic);
        let id = &mut Identity[identity];
        let changed = id.claims.contains(cid) && id.claims.borrow(cid).issuer == issuer;
        id.claims.upsert(cid, Claim { topic, scheme, issuer, signature, data, uri });
        if (changed) {
            event::emit(ClaimChanged { identity, claim_id: cid, topic, scheme, issuer, signature, data, uri });
        } else {
            if (!id.claims_by_topic.contains(topic)) { id.claims_by_topic.add(topic, vector[]); };
            id.claims_by_topic.borrow_mut(topic).push_back(cid);
            event::emit(ClaimAdded { identity, claim_id: cid, topic, scheme, issuer, signature, data, uri });
        }
    }

    public entry fun remove_claim(caller: &signer, identity: address, claim_id: vector<u8>) acquires Identity {
        assert_claim_key(caller, identity);
        remove_claim_internal(identity, claim_id);
    }

    fun remove_claim_internal(identity: address, claim_id: vector<u8>) acquires Identity {
        let id = &mut Identity[identity];
        assert!(id.claims.contains(claim_id), E_NO_SUCH_CLAIM);
        let c = id.claims.remove(claim_id);
        let list = id.claims_by_topic.borrow_mut(c.topic);
        let (found, idx) = list.index_of(&claim_id);
        if (found) { list.swap_remove(idx); };
        event::emit(ClaimRemoved {
            identity, claim_id, topic: c.topic, scheme: c.scheme, issuer: c.issuer,
            signature: c.signature, data: c.data, uri: c.uri,
        });
    }

    #[view]
    /// `getClaim`: (topic, scheme, issuer, signature, data, uri). Zero values when absent.
    public fun get_claim(identity: address, claim_id: vector<u8>): (u256, u64, address, vector<u8>, vector<u8>, String) acquires Identity {
        let id = &Identity[identity];
        if (!id.claims.contains(claim_id)) return (0, 0, @0x0, vector[], vector[], string::utf8(b""));
        let c = id.claims.borrow(claim_id);
        (c.topic, c.scheme, c.issuer, c.signature, c.data, c.uri)
    }

    #[view]
    public fun get_claim_ids_by_topic(identity: address, topic: u256): vector<vector<u8>> acquires Identity {
        let id = &Identity[identity];
        if (!id.claims_by_topic.contains(topic)) return vector[];
        *id.claims_by_topic.borrow(topic)
    }

    // ------------------------------------------------------------------ claim validity (Identity + ClaimIssuer)

    #[view]
    /// `isClaimValid`: true if `signature` (= pubkey || sig) was made by a current CLAIM key of `issuer`
    /// over `claim_digest(identity, topic, data)` and has not been revoked. Never aborts.
    public fun is_claim_valid(issuer: address, identity: address, topic: u256, signature: vector<u8>, data: vector<u8>): bool
    acquires Identity, RevocationList {
        if (!exists<Identity>(issuer)) return false;
        if (signature.length() != CLAIM_SIGNATURE_LEN) return false;
        let pk = signature.slice(0, ED25519_PK_LEN);
        let sig = signature.slice(ED25519_PK_LEN, CLAIM_SIGNATURE_LEN);
        if (!key_has_purpose(issuer, pk, CLAIM)) return false;
        if (is_claim_revoked(issuer, signature)) return false;
        let upk = ed25519::new_unvalidated_public_key_from_bytes(pk);
        let s = ed25519::new_signature_from_bytes(sig);
        ed25519::signature_verify_strict(&s, &upk, claim_digest(identity, topic, data))
    }

    #[view]
    public fun is_claim_revoked(issuer: address, signature: vector<u8>): bool acquires RevocationList {
        exists<RevocationList>(issuer) && RevocationList[issuer].revoked.contains(signature)
    }

    #[view]
    public fun is_claim_issuer(account: address): bool {
        exists<RevocationList>(account)
    }

    public(package) fun revoke_signature(issuer: address, signature: vector<u8>) acquires RevocationList {
        assert!(exists<RevocationList>(issuer), E_NOT_CLAIM_ISSUER);
        let list = &mut RevocationList[issuer];
        assert!(!list.revoked.contains(signature), E_ALREADY_REVOKED);
        list.revoked.add(signature, true);
        event::emit(ClaimRevoked { issuer, signature });
    }

    /// True if `identity` holds a claim on `topic` from one of `issuers` that is currently valid.
    /// (The per-topic loop of `IdentityRegistry.isVerified` / `Verifier.verify`.)
    public fun has_valid_claim(identity: address, topic: u256, issuers: &vector<address>): bool
    acquires Identity, RevocationList {
        if (!exists<Identity>(identity)) return false;
        issuers.any(|issuer| {
            let cid = claim_id(*issuer, topic);
            let id = &Identity[identity];
            if (!id.claims.contains(cid)) { false } else {
                let c = *id.claims.borrow(cid);
                c.topic == topic && is_claim_valid(c.issuer, identity, topic, c.signature, c.data)
            }
        })
    }

    // ------------------------------------------------------------------ ERC-734 execute / approve

    public fun action_add_key(key: vector<u8>, purpose: u64, key_type: u64): ExecutionAction {
        ExecutionAction::AddKey { key, purpose, key_type }
    }
    public fun action_remove_key(key: vector<u8>, purpose: u64): ExecutionAction {
        ExecutionAction::RemoveKey { key, purpose }
    }
    public fun action_add_claim(topic: u256, scheme: u64, issuer: address, signature: vector<u8>, data: vector<u8>, uri: String): ExecutionAction {
        ExecutionAction::AddClaim { topic, scheme, issuer, signature, data, uri }
    }
    public fun action_remove_claim(claim_id: vector<u8>): ExecutionAction {
        ExecutionAction::RemoveClaim { claim_id }
    }
    /// External call executed with the identity's signer once approved. The closure must not call back
    /// into this module (Aptos forbids module re-entrancy).
    public fun action_call(f: |&signer| has copy + drop + store): ExecutionAction {
        ExecutionAction::Call { f }
    }

    fun is_self_action(a: &ExecutionAction): bool {
        !(a is ExecutionAction::Call)
    }

    /// `execute`: anyone can request. Auto-approved when the caller holds a MANAGEMENT key, or an ACTION
    /// key for an external call (same rules as ONCHAINID).
    public fun execute(caller: &signer, identity: address, action: ExecutionAction): u64 acquires Identity, RevocationList {
        assert_identity(identity);
        let to_self = is_self_action(&action);
        let id = &mut Identity[identity];
        let execution_id = id.execution_nonce;
        id.executions.add(execution_id, Execution { action, approved: false, executed: false });
        id.execution_nonce = execution_id + 1;
        event::emit(ExecutionRequested { identity, execution_id, to_self });
        let key = address_key(signer::address_of(caller));
        if (key_has_purpose(identity, key, MANAGEMENT)) {
            approve_internal(caller, identity, execution_id, true);
        } else if (!to_self && key_has_purpose(identity, key, ACTION)) {
            approve_internal(caller, identity, execution_id, true);
        };
        execution_id
    }

    public entry fun execute_add_key(caller: &signer, identity: address, key: vector<u8>, purpose: u64, key_type: u64) acquires Identity, RevocationList {
        execute(caller, identity, action_add_key(key, purpose, key_type));
    }
    public entry fun execute_remove_key(caller: &signer, identity: address, key: vector<u8>, purpose: u64) acquires Identity, RevocationList {
        execute(caller, identity, action_remove_key(key, purpose));
    }
    public entry fun execute_add_claim(
        caller: &signer, identity: address, topic: u256, scheme: u64, issuer: address,
        signature: vector<u8>, data: vector<u8>, uri: String,
    ) acquires Identity, RevocationList {
        execute(caller, identity, action_add_claim(topic, scheme, issuer, signature, data, uri));
    }
    public entry fun execute_remove_claim(caller: &signer, identity: address, claim_id: vector<u8>) acquires Identity, RevocationList {
        execute(caller, identity, action_remove_claim(claim_id));
    }

    /// `approve`: self-administration needs a MANAGEMENT key, external calls an ACTION key.
    public entry fun approve(caller: &signer, identity: address, execution_id: u64, approve: bool) acquires Identity, RevocationList {
        assert_identity(identity);
        approve_internal(caller, identity, execution_id, approve);
    }

    fun approve_internal(caller: &signer, identity: address, execution_id: u64, approve: bool): bool acquires Identity, RevocationList {
        let (action, executed) = {
            let id = &Identity[identity];
            assert!(execution_id < id.execution_nonce, E_NO_SUCH_EXECUTION);
            let e = id.executions.borrow(execution_id);
            (e.action, e.executed)
        };
        assert!(!executed, E_ALREADY_EXECUTED);
        let key = address_key(signer::address_of(caller));
        if (is_self_action(&action)) {
            assert!(key_has_purpose(identity, key, MANAGEMENT), E_NOT_MANAGER);
        } else {
            assert!(key_has_purpose(identity, key, ACTION), E_NOT_ACTION_KEY);
        };
        event::emit(Approved { identity, execution_id, approved: approve });
        if (!approve) {
            Identity[identity].executions.borrow_mut(execution_id).approved = false;
            return false
        };
        Identity[identity].executions.borrow_mut(execution_id).approved = true;
        match (action) {
            ExecutionAction::AddKey { key, purpose, key_type } => add_key_internal(identity, key, purpose, key_type),
            ExecutionAction::RemoveKey { key, purpose } => remove_key_internal(identity, key, purpose),
            ExecutionAction::AddClaim { topic, scheme, issuer, signature, data, uri } =>
                add_claim_internal(identity, topic, scheme, issuer, signature, data, uri),
            ExecutionAction::RemoveClaim { claim_id } => remove_claim_internal(identity, claim_id),
            ExecutionAction::Call { f } => {
                let s = object::generate_signer_for_extending(&Identity[identity].extend_ref);
                f(&s);
            },
        };
        Identity[identity].executions.borrow_mut(execution_id).executed = true;
        event::emit(Executed { identity, execution_id });
        true
    }

    #[view]
    /// (exists, to_self, approved, executed)
    public fun get_execution(identity: address, execution_id: u64): (bool, bool, bool, bool) acquires Identity {
        let id = &Identity[identity];
        if (!id.executions.contains(execution_id)) return (false, false, false, false);
        let e = id.executions.borrow(execution_id);
        (true, is_self_action(&e.action), e.approved, e.executed)
    }

    #[view]
    public fun execution_nonce(identity: address): u64 acquires Identity {
        Identity[identity].execution_nonce
    }

    #[view]
    public fun version(): String {
        string::utf8(b"2.2.1")
    }

    // constants exposed for other modules / clients
    public fun purpose_management(): u64 { MANAGEMENT }
    public fun purpose_action(): u64 { ACTION }
    public fun purpose_claim(): u64 { CLAIM }
    public fun purpose_encryption(): u64 { ENCRYPTION }
    public fun key_type_address(): u64 { KEY_TYPE_ADDRESS }
    public fun key_type_ed25519(): u64 { KEY_TYPE_ED25519 }
}
