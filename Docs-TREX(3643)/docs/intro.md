---
title: Introduction
slug: /
sidebar_position: 1
custom_edit_url: null
---

# T-REX developer documentation

These docs cover four implementations of **ERC-3643 (T-REX v4.1.3)**, the permissioned-token standard for securities
and other regulated assets, together with the **ONCHAINID v2.2.1** identity layer it depends on. All four live next
to this site in the same folder:

| Implementation | Folder | Language and chain | Start with |
|---|---|---|---|
| Solidity · EVM | `Solidity-TREX(3643)/` | the official contracts (vendored, verified unchanged) with a Hardhat 2 test-bed | [Overview](./solidity/overview.md) |
| Move · Aptos | `Move-TREX(3643)/` | Move 2 port on the Aptos Fungible Asset standard | [Overview](./move/overview.md) |
| Cairo · Starknet | `Cairo-TREX(3643)/` | Cairo 2 port with class-replacement upgrades | [Overview](./cairo/overview.md) |
| Python · Algorand | `Python-TREX(3643)/` | Algorand Python, compiled to TEAL, with the token as an ARC-20 Smart ASA | [Overview](./python/overview.md) |

Every port implements the same contracts and the same rules. A Solidity function either has a counterpart in each
port or a documented reason why it does not apply (see the [parity matrix](./reference/parity-matrix.md)). The
differences come from the chains: account and storage models, upgrade mechanisms, transaction limits and signature
schemes.

:::warning Not audited
None of the four implementations has been audited. Get an independent security review before deploying anything that
holds real value. Every key, name and reference in the examples and test suites is dummy data.
:::

## How these docs are organised

| Section | What it contains | Written |
|---|---|---|
| [Choose a chain](./choose-a-chain.md) | the four implementations side by side | by hand |
| Concepts | the T-REX model once, with a note for each chain where it differs | by hand |
| Cookbook | tasks (onboard an investor, issue, freeze, recover, deploy, upgrade) with one tab per chain | by hand |
| Per-chain sections (navbar) | the project's README, TypeScript integration and guides, plus a generated API reference | copied and generated from the projects |
| Reference | parity matrix, revert messages, glossary, toolchain versions, hosting | generated and by hand |

The per-chain guides are **copied from each project's `Docs/` folder** each time the site is built, and the API
reference is **generated from the compiled artifacts**. The site therefore stays in step with the code: to fix a
guide, edit the file in the project, not the copy here. See [Maintaining these docs](./reference/maintaining.md).

## The standard in one paragraph

An ERC-3643 token behaves like an ERC-20 token, except that **every transfer is checked**. The receiver must be
**verified**: registered in the token's Identity Registry with an ONCHAINID identity that holds valid claims (for
example KYC) from issuers the token trusts. The transfer must also pass the token's **compliance** rules (country
restrictions, holder limits, balance caps and so on). **Agents** appointed by the issuer can mint, burn, freeze
wallets or amounts, pause the token, force transfers and recover tokens from lost wallets. The
[architecture](./concepts/architecture.md) page shows how the contracts fit together.

## Running the docs locally

```bash
cd "Docs-TREX(3643)"
npm install          # once
npm start            # generate + dev server on http://localhost:3000 (live reload)
npm run build        # generate + static site in build/ (fails on any broken link)
npm run serve        # serve build/ on http://localhost:3000
```

The site has no remote dependencies at run time. Search is a local index built with the site.
