//! Shared helpers: Ethereum-compatible keccak / ABI encoding / ECDSA recovery (ONCHAINID claims), ONCHAINID
//! key derivation, ByteArray hashing and hex formatting.

use core::integer::u128_byte_reverse;
use core::keccak::compute_keccak_byte_array;
use core::poseidon::poseidon_hash_span;
use starknet::eth_signature::public_key_point_to_eth_address;
use starknet::secp256_trait::{Signature, recover_public_key};
use starknet::secp256k1::Secp256k1Point;
use starknet::{ContractAddress, EthAddress};

/// keccak256 with the result in Ethereum (big-endian) byte order.
pub fn keccak_be(data: @ByteArray) -> u256 {
    let h = compute_keccak_byte_array(data);
    u256 { low: u128_byte_reverse(h.high), high: u128_byte_reverse(h.low) }
}

pub fn append_word(ref b: ByteArray, w: u256) {
    b.append_word(w.high.into(), 16);
    b.append_word(w.low.into(), 16);
}

pub fn address_to_u256(a: ContractAddress) -> u256 {
    let f: felt252 = a.into();
    f.into()
}

pub fn eth_to_u256(a: EthAddress) -> u256 {
    let f: felt252 = a.into();
    f.into()
}

/// One ABI parameter for `abi_encode`.
#[derive(Drop)]
pub enum AbiParam {
    /// static 32-byte value (address, uint256, bytes32, bool...)
    Word: u256,
    /// dynamic `bytes` / `string`
    Bytes: ByteArray,
    /// dynamic `bytes32[]` / `uint256[]`
    Words: Array<u256>,
}

fn padded_len(len: usize) -> usize {
    (len + 31) / 32 * 32
}

/// Solidity `abi.encode(...)` for static words, dynamic bytes/strings and dynamic word arrays.
pub fn abi_encode(params: @Array<AbiParam>) -> ByteArray {
    let mut head: ByteArray = "";
    let mut tail: ByteArray = "";
    let head_size: usize = params.len() * 32;
    for p in params.span() {
        match p {
            AbiParam::Word(w) => append_word(ref head, *w),
            AbiParam::Bytes(bytes) => {
                append_word(ref head, (head_size + tail.len()).into());
                append_word(ref tail, bytes.len().into());
                tail.append(bytes);
                let pad = padded_len(bytes.len()) - bytes.len();
                for _ in 0..pad {
                    tail.append_byte(0);
                }
            },
            AbiParam::Words(ws) => {
                append_word(ref head, (head_size + tail.len()).into());
                append_word(ref tail, ws.len().into());
                for w in ws.span() {
                    append_word(ref tail, *w);
                }
            },
        }
    }
    head.append(@tail);
    head
}

/// ONCHAINID key of an account / signer: `keccak256(abi.encode(address))`.
pub fn address_key(a: u256) -> u256 {
    let mut b: ByteArray = "";
    append_word(ref b, a);
    keccak_be(@b)
}

pub fn contract_key(a: ContractAddress) -> u256 {
    address_key(address_to_u256(a))
}

pub fn eth_key(a: EthAddress) -> u256 {
    address_key(eth_to_u256(a))
}

/// `toEthSignedMessageHash(hash)`: keccak256("\x19Ethereum Signed Message:\n32" || hash)
pub fn eth_signed_hash(h: u256) -> u256 {
    let mut b: ByteArray = "\x19Ethereum Signed Message:\n32";
    append_word(ref b, h);
    keccak_be(@b)
}

/// ONCHAINID claim data hash: `keccak256(abi.encode(identity, topic, data))`.
pub fn claim_data_hash(identity: ContractAddress, topic: u256, data: @ByteArray) -> u256 {
    let params = array![AbiParam::Word(address_to_u256(identity)), AbiParam::Word(topic), AbiParam::Bytes(data.clone())];
    keccak_be(@abi_encode(@params))
}

fn read_word(b: @ByteArray, start: usize) -> u256 {
    let mut acc: u256 = 0;
    for i in start..start + 32 {
        acc = acc * 256 + b[i].into();
    }
    acc
}

/// Recover the Ethereum address that produced a 65-byte (r, s, v) signature over `hash`.
pub fn recover_signer(sig: @ByteArray, hash: u256) -> Option<EthAddress> {
    if sig.len() != 65 {
        return Option::None;
    }
    let r = read_word(sig, 0);
    let s = read_word(sig, 32);
    let v: u8 = sig[64];
    let y_parity = if v == 27 || v == 0 {
        false
    } else if v == 28 || v == 1 {
        true
    } else {
        return Option::None;
    };
    match recover_public_key::<Secp256k1Point>(hash, Signature { r, s, y_parity }) {
        Option::Some(p) => Option::Some(public_key_point_to_eth_address(p)),
        Option::None => Option::None,
    }
}

/// Stable felt key for a ByteArray (salts, signatures).
pub fn hash_bytes(b: @ByteArray) -> felt252 {
    let mut out: Array<felt252> = array![];
    b.serialize(ref out);
    poseidon_hash_span(out.span())
}

/// "0x" + 64 lowercase hex characters (Solidity `Strings.toHexString(address)` uses 40).
pub fn felt_to_hex(value: felt252) -> ByteArray {
    let mut v: u256 = value.into();
    let mut digits: Array<u8> = array![];
    for _ in 0..64_u32 {
        let nibble: u8 = (v % 16).try_into().unwrap();
        digits.append(if nibble < 10 { 48 + nibble } else { 87 + nibble });
        v = v / 16;
    }
    let mut out: ByteArray = "0x";
    let mut i = digits.len();
    while i > 0 {
        i -= 1;
        out.append_byte(*digits.at(i));
    }
    out
}

pub fn zero() -> ContractAddress {
    0.try_into().unwrap()
}
