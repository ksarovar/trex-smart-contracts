/// Compliance context types shared by the engine, the token and every compliance module.
///
/// Kept separate from `modular_compliance` on purpose: during a wallet transfer the framework dispatches
/// into the token's hooks, and from that point the VM forbids re-entering ANY module already on the call
/// stack (even pure getters). Modules therefore read the context through this module, which is never on
/// the stack while they run.
module trex::compliance_ctx {
    const KIND_TRANSFER: u8 = 0;
    const KIND_MINT: u8 = 1;
    const KIND_BURN: u8 = 2;

    /// Everything a module may need about an operation. For `check` the balances / supply are the values
    /// BEFORE the operation; for the action hooks they are the values AFTER it (Solidity hooks run after
    /// balances are updated). `from` is @0x0 for a mint, `to` is @0x0 for a burn.
    struct TransferCtx has copy, drop, store {
        token: address,
        compliance: address,
        kind: u8,
        from: address,
        to: address,
        amount: u64,
        from_identity: address,
        to_identity: address,
        from_country: u16,
        to_country: u16,
        from_balance: u64,
        to_balance: u64,
        total_supply: u64,
        from_is_agent: bool,
    }

    struct BindCtx has copy, drop, store {
        compliance: address,
        token: address,
    }

    /// Witness proving a call comes from the compliance engine (replaces `onlyComplianceCall`).
    /// Cannot be copied or stored; only code of this package can create it.
    struct ComplianceCall has drop {
        compliance: address,
    }

    public fun new_transfer_ctx(
        token: address, compliance: address, kind: u8, from: address, to: address, amount: u64,
        from_identity: address, to_identity: address, from_country: u16, to_country: u16,
        from_balance: u64, to_balance: u64, total_supply: u64, from_is_agent: bool,
    ): TransferCtx {
        TransferCtx {
            token, compliance, kind, from, to, amount, from_identity, to_identity, from_country, to_country,
            from_balance, to_balance, total_supply, from_is_agent,
        }
    }

    public fun new_bind_ctx(compliance: address, token: address): BindCtx { BindCtx { compliance, token } }

    public(package) fun new_call(compliance: address): ComplianceCall { ComplianceCall { compliance } }

    public fun ctx_token(c: &TransferCtx): address { c.token }
    public fun ctx_compliance(c: &TransferCtx): address { c.compliance }
    public fun ctx_kind(c: &TransferCtx): u8 { c.kind }
    public fun ctx_from(c: &TransferCtx): address { c.from }
    public fun ctx_to(c: &TransferCtx): address { c.to }
    public fun ctx_amount(c: &TransferCtx): u64 { c.amount }
    public fun ctx_from_identity(c: &TransferCtx): address { c.from_identity }
    public fun ctx_to_identity(c: &TransferCtx): address { c.to_identity }
    public fun ctx_from_country(c: &TransferCtx): u16 { c.from_country }
    public fun ctx_to_country(c: &TransferCtx): u16 { c.to_country }
    public fun ctx_from_balance(c: &TransferCtx): u64 { c.from_balance }
    public fun ctx_to_balance(c: &TransferCtx): u64 { c.to_balance }
    public fun ctx_total_supply(c: &TransferCtx): u64 { c.total_supply }
    public fun ctx_from_is_agent(c: &TransferCtx): bool { c.from_is_agent }
    public fun bind_ctx_compliance(c: &BindCtx): address { c.compliance }
    public fun bind_ctx_token(c: &BindCtx): address { c.token }
    public fun call_compliance(c: &ComplianceCall): address { c.compliance }
    public fun kind_transfer(): u8 { KIND_TRANSFER }
    public fun kind_mint(): u8 { KIND_MINT }
    public fun kind_burn(): u8 { KIND_BURN }
}
