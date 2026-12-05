---
title: Hosting these docs
sidebar_position: 5
custom_edit_url: null
---

# Hosting these docs (free options)

The site is **local only**. It has not been deployed anywhere, and nothing in this folder connects to a hosting
service or a Git provider. `npm run build` writes a self-contained static site to `build/`, and `npm run serve` serves
it on `http://localhost:3000`.

If you later want a shared copy, every option below takes that `build/` folder **directly from your machine** with a
CLI or a drag-and-drop upload. None of them needs a GitHub repository.

## Before publishing anywhere

1. Set `url` (your final domain) and `baseUrl` (`/`, or `/docs-path/` for a sub-path) in `docusaurus.config.ts`, then
   rebuild.
2. Check that nothing private is in the projects' `Docs/` folders or READMEs: the build copies them. The repository's
   test data is dummy data, but your own notes may not be.
3. Decide who may read it. A public URL can be indexed by search engines. For private docs, use a host with access
   control (see the last column) or keep using `npm run serve` on an internal machine.

## Options

| Host | Free tier | Deploy without Git | Access control on the free tier |
|---|---|---|---|
| **Cloudflare Pages** | static sites, generous bandwidth | `npx wrangler pages deploy build --project-name trex-docs`, or upload the folder in the dashboard | yes: Cloudflare Access (Zero Trust) can restrict the site to named emails for small teams |
| **Netlify** | static sites with monthly usage limits | `npx netlify-cli deploy --dir=build --prod`, or drag the `build/` folder onto Netlify Drop | password protection is a paid feature |
| **Vercel** | Hobby plan (personal, **non-commercial** use only) | `npx vercel deploy build --prod` | limited on Hobby |
| **Surge** | free static publishing on `*.surge.sh` | `npx surge build trex-docs.surge.sh` | no (public) |
| **Firebase Hosting** | Spark plan | `firebase init hosting` (public dir `build`), then `firebase deploy` | no (public) |
| **Your own server** | free if you have one | copy `build/` to any static web server (nginx, Caddy, S3-compatible storage) | whatever the server provides |

GitHub Pages is the other common free option for Docusaurus, but it needs a GitHub repository, so it is not used here.

Free tiers and limits change. Check the provider's current terms before you rely on one, especially for commercial use.

## Example: Cloudflare Pages without Git

```bash
cd "Docs-TREX(3643)"
npm run build                                      # generates and builds; fails on broken links
npx wrangler login                                 # opens a browser once
npx wrangler pages deploy build --project-name trex-docs
```

Each run creates a new deployment from the local `build/` folder. To take the site down, delete the project in the
Cloudflare dashboard.

## Serving on an internal network instead

```bash
npm run build
npm run serve -- --host 0.0.0.0 --port 3000       # reachable by machines on your network
```
