//! Port of Hardhat `test/unit/factory.test.ts` + `proxy.test.ts`: TREXFactory one-transaction suite deployment,
//! TREXGateway (deployers, public mode, fees, discounts), TREXImplementationAuthority versions, IAFactory and the
//! in-place upgrade path (`replace_class`).
use starknet::ContractAddress;
use crate::helpers::*;
use trex::errors;
use trex::interfaces::{
    ClaimDetails, IAgentRoleDispatcher, IAgentRoleDispatcherTrait, IClaimTopicsRegistryDispatcher, IClaimTopicsRegistryDispatcherTrait,
    IERC734DispatcherTrait, IIAFactoryDispatcher, IIAFactoryDispatcherTrait, IIAFactorySafeDispatcher, IIAFactorySafeDispatcherTrait,
    IIdFactoryDispatcher, IIdFactoryDispatcherTrait, IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait,
    IModularComplianceDispatcher, IModularComplianceDispatcherTrait, IOwnableDispatcher, IOwnableDispatcherTrait, IProxyDispatcher,
    IProxyDispatcherTrait, IProxySafeDispatcher, IProxySafeDispatcherTrait, ITREXFactoryDispatcher, ITREXFactoryDispatcherTrait,
    ITREXFactorySafeDispatcher, ITREXFactorySafeDispatcherTrait, ITREXGatewayDispatcher, ITREXGatewayDispatcherTrait,
    ITREXGatewaySafeDispatcher, ITREXGatewaySafeDispatcherTrait, ITREXImplementationAuthorityDispatcher,
    ITREXImplementationAuthorityDispatcherTrait, ITREXImplementationAuthoritySafeDispatcher,
    ITREXImplementationAuthoritySafeDispatcherTrait, ITokenDispatcher, ITokenDispatcherTrait, ITrustedIssuersRegistryDispatcher,
    ITrustedIssuersRegistryDispatcherTrait, ModuleCall, TREXContracts, TokenDetails, Version,
};
use trex::mocks::upgrade_probe::{IUpgradeProbeDispatcher, IUpgradeProbeDispatcherTrait};
use trex::utils::{contract_key, felt_to_hex};

#[derive(Drop, Copy)]
struct Env {
    ia: ContractAddress,
    oid_ia: ContractAddress,
    id_factory: ContractAddress,
    factory: ContractAddress,
    ia_factory: ContractAddress,
    issuer: ContractAddress,
    test_module: ContractAddress,
}

fn env() -> Env {
    let ia = deploy_ia();
    let oid_ia = deploy_oid_ia();
    let id_factory = deploy("IdFactory", array![oid_ia.into(), admin().into()]);
    let factory = deploy("TREXFactory", array![ia.into(), id_factory.into(), admin().into()]);
    prank(id_factory, admin());
    IIdFactoryDispatcher { contract_address: id_factory }.add_token_factory(factory);
    prank(ia, admin());
    ITREXImplementationAuthorityDispatcher { contract_address: ia }.set_trex_factory(factory);
    let mut c = array![];
    factory.serialize(ref c);
    class_hash("TREXImplementationAuthority").serialize(ref c);
    let ia_factory = deploy("IAFactory", c);
    prank(ia, admin());
    ITREXImplementationAuthorityDispatcher { contract_address: ia }.set_ia_factory(ia_factory);
    let issuer = deploy_claim_issuer(kyc_provider());
    Env { ia, oid_ia, id_factory, factory, ia_factory, issuer, test_module: deploy("TestModule", array![]) }
}

fn details(e: Env, owner: ContractAddress, name: ByteArray) -> TokenDetails {
    TokenDetails {
        owner, name, symbol: "FTK", decimals: 0, irs: zero(), onchain_id: zero(), ir_agents: array![agent()],
        token_agents: array![agent()], compliance_modules: array![e.test_module],
        compliance_settings: array![ModuleCall { selector: selector!("block_module"), calldata: array![0] }],
    }
}

fn claims(e: Env) -> ClaimDetails {
    ClaimDetails { claim_topics: array![KYC], issuers: array![e.issuer], issuer_claims: array![array![KYC]] }
}

fn factory(e: Env) -> ITREXFactoryDispatcher { ITREXFactoryDispatcher { contract_address: e.factory } }
fn fsafe(e: Env) -> ITREXFactorySafeDispatcher { ITREXFactorySafeDispatcher { contract_address: e.factory } }
fn ia(a: ContractAddress) -> ITREXImplementationAuthorityDispatcher { ITREXImplementationAuthorityDispatcher { contract_address: a } }
fn owner_of(a: ContractAddress) -> ContractAddress { IOwnableDispatcher { contract_address: a }.owner() }

fn deploy_suite_via_factory(e: Env, salt: ByteArray) -> ContractAddress {
    prank(e.factory, admin());
    factory(e).deploy_trex_suite(salt.clone(), details(e, admin(), "Factory Token"), claims(e));
    factory(e).get_token(salt)
}

#[test]
fn factory_deploys_and_wires_full_suite() {
    let e = env();
    let token_addr = deploy_suite_via_factory(e, "suite-1");
    assert!(token_addr != zero());
    let t = ITokenDispatcher { contract_address: token_addr };
    let ir_addr = t.identity_registry();
    let ird = IIdentityRegistryDispatcher { contract_address: ir_addr };
    let mc = t.compliance();
    assert!(t.name() == "Factory Token" && t.symbol() == "FTK" && t.paused());
    // ownership handed to the token owner (IRS stays with the factory, as upstream)
    assert!(owner_of(token_addr) == admin() && owner_of(ir_addr) == admin() && owner_of(mc) == admin());
    assert!(owner_of(ird.topics_registry()) == admin() && owner_of(ird.issuers_registry()) == admin());
    assert!(owner_of(ird.identity_storage()) == e.factory);
    // agents
    assert!(IAgentRoleDispatcher { contract_address: token_addr }.is_agent(agent()));
    assert!(IAgentRoleDispatcher { contract_address: ir_addr }.is_agent(agent()));
    assert!(IAgentRoleDispatcher { contract_address: ir_addr }.is_agent(token_addr));
    // claims config
    assert!(IClaimTopicsRegistryDispatcher { contract_address: ird.topics_registry() }.get_claim_topics() == array![KYC]);
    assert!(ITrustedIssuersRegistryDispatcher { contract_address: ird.issuers_registry() }.is_trusted_issuer(e.issuer));
    // compliance modules
    let mcd = IModularComplianceDispatcher { contract_address: mc };
    assert!(mcd.get_modules() == array![e.test_module] && mcd.get_token_bound() == token_addr);
    // token ONCHAINID created by the IdFactory, managed by the token owner
    let tid = t.onchain_id();
    assert!(tid != zero());
    assert!(IIdFactoryDispatcher { contract_address: e.id_factory }.get_token(tid) == token_addr);
    assert!(trex::interfaces::IERC734Dispatcher { contract_address: tid }.key_has_purpose(contract_key(admin()), 1));
    // every proxy points at the reference IA
    assert!(IProxyDispatcher { contract_address: token_addr }.get_implementation_authority() == e.ia);
    assert!(IProxyDispatcher { contract_address: ird.identity_storage() }.get_implementation_authority() == e.ia);
}

#[test]
fn factory_suite_is_usable() {
    let e = env();
    let token_addr = deploy_suite_via_factory(e, "suite-usable");
    let t = ITokenDispatcher { contract_address: token_addr };
    let k = new_key();
    add_claim_key(e.issuer, kyc_provider(), k);
    let alice_id = deploy_identity(alice(), e.oid_ia);
    issue_claim(alice_id, alice(), e.issuer, k, KYC, "KYC=PASSED");
    let ir_addr = t.identity_registry();
    prank(ir_addr, agent());
    IIdentityRegistryDispatcher { contract_address: ir_addr }.register_identity(alice(), alice_id, US);
    prank(token_addr, agent());
    t.unpause();
    prank(token_addr, agent());
    t.mint(alice(), 100);
    assert!(t.balance_of(alice()) == 100);
}

#[test]
#[feature("safe_dispatcher")]
fn factory_validation_and_access() {
    let e = env();
    deploy_suite_via_factory(e, "dup");
    prank(e.factory, admin());
    assert_err(fsafe(e).deploy_trex_suite("dup", details(e, admin(), "X"), claims(e)), errors::TOKEN_DEPLOYED);
    prank(e.factory, attacker());
    assert_err(fsafe(e).deploy_trex_suite("x1", details(e, admin(), "X"), claims(e)), owner_err());
    let bad_pattern = ClaimDetails { claim_topics: array![KYC], issuers: array![e.issuer], issuer_claims: array![] };
    prank(e.factory, admin());
    assert_err(fsafe(e).deploy_trex_suite("x2", details(e, admin(), "X"), bad_pattern), errors::CLAIM_PATTERN);
    let many_topics = ClaimDetails { claim_topics: array![1, 2, 3, 4, 5, 6], issuers: array![], issuer_claims: array![] };
    prank(e.factory, admin());
    assert_err(fsafe(e).deploy_trex_suite("x3", details(e, admin(), "X"), many_topics), errors::MAX_TOPICS);
    let mut d = details(e, admin(), "X");
    d.token_agents = array![addr(1), addr(2), addr(3), addr(4), addr(5), addr(6)];
    prank(e.factory, admin());
    assert_err(fsafe(e).deploy_trex_suite("x4", d, claims(e)), errors::MAX_AGENTS);
    let mut d = details(e, admin(), "X");
    d.compliance_modules = array![];
    prank(e.factory, admin());
    assert_err(fsafe(e).deploy_trex_suite("x5", d, claims(e)), errors::COMPLIANCE_PATTERN);
    // admin setters
    prank(e.factory, admin());
    assert_err(fsafe(e).set_id_factory(zero()), errors::ZERO_ADDRESS);
    let mut c = array![];
    true.serialize(ref c);
    zero().serialize(ref c);
    zero().serialize(ref c);
    admin().serialize(ref c);
    let empty_ia = deploy("TREXImplementationAuthority", c);
    prank(e.factory, admin());
    assert_err(fsafe(e).set_implementation_authority(empty_ia), errors::INVALID_IA);
    prank(e.factory, attacker());
    assert_err(fsafe(e).set_implementation_authority(e.ia), owner_err());
    assert!(factory(e).get_implementation_authority() == e.ia && factory(e).get_id_factory() == e.id_factory);
}

#[test]
fn factory_recovers_contract_ownership() {
    let e = env();
    let token_addr = deploy_suite_via_factory(e, "recover");
    let irs = IIdentityRegistryDispatcher { contract_address: ITokenDispatcher { contract_address: token_addr }.identity_registry() }
        .identity_storage();
    prank(e.factory, admin());
    factory(e).recover_contract_ownership(irs, admin());
    assert!(owner_of(irs) == admin());
}

// ------------------------------------------------------------------ Implementation Authority

fn v(major: u8, minor: u8, patch: u8) -> Version { Version { major, minor, patch } }

#[test]
#[feature("safe_dispatcher")]
fn ia_version_management() {
    let e = env();
    let a = ia(e.ia);
    let s = ITREXImplementationAuthoritySafeDispatcher { contract_address: e.ia };
    assert!(a.is_reference_contract() && a.get_reference_contract() == e.ia);
    assert!(a.get_trex_factory() == e.factory);
    let cur = a.get_current_version();
    assert!(cur.major == 4 && cur.minor == 1 && cur.patch == 3);
    assert!(a.get_token_implementation() == class_hash("Token"));
    assert!(a.get_mc_implementation() == class_hash("ModularCompliance"));
    prank(e.ia, admin());
    assert_err(s.add_trex_version(v413(), trex_contracts()), errors::VERSION_EXISTS);
    prank(e.ia, admin());
    assert_err(s.use_trex_version(v413()), errors::VERSION_IN_USE);
    prank(e.ia, admin());
    assert_err(s.use_trex_version(v(9, 9, 9)), errors::VERSION_UNKNOWN);
    let mut bad = trex_contracts();
    bad.ctr_implementation = 0.try_into().unwrap();
    prank(e.ia, admin());
    assert_err(s.add_trex_version(v(4, 2, 0), bad), errors::ZERO_ADDRESS);
    prank(e.ia, attacker());
    assert_err(s.add_trex_version(v(4, 2, 0), trex_contracts()), owner_err());
    prank(e.ia, admin());
    a.add_trex_version(v(4, 2, 0), trex_contracts());
    let c: TREXContracts = a.get_contracts(v(4, 2, 0));
    assert!(c.token_implementation == class_hash("Token"));
    prank(e.ia, admin());
    a.use_trex_version(v(4, 2, 0));
    assert!(a.get_current_version().minor == 2);
    prank(e.ia, admin());
    assert_err(s.fetch_version(v413()), errors::REFERENCE_CANNOT_FETCH);
    // a factory that does not point at this IA cannot be set
    let other_ia = deploy_ia();
    let f2 = deploy("TREXFactory", array![other_ia.into(), e.id_factory.into(), admin().into()]);
    prank(e.ia, admin());
    assert_err(s.set_trex_factory(f2), errors::ONLY_REFERENCE);
}

#[test]
#[feature("safe_dispatcher")]
fn upgrade_path_replaces_class_and_keeps_storage() {
    let e = env();
    let token_addr = deploy_suite_via_factory(e, "upgrade");
    let t = ITokenDispatcher { contract_address: token_addr };
    let k = new_key();
    add_claim_key(e.issuer, kyc_provider(), k);
    let alice_id = deploy_identity(alice(), e.oid_ia);
    issue_claim(alice_id, alice(), e.issuer, k, KYC, "KYC=PASSED");
    prank(t.identity_registry(), agent());
    IIdentityRegistryDispatcher { contract_address: t.identity_registry() }.register_identity(alice(), alice_id, US);
    prank(token_addr, agent());
    t.mint(alice(), 777);
    // only the current IA may re-point a proxy
    prank(token_addr, attacker());
    assert_err(IProxySafeDispatcher { contract_address: token_addr }.set_implementation_authority(attacker()), errors::ONLY_CURRENT_IA);
    // no-op while the class already matches
    IProxyDispatcher { contract_address: token_addr }.upgrade_to_authority_implementation();
    assert!(t.balance_of(alice()) == 777);
    // publish v4.2.0 with a new token class, upgrade in place
    let mut next = trex_contracts();
    next.token_implementation = class_hash("UpgradeProbe");
    prank(e.ia, admin());
    ia(e.ia).add_and_use_trex_version(v(4, 2, 0), next);
    IProxyDispatcher { contract_address: token_addr }.upgrade_to_authority_implementation();
    let probe = IUpgradeProbeDispatcher { contract_address: token_addr };
    assert!(probe.probe_version() == 'probe-v2');
    assert!(probe.probe_balance(alice()) == 777); // storage kept
    assert!(owner_of(token_addr) == admin());
    // roll back to 4.1.3 and upgrade back
    prank(e.ia, admin());
    ia(e.ia).use_trex_version(v413());
    IProxyDispatcher { contract_address: token_addr }.upgrade_to_authority_implementation();
    assert!(t.balance_of(alice()) == 777 && t.name() == "Factory Token");
}

#[test]
#[feature("safe_dispatcher")]
fn change_implementation_authority_to_private_ia() {
    let e = env();
    let token_addr = deploy_suite_via_factory(e, "private-ia");
    let t = ITokenDispatcher { contract_address: token_addr };
    let ird = IIdentityRegistryDispatcher { contract_address: t.identity_registry() };
    let irs = ird.identity_storage();
    let s = ITREXImplementationAuthoritySafeDispatcher { contract_address: e.ia };
    // the IRS is still owned by the factory -> caller is not owner of all
    prank(e.ia, admin());
    assert_err(s.change_implementation_authority(token_addr, zero()), errors::NOT_OWNER_OF_ALL);
    prank(e.factory, admin());
    factory(e).recover_contract_ownership(irs, admin());
    prank(e.ia, attacker());
    assert_err(s.change_implementation_authority(token_addr, zero()), errors::NOT_OWNER_OF_ALL);
    prank(e.ia, admin());
    ia(e.ia).change_implementation_authority(token_addr, zero());
    let new_ia = IProxyDispatcher { contract_address: token_addr }.get_implementation_authority();
    assert!(new_ia != e.ia);
    assert!(IIAFactoryDispatcher { contract_address: e.ia_factory }.deployed_by_factory(new_ia));
    assert!(owner_of(new_ia) == admin() && !ia(new_ia).is_reference_contract());
    assert!(ia(new_ia).get_current_version().patch == 3);
    assert!(ia(new_ia).get_token_implementation() == class_hash("Token"));
    for c in array![t.identity_registry(), t.compliance(), irs, ird.topics_registry(), ird.issuers_registry()].span() {
        assert!(IProxyDispatcher { contract_address: *c }.get_implementation_authority() == new_ia);
    }
    let ps = ITREXImplementationAuthoritySafeDispatcher { contract_address: new_ia };
    prank(new_ia, admin());
    assert_err(ps.fetch_version(v413()), errors::VERSION_FETCHED);
    prank(new_ia, admin());
    assert_err(ps.add_trex_version(v(5, 0, 0), trex_contracts()), errors::ONLY_REFERENCE_ADDS);
    // a stranger IA (not deployed by the IAFactory, wrong version) is refused
    let mut c = array![];
    false.serialize(ref c);
    e.factory.serialize(ref c);
    e.ia_factory.serialize(ref c);
    admin().serialize(ref c);
    let rogue = deploy("TREXImplementationAuthority", c);
    prank(new_ia, admin());
    assert_err(ps.change_implementation_authority(token_addr, rogue), errors::IA_VERSION_MISMATCH);
    prank(new_ia, admin());
    assert_err(ps.change_implementation_authority(token_addr, zero()), errors::ONLY_REFERENCE_DEPLOYS);
    // back to the reference IA
    prank(new_ia, admin());
    ia(new_ia).change_implementation_authority(token_addr, e.ia);
    assert!(IProxyDispatcher { contract_address: token_addr }.get_implementation_authority() == e.ia);
}

#[test]
#[feature("safe_dispatcher")]
fn ia_factory_only_reference_deploys() {
    let e = env();
    let token_addr = deploy_suite_via_factory(e, "iaf");
    prank(e.ia_factory, attacker());
    assert_err(IIAFactorySafeDispatcher { contract_address: e.ia_factory }.deploy_ia(token_addr), errors::ONLY_REFERENCE_IA_DEPLOYS);
    assert!(!IIAFactoryDispatcher { contract_address: e.ia_factory }.deployed_by_factory(e.ia));
}

// ------------------------------------------------------------------ TREXGateway

fn gateway_env(public: bool) -> (Env, ContractAddress) {
    let e = env();
    let mut c = array![];
    e.factory.serialize(ref c);
    public.serialize(ref c);
    admin().serialize(ref c);
    let gw = deploy("TREXGateway", c);
    prank(e.factory, admin());
    IOwnableDispatcher { contract_address: e.factory }.transfer_ownership(gw);
    (e, gw)
}

fn gw_salt(owner: ContractAddress, name: ByteArray) -> ByteArray {
    let mut s = felt_to_hex(owner.into());
    s.append(@name);
    s
}

#[test]
#[feature("safe_dispatcher")]
fn gateway_deployers_and_public_mode() {
    let (e, gw_addr) = gateway_env(false);
    let gw = ITREXGatewayDispatcher { contract_address: gw_addr };
    let gws = ITREXGatewaySafeDispatcher { contract_address: gw_addr };
    assert!(gw.get_factory() == e.factory && !gw.get_public_deployment_status());
    prank(gw_addr, outsider());
    assert_err(gws.deploy_trex_suite(details(e, outsider(), "A"), claims(e)), errors::PUBLIC_NOT_ALLOWED);
    prank(gw_addr, attacker());
    assert_err(gws.add_deployer(bob()), errors::ONLY_ADMIN);
    prank(gw_addr, admin());
    gw.add_deployer(bob());
    assert!(gw.is_deployer(bob()));
    prank(gw_addr, admin());
    assert_err(gws.add_deployer(bob()), errors::DEPLOYER_EXISTS);
    // deployers may deploy on behalf of any owner
    prank(gw_addr, bob());
    gw.deploy_trex_suite(details(e, charlie(), "B"), claims(e));
    let tok = factory(e).get_token(gw_salt(charlie(), "B"));
    assert!(tok != zero() && owner_of(tok) == charlie());
    // public mode: anyone for themselves only
    prank(gw_addr, admin());
    gw.set_public_deployment_status(true);
    prank(gw_addr, admin());
    assert_err(gws.set_public_deployment_status(true), errors::PUBLIC_ENABLED);
    prank(gw_addr, outsider());
    assert_err(gws.deploy_trex_suite(details(e, charlie(), "C"), claims(e)), errors::CANNOT_DEPLOY_ON_BEHALF);
    prank(gw_addr, outsider());
    gw.deploy_trex_suite(details(e, outsider(), "C"), claims(e));
    assert!(factory(e).get_token(gw_salt(outsider(), "C")) != zero());
    prank(gw_addr, admin());
    gw.set_public_deployment_status(false);
    prank(gw_addr, admin());
    assert_err(gws.set_public_deployment_status(false), errors::PUBLIC_DISABLED);
    // admin agents
    prank(gw_addr, admin());
    IAgentRoleDispatcher { contract_address: gw_addr }.add_agent(agent());
    prank(gw_addr, agent());
    gw.batch_add_deployer(array![charlie(), david()]);
    prank(gw_addr, agent());
    gw.batch_remove_deployer(array![charlie(), david()]);
    prank(gw_addr, agent());
    gw.remove_deployer(bob());
    prank(gw_addr, agent());
    assert_err(gws.remove_deployer(bob()), errors::DEPLOYER_NOT_EXISTS);
    // batch limit (5)
    let mut tds = array![];
    let mut cds = array![];
    let mut i = 0_u8;
    while i < 6 {
        tds.append(details(e, admin(), "batch"));
        cds.append(claims(e));
        i += 1;
    }
    prank(gw_addr, admin());
    assert_err(gws.batch_deploy_trex_suite(tds, cds), errors::BATCH_MAX);
    // owner-only settings
    prank(gw_addr, agent());
    assert_err(gws.set_public_deployment_status(true), owner_err());
    prank(gw_addr, admin());
    gw.transfer_factory_ownership(admin());
    assert!(owner_of(e.factory) == admin());
}

#[test]
#[feature("safe_dispatcher")]
fn gateway_batch_deploy() {
    let (e, gw_addr) = gateway_env(false);
    let gw = ITREXGatewayDispatcher { contract_address: gw_addr };
    prank(gw_addr, admin());
    gw.add_deployer(admin());
    prank(gw_addr, admin());
    gw.batch_deploy_trex_suite(array![details(e, admin(), "B1"), details(e, admin(), "B2")], array![claims(e), claims(e)]);
    assert!(factory(e).get_token(gw_salt(admin(), "B1")) != zero());
    assert!(factory(e).get_token(gw_salt(admin(), "B2")) != zero());
}

#[test]
#[feature("safe_dispatcher")]
fn gateway_fees_and_discounts() {
    // fee token: any ERC-20-style token with transfer_from; here a funded T-REX token (Alice pays, Bob collects)
    let s = deploy_funded();
    let (e, gw_addr) = gateway_env(true);
    let gw = ITREXGatewayDispatcher { contract_address: gw_addr };
    let gws = ITREXGatewaySafeDispatcher { contract_address: gw_addr };
    prank(gw_addr, admin());
    assert_err(gws.set_deployment_fee(100, zero(), bob()), errors::ZERO_ADDRESS);
    prank(gw_addr, admin());
    gw.set_deployment_fee(100, s.token, bob());
    prank(gw_addr, admin());
    gw.enable_deployment_fee(true);
    prank(gw_addr, admin());
    assert_err(gws.enable_deployment_fee(true), errors::FEES_ENABLED);
    let f = gw.get_deployment_fee();
    assert!(f.fee == 100 && f.fee_token == s.token && f.fee_collector == bob() && gw.is_deployment_fee_enabled());
    // without allowance the deployment fails
    prank(gw_addr, alice());
    assert_reverts(gws.deploy_trex_suite(details(e, alice(), "F0"), claims(e)));
    prank(s.token, alice());
    token(s).approve(gw_addr, 1000);
    prank(gw_addr, alice());
    gw.deploy_trex_suite(details(e, alice(), "F1"), claims(e));
    assert!(token(s).balance_of(bob()) == 600 && token(s).balance_of(alice()) == 900);
    // 50% discount
    prank(gw_addr, admin());
    gw.apply_fee_discount(alice(), 5000);
    assert!(gw.calculate_fee(alice()) == 50);
    prank(gw_addr, alice());
    gw.deploy_trex_suite(details(e, alice(), "F2"), claims(e));
    assert!(token(s).balance_of(bob()) == 650);
    // 100% discount: no transfer at all
    prank(gw_addr, admin());
    gw.batch_apply_fee_discount(array![alice()], array![10000]);
    prank(gw_addr, alice());
    gw.deploy_trex_suite(details(e, alice(), "F3"), claims(e));
    assert!(token(s).balance_of(bob()) == 650);
    prank(gw_addr, admin());
    assert_err(gws.apply_fee_discount(alice(), 10001), errors::DISCOUNT_RANGE);
    prank(gw_addr, admin());
    gw.enable_deployment_fee(false);
    prank(gw_addr, admin());
    assert_err(gws.enable_deployment_fee(false), errors::FEES_DISABLED);
}
