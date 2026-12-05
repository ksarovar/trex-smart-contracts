---
title: Roles and permissions
sidebar_position: 4
custom_edit_url: null
---

# Roles and permissions

T-REX has two administrative roles on each suite contract. The **owner** configures; **agents** operate. Investors
act only on their own balances and identities. The roles and their rights are the same on all four chains.

| Action | Owner | Agent | Investor | Anyone |
|---|:---:|:---:|:---:|:---:|
| set name, symbol, ONCHAINID, identity registry, compliance of the token | ✓ | | | |
| add / remove agents (token, identity registry) | ✓ | | | |
| pause / unpause the token | | ✓ | | |
| mint, burn (and their batch versions) | | ✓ | | |
| freeze a wallet, freeze / unfreeze an amount | | ✓ | | |
| forced transfer | | ✓ | | |
| recover tokens from a lost wallet | | ✓ | | |
| register, update, delete an investor in the identity registry | | ✓ (agent of the IR) | | |
| set required claim topics, trusted issuers | ✓ (of the CTR / TIR) | | | |
| add / remove / configure compliance modules | ✓ (of the compliance) | | | |
| transfer, approve, transferFrom | | | ✓ (own tokens, checked) | |
| manage keys and claims of an identity | | | ✓ (MANAGEMENT key) | |
| read anything | | | | ✓ |

Notes:

- **Agents of the token and of the identity registry are separate lists.** The factory sets both from
  `TokenDetails.tokenAgents` and `TokenDetails.irAgents`.
- The token is an agent of its own identity registry where it needs to be (recovery re-registers the new wallet).
- The identity registry storage is administered through the identity registries **bound** to it.
- Ownership is single-step (`transferOwnership`) like OpenZeppelin's `Ownable`. On public networks the deployment
  scripts of the Move, Cairo and Algorand projects require the final owner to be a **multisig** that is not the
  deployer. The Solidity production route hands ownership to the owner named in its config; make that a multisig too.

## How each chain identifies the caller

| | Solidity · EVM | Move · Aptos | Cairo · Starknet | Python · Algorand |
|---|---|---|---|---|
| caller | `msg.sender` | the `&signer` argument (first parameter of entry functions) | `get_caller_address()` (the account contract) | `Txn.sender`, or the calling app for app-to-app calls |
| owner check | `onlyOwner` | `roles::assert_owner` on the object | OpenZeppelin `OwnableComponent` | `Ownable` base (`common/roles.py`) |
| agent check | `onlyAgent` | `roles::assert_agent` | `AgentRoleComponent` | `AgentRole` base |
| revert text | `AgentRole: caller does not have the Agent role` | abort code of `roles` (same text in the source comment) | `'AgentRole: caller not Agent'` (31-character limit) | `AgentRole: caller does not have the Agent role` |

See the *Recovery and administration* guide of each project for the full matrices tested in the suites:
[Solidity](../solidity/guides/10-recovery-and-admin.md) · [Move](../move/guides/09-recovery-and-admin.md) ·
[Cairo](../cairo/guides/09-recovery-and-admin.md) · [Python](../python/guides/09-recovery-and-admin.md).
