//! ONCHAINID `Identity` logic (ERC-734 keys, ERC-735 claims, execute/approve), shared by the `Identity` and
//! `ClaimIssuer` contracts. Port of `onchainid/Identity.sol` v2.2.1.
//!
//! Faithful details:
//!  * keys are `keccak256(abi.encode(address))` (u256) exactly like ONCHAINID; a MANAGEMENT key satisfies
//!    every purpose;
//!  * claim validity recovers the secp256k1 signer of
//!    `toEthSignedMessageHash(keccak256(abi.encode(identity, topic, data)))`, so Ethereum ONCHAINID tooling can
//!    sign Starknet claims (encode the identity as a uint256 word);
//!  * `execute` / `approve` perform real calls (to, selector, calldata) and emit `ExecutionFailed` / return
//!    false when the call fails, like Solidity;
//!  * `msg.sender == address(this)` (self-calls through `execute`) is accepted as manager / claim key.

use crate::interfaces::{IERC735Dispatcher, IERC735DispatcherTrait};

pub const MANAGEMENT: u256 = 1;
pub const ACTION: u256 = 2;
pub const CLAIM: u256 = 3;
pub const ENCRYPTION: u256 = 4;

#[starknet::storage_node]
pub struct KeyNode {
    pub purposes: starknet::storage::Vec<u256>,
    pub key_type: u256,
    pub key: u256,
}

#[starknet::storage_node]
pub struct ClaimNode {
    pub topic: u256,
    pub scheme: u256,
    pub issuer: starknet::ContractAddress,
    pub signature: ByteArray,
    pub data: ByteArray,
    pub uri: ByteArray,
}

#[starknet::storage_node]
pub struct ExecutionNode {
    pub to: starknet::ContractAddress,
    pub selector: felt252,
    pub calldata: starknet::storage::Vec<felt252>,
    pub approved: bool,
    pub executed: bool,
}

/// `claimId = keccak256(abi.encode(issuer, topic))`
pub fn claim_id(issuer: starknet::ContractAddress, topic: u256) -> u256 {
    let params = array![crate::utils::AbiParam::Word(crate::utils::address_to_u256(issuer)), crate::utils::AbiParam::Word(topic)];
    crate::utils::keccak_be(@crate::utils::abi_encode(@params))
}

#[starknet::component]
pub mod IdentityComponent {
    use starknet::storage::{Map, MutableVecTrait, StoragePathEntry, StoragePointerReadAccess, StoragePointerWriteAccess, VecTrait};
    use starknet::syscalls::call_contract_syscall;
    use starknet::{ContractAddress, EthAddress, get_caller_address, get_contract_address};
    use crate::errors;
    use crate::interfaces::{IERC734, IERC735, IIdentityDispatcher, IIdentityDispatcherTrait};
    use crate::utils::{claim_data_hash, contract_key, eth_key, eth_signed_hash, recover_signer, zero};
    use super::{ACTION, CLAIM, ClaimNode, ExecutionNode, KeyNode, MANAGEMENT, claim_id};

    #[storage]
    pub struct Storage {
        pub Identity_keys: Map<u256, KeyNode>,
        pub Identity_keys_by_purpose: Map<u256, starknet::storage::Vec<u256>>,
        pub Identity_claims: Map<u256, ClaimNode>,
        pub Identity_claims_by_topic: Map<u256, starknet::storage::Vec<u256>>,
        pub Identity_executions: Map<u256, ExecutionNode>,
        pub Identity_execution_nonce: u256,
        pub Identity_initialized: bool,
        pub Identity_can_interact: bool,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        KeyAdded: KeyAdded,
        KeyRemoved: KeyRemoved,
        ClaimAdded: ClaimAdded,
        ClaimChanged: ClaimChanged,
        ClaimRemoved: ClaimRemoved,
        ExecutionRequested: ExecutionRequested,
        Approved: Approved,
        Executed: Executed,
        ExecutionFailed: ExecutionFailed,
    }

    #[derive(Drop, starknet::Event)]
    pub struct KeyAdded {
        #[key]
        pub key: u256,
        #[key]
        pub purpose: u256,
        #[key]
        pub key_type: u256,
    }

    #[derive(Drop, starknet::Event)]
    pub struct KeyRemoved {
        #[key]
        pub key: u256,
        #[key]
        pub purpose: u256,
        #[key]
        pub key_type: u256,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ClaimAdded {
        #[key]
        pub claim_id: u256,
        #[key]
        pub topic: u256,
        pub scheme: u256,
        #[key]
        pub issuer: ContractAddress,
        pub signature: ByteArray,
        pub data: ByteArray,
        pub uri: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ClaimChanged {
        #[key]
        pub claim_id: u256,
        #[key]
        pub topic: u256,
        pub scheme: u256,
        #[key]
        pub issuer: ContractAddress,
        pub signature: ByteArray,
        pub data: ByteArray,
        pub uri: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ClaimRemoved {
        #[key]
        pub claim_id: u256,
        #[key]
        pub topic: u256,
        pub scheme: u256,
        #[key]
        pub issuer: ContractAddress,
        pub signature: ByteArray,
        pub data: ByteArray,
        pub uri: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ExecutionRequested {
        #[key]
        pub execution_id: u256,
        #[key]
        pub to: ContractAddress,
        pub selector: felt252,
        pub calldata: Span<felt252>,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Approved {
        #[key]
        pub execution_id: u256,
        pub approved: bool,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Executed {
        #[key]
        pub execution_id: u256,
        #[key]
        pub to: ContractAddress,
        pub selector: felt252,
        pub calldata: Span<felt252>,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ExecutionFailed {
        #[key]
        pub execution_id: u256,
        #[key]
        pub to: ContractAddress,
        pub selector: felt252,
        pub calldata: Span<felt252>,
    }

    // ------------------------------------------------------------------ ERC-734

    #[embeddable_as(ERC734Impl)]
    impl ERC734<TContractState, +HasComponent<TContractState>, +Drop<TContractState>> of IERC734<ComponentState<TContractState>> {
        fn add_key(ref self: ComponentState<TContractState>, key: u256, purpose: u256, key_type: u256) -> bool {
            self.assert_can_interact();
            self.assert_manager();
            self._add_key(key, purpose, key_type);
            true
        }

        fn remove_key(ref self: ComponentState<TContractState>, key: u256, purpose: u256) -> bool {
            self.assert_can_interact();
            self.assert_manager();
            let node = self.Identity_keys.entry(key);
            assert(node.key.read() == key && key != 0, errors::KEY_NOT_REGISTERED);
            let purposes = node.purposes;
            let len = purposes.len();
            let mut idx = len;
            for i in 0..len {
                if purposes.at(i).read() == purpose {
                    idx = i;
                    break;
                }
            }
            assert(idx < len, errors::KEY_NO_PURPOSE);
            purposes.at(idx).write(purposes.at(len - 1).read());
            let _ = purposes.pop();
            // remove from keys_by_purpose
            let by = self.Identity_keys_by_purpose.entry(purpose);
            let blen = by.len();
            for j in 0..blen {
                if by.at(j).read() == key {
                    by.at(j).write(by.at(blen - 1).read());
                    let _ = by.pop();
                    break;
                }
            }
            let key_type = node.key_type.read();
            if len - 1 == 0 {
                node.key.write(0);
                node.key_type.write(0);
            }
            self.emit(KeyRemoved { key, purpose, key_type });
            true
        }

        fn execute(ref self: ComponentState<TContractState>, to: ContractAddress, selector: felt252, calldata: Array<felt252>) -> u256 {
            self.assert_can_interact();
            let execution_id = self.Identity_execution_nonce.read();
            let node = self.Identity_executions.entry(execution_id);
            node.to.write(to);
            node.selector.write(selector);
            for f in calldata.span() {
                node.calldata.push(*f);
            }
            self.Identity_execution_nonce.write(execution_id + 1);
            self.emit(ExecutionRequested { execution_id, to, selector, calldata: calldata.span() });
            let caller_key = contract_key(get_caller_address());
            if self._key_has_purpose(caller_key, MANAGEMENT) {
                self._approve(execution_id, true);
            } else if to != get_contract_address() && self._key_has_purpose(caller_key, ACTION) {
                self._approve(execution_id, true);
            }
            execution_id
        }

        fn approve(ref self: ComponentState<TContractState>, id: u256, approve: bool) -> bool {
            self.assert_can_interact();
            self._approve(id, approve)
        }

        fn get_key(self: @ComponentState<TContractState>, key: u256) -> (Array<u256>, u256, u256) {
            let node = self.Identity_keys.entry(key);
            (self._purposes(key), node.key_type.read(), node.key.read())
        }

        fn get_key_purposes(self: @ComponentState<TContractState>, key: u256) -> Array<u256> {
            self._purposes(key)
        }

        fn get_keys_by_purpose(self: @ComponentState<TContractState>, purpose: u256) -> Array<u256> {
            let by = self.Identity_keys_by_purpose.entry(purpose);
            let mut out = array![];
            for i in 0..by.len() {
                out.append(by.at(i).read());
            }
            out
        }

        fn key_has_purpose(self: @ComponentState<TContractState>, key: u256, purpose: u256) -> bool {
            self._key_has_purpose(key, purpose)
        }
    }

    // ------------------------------------------------------------------ ERC-735

    #[embeddable_as(ERC735Impl)]
    impl ERC735<TContractState, +HasComponent<TContractState>, +Drop<TContractState>> of IERC735<ComponentState<TContractState>> {
        fn add_claim(
            ref self: ComponentState<TContractState>, topic: u256, scheme: u256, issuer: ContractAddress,
            signature: ByteArray, data: ByteArray, uri: ByteArray,
        ) -> u256 {
            self.assert_can_interact();
            self.assert_claim_key();
            let me = get_contract_address();
            if issuer != me {
                let valid = IIdentityDispatcher { contract_address: issuer }
                    .is_claim_valid(me, topic, signature.clone(), data.clone());
                assert(valid, errors::INVALID_CLAIM);
            }
            let id = claim_id(issuer, topic);
            let node = self.Identity_claims.entry(id);
            let is_new = node.issuer.read() != issuer;
            node.topic.write(topic);
            node.scheme.write(scheme);
            node.signature.write(signature.clone());
            node.data.write(data.clone());
            node.uri.write(uri.clone());
            if is_new {
                self.Identity_claims_by_topic.entry(topic).push(id);
                node.issuer.write(issuer);
                self.emit(ClaimAdded { claim_id: id, topic, scheme, issuer, signature, data, uri });
            } else {
                self.emit(ClaimChanged { claim_id: id, topic, scheme, issuer, signature, data, uri });
            }
            id
        }

        fn remove_claim(ref self: ComponentState<TContractState>, claim_id: u256) -> bool {
            self.assert_can_interact();
            self.assert_claim_key();
            let node = self.Identity_claims.entry(claim_id);
            let topic = node.topic.read();
            assert(topic != 0, errors::NO_SUCH_CLAIM);
            let list = self.Identity_claims_by_topic.entry(topic);
            let len = list.len();
            for i in 0..len {
                if list.at(i).read() == claim_id {
                    list.at(i).write(list.at(len - 1).read());
                    let _ = list.pop();
                    break;
                }
            }
            self.emit(ClaimRemoved {
                claim_id, topic, scheme: node.scheme.read(), issuer: node.issuer.read(),
                signature: node.signature.read(), data: node.data.read(), uri: node.uri.read(),
            });
            node.topic.write(0);
            node.scheme.write(0);
            node.issuer.write(zero());
            node.signature.write("");
            node.data.write("");
            node.uri.write("");
            true
        }

        fn get_claim(self: @ComponentState<TContractState>, claim_id: u256) -> (u256, u256, ContractAddress, ByteArray, ByteArray, ByteArray) {
            let n = self.Identity_claims.entry(claim_id);
            (n.topic.read(), n.scheme.read(), n.issuer.read(), n.signature.read(), n.data.read(), n.uri.read())
        }

        fn get_claim_ids_by_topic(self: @ComponentState<TContractState>, topic: u256) -> Array<u256> {
            let list = self.Identity_claims_by_topic.entry(topic);
            let mut out = array![];
            for i in 0..list.len() {
                out.append(list.at(i).read());
            }
            out
        }
    }

    // ------------------------------------------------------------------ internals

    #[generate_trait]
    pub impl InternalImpl<TContractState, +HasComponent<TContractState>> of InternalTrait<TContractState> {
        /// `__Identity_init` / constructor
        fn initializer(ref self: ComponentState<TContractState>, initial_management_key: ContractAddress, is_library: bool) {
            assert(initial_management_key != zero(), errors::ZERO_ADDRESS);
            assert(!self.Identity_initialized.read(), errors::ALREADY_INITIALIZED_ID);
            self.Identity_initialized.write(true);
            self.Identity_can_interact.write(!is_library);
            if !is_library {
                self._add_key(contract_key(initial_management_key), MANAGEMENT, 1);
            }
        }

        /// Constructor variant used by the IdFactory for `createIdentityWithManagementKeys`.
        fn initializer_with_keys(ref self: ComponentState<TContractState>, management_keys: Span<u256>) {
            assert(!self.Identity_initialized.read(), errors::ALREADY_INITIALIZED_ID);
            self.Identity_initialized.write(true);
            self.Identity_can_interact.write(true);
            for k in management_keys {
                self._add_key(*k, MANAGEMENT, 1);
            }
        }

        fn assert_can_interact(self: @ComponentState<TContractState>) {
            assert(self.Identity_can_interact.read(), errors::LIBRARY_FORBIDDEN);
        }

        fn assert_manager(self: @ComponentState<TContractState>) {
            let caller = get_caller_address();
            assert(caller == get_contract_address() || self._key_has_purpose(contract_key(caller), MANAGEMENT), errors::NOT_MANAGER);
        }

        fn assert_claim_key(self: @ComponentState<TContractState>) {
            let caller = get_caller_address();
            assert(caller == get_contract_address() || self._key_has_purpose(contract_key(caller), CLAIM), errors::NOT_CLAIM_KEY);
        }

        fn _add_key(ref self: ComponentState<TContractState>, key: u256, purpose: u256, key_type: u256) {
            let node = self.Identity_keys.entry(key);
            if node.key.read() == key && key != 0 {
                let purposes = node.purposes;
                for i in 0..purposes.len() {
                    assert(purposes.at(i).read() != purpose, errors::KEY_HAS_PURPOSE);
                }
                purposes.push(purpose);
            } else {
                node.key.write(key);
                // a key whose purposes were all removed may still have stale entries length 0
                node.purposes.push(purpose);
                node.key_type.write(key_type);
            }
            self.Identity_keys_by_purpose.entry(purpose).push(key);
            self.emit(KeyAdded { key, purpose, key_type });
        }

        fn _purposes(self: @ComponentState<TContractState>, key: u256) -> Array<u256> {
            let purposes = self.Identity_keys.entry(key).purposes;
            let mut out = array![];
            for i in 0..purposes.len() {
                out.append(purposes.at(i).read());
            }
            out
        }

        /// `keyHasPurpose`: a MANAGEMENT key satisfies every purpose.
        fn _key_has_purpose(self: @ComponentState<TContractState>, key: u256, purpose: u256) -> bool {
            let node = self.Identity_keys.entry(key);
            if node.key.read() == 0 || node.key.read() != key {
                return false;
            }
            let purposes = node.purposes;
            for i in 0..purposes.len() {
                let p = purposes.at(i).read();
                if p == MANAGEMENT || p == purpose {
                    return true;
                }
            }
            false
        }

        fn _approve(ref self: ComponentState<TContractState>, id: u256, approve: bool) -> bool {
            assert(id < self.Identity_execution_nonce.read(), errors::NO_SUCH_EXECUTION);
            let node = self.Identity_executions.entry(id);
            assert(!node.executed.read(), errors::ALREADY_EXECUTED);
            let to = node.to.read();
            let caller_key = contract_key(get_caller_address());
            if to == get_contract_address() {
                assert(self._key_has_purpose(caller_key, MANAGEMENT), errors::NO_MANAGEMENT_KEY);
            } else {
                assert(self._key_has_purpose(caller_key, ACTION), errors::NOT_ACTION_KEY);
            }
            self.emit(Approved { execution_id: id, approved: approve });
            if !approve {
                node.approved.write(false);
                return false;
            }
            node.approved.write(true);
            let selector = node.selector.read();
            let mut calldata: Array<felt252> = array![];
            for i in 0..node.calldata.len() {
                calldata.append(node.calldata.at(i).read());
            }
            match call_contract_syscall(to, selector, calldata.span()) {
                Result::Ok(_) => {
                    node.executed.write(true);
                    self.emit(Executed { execution_id: id, to, selector, calldata: calldata.span() });
                    true
                },
                Result::Err(_) => {
                    self.emit(ExecutionFailed { execution_id: id, to, selector, calldata: calldata.span() });
                    false
                },
            }
        }

        /// `getRecoveredAddress(sig, dataHash)`; zero address if the signature is malformed.
        fn _recovered_address(self: @ComponentState<TContractState>, sig: @ByteArray, data_hash: u256) -> EthAddress {
            match recover_signer(sig, data_hash) {
                Option::Some(a) => a,
                Option::None => 0_felt252.try_into().unwrap(),
            }
        }

        /// `Identity.isClaimValid`: the recovered signer must be a CLAIM key of this identity.
        fn _is_claim_valid_by_keys(self: @ComponentState<TContractState>, identity: ContractAddress, topic: u256, sig: @ByteArray, data: @ByteArray) -> bool {
            let prefixed = eth_signed_hash(claim_data_hash(identity, topic, data));
            match recover_signer(sig, prefixed) {
                Option::Some(signer) => self._key_has_purpose(eth_key(signer), CLAIM),
                Option::None => false,
            }
        }
    }
}

/// The per-topic loop of `IdentityRegistry.isVerified` / `Verifier.verify`: does `identity` hold a claim on
/// `topic` from one of `issuers` that the issuer currently considers valid? A reverting `isClaimValid`
/// counts as invalid (Solidity `try/catch`).
pub fn has_valid_claim(identity: starknet::ContractAddress, topic: u256, issuers: Span<starknet::ContractAddress>) -> bool {
    let holder = IERC735Dispatcher { contract_address: identity };
    for issuer in issuers {
        let (found_topic, _scheme, claim_issuer, sig, data, _uri) = holder.get_claim(claim_id(*issuer, topic));
        if found_topic == topic {
            let mut calldata: Array<felt252> = array![];
            identity.serialize(ref calldata);
            topic.serialize(ref calldata);
            sig.serialize(ref calldata);
            data.serialize(ref calldata);
            match starknet::syscalls::call_contract_syscall(claim_issuer, selector!("is_claim_valid"), calldata.span()) {
                Result::Ok(ret) => {
                    let mut r = ret;
                    let valid: bool = Serde::deserialize(ref r).unwrap_or(false);
                    if valid {
                        return true;
                    }
                },
                Result::Err(_) => {},
            }
        }
    }
    false
}
