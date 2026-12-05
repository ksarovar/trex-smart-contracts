import type { Config } from "@docusaurus/types";
import type * as Preset from "@docusaurus/preset-classic";
import { themes as prismThemes } from "prism-react-renderer";

// Local-only developer documentation for the four ERC-3643 / T-REX implementations in this folder's siblings.
// `npm run generate` copies each project's guides and builds the API reference before `start` and `build`.
// Nothing here is deployed: see docs/reference/hosting.md for free hosting options if you ever want a public copy.

const config: Config = {
  title: "T-REX Developer Docs",
  tagline: "ERC-3643 permissioned tokens on Solidity, Move, Cairo and Python",
  favicon: "img/favicon.svg",

  url: "http://localhost",
  baseUrl: "/",

  onBrokenLinks: "throw",
  onBrokenAnchors: "warn",

  i18n: { defaultLocale: "en", locales: ["en"] },

  markdown: {
    // .md files are parsed as CommonMark (the projects' own guides), .mdx files as MDX (cookbook tabs)
    format: "detect",
    mermaid: true,
    hooks: { onBrokenMarkdownLinks: "throw" },
  },

  themes: [
    "@docusaurus/theme-mermaid",
    [
      "@easyops-cn/docusaurus-search-local",
      {
        hashed: true,
        indexBlog: false,
        indexPages: true,
        docsRouteBasePath: "/docs",
        language: ["en"],
        highlightSearchTermsOnTargetPage: true,
        explicitSearchResultPath: true,
        searchResultLimits: 10,
      },
    ],
  ],

  presets: [
    [
      "classic",
      {
        docs: { sidebarPath: "./sidebars.ts" },
        blog: false,
        theme: { customCss: "./src/css/custom.css" },
      } satisfies Preset.Options,
    ],
  ],

  themeConfig: {
    colorMode: { respectPrefersColorScheme: true },
    navbar: {
      title: "T-REX Docs",
      logo: { alt: "T-REX Developer Docs", src: "img/logo.svg" },
      items: [
        { type: "docSidebar", sidebarId: "learn", position: "left", label: "Learn" },
        { type: "docSidebar", sidebarId: "solidity", position: "left", label: "Solidity" },
        { type: "docSidebar", sidebarId: "move", position: "left", label: "Move" },
        { type: "docSidebar", sidebarId: "cairo", position: "left", label: "Cairo" },
        { type: "docSidebar", sidebarId: "python", position: "left", label: "Python" },
        { type: "doc", docId: "cookbook/overview", position: "right", label: "Cookbook" },
        { type: "doc", docId: "reference/parity-matrix", position: "right", label: "Parity matrix" },
      ],
    },
    footer: {
      style: "dark",
      links: [
        {
          title: "Learn",
          items: [
            { label: "Introduction", to: "/docs/" },
            { label: "Choose a chain", to: "/docs/choose-a-chain" },
            { label: "Architecture", to: "/docs/concepts/architecture" },
            { label: "Cookbook", to: "/docs/cookbook/overview" },
          ],
        },
        {
          title: "Implementations",
          items: [
            { label: "Solidity · EVM", to: "/docs/solidity" },
            { label: "Move · Aptos", to: "/docs/move" },
            { label: "Cairo · Starknet", to: "/docs/cairo" },
            { label: "Python · Algorand", to: "/docs/python" },
          ],
        },
        {
          title: "Reference",
          items: [
            { label: "Parity matrix", to: "/docs/reference/parity-matrix" },
            { label: "Revert messages", to: "/docs/reference/errors" },
            { label: "Glossary", to: "/docs/reference/glossary" },
            { label: "Toolchain versions", to: "/docs/reference/toolchain" },
          ],
        },
      ],
      copyright:
        "Ports of T-REX v4.1.3 (Tokeny) and ONCHAINID v2.2.1, GPL-3.0. Not audited. All test data is dummy data. Built with Docusaurus.",
    },
    prism: {
      theme: prismThemes.github,
      darkTheme: prismThemes.dracula,
      additionalLanguages: ["solidity", "bash", "toml", "diff"],
    },
    mermaid: { theme: { light: "neutral", dark: "dark" } },
    tableOfContents: { minHeadingLevel: 2, maxHeadingLevel: 3 },
  } satisfies Preset.ThemeConfig,
};

export default config;
