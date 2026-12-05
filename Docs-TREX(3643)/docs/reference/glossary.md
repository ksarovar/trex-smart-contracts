---
title: Glossary
sidebar_position: 3
custom_edit_url: null
---

# Glossary

| Term | Meaning |
|---|---|
| **Agent** | an address appointed by the owner of the token (or of the identity registry) to operate it: mint, burn, freeze, pause, force transfers, recover wallets, register investors |
| **ARC-4 / ARC-56** | Algorand's ABI calling convention and its application-spec format (methods, state, structs, error messages by program counter) |
| **ARC-20 (Smart ASA)** | an Algorand Standard Asset controlled by an application: the app is manager, reserve, freeze and clawback, so only the app moves the asset |
| **ASA** | Algorand Standard Asset: a native token. Accounts must opt in before holding one |
| **AVM** | Algorand Virtual Machine, which runs TEAL programs |
| **Bare call / pad** | an Algorand application call with no method: the Python port accepts it from every contract so clients can add apps to a group to share resource references and opcode budget |
| **Claim** | a signed statement about an identity (topic, scheme, issuer, signature, data, uri), e.g. "KYC passed" |
| **Claim issuer** | an identity contract owned by a KYC provider whose CLAIM keys sign claims; it can revoke them |
| **Claim topic** | a number identifying a kind of claim; the ClaimTopicsRegistry lists the topics a token requires |
| **Class hash** | Starknet: the identifier of declared contract code; `replace_class` switches a contract to another class |
| **Compliance module** | a contract (Move: module) plugged into the ModularCompliance that approves or rejects transfers and tracks state |
| **CREATE2** | EVM opcode for deterministic contract addresses; the TREXFactory uses it with the suite's salt |
| **Dispatchable hooks** | Aptos Fungible Asset feature: the asset's own withdraw / deposit functions run on every transfer, including plain wallet transfers |
| **EIP-191** | the `"\x19Ethereum Signed Message:\n32"` prefix used when signing claim digests |
| **ERC-734 / ERC-735** | key management and claim holder standards implemented by ONCHAINID |
| **ERC-3643** | the T-REX permissioned-token standard: an ERC-20 whose transfers require verified identities and compliance |
| **Forced transfer** | an agent moving tokens without the holder's signature (court order, error correction) |
| **Fungible Asset (FA)** | Aptos' token standard: a `Metadata` object plus per-account stores |
| **Identity (ONCHAINID)** | an investor's on-chain identity contract holding keys and claims |
| **Identity Registry (IR)** | per token: answers whether a wallet is verified, and holds the links to its storage and claim registries |
| **Identity Registry Storage (IRS)** | wallet → (identity, country); can be shared by several tokens |
| **Implementation Authority (IA)** | the contract that names the current code version for a family of suite contracts |
| **Key purpose** | 1 MANAGEMENT, 2 ACTION, 3 CLAIM, 4 ENCRYPTION (ERC-734) |
| **Modular Compliance (MC)** | per token: the list of compliance modules, called on every transfer, mint and burn |
| **Opcode budget** | Algorand: each application call allows 700 opcodes; budgets of calls in one group are pooled |
| **Partial freeze** | locking part of a wallet's balance (`freezePartialTokens`) |
| **Preflight** | running a transaction without committing it (staticCall, simulation, fee estimation) to get its result or revert reason |
| **Program digest** | Algorand port: `sha512_256` over the page hashes of an approval program; the IA publishes one per contract kind |
| **Recovery** | moving an investor's tokens and registration from a lost wallet to a new one that is a MANAGEMENT key of the same identity |
| **Resource references** | Algorand: the accounts, apps, assets and boxes a transaction may touch (8 per transaction, shared across a group) |
| **Salt** | the string that makes a suite deployment unique (and its addresses deterministic where the chain allows) |
| **Suite** | the six contracts of one token: Token, IR, IRS, CTR, TIR, MC |
| **T-REX** | Token for Regulated EXchanges: Tokeny's implementation of ERC-3643 |
| **TEAL** | the AVM's assembly language; the Python port compiles Algorand Python to it |
| **Trusted Issuers Registry (TIR)** | per token: the claim issuers it trusts, and for which topics |
| **Verified** | a wallet that is registered and whose identity holds a valid claim from a trusted issuer for every required topic |
