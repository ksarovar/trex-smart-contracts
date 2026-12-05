---
title: Maintaining these docs
sidebar_position: 6
custom_edit_url: null
---

# Maintaining these docs

## What is generated and from where

`npm start` and `npm run build` first run `scripts/generate.mjs` (Node, no dependencies). It rebuilds these pages
every time, so **do not edit them here**:

| Site pages | Source | How |
|---|---|---|
| `docs/<chain>/overview.md` | `<Project>/README.md` | copied; links rewritten to site pages |
| `docs/<chain>/integration.md` | `<Project>/integration/README.md` | copied; links rewritten |
| `docs/<chain>/guides/*.md` | `<Project>/Docs/*.md` | copied; links rewritten; `Docs/README.md` becomes the *Guides* index |
| `docs/solidity/api/*` | `Solidity-TREX(3643)/artifacts/build-info/*.json` | ABI + NatSpec (`See {IToken-x}` references are resolved to the interface's comment) |
| `docs/move/api/*` | `Move-TREX(3643)/sources/**/*.move` | `public`, `entry` and `#[view]` functions with their `///` comments (`#[test_only]` skipped) |
| `docs/cairo/api/*` | `Cairo-TREX(3643)/target/release/*.contract_class.json` + `src/**/*.cairo` | ABI per embedded interface + `///` comments on the interface traits |
| `docs/python/api/*` | `Python-TREX(3643)/artifacts/*.arc56.json` + `smart_contracts/**/*.py` | ARC-56 methods + class docstrings |
| `docs/reference/parity-matrix.md` | the three ports' `Docs/PARITY.md` | tables merged by Solidity file and function |
| `docs/reference/errors.md` | `Move-TREX(3643)/sources`, `Cairo-TREX(3643)/src/errors.cairo`, `Python-TREX(3643)/smart_contracts/common/errors.py` | constants merged by message |

A port function without its own comment is described with the NatSpec of the Solidity function it ports. The link
comes from the port's PARITY.md, and the text is marked *Solidity* on the page.

Links in the copied files are rewritten: a link to another project's README or guide becomes a link to the site's
page. A link to a source file (which has no page here) keeps its text and loses the link.

Everything else under `docs/` is written by hand: `intro.md`, `choose-a-chain.md`, `concepts/`, `cookbook/` and the
rest of `reference/`.

## Keeping it current

| You changed | Do |
|---|---|
| a project's README, integration README or `Docs/*.md` | rebuild the site (nothing else) |
| Solidity contracts | `npm run compile` in `Solidity-TREX(3643)`, then rebuild |
| Move sources | rebuild (sources are read directly) |
| Cairo contracts | `scarb build --release` in `Cairo-TREX(3643)` (the generator reads `target/release`), then rebuild |
| Algorand Python contracts | `python3 scripts/build.py` in `Python-TREX(3643)`, then rebuild |
| a port's PARITY.md | rebuild (the matrix and the API fallbacks follow) |
| a fact on a hand-written page (test counts, versions) | edit the page: these are not generated |

## Checks

- `npm run build` fails on any broken link, including the links rewritten in the copied guides (`onBrokenLinks` and
  `onBrokenMarkdownLinks` are set to `throw`). Broken anchors only warn.
- `npm run typecheck` type-checks the config and the landing page.
- The `.md` files are parsed as CommonMark and the `.mdx` files as MDX (`markdown.format: "detect"`). Write new pages
  as `.md` unless they need components such as tabs.

## Adding a page

Put a Markdown file in the right folder of `docs/` with `title` and `sidebar_position` front matter. The sidebars
(`sidebars.ts`) are generated from the folders. The cookbook pages use the shared tab group:

```mdx
import Tabs from "@theme/Tabs";
import TabItem from "@theme/TabItem";

<Tabs groupId="chain" queryString>
<TabItem value="solidity" label="Solidity">…</TabItem>
<TabItem value="move" label="Move">…</TabItem>
<TabItem value="cairo" label="Cairo">…</TabItem>
<TabItem value="python" label="Python">…</TabItem>
</Tabs>
```
