//! Port of the ONCHAINID v2.2.1 behaviour used by T-REX (Hardhat `test/unit/onchainid.test.ts`):
//! ERC-734 keys, execute/approve, ERC-735 claims, ClaimIssuer revocation, IdFactory, Gateway, Verifier,
//! and the implementation-authority upgrade path.
use snforge_std::{ContractClassTrait, DeclareResultTrait, declare, start_cheat_block_timestamp_global};
use starknet::{ContractAddress, EthAddress};
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    IClaimIssuerDispatcher, IClaimIssuerDispatcherTrait, IClaimIssuerSafeDispatcher, IClaimIssuerSafeDispatcherTrait,
    IClaimTopicsRegistryDispatcher, IClaimTopicsRegistryDispatcherTrait, IERC734Dispatcher, IERC734DispatcherTrait,
    IERC734SafeDispatcher, IERC734SafeDispatcherTrait, IERC735Dispatcher, IERC735DispatcherTrait, IERC735SafeDispatcher,
    IERC735SafeDispatcherTrait, IGatewayDispatcher, IGatewayDispatcherTrait, IGatewaySafeDispatcher, IGatewaySafeDispatcherTrait,
    IIdFactoryDispatcher, IIdFactoryDispatcherTrait, IIdentityRegistryDispatcherTrait, IIdFactorySafeDispatcher, IIdFactorySafeDispatcherTrait, IIdentityDispatcher,
    IIdentityDispatcherTrait, IIdentitySafeDispatcher, IIdentitySafeDispatcherTrait, IOIDImplementationAuthorityDispatcher, IOIDImplementationAuthorityDispatcherTrait,
    IOIDImplementationAuthoritySafeDispatcher, IOIDImplementationAuthoritySafeDispatcherTrait, IOwnableDispatcher,
    IOwnableDispatcherTrait, IVerifierDispatcher, IVerifierDispatcherTrait,
};
use trex::utils::{AbiParam, abi_encode, address_to_u256, claim_data_hash, contract_key, eth_key, eth_signed_hash, felt_to_hex, keccak_be};

const MANAGEMENT: u256 = 1;
const ACTION: u256 = 2;
const CLAIM: u256 = 3;

fn keys(a: ContractAddress) -> IERC734Dispatcher { IERC734Dispatcher { contract_address: a } }
fn keys_safe(a: ContractAddress) -> IERC734SafeDispatcher { IERC734SafeDispatcher { contract_address: a } }
fn claims(a: ContractAddress) -> IERC735Dispatcher { IERC735Dispatcher { contract_address: a } }

// ------------------------------------------------------------------ ERC-734 keys

#[test]
#[feature("safe_dispatcher")]
fn initial_management_key_and_key_management() {
    let oid_ia = deploy_oid_ia();
    let id = deploy_identity(alice(), oid_ia);
    let alice_key = contract_key(alice());
    assert!(keys(id).key_has_purpose(alice_key, MANAGEMENT));
    assert!(keys(id).key_has_purpose(alice_key, CLAIM)); // management satisfies every purpose
    assert!(keys(id).get_keys_by_purpose(MANAGEMENT) == array![alice_key]);
    let (purposes, key_type, key) = keys(id).get_key(alice_key);
    assert!(purposes == array![MANAGEMENT] && key_type == 1 && key == alice_key);
    assert!(IIdentityDispatcher { contract_address: id }.version() == "2.2.1");

    let bob_key = contract_key(bob());
    prank(id, alice());
    keys(id).add_key(bob_key, ACTION, 1);
    prank(id, alice());
    keys(id).add_key(bob_key, CLAIM, 1);
    assert!(keys(id).get_key_purposes(bob_key) == array![ACTION, CLAIM]);
    prank(id, alice());
    assert_err(keys_safe(id).add_key(bob_key, ACTION, 1), errors::KEY_HAS_PURPOSE);
    prank(id, bob());
    assert_err(keys_safe(id).add_key(contract_key(attacker()), MANAGEMENT, 1), errors::NOT_MANAGER);
    prank(id, alice());
    keys(id).remove_key(bob_key, ACTION);
    assert!(keys(id).get_key_purposes(bob_key) == array![CLAIM]);
    prank(id, alice());
    assert_err(keys_safe(id).remove_key(bob_key, ACTION), errors::KEY_NO_PURPOSE);
    prank(id, alice());
    assert_err(keys_safe(id).remove_key(contract_key(charlie()), CLAIM), errors::KEY_NOT_REGISTERED);
    prank(id, alice());
    keys(id).remove_key(bob_key, CLAIM);
    assert!(keys(id).get_key_purposes(bob_key).len() == 0);
}

#[test]
#[feature("safe_dispatcher")]
fn library_identity_is_frozen() {
    let mut c = array![];
    alice().serialize(ref c);
    true.serialize(ref c);
    zero().serialize(ref c);
    let lib = deploy("Identity", c);
    prank(lib, alice());
    assert_err(keys_safe(lib).add_key(contract_key(bob()), ACTION, 1), errors::LIBRARY_FORBIDDEN);
}

// ------------------------------------------------------------------ execute / approve

fn target_registry(owner: ContractAddress) -> ContractAddress {
    deploy("ClaimTopicsRegistry", array![owner.into(), 0])
}

fn add_topic_call(topic: u256) -> Array<felt252> {
    array![topic.low.into(), topic.high.into()]
}

#[test]
#[feature("safe_dispatcher")]
fn execute_by_management_key_runs_immediately() {
    let id = deploy_identity(alice(), deploy_oid_ia());
    let reg = target_registry(id);
    prank(id, alice());
    let exec_id = keys(id).execute(reg, selector!("add_claim_topic"), add_topic_call(7));
    assert!(exec_id == 0);
    assert!(IClaimTopicsRegistryDispatcher { contract_address: reg }.get_claim_topics() == array![7]);
    prank(id, alice());
    assert_err(keys_safe(id).approve(0, true), errors::ALREADY_EXECUTED);
    prank(id, alice());
    assert_err(keys_safe(id).approve(5, true), errors::NO_SUCH_EXECUTION);
}

#[test]
#[feature("safe_dispatcher")]
fn execute_by_action_key_and_pending_requests() {
    let id = deploy_identity(alice(), deploy_oid_ia());
    let reg = target_registry(id);
    prank(id, alice());
    keys(id).add_key(contract_key(bob()), ACTION, 1);
    // action key: external call runs immediately
    prank(id, bob());
    keys(id).execute(reg, selector!("add_claim_topic"), add_topic_call(1));
    // action key on the identity itself: stays pending (needs management approval)
    prank(id, bob());
    let pending = keys(id).execute(id, selector!("add_key"), array![0x99, 0, 2, 0, 1, 0]);
    assert!(!keys(id).key_has_purpose(0x99, ACTION));
    prank(id, bob());
    assert_err(keys_safe(id).approve(pending, true), errors::NO_MANAGEMENT_KEY);
    prank(id, alice());
    assert!(keys(id).approve(pending, true));
    assert!(keys(id).key_has_purpose(0x99, ACTION));
    // no key: pending until an action key approves
    prank(id, outsider());
    let req = keys(id).execute(reg, selector!("add_claim_topic"), add_topic_call(2));
    assert!(IClaimTopicsRegistryDispatcher { contract_address: reg }.get_claim_topics() == array![1]);
    prank(id, outsider());
    assert_err(keys_safe(id).approve(req, true), errors::NOT_ACTION_KEY);
    prank(id, bob());
    assert!(!keys(id).approve(req, false)); // rejected, stays unexecuted
    prank(id, bob());
    assert!(keys(id).approve(req, true));
    assert!(IClaimTopicsRegistryDispatcher { contract_address: reg }.get_claim_topics() == array![1, 2]);
}

#[test]
fn failed_execution_is_caught_and_can_be_retried() {
    let id = deploy_identity(alice(), deploy_oid_ia());
    let reg = target_registry(id);
    prank(id, alice());
    keys(id).execute(reg, selector!("add_claim_topic"), add_topic_call(3));
    // duplicate topic -> the inner call reverts -> ExecutionFailed, outer call succeeds
    prank(id, outsider());
    let req = keys(id).execute(reg, selector!("add_claim_topic"), add_topic_call(3));
    prank(id, alice());
    assert!(!keys(id).approve(req, true));
    prank(id, alice());
    assert!(!keys(id).approve(req, true)); // not marked executed, may be retried
}

// ------------------------------------------------------------------ ERC-735 claims + ClaimIssuer

#[test]
#[feature("safe_dispatcher")]
fn claims_lifecycle() {
    let s = deploy_suite();
    let ids = claims(s.alice_id).get_claim_ids_by_topic(KYC);
    assert!(ids.len() == 1);
    let (topic, scheme, issuer, sig, data, uri) = claims(s.alice_id).get_claim(*ids.at(0));
    assert!(topic == KYC && scheme == 1 && issuer == s.issuer && uri == "");
    assert!(data == "KYC=PASSED;ref=TEST-ALICE-0001");
    assert!(IIdentityDispatcher { contract_address: s.issuer }.is_claim_valid(s.alice_id, KYC, sig.clone(), data.clone()));
    // same claim is not valid for another identity or topic
    assert!(!IIdentityDispatcher { contract_address: s.issuer }.is_claim_valid(s.bob_id, KYC, sig.clone(), data.clone()));
    assert!(!IIdentityDispatcher { contract_address: s.issuer }.is_claim_valid(s.alice_id, ACCREDITED, sig.clone(), data.clone()));
    // recovered signer is the KYC key
    let rec = IIdentityDispatcher { contract_address: s.issuer }.get_recovered_address(sig.clone(), eth_signed_hash(claim_data_hash(s.alice_id, KYC, @data)));
    assert!(rec == key_address(s.kyc_key));
    // updating a claim keeps one id per (issuer, topic)
    issue_claim(s.alice_id, alice(), s.issuer, s.kyc_key, KYC, "KYC=PASSED;ref=RENEWED");
    assert!(claims(s.alice_id).get_claim_ids_by_topic(KYC).len() == 1);
    // forged / mismatching signatures are rejected on add
    let forged = sign_claim(s.kyc_key, s.alice_id, KYC, @"other data");
    prank(s.alice_id, alice());
    let r = IERC735SafeDispatcher { contract_address: s.alice_id }.add_claim(KYC, 1, s.issuer, forged, "KYC=PASSED;forged", "");
    assert_err(r, errors::INVALID_CLAIM);
    prank(s.alice_id, attacker());
    let r = IERC735SafeDispatcher { contract_address: s.alice_id }.add_claim(KYC, 1, s.alice_id, "", "", "");
    assert_err(r, errors::NOT_CLAIM_KEY);
    prank(s.alice_id, alice());
    assert_err(IERC735SafeDispatcher { contract_address: s.alice_id }.remove_claim(12345), errors::NO_SUCH_CLAIM);
    // self-issued claims skip the signature check
    prank(s.alice_id, alice());
    claims(s.alice_id).add_claim(99, 1, s.alice_id, "", "self", "");
    assert!(claims(s.alice_id).get_claim_ids_by_topic(99).len() == 1);
}

#[test]
#[feature("safe_dispatcher")]
fn claim_issuer_revocation() {
    let s = deploy_suite();
    let ci = IClaimIssuerDispatcher { contract_address: s.issuer };
    let cis = IClaimIssuerSafeDispatcher { contract_address: s.issuer };
    let sig = issue_claim(s.charlie_id, charlie(), s.issuer, s.kyc_key, KYC, "KYC=PASSED;C");
    assert!(ir(s).is_verified(charlie()));
    assert!(!ci.is_claim_revoked(sig.clone()));
    prank(s.issuer, attacker());
    assert_err(cis.revoke_claim_by_signature(sig.clone()), errors::NOT_MANAGER);
    prank(s.issuer, kyc_provider());
    ci.revoke_claim_by_signature(sig.clone());
    assert!(ci.is_claim_revoked(sig.clone()));
    assert!(!ir(s).is_verified(charlie()));
    prank(s.issuer, kyc_provider());
    assert_err(cis.revoke_claim_by_signature(sig.clone()), errors::ALREADY_REVOKED);
    let ids = claims(s.bob_id).get_claim_ids_by_topic(KYC);
    prank(s.issuer, kyc_provider());
    ci.revoke_claim(*ids.at(0), s.bob_id);
    prank(s.issuer, kyc_provider());
    assert_err(cis.revoke_claim(*ids.at(0), s.bob_id), errors::ALREADY_REVOKED);
    assert!(!ir(s).is_verified(bob()));
}

#[test]
fn retiring_signing_key_invalidates_its_claims() {
    let s = deploy_suite();
    assert!(!ir(s).is_verified(david()));
    // re-adding the key restores validity
    add_claim_key(s.issuer, kyc_provider(), s.retired_key);
    assert!(ir(s).is_verified(david()));
    assert!(keys(s.issuer).key_has_purpose(eth_key(key_address(s.retired_key)), CLAIM));
}

// ------------------------------------------------------------------ OID implementation authority + upgrade

#[test]
#[feature("safe_dispatcher")]
fn oid_implementation_authority_and_upgrade() {
    let oid_ia = deploy_oid_ia();
    let ia = IOIDImplementationAuthorityDispatcher { contract_address: oid_ia };
    assert!(ia.get_implementation() == class_hash("Identity"));
    let id = deploy_identity(alice(), oid_ia);
    assert!(IIdentityDispatcher { contract_address: id }.implementation_authority() == oid_ia);
    prank(oid_ia, attacker());
    assert_err(IOIDImplementationAuthoritySafeDispatcher { contract_address: oid_ia }.update_implementation(class_hash("ClaimIssuer")), owner_err());
    // point the authority at a new implementation (here: the ClaimIssuer class, a superset of Identity)
    prank(oid_ia, admin());
    ia.update_implementation(class_hash("ClaimIssuer"));
    prank(id, attacker());
    let r = IIdentitySafeDispatcher { contract_address: id }.upgrade_to_authority_implementation();
    assert_err(r, errors::NOT_MANAGER);
    prank(id, alice());
    IIdentityDispatcher { contract_address: id }.upgrade_to_authority_implementation();
    // storage (keys) preserved, new entry points available
    assert!(keys(id).key_has_purpose(contract_key(alice()), MANAGEMENT));
    assert!(!IClaimIssuerDispatcher { contract_address: id }.is_claim_revoked("x"));
}

// ------------------------------------------------------------------ IdFactory

fn deploy_id_factory(oid_ia: ContractAddress) -> ContractAddress {
    deploy("IdFactory", array![oid_ia.into(), admin().into()])
}

#[test]
#[feature("safe_dispatcher")]
fn id_factory_create_and_link() {
    let oid_ia = deploy_oid_ia();
    let f_addr = deploy_id_factory(oid_ia);
    let f = IIdFactoryDispatcher { contract_address: f_addr };
    let fs = IIdFactorySafeDispatcher { contract_address: f_addr };
    assert!(f.implementation_authority() == oid_ia);
    prank(f_addr, admin());
    let id = f.create_identity(alice(), "alice-salt");
    assert!(f.get_identity(alice()) == id);
    assert!(f.get_wallets(id) == array![alice()]);
    assert!(f.is_salt_taken("OIDalice-salt"));
    assert!(keys(id).key_has_purpose(contract_key(alice()), MANAGEMENT));
    prank(f_addr, admin());
    assert_err(fs.create_identity(bob(), "alice-salt"), errors::SALT_TAKEN);
    prank(f_addr, admin());
    assert_err(fs.create_identity(alice(), "other"), errors::WALLET_LINKED);
    prank(f_addr, attacker());
    assert_err(fs.create_identity(attacker(), "x"), owner_err());
    prank(f_addr, admin());
    assert_err(fs.create_identity(bob(), ""), errors::EMPTY_STRING);
    // wallet linking
    prank(f_addr, alice());
    f.link_wallet(alice_new());
    assert!(f.get_identity(alice_new()) == id);
    prank(f_addr, alice());
    assert_err(fs.link_wallet(alice_new()), errors::NEW_WALLET_LINKED);
    prank(f_addr, outsider());
    assert_err(fs.link_wallet(bob()), errors::WALLET_NOT_LINKED);
    prank(f_addr, alice());
    assert_err(fs.unlink_wallet(alice()), errors::UNLINK_SELF);
    prank(f_addr, outsider());
    assert_err(fs.unlink_wallet(alice()), errors::ONLY_LINKED_UNLINK);
    prank(f_addr, alice_new());
    f.unlink_wallet(alice());
    assert!(f.get_identity(alice()) == zero());
    assert!(f.get_wallets(id) == array![alice_new()]);
}

#[test]
#[feature("safe_dispatcher")]
fn id_factory_management_keys_and_token_identities() {
    let oid_ia = deploy_oid_ia();
    let f_addr = deploy_id_factory(oid_ia);
    let f = IIdFactoryDispatcher { contract_address: f_addr };
    let fs = IIdFactorySafeDispatcher { contract_address: f_addr };
    prank(f_addr, admin());
    let id = f.create_identity_with_management_keys(bob(), "bob", array![contract_key(charlie()), contract_key(david())]);
    assert!(keys(id).key_has_purpose(contract_key(charlie()), MANAGEMENT));
    assert!(!keys(id).key_has_purpose(contract_key(f_addr), MANAGEMENT)); // factory key removed
    assert!(!keys(id).key_has_purpose(contract_key(bob()), MANAGEMENT));
    prank(f_addr, admin());
    assert_err(fs.create_identity_with_management_keys(charlie(), "c", array![]), errors::EMPTY_KEYS);
    prank(f_addr, admin());
    assert_err(fs.create_identity_with_management_keys(charlie(), "c", array![contract_key(charlie())]), errors::WALLET_IN_KEYS);
    // token identities: owner or registered token factories only
    let token_addr = addr(0x70CE);
    prank(f_addr, outsider());
    assert_err(fs.create_token_identity(token_addr, admin(), "T"), errors::ONLY_FACTORY_OR_OWNER);
    prank(f_addr, admin());
    f.add_token_factory(outsider());
    assert!(f.is_token_factory(outsider()));
    prank(f_addr, admin());
    assert_err(fs.add_token_factory(outsider()), errors::ALREADY_FACTORY);
    prank(f_addr, outsider());
    let tid = f.create_token_identity(token_addr, admin(), "T");
    assert!(f.get_token(tid) == token_addr);
    assert!(keys(tid).key_has_purpose(contract_key(admin()), MANAGEMENT));
    prank(f_addr, outsider());
    assert_err(fs.create_token_identity(token_addr, admin(), "T2"), errors::TOKEN_LINKED);
    // a token address can never be linked as a wallet
    prank(f_addr, admin());
    f.create_identity(alice(), "a");
    prank(f_addr, alice());
    assert_err(fs.link_wallet(token_addr), errors::TOKEN_ADDRESS);
    prank(f_addr, admin());
    f.remove_token_factory(outsider());
    prank(f_addr, admin());
    assert_err(fs.remove_token_factory(outsider()), errors::NOT_FACTORY);
}

// ------------------------------------------------------------------ Gateway

fn deploy_gateway(f_addr: ContractAddress, signer: EthAddress) -> ContractAddress {
    let mut c = array![];
    f_addr.serialize(ref c);
    array![signer].serialize(ref c);
    admin().serialize(ref c);
    let gw = deploy("Gateway", c);
    prank(f_addr, admin());
    IOwnableDispatcher { contract_address: f_addr }.transfer_ownership(gw);
    gw
}

fn deploy_digest(owner: ContractAddress, salt: ByteArray, expiry: u256) -> u256 {
    keccak_be(@abi_encode(@array![
        AbiParam::Bytes("Authorize ONCHAINID deployment"), AbiParam::Word(address_to_u256(owner)), AbiParam::Bytes(salt),
        AbiParam::Word(expiry),
    ]))
}

#[test]
#[feature("safe_dispatcher")]
fn gateway_signed_deployments() {
    start_cheat_block_timestamp_global(1000);
    let f_addr = deploy_id_factory(deploy_oid_ia());
    let signer = new_key();
    let gw_addr = deploy_gateway(f_addr, key_address(signer));
    let gw = IGatewayDispatcher { contract_address: gw_addr };
    let gws = IGatewaySafeDispatcher { contract_address: gw_addr };
    assert!(gw.approved_signers(key_address(signer)) && gw.id_factory() == f_addr);
    // signed deployment (anyone may submit)
    let sig = sign_hash(signer, deploy_digest(alice(), "s1", 2000));
    prank(gw_addr, outsider());
    let id = gw.deploy_identity_with_salt(alice(), "s1", 2000, sig.clone());
    assert!(IIdFactoryDispatcher { contract_address: f_addr }.get_identity(alice()) == id);
    // tampered parameters -> different signer -> unapproved
    let sig_b = sign_hash(signer, deploy_digest(bob(), "s2", 2000));
    assert_err(gws.deploy_identity_with_salt(bob(), "s2-other", 2000, sig_b.clone()), errors::UNAPPROVED_SIGNER);
    // expired
    let sig_old = sign_hash(signer, deploy_digest(bob(), "s3", 999));
    assert_err(gws.deploy_identity_with_salt(bob(), "s3", 999, sig_old), errors::EXPIRED_SIGNATURE);
    // revoked signature
    prank(gw_addr, admin());
    gw.revoke_signature(sig_b.clone());
    assert!(gw.revoked_signatures(sig_b.clone()));
    assert_err(gws.deploy_identity_with_salt(bob(), "s2", 2000, sig_b.clone()), errors::REVOKED_SIGNATURE);
    prank(gw_addr, admin());
    assert_err(gws.revoke_signature(sig_b.clone()), errors::SIGNATURE_REVOKED);
    prank(gw_addr, admin());
    gw.approve_signature(sig_b.clone());
    prank(gw_addr, admin());
    assert_err(gws.approve_signature(sig_b.clone()), errors::SIGNATURE_NOT_REVOKED);
    gw.deploy_identity_with_salt(bob(), "s2", 2000, sig_b);
    // expiry 0 = never expires; unknown signer rejected
    let rogue = new_key();
    let sig_r = sign_hash(rogue, deploy_digest(charlie(), "s4", 0));
    assert_err(gws.deploy_identity_with_salt(charlie(), "s4", 0, sig_r), errors::UNAPPROVED_SIGNER);
    prank(gw_addr, admin());
    gw.approve_signer(key_address(rogue));
    prank(gw_addr, admin());
    assert_err(gws.approve_signer(key_address(rogue)), errors::SIGNER_APPROVED);
    let sig_r = sign_hash(rogue, deploy_digest(charlie(), "s4", 0));
    gw.deploy_identity_with_salt(charlie(), "s4", 0, sig_r);
    prank(gw_addr, admin());
    gw.revoke_signer(key_address(rogue));
    prank(gw_addr, admin());
    assert_err(gws.revoke_signer(key_address(rogue)), errors::SIGNER_NOT_APPROVED);
    prank(gw_addr, attacker());
    assert_err(gws.approve_signer(key_address(rogue)), owner_err());
}

#[test]
#[feature("safe_dispatcher")]
fn gateway_management_keys_wallet_deploy_and_factory_calls() {
    let f_addr = deploy_id_factory(deploy_oid_ia());
    let signer = new_key();
    let gw_addr = deploy_gateway(f_addr, key_address(signer));
    let gw = IGatewayDispatcher { contract_address: gw_addr };
    let gws = IGatewaySafeDispatcher { contract_address: gw_addr };
    let mk = array![contract_key(charlie())];
    let digest = keccak_be(@abi_encode(@array![
        AbiParam::Bytes("Authorize ONCHAINID deployment"), AbiParam::Word(address_to_u256(bob())), AbiParam::Bytes("mk"),
        AbiParam::Words(mk.clone()), AbiParam::Word(0),
    ]));
    let id = gw.deploy_identity_with_salt_and_management_keys(bob(), "mk", mk, 0, sign_hash(signer, digest));
    assert!(keys(id).key_has_purpose(contract_key(charlie()), MANAGEMENT));
    // deploy for own wallet: salt = hex(wallet)
    prank(gw_addr, david());
    let id2 = gw.deploy_identity_for_wallet(david());
    assert!(IIdFactoryDispatcher { contract_address: f_addr }.get_identity(david()) == id2);
    assert!(IIdFactoryDispatcher { contract_address: f_addr }.is_salt_taken({
        let mut s: ByteArray = "OID";
        s.append(@felt_to_hex(david().into()));
        s
    }));
    // generic factory call through the gateway (owner only)
    let mut cd = array![];
    outsider().serialize(ref cd);
    prank(gw_addr, admin());
    gw.call_factory(selector!("add_token_factory"), cd.span());
    assert!(IIdFactoryDispatcher { contract_address: f_addr }.is_token_factory(outsider()));
    prank(gw_addr, admin());
    assert_err(gws.call_factory(selector!("add_token_factory"), cd.span()), errors::FACTORY_CALL_FAILED);
    prank(gw_addr, attacker());
    assert_err(gws.call_factory(selector!("add_token_factory"), cd.span()), owner_err());
    prank(gw_addr, admin());
    gw.transfer_factory_ownership(admin());
    assert!(IOwnableDispatcher { contract_address: f_addr }.owner() == admin());
}

#[test]
#[feature("safe_dispatcher")]
fn gateway_signer_limit() {
    let f_addr = deploy_id_factory(deploy_oid_ia());
    let mut signers: Array<EthAddress> = array![];
    let mut i: felt252 = 1;
    while i != 12 {
        signers.append(i.try_into().unwrap());
        i += 1;
    }
    let mut c = array![];
    f_addr.serialize(ref c);
    signers.serialize(ref c);
    admin().serialize(ref c);
    let r = declare_and_try_deploy("Gateway", c);
    assert!(r == errors::TOO_MANY_SIGNERS);
}

fn declare_and_try_deploy(name: ByteArray, calldata: Array<felt252>) -> felt252 {
    let class = declare(name).unwrap();
    let r: Result<(ContractAddress, Span<felt252>), Array<felt252>> = class.contract_class().deploy(@calldata);
    match r {
        Result::Ok(_) => 0,
        Result::Err(e) => { let e: Array<felt252> = e; *e.at(0) },
    }
}

// ------------------------------------------------------------------ Verifier

#[test]
fn verifier_contract() {
    let s = deploy_suite();
    let v_addr = deploy("Verifier", array![admin().into()]);
    let v = IVerifierDispatcher { contract_address: v_addr };
    assert!(v.verify(s.charlie_id)); // no required topics -> everybody passes
    prank(v_addr, admin());
    v.add_claim_topic(KYC);
    assert!(v.is_claim_topic_required(KYC) && v.required_claim_topics() == array![KYC]);
    assert!(!v.verify(s.alice_id)); // no trusted issuer for KYC yet
    prank(v_addr, admin());
    v.add_trusted_issuer(s.issuer, array![KYC]);
    assert!(v.is_trusted_issuer(s.issuer) && v.has_claim_topic(s.issuer, KYC));
    assert!(v.get_trusted_issuers_for_claim_topic(KYC) == array![s.issuer]);
    assert!(v.verify(s.alice_id) && v.verify(s.bob_id));
    assert!(!v.verify(s.charlie_id) && !v.verify(s.david_id));
    prank(v_addr, admin());
    v.update_issuer_claim_topics(s.issuer, array![ACCREDITED]);
    assert!(!v.verify(s.alice_id));
    prank(v_addr, admin());
    v.remove_trusted_issuer(s.issuer);
    assert!(v.get_trusted_issuers().len() == 0);
    prank(v_addr, admin());
    v.remove_claim_topic(KYC);
    assert!(v.verify(s.charlie_id));
}
