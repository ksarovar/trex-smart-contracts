//! Test fixture: deploys the complete suite with the same actors and states as the Hardhat test-bed.
//!   Alice, Bob : registered + valid KYC claim        -> verified
//!   Charlie    : registered, no claim                 -> not verified
//!   David      : claim signed by a key later retired  -> not verified ("expired")
//! All data is dummy test data. Claim keys are real secp256k1 key pairs.

use snforge_std::signature::secp256k1_curve::{Secp256k1CurveKeyPairImpl, Secp256k1CurveSignerImpl};
use snforge_std::signature::{KeyPair, KeyPairTrait};
use snforge_std::{CheatSpan, ContractClassTrait, DeclareResultTrait, cheat_caller_address, declare};
use starknet::eth_signature::public_key_point_to_eth_address;
use starknet::secp256k1::Secp256k1Point;
use starknet::{ClassHash, ContractAddress, EthAddress};
use trex::interfaces::{
    IAgentRoleDispatcher, IAgentRoleDispatcherTrait, IClaimTopicsRegistryDispatcher, IClaimTopicsRegistryDispatcherTrait, IERC734Dispatcher,
    IERC734DispatcherTrait, IERC735Dispatcher, IERC735DispatcherTrait, IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait,
    IIdentityRegistryStorageDispatcher, IIdentityRegistryStorageDispatcherTrait, IModularComplianceDispatcher, IModularComplianceDispatcherTrait,
    ITREXImplementationAuthorityDispatcher, ITREXImplementationAuthorityDispatcherTrait, ITokenDispatcher, ITokenDispatcherTrait,
    ITrustedIssuersRegistryDispatcher, ITrustedIssuersRegistryDispatcherTrait, TREXContracts, Version,
};
use trex::utils::{append_word, claim_data_hash, eth_key, eth_signed_hash, recover_signer};

pub const KYC: u256 = 1;
pub const ACCREDITED: u256 = 2;
pub const US: u16 = 840;
pub const GB: u16 = 826;
pub const DE: u16 = 276;
pub const FR: u16 = 250;
pub const JP: u16 = 392;

pub fn addr(v: felt252) -> ContractAddress { v.try_into().unwrap() }
pub fn admin() -> ContractAddress { addr(0xAD) }
pub fn agent() -> ContractAddress { addr(0xA6) }
pub fn kyc_provider() -> ContractAddress { addr(0xC1) }
pub fn alice() -> ContractAddress { addr(0xA11CE) }
pub fn bob() -> ContractAddress { addr(0xB0B) }
pub fn charlie() -> ContractAddress { addr(0xC4A) }
pub fn david() -> ContractAddress { addr(0xDA) }
pub fn attacker() -> ContractAddress { addr(0xBAD) }
pub fn alice_new() -> ContractAddress { addr(0xA2) }
pub fn outsider() -> ContractAddress { addr(0x0FF) }
pub fn zero() -> ContractAddress { addr(0) }

/// Next call to `target` is made by `who`.
pub fn prank(target: ContractAddress, who: ContractAddress) {
    cheat_caller_address(target, who, CheatSpan::TargetCalls(1));
}

/// Next `n` calls to `target` are made by `who`.
pub fn prank_n(target: ContractAddress, who: ContractAddress, n: u32) {
    cheat_caller_address(target, who, CheatSpan::TargetCalls(n.try_into().unwrap()));
}

pub fn class_hash(name: ByteArray) -> ClassHash {
    *declare(name).unwrap().contract_class().class_hash
}

pub fn deploy(name: ByteArray, calldata: Array<felt252>) -> ContractAddress {
    let (a, _) = declare(name).unwrap().contract_class().deploy(@calldata).unwrap();
    a
}

pub fn deploy_identity(wallet: ContractAddress, oid_ia: ContractAddress) -> ContractAddress {
    let mut c = array![];
    wallet.serialize(ref c);
    false.serialize(ref c);
    oid_ia.serialize(ref c);
    deploy("Identity", c)
}

pub fn deploy_claim_issuer(manager: ContractAddress) -> ContractAddress {
    deploy("ClaimIssuer", array![manager.into()])
}

pub fn new_key() -> KeyPair<u256, Secp256k1Point> {
    KeyPairTrait::<u256, Secp256k1Point>::generate()
}

pub fn key_address(kp: KeyPair<u256, Secp256k1Point>) -> EthAddress {
    public_key_point_to_eth_address(kp.public_key)
}

/// 65-byte (r, s, v) signature over toEthSignedMessageHash(hash).
pub fn sign_hash(kp: KeyPair<u256, Secp256k1Point>, digest: u256) -> ByteArray {
    let h = eth_signed_hash(digest);
    let (r, s): (u256, u256) = kp.sign(h).unwrap();
    let expected = key_address(kp);
    let mut sig: ByteArray = "";
    append_word(ref sig, r);
    append_word(ref sig, s);
    let mut sig27 = sig.clone();
    sig27.append_byte(27);
    if recover_signer(@sig27, h) == Option::Some(expected) {
        return sig27;
    }
    sig.append_byte(28);
    sig
}

/// ONCHAINID claim signature for (identity, topic, data).
pub fn sign_claim(kp: KeyPair<u256, Secp256k1Point>, identity: ContractAddress, topic: u256, data: @ByteArray) -> ByteArray {
    sign_hash(kp, claim_data_hash(identity, topic, data))
}

pub fn add_claim_key(issuer: ContractAddress, manager: ContractAddress, kp: KeyPair<u256, Secp256k1Point>) {
    prank(issuer, manager);
    IERC734Dispatcher { contract_address: issuer }.add_key(eth_key(key_address(kp)), 3, 1);
}

/// Holder stores a claim signed by `kp` for `issuer`.
pub fn issue_claim(identity: ContractAddress, holder: ContractAddress, issuer: ContractAddress, kp: KeyPair<u256, Secp256k1Point>, topic: u256, data: ByteArray) -> ByteArray {
    let sig = sign_claim(kp, identity, topic, @data);
    prank(identity, holder);
    IERC735Dispatcher { contract_address: identity }.add_claim(topic, 1, issuer, sig.clone(), data, "");
    sig
}

#[derive(Drop, Copy)]
pub struct Suite {
    pub token: ContractAddress,
    pub ir: ContractAddress,
    pub irs: ContractAddress,
    pub tir: ContractAddress,
    pub ctr: ContractAddress,
    pub mc: ContractAddress,
    pub test_module: ContractAddress,
    pub ia: ContractAddress,
    pub oid_ia: ContractAddress,
    pub issuer: ContractAddress,
    pub token_identity: ContractAddress,
    pub alice_id: ContractAddress,
    pub bob_id: ContractAddress,
    pub charlie_id: ContractAddress,
    pub david_id: ContractAddress,
    pub kyc_key: KeyPair<u256, Secp256k1Point>,
    pub retired_key: KeyPair<u256, Secp256k1Point>,
}

pub fn trex_contracts() -> TREXContracts {
    TREXContracts {
        token_implementation: class_hash("Token"),
        ctr_implementation: class_hash("ClaimTopicsRegistry"),
        ir_implementation: class_hash("IdentityRegistry"),
        irs_implementation: class_hash("IdentityRegistryStorage"),
        tir_implementation: class_hash("TrustedIssuersRegistry"),
        mc_implementation: class_hash("ModularCompliance"),
    }
}

pub fn v413() -> Version { Version { major: 4, minor: 1, patch: 3 } }

pub fn deploy_ia() -> ContractAddress {
    let mut c = array![];
    true.serialize(ref c);
    zero().serialize(ref c);
    zero().serialize(ref c);
    admin().serialize(ref c);
    let ia = deploy("TREXImplementationAuthority", c);
    prank(ia, admin());
    ITREXImplementationAuthorityDispatcher { contract_address: ia }.add_and_use_trex_version(v413(), trex_contracts());
    ia
}

pub fn deploy_oid_ia() -> ContractAddress {
    let mut c = array![];
    class_hash("Identity").serialize(ref c);
    admin().serialize(ref c);
    deploy("ImplementationAuthority", c)
}

/// Infrastructure only: no investors, zero supply, token unpaused.
pub fn deploy_infrastructure() -> Suite {
    let ia = deploy_ia();
    let oid_ia = deploy_oid_ia();
    let base = array![admin().into(), ia.into()];
    let ctr = deploy("ClaimTopicsRegistry", base.clone());
    let tir = deploy("TrustedIssuersRegistry", base.clone());
    let irs = deploy("IdentityRegistryStorage", base.clone());
    let ir = deploy("IdentityRegistry", array![admin().into(), ia.into(), tir.into(), ctr.into(), irs.into()]);
    prank(irs, admin());
    IIdentityRegistryStorageDispatcher { contract_address: irs }.bind_identity_registry(ir);
    let mc = deploy("ModularCompliance", base.clone());
    let test_module = deploy("TestModule", array![]);
    prank(mc, admin());
    IModularComplianceDispatcher { contract_address: mc }.add_module(test_module);

    let issuer = deploy_claim_issuer(kyc_provider());
    let kyc_key = new_key();
    let retired_key = new_key();
    add_claim_key(issuer, kyc_provider(), kyc_key);
    add_claim_key(issuer, kyc_provider(), retired_key);
    prank(tir, admin());
    ITrustedIssuersRegistryDispatcher { contract_address: tir }.add_trusted_issuer(issuer, array![KYC]);
    prank(ctr, admin());
    IClaimTopicsRegistryDispatcher { contract_address: ctr }.add_claim_topic(KYC);

    let token_identity = deploy_identity(admin(), oid_ia);
    let mut tc = array![];
    admin().serialize(ref tc);
    ia.serialize(ref tc);
    ir.serialize(ref tc);
    mc.serialize(ref tc);
    let name: ByteArray = "Test Security Token";
    let symbol: ByteArray = "TST";
    name.serialize(ref tc);
    symbol.serialize(ref tc);
    0_u8.serialize(ref tc);
    token_identity.serialize(ref tc);
    let token = deploy("Token", tc);
    prank(token, admin());
    IAgentRoleDispatcher { contract_address: token }.add_agent(agent());
    prank_n(ir, admin(), 2);
    IAgentRoleDispatcher { contract_address: ir }.add_agent(agent());
    IAgentRoleDispatcher { contract_address: ir }.add_agent(token);
    prank(token, agent());
    ITokenDispatcher { contract_address: token }.unpause();
    Suite {
        token, ir, irs, tir, ctr, mc, test_module, ia, oid_ia, issuer, token_identity,
        alice_id: zero(), bob_id: zero(), charlie_id: zero(), david_id: zero(), kyc_key, retired_key,
    }
}

/// Full suite: Alice / Bob verified, Charlie / David not. Zero supply.
pub fn deploy_suite() -> Suite {
    let mut s = deploy_infrastructure();
    s.alice_id = deploy_identity(alice(), s.oid_ia);
    s.bob_id = deploy_identity(bob(), s.oid_ia);
    s.charlie_id = deploy_identity(charlie(), s.oid_ia);
    s.david_id = deploy_identity(david(), s.oid_ia);
    issue_claim(s.alice_id, alice(), s.issuer, s.kyc_key, KYC, "KYC=PASSED;ref=TEST-ALICE-0001");
    issue_claim(s.bob_id, bob(), s.issuer, s.kyc_key, KYC, "KYC=PASSED;ref=TEST-BOB-0001");
    issue_claim(s.david_id, david(), s.issuer, s.retired_key, KYC, "KYC=PASSED;ref=TEST-DAVID-0001");
    prank(s.issuer, kyc_provider());
    IERC734Dispatcher { contract_address: s.issuer }.remove_key(eth_key(key_address(s.retired_key)), 3);
    prank(s.ir, agent());
    IIdentityRegistryDispatcher { contract_address: s.ir }
        .batch_register_identity(
            array![alice(), bob(), charlie(), david()], array![s.alice_id, s.bob_id, s.charlie_id, s.david_id], array![US, GB, DE, FR],
        );
    s
}

/// Full suite + Alice 1000, Bob 500.
pub fn deploy_funded() -> Suite {
    let s = deploy_suite();
    prank_n(s.token, agent(), 2);
    let t = ITokenDispatcher { contract_address: s.token };
    t.mint(alice(), 1000);
    t.mint(bob(), 500);
    s
}

pub fn verify_charlie(s: Suite) {
    issue_claim(s.charlie_id, charlie(), s.issuer, s.kyc_key, KYC, "KYC=PASSED;ref=TEST-CHARLIE");
}

pub fn token(s: Suite) -> ITokenDispatcher { ITokenDispatcher { contract_address: s.token } }
pub fn ir(s: Suite) -> IIdentityRegistryDispatcher { IIdentityRegistryDispatcher { contract_address: s.ir } }

/// First felt of a revert reason (the innermost panic message).
pub fn reason(err: Array<felt252>) -> felt252 {
    *err.at(0)
}

/// Assert that a safe-dispatcher call reverted with `msg` (innermost panic message).
pub fn assert_err<T, +Drop<T>>(r: Result<T, Array<felt252>>, msg: felt252) {
    match r {
        Result::Ok(_) => panic!("expected revert: {}", msg),
        Result::Err(e) => {
            let got = *e.at(0);
            assert!(got == msg, "wrong revert reason");
        },
    }
}

pub fn assert_reverts<T, +Drop<T>>(r: Result<T, Array<felt252>>) {
    match r {
        Result::Ok(_) => panic!("expected a revert"),
        Result::Err(_) => {},
    }
}

pub fn owner_err() -> felt252 { 'Caller is not the owner' }
