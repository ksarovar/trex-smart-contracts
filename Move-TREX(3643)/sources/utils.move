/// Small helpers shared by several modules.
module trex::utils {
    use std::bcs;
    use std::string::{Self, String};

    const HEX: vector<u8> = b"0123456789abcdef";

    /// "0x" + 64 lowercase hex characters (Solidity `Strings.toHexString(address)` uses 40).
    public fun address_to_hex_string(a: address): String {
        let bytes = bcs::to_bytes(&a);
        let out = b"0x";
        bytes.for_each(|b| {
            out.push_back(HEX[((b >> 4) as u64)]);
            out.push_back(HEX[((b & 0x0f) as u64)]);
        });
        string::utf8(out)
    }

    public fun concat(a: String, b: String): String {
        let r = a;
        r.append(b);
        r
    }
}
