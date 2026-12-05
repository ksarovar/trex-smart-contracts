# Docs-TREX(3643): combined developer documentation

A [Docusaurus](https://docusaurus.io/) 3 site that documents the four ERC-3643 / T-REX implementations in this folder's
siblings in one place: `Solidity-TREX(3643)`, `Move-TREX(3643)`, `Cairo-TREX(3643)` and `Python-TREX(3643)`.

**Local only.** Nothing here is deployed or connected to a Git provider. `docs/reference/hosting.md` lists free hosting
options for later.

## Quick start

Requirements: Node.js ≥ 20 (built with 20.19.5).

```bash
cd "Docs-TREX(3643)"
npm install
npm start            # generate + dev server with live reload: http://localhost:3000
npm run build        # generate + static site in build/ (fails on any broken link)
npm run serve        # serve build/ on http://localhost:3000
npm run typecheck    # TypeScript check of the config and the landing page
```

## What is in the site

| Section | Content | Source |
|---|---|---|
| Learn | introduction, chain comparison, concepts (architecture, identity and claims, compliance, roles, token lifecycle, recovery, upgrades, factory) | written here (`docs/`) |
| Cookbook | task recipes with one tab per chain: onboard an investor, issue and transfer, freeze, recover, compliance modules, deploy, upgrade | written here (`docs/cookbook/*.mdx`) |
| Solidity / Move / Cairo / Python | each project's README, TypeScript integration and `Docs/` guides | **copied** by `scripts/generate.mjs` |
| API reference (per chain) | every public function, grouped the same way on every chain | **generated** from compiled artifacts and sources |
| Parity matrix | every Solidity function and its counterpart in Move, Cairo and Algorand Python | **generated** from the three `Docs/PARITY.md` |
| Revert messages | the shared T-REX messages and their constants per chain | **generated** from the ports' error constants |

The generated parts are rebuilt on every `npm start` / `npm run build`. Edit the sources in the projects, not the copies
in `docs/` (they are listed in `.gitignore`). `docs/reference/maintaining.md` explains what the generator reads.

## Layout

```
Docs-TREX(3643)/
├── docusaurus.config.ts      site config: CommonMark for .md, MDX for .mdx, Mermaid, offline search, broken links fail
├── sidebars.ts               one sidebar for Learn, one per chain (generated from the folders)
├── scripts/generate.mjs      copies the guides, generates the API reference, parity matrix and revert messages
├── docs/
│   ├── intro.md, choose-a-chain.md
│   ├── concepts/             written here
│   ├── cookbook/             written here (.mdx, tabs per chain)
│   ├── reference/            glossary, toolchain, hosting, maintaining (+ generated parity-matrix.md, errors.md)
│   └── solidity/ move/ cairo/ python/   generated: overview.md, integration.md, guides/, api/
├── src/pages/index.tsx       landing page
├── src/css/custom.css        theme colours
└── static/img/               logo, favicon
```

## Stack

Docusaurus 3.10.2 (classic preset), `@docusaurus/theme-mermaid`, `@easyops-cn/docusaurus-search-local` 0.55.3 (search
index built locally, no external service), React 19, TypeScript 5.9.
