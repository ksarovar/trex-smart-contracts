#!/usr/bin/env node
/**
 * Builds the generated parts of the docs from the four sibling projects. Node >= 20, no dependencies.
 *
 *   docs/<chain>/overview.md       <- <Project>/README.md
 *   docs/<chain>/integration.md    <- <Project>/integration/README.md
 *   docs/<chain>/guides/*.md       <- <Project>/Docs/*.md          (links rewritten to the site's pages)
 *   docs/<chain>/api/*.md          <- compiled artifacts / sources  (every public function, grouped by area)
 *   docs/reference/parity-matrix.md <- the three ports' Docs/PARITY.md tables, merged by Solidity function
 *   docs/reference/errors.md        <- the ports' revert-message constants, merged by message
 *
 * Sources per chain:
 *   Solidity  artifacts/build-info/*.json (ABI + NatSpec userdoc/devdoc from the compiler metadata)
 *   Move      sources/**\/*.move (public / entry / #[view] functions and their /// comments)
 *   Cairo     target/release/*.contract_class.json (ABI) + /// comments on the interface traits in src/
 *   Python    artifacts/*.arc56.json (ARC-56 app specs) + class docstrings in smart_contracts/
 * Port functions without their own comment show the NatSpec of the Solidity function they port (from PARITY.md).
 *
 *   node scripts/generate.mjs        (run automatically by `npm start` and `npm run build`)
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SITE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const REPO = path.resolve(SITE, "..");
const DOCS = path.join(SITE, "docs");

const CHAINS = {
  solidity: { folder: "Solidity-TREX(3643)", label: "Solidity · EVM", name: "Solidity" },
  move: { folder: "Move-TREX(3643)", label: "Move · Aptos", name: "Move" },
  cairo: { folder: "Cairo-TREX(3643)", label: "Cairo · Starknet", name: "Cairo" },
  python: { folder: "Python-TREX(3643)", label: "Python · Algorand", name: "Python (Algorand)" },
};
const PORTS = ["move", "cairo", "python"];

const GROUPS = [
  ["token", "Token and agent roles"],
  ["registries", "Identity registries"],
  ["compliance", "Modular compliance and modules"],
  ["legacy-compliance", "Legacy compliance"],
  ["factory-and-upgrades", "Factory, gateway and upgrades"],
  ["onchainid", "ONCHAINID identities and claims"],
  ["utilities", "Shared utilities"],
];

// ------------------------------------------------------------------ helpers

const read = (p) => fs.readFileSync(p, "utf8");
const write = (p, s) => {
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, s);
};
const posix = (p) => p.split(path.sep).join("/");
const repoRel = (p) => posix(path.relative(REPO, p));
const oneLine = (s) => String(s ?? "").replace(/\s+/g, " ").trim();
const escapeRe = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
const walk = (dir, ext) =>
  fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = path.join(dir, e.name);
    return e.isDirectory() ? walk(p, ext) : e.name.endsWith(ext) ? [p] : [];
  });

function frontMatter(obj) {
  const lines = Object.entries(obj).map(([k, v]) => `${k}: ${v === null ? "null" : typeof v === "string" ? JSON.stringify(v) : v}`);
  return `---\n${lines.join("\n")}\n---\n\n`;
}

/** Escape text for a CommonMark page: `<`/`>` outside code spans would become raw HTML; `|` breaks tables. */
function escText(s, { table = false } = {}) {
  return String(s ?? "")
    .split(/(`[^`]*`)/)
    .map((part, i) => {
      if (i % 2 === 1) return table ? part.replace(/\|/g, "\\|") : part;
      let t = part.replace(/</g, "&lt;").replace(/>/g, "&gt;");
      if (table) t = t.replace(/\|/g, "\\|");
      return t;
    })
    .join("");
}

const clip = (s, n = 600) => (s.length > n ? s.slice(0, n - 1).replace(/\s+\S*$/, "") + " …" : s);

// ------------------------------------------------------------------ 1. guides (copied, links rewritten)

/** Where a file of one of the projects lives on this site, or null when the site has no page for it. */
function sitePathFor(abs) {
  if (abs === path.join(REPO, "README.md")) return path.join(DOCS, "intro.md");
  for (const [key, c] of Object.entries(CHAINS)) {
    const root = path.join(REPO, c.folder);
    if (abs === root) return path.join(DOCS, key, "overview.md");
    if (!abs.startsWith(root + path.sep)) continue;
    const r = posix(path.relative(root, abs));
    if (r === "README.md") return path.join(DOCS, key, "overview.md");
    if (r === "integration/README.md") return path.join(DOCS, key, "integration.md");
    if (r === "Docs") return path.join(DOCS, key, "guides", "README.md");
    const m = /^Docs\/([^/]+\.md)$/.exec(r);
    if (m && fs.existsSync(abs)) return path.join(DOCS, key, "guides", m[1]);
    return null;
  }
  return null;
}

function mapLink(dest, src, out) {
  if (dest === "" || dest.startsWith("#") || /^[a-z][a-z0-9+.-]*:/i.test(dest)) return dest;
  const hashAt = dest.indexOf("#");
  const file = hashAt < 0 ? dest : dest.slice(0, hashAt);
  const hash = hashAt < 0 ? "" : dest.slice(hashAt);
  let decoded = file;
  try {
    decoded = decodeURI(file);
  } catch {
    /* keep as written */
  }
  const target = sitePathFor(path.resolve(path.dirname(src), decoded).replace(/[\\/]+$/, ""));
  if (!target) return null;
  let rel = posix(path.relative(path.dirname(out), target));
  if (!rel.startsWith(".")) rel = "./" + rel;
  return rel + hash;
}

/** Rewrite inline links on one line. Handles `<dest>` and destinations with balanced parentheses. */
function rewriteLine(line, src, out, stats) {
  let res = "";
  let i = 0;
  while (i < line.length) {
    const j = line.indexOf("](", i);
    if (j < 0) {
      res += line.slice(i);
      break;
    }
    let start = -1;
    for (let k = j - 1, depth = 0; k >= i; k--) {
      if (line[k] === "]") depth++;
      else if (line[k] === "[") {
        if (depth === 0) {
          start = k;
          break;
        }
        depth--;
      }
    }
    let p = j + 2;
    let dest;
    if (line[p] === "<") {
      const q = line.indexOf(">", p);
      if (q < 0) {
        res += line.slice(i, j + 2);
        i = j + 2;
        continue;
      }
      dest = line.slice(p + 1, q);
      p = q + 1;
    } else {
      let q = p;
      for (let d = 0; q < line.length; q++) {
        const ch = line[q];
        if (ch === "(") d++;
        else if (ch === ")") {
          if (d === 0) break;
          d--;
        } else if (ch === " ") break;
      }
      dest = line.slice(p, q);
      p = q;
    }
    const title = /^\s+("[^"]*"|'[^']*')/.exec(line.slice(p));
    if (title) p += title[0].length;
    if (start < 0 || line[p] !== ")") {
      res += line.slice(i, j + 2);
      i = j + 2;
      continue;
    }
    const isImage = start > 0 && line[start - 1] === "!";
    const text = line.slice(start + 1, j);
    const mapped = isImage ? dest : mapLink(dest, src, out);
    res += line.slice(i, start);
    if (mapped === null) {
      res += text; // no page for it on this site (source file, folder): keep the text, drop the link
      stats.unlinked++;
    } else {
      const d = /[\s()]/.test(mapped) ? `<${mapped}>` : mapped;
      res += `[${text}](${d}${title ? title[0] : ""})`;
      if (mapped !== dest) stats.rewritten++;
    }
    i = p + 1;
  }
  return res;
}

function rewriteLinks(text, src, out, stats) {
  let fence = null;
  return text
    .split("\n")
    .map((line) => {
      const f = /^\s*(```+|~~~+)/.exec(line);
      if (f) {
        if (!fence) fence = f[1][0];
        else if (f[1][0] === fence) fence = null;
        return line;
      }
      return fence ? line : rewriteLine(line, src, out, stats);
    })
    .join("\n");
}

function copyDoc(src, out, meta, stats) {
  let text = read(src);
  if (text.startsWith("---\n")) throw new Error(`${src}: unexpected front matter`);
  text = rewriteLinks(text, src, out, stats);
  const footer = `\n\n---\n\n<small>Source: <code>${repoRel(src)}</code>. Copied by <code>npm run generate</code>: edit the source file, not this page.</small>\n`;
  write(out, frontMatter({ ...meta, custom_edit_url: null }) + text.trimEnd() + footer);
  stats.pages++;
}

function syncChain(key, stats) {
  const root = path.join(REPO, CHAINS[key].folder);
  const out = path.join(DOCS, key);
  for (const p of ["guides", "api", "overview.md", "integration.md"]) fs.rmSync(path.join(out, p), { recursive: true, force: true });
  copyDoc(path.join(root, "README.md"), path.join(out, "overview.md"), { sidebar_label: "Overview", sidebar_position: 1, slug: `/${key}` }, stats);
  copyDoc(path.join(root, "integration", "README.md"), path.join(out, "integration.md"), { sidebar_label: "TypeScript integration", sidebar_position: 2 }, stats);
  write(path.join(out, "guides", "_category_.json"), JSON.stringify({ label: "Guides", position: 3, collapsed: false }, null, 2) + "\n");
  for (const f of fs.readdirSync(path.join(root, "Docs")).filter((f) => f.endsWith(".md")).sort()) {
    const meta = f === "PARITY.md" ? { sidebar_label: "Parity with Solidity", sidebar_position: 99 } : {};
    copyDoc(path.join(root, "Docs", f), path.join(out, "guides", f), meta, stats);
  }
}

// ------------------------------------------------------------------ 2. PARITY.md tables

function splitRow(line) {
  return line
    .trim()
    .replace(/^\|/, "")
    .replace(/\|$/, "")
    .replace(/\\\|/g, "\u0000")
    .split("|")
    .map((c) => c.replace(/\u0000/g, "\\|").trim());
}

function parseParity(key) {
  const text = read(path.join(REPO, CHAINS[key].folder, "Docs", "PARITY.md"));
  const totals = oneLine((/\*\*Totals:\*\*\s*(.+)/.exec(text) ?? [])[1] ?? "").replace(/\*\*/g, "");
  const sections = [];
  let cur = null;
  let header = null;
  let prevTable = false;
  for (const raw of text.split("\n")) {
    const line = raw.trim();
    const h = /^##\s+`([^`]+\.sol)`\s*(?:→\s*(.*))?$/.exec(line);
    if (h) {
      cur = { path: h[1], target: (h[2] ?? "").trim(), notes: [], rows: [] };
      sections.push(cur);
      prevTable = false;
      continue;
    }
    if (/^#{1,6}\s/.test(line)) {
      cur = null;
      prevTable = false;
      continue;
    }
    if (!cur) continue;
    if (line.startsWith("|")) {
      const cells = splitRow(line);
      if (!prevTable) header = cells;
      else if (!/^:?-+:?$/.test(cells[0]) && /^solidity$/i.test(header[0])) {
        cur.rows.push({ sol: cells[0].replace(/`/g, ""), port: cells[1] ?? "", status: cells[2] ?? "", note: cells[3] ?? "" });
      }
      prevTable = true;
      continue;
    }
    prevTable = false;
    const note = /^_(.+)_$/.exec(line);
    if (note) cur.notes.push(note[1]);
  }
  return { totals, sections };
}

/** port function -> the Solidity function it ports, preferring the PARITY section that names the container. */
function parityLookup(parity) {
  const idx = [];
  for (const s of parity.sections) {
    const solContract = path.basename(s.path, ".sol");
    for (const r of s.rows) {
      const names = [...r.port.matchAll(/`([^`]+)`/g)].map((m) => m[1].replace(/\(.*$/, "").split(/::|\./).pop().trim());
      if (names.length) idx.push({ names: new Set(names), target: s.target, solContract, solFn: r.sol });
    }
  }
  return (container, fn) => {
    const hits = idx.filter((e) => e.names.has(fn));
    if (!hits.length) return null;
    const re = new RegExp(`\\b${escapeRe(container)}\\b`);
    return hits.find((e) => re.test(e.target)) ?? hits[0];
  };
}

// ------------------------------------------------------------------ 3. Solidity (ABI + NatSpec)

function loadSolidity() {
  const root = path.join(REPO, CHAINS.solidity.folder);
  const dir = path.join(root, "artifacts", "build-info");
  let output = null;
  for (const f of fs.readdirSync(dir).filter((f) => f.endsWith(".json"))) {
    const j = JSON.parse(read(path.join(dir, f)));
    if (j.output?.contracts?.["contracts/erc3643/token/Token.sol"]) output = j.output;
  }
  if (!output) throw new Error("Solidity build-info not found: run `npm run compile` in Solidity-TREX(3643)");
  const all = {};
  for (const [source, cs] of Object.entries(output.contracts)) {
    for (const [name, c] of Object.entries(cs)) {
      const meta = JSON.parse(c.metadata || "{}").output ?? {};
      const entry = {
        name,
        source,
        abi: c.abi ?? [],
        userdoc: meta.userdoc ?? {},
        devdoc: meta.devdoc ?? {},
        deployable: (c.evm?.bytecode?.object ?? "").length > 0,
      };
      if (!all[name] || source.startsWith("contracts/")) all[name] = entry;
    }
  }
  return all;
}

function makeNatspec(all) {
  const docOf = (c, fn, depth = 0) => {
    if (!c) return null;
    const methods = { ...(c.devdoc.methods ?? {}), ...(c.userdoc.methods ?? {}) };
    const sig = Object.keys(methods).find((s) => s === fn || s.startsWith(fn + "("));
    if (!sig) return null;
    const notice = c.userdoc.methods?.[sig]?.notice ?? "";
    const details = c.devdoc.methods?.[sig]?.details ?? "";
    const see = /^See \{(\w+)-(\w+)\}\.?$/.exec(details.trim());
    if (see && depth < 3) {
      const r = docOf(all[see[1]], see[2], depth + 1);
      if (r) return r;
    }
    // T-REX NatSpec puts each sentence on its own comment line, which the compiler joins with a double space
    // (a line break before a capitalised word); other double spaces are wrapped lines
    const sentences = (t) => oneLine(String(t).replace(/([^\s.!?:;,])(?:[ \t]*\n\s*| {2,})(?=[A-Z])/g, "$1. "));
    const parts = [notice, see ? "" : details].map(sentences).filter(Boolean);
    return parts.map((t, i) => (i < parts.length - 1 && !/[.!?:]$/.test(t) ? t + "." : t)).join(" ") || null;
  };
  const fallbacks = ["IProxy", "IModule", "ICompliance", "IIdentity", "IERC734", "IERC735", "IERC20"];
  return (contract, fn) => {
    for (const cn of [contract, "I" + contract, ...fallbacks]) {
      const r = docOf(all[cn], fn);
      if (r) return r;
    }
    return null;
  };
}

function solidityGroup(src) {
  if (src.startsWith("contracts/onchainid/")) return "onchainid";
  if (/\/token\/|\/roles\//.test(src)) return "token";
  if (/\/registry\//.test(src)) return "registries";
  if (/compliance\/legacy\//.test(src)) return "legacy-compliance";
  if (/compliance\/modular\/|^contracts\/modules\//.test(src)) return "compliance";
  if (/\/factory\/|\/proxy\//.test(src)) return "factory-and-upgrades";
  return "utilities";
}

function solidityContainers(all, natspec) {
  const EXCLUDE = /(^|\/)(_testContracts|test)\/|onchainid\/Test\.sol$|\/interface\/|\/storage\/|(TokenStorage|MCStorage|Roles|Structs)\.sol$/;
  // structs: show the struct name (from internalType) instead of the bare ABI `tuple`
  const typeOf = (p) => (p.type.startsWith("tuple") && p.internalType ? p.internalType.replace(/^struct\s+/, "").split(".").pop() : p.type);
  const param = (p) => [typeOf(p), p.name].filter(Boolean).join(" ");
  const out = [];
  for (const c of Object.values(all)) {
    if (!c.source.startsWith("contracts/") || EXCLUDE.test(c.source)) continue;
    if (/^I[A-Z]/.test(c.name) && !c.deployable) continue; // interfaces
    const fns = c.abi.filter((e) => e.type === "function");
    if (!fns.length) continue;
    out.push({
      name: c.name,
      group: solidityGroup(c.source),
      source: `${CHAINS.solidity.folder}/${c.source}`,
      kindLabel: c.deployable ? "contract" : "abstract contract",
      doc: oneLine(c.userdoc.notice ?? c.devdoc.title ?? c.devdoc.details ?? ""),
      functions: fns.map((f) => ({
        name: f.name,
        sig: `(${f.inputs.map(param).join(", ")})${f.outputs.length ? " → " + f.outputs.map(param).join(", ") : ""}`,
        kind: { view: "view", pure: "pure", payable: "payable" }[f.stateMutability] ?? "write",
        doc: natspec(c.name, f.name) ?? "",
      })),
    });
  }
  return out;
}

// ------------------------------------------------------------------ 4. Move (sources)

function moveGroup(rel) {
  if (rel.startsWith("token/") || rel === "roles.move") return "token";
  if (rel.startsWith("registry/")) return "registries";
  if (rel.startsWith("compliance/")) return "compliance";
  if (rel.startsWith("factory/")) return "factory-and-upgrades";
  if (rel.startsWith("onchainid/")) return "onchainid";
  return "utilities";
}

function moveContainers() {
  const root = path.join(REPO, CHAINS.move.folder, "sources");
  const out = [];
  for (const file of walk(root, ".move").sort()) {
    const lines = read(file).split("\n");
    let module = null;
    let moduleDoc = "";
    let docs = [];
    let attrs = [];
    const functions = [];
    for (let i = 0; i < lines.length; i++) {
      const t = lines[i].trim();
      const mod = /^module\s+[\w:]+::(\w+)\s*\{/.exec(t);
      if (mod) {
        module = mod[1];
        moduleDoc = docs.join("\n");
        docs = [];
        attrs = [];
        continue;
      }
      if (t.startsWith("///")) {
        docs.push(t.replace(/^\/\/\/\s?/, ""));
        continue;
      }
      if (t.startsWith("#[")) {
        attrs.push(t);
        continue;
      }
      const fn = /^(?:(public(?:\(\w+\))?|package|friend)\s+)?(entry\s+)?(?:inline\s+)?(?:native\s+)?fun\s+(\w+)/.exec(t);
      if (fn) {
        const visible = fn[1] === "public" || Boolean(fn[2]);
        const testOnly = attrs.some((a) => /test/.test(a));
        if (visible && !testOnly) {
          let decl = "";
          for (let k = i, depth = 0, done = false; k < lines.length && !done; k++) {
            const l = k === i ? lines[k].slice(lines[k].indexOf("fun ") + 4 + fn[3].length) : lines[k];
            for (const ch of l) {
              if (ch === "(" || ch === "<") depth++;
              else if (ch === ")" || ch === ">") depth--;
              else if ((ch === "{" || ch === ";") && depth <= 0) {
                done = true;
                break;
              }
              decl += ch;
            }
            decl += " ";
          }
          const sig = oneLine(decl)
            .replace(/\s+acquires\s+[\w\s,:]+$/, "")
            .replace(/,\s*\)/g, ")")
            .replace(/\(\s+/g, "(")
            .replace(/\)\s*:\s*/, ") → ");
          functions.push({
            name: fn[3],
            sig,
            kind: attrs.some((a) => a.includes("view")) ? "view" : fn[2] ? "entry" : "public",
            doc: oneLine(docs.join(" ")),
          });
        }
      }
      docs = [];
      attrs = [];
    }
    if (module && functions.length) {
      const rel = posix(path.relative(root, file));
      out.push({ name: module, group: moveGroup(rel), source: repoRel(file), kindLabel: "module", doc: moduleDoc, functions });
    }
  }
  return out;
}

// ------------------------------------------------------------------ 5. Cairo (contract-class ABI + trait comments)

function cairoGroup(rel) {
  if (rel.startsWith("token/") || rel === "components/agent_role.cairo") return "token";
  if (rel.startsWith("registry/")) return "registries";
  if (rel.startsWith("compliance/modular/")) return "compliance";
  if (rel.startsWith("compliance/legacy/")) return "legacy-compliance";
  if (/^(factory|proxy)\//.test(rel) || rel === "components/authority.cairo") return "factory-and-upgrades";
  if (rel.startsWith("onchainid/")) return "onchainid";
  return "utilities";
}

const cairoType = (t) =>
  t
    .replace(/(?:\w+::)+(\w+)/g, "$1")
    .replace(/::</g, "<");

function cairoContainers() {
  const root = path.join(REPO, CHAINS.cairo.folder);
  const src = path.join(root, "src");
  const traitDocs = {};
  const contracts = {};
  for (const file of walk(src, ".cairo")) {
    const lines = read(file).split("\n");
    let trait = null;
    let docs = [];
    let sawContractAttr = false;
    for (const raw of lines) {
      const t = raw.trim();
      let m;
      if ((m = /^(?:pub\s+)?trait\s+(\w+)/.exec(t))) {
        trait = m[1];
        docs = [];
      } else if (t.startsWith("///")) {
        docs.push(t.replace(/^\/\/\/\s?/, ""));
        continue;
      } else if (t.startsWith("#[")) {
        if (t.includes("starknet::contract")) sawContractAttr = true;
        continue;
      } else if (trait && (m = /^fn\s+(\w+)/.exec(t))) {
        if (docs.length) traitDocs[`${trait}::${m[1]}`] = oneLine(docs.join(" "));
      } else if (sawContractAttr && (m = /^(?:pub\s+)?mod\s+(\w+)\s*\{/.exec(t))) {
        contracts[m[1]] = { file, doc: docs.join("\n") };
        sawContractAttr = false;
      }
      if (raw.startsWith("}")) trait = null;
      docs = [];
    }
  }
  const dir = path.join(root, "target", "release");
  if (!fs.existsSync(dir)) throw new Error("Cairo contract classes not found: run `scarb build --release` in Cairo-TREX(3643)");
  const out = [];
  for (const f of fs.readdirSync(dir).filter((f) => f.endsWith(".contract_class.json") && !f.includes(".compiled_")).sort()) {
    const name = f.replace(/^trex_/, "").replace(/\.contract_class\.json$/, "");
    if (/Probe|Mock/.test(name)) continue;
    const abi = JSON.parse(read(path.join(dir, f))).abi;
    const ifaces = Object.fromEntries(abi.filter((e) => e.type === "interface").map((e) => [e.name, e]));
    const functions = [];
    const used = [];
    const ctor = abi.find((e) => e.type === "constructor");
    if (ctor) functions.push({ name: "constructor", sig: `(${ctor.inputs.map((i) => `${i.name}: ${cairoType(i.type)}`).join(", ")})`, kind: "constructor", doc: "" });
    for (const impl of abi.filter((e) => e.type === "impl")) {
      const iface = ifaces[impl.interface_name];
      if (!iface) continue;
      const short = iface.name.split("::").pop();
      used.push(short);
      for (const it of iface.items.filter((x) => x.type === "function")) {
        const outs = it.outputs.map((o) => cairoType(o.type)).join(", ");
        functions.push({
          name: it.name,
          sig: `(${it.inputs.map((i) => `${i.name}: ${cairoType(i.type)}`).join(", ")})${outs ? " → " + outs : ""}`,
          kind: it.state_mutability === "view" ? "view" : "external",
          doc: traitDocs[`${short}::${it.name}`] ?? "",
        });
      }
    }
    const info = contracts[name];
    const rel = info ? posix(path.relative(src, info.file)) : "";
    out.push({
      name,
      group: cairoGroup(rel),
      source: info ? repoRel(info.file) : `${CHAINS.cairo.folder}/src`,
      kindLabel: "contract",
      doc: info?.doc ?? "",
      extra: used.length ? `Interfaces: ${used.map((u) => "`" + u + "`").join(", ")}` : "",
      functions,
    });
  }
  return out;
}

// ------------------------------------------------------------------ 6. Python / Algorand (ARC-56)

function pythonGroup(rel) {
  if (rel.startsWith("token/")) return "token";
  if (rel.startsWith("registry/")) return "registries";
  if (rel.startsWith("compliance/modular/")) return "compliance";
  if (rel.startsWith("compliance/legacy/")) return "legacy-compliance";
  if (/^(proxy|factory)\//.test(rel)) return "factory-and-upgrades";
  if (rel.startsWith("onchainid/")) return "onchainid";
  return "utilities";
}

function pythonContainers() {
  const root = path.join(REPO, CHAINS.python.folder);
  const src = path.join(root, "smart_contracts");
  const classes = {};
  for (const file of walk(src, ".py")) {
    for (const m of read(file).matchAll(/^class\s+(\w+)\(([^)]*)\)[^:\n]*:\s*\n(?:[ \t]+"""([\s\S]*?)""")?/gm)) {
      classes[m[1]] = { file, doc: m[3] ? m[3].split(/\n\s*\n/)[0].split("\n").map((l) => l.trim()).join("\n") : "" };
    }
  }
  const dir = path.join(root, "artifacts");
  const out = [];
  for (const f of fs.readdirSync(dir).filter((f) => f.endsWith(".arc56.json")).sort()) {
    const spec = JSON.parse(read(path.join(dir, f)));
    if (/Probe|Mock/.test(spec.name)) continue;
    const typeOf = (x) => x.struct ?? x.type;
    const functions = spec.methods.map((m) => {
      const onCall = m.actions?.call ?? [];
      const kind = m.actions?.create?.length && !onCall.length ? "create" : onCall.some((a) => a !== "NoOp") ? onCall.join("/") : m.readonly ? "readonly" : "call";
      const ret = typeOf(m.returns);
      return {
        name: m.name,
        sig: `(${m.args.map((a) => `${a.name}: ${typeOf(a)}`).join(", ")})${ret && ret !== "void" ? " → " + ret : ""}`,
        kind,
        doc: oneLine(m.desc ?? ""),
      };
    });
    const bare = [...(spec.bareActions?.create ?? []).map((a) => `create ${a}`), ...(spec.bareActions?.call ?? [])];
    const info = classes[spec.name];
    out.push({
      name: spec.name,
      group: info ? pythonGroup(posix(path.relative(src, info.file))) : "utilities",
      source: info ? repoRel(info.file) : `${CHAINS.python.folder}/smart_contracts`,
      kindLabel: "application",
      doc: info?.doc ?? "",
      extra: bare.length ? `Bare calls: ${bare.map((b) => "`" + b + "`").join(", ")} (padding calls that carry extra references and opcode budget)` : "",
      functions,
    });
  }
  return out;
}

// ------------------------------------------------------------------ 7. API pages

const SOURCES_NOTE = {
  solidity: "the Solidity compiler's ABI and NatSpec (`artifacts/build-info`)",
  move: "the Move sources (`sources/**/*.move`): public, entry and `#[view]` functions",
  cairo: "the compiled contract classes (`target/release/*.contract_class.json`) and the interface traits in `src/`",
  python: "the ARC-56 app specs (`artifacts/*.arc56.json`) compiled from `smart_contracts/`",
};
const KINDS = {
  solidity: "`view` / `pure` read state only; `write` sends a transaction.",
  move: "`entry` functions are called in transactions, `#[view]` functions through the view API, `public` functions from other Move code.",
  cairo: "`view` functions are called without a transaction; `external` functions are invoked by an account.",
  python: "`readonly` methods are read by simulating; `call` methods are sent in an application call; `create` methods create the application.",
};

function writeApi(key, containers, lookup, natspec) {
  const dir = path.join(DOCS, key, "api");
  write(path.join(dir, "_category_.json"), JSON.stringify({ label: "API reference", position: 4 }, null, 2) + "\n");
  let documented = 0;
  let fromSolidity = 0;
  let total = 0;
  const summary = [];
  GROUPS.forEach(([group, title], gi) => {
    const items = containers.filter((c) => c.group === group).sort((a, b) => a.name.localeCompare(b.name));
    if (!items.length) return;
    let body = "";
    let count = 0;
    for (const c of items) {
      body += `## ${c.name}\n\n**Source:** \`${c.source}\` · ${c.kindLabel}\n\n`;
      if (c.doc) body += escText(c.doc) + "\n\n";
      if (c.extra) body += c.extra + "\n\n";
      for (const f of c.functions) {
        count++;
        let desc = escText(f.doc);
        if (f.doc) documented++;
        const map = lookup?.(c.name, f.name);
        if (map) {
          const ref = `\`${map.solContract}.${map.solFn}\``;
          if (!f.doc) {
            const ns = natspec(map.solContract, map.solFn);
            desc = ns ? `*Solidity ${ref}:* ${escText(clip(ns))}` : `Ports Solidity ${ref}.`;
            fromSolidity++;
          } else desc += ` *(Solidity ${ref})*`;
        }
        body += `- \`${f.name}\` \`${f.sig}\` · *${f.kind}*${desc ? " — " + desc : ""}\n`;
      }
      body += "\n";
    }
    total += count;
    summary.push({ group, title, contracts: items.map((c) => c.name), count });
    const head = frontMatter({ title, sidebar_position: gi + 1, custom_edit_url: null });
    const intro = `Generated from ${SOURCES_NOTE[key]} by \`npm run generate\`. ${items.length} ${items.length === 1 ? items[0].kindLabel : items[0].kindLabel + "s"} · ${count} functions. ${KINDS[key]}\n\n`;
    write(path.join(dir, `${group}.md`), head + intro + body);
  });
  const rows = summary.map((s) => `| [${s.title}](./${s.group}.md) | ${s.contracts.map((c) => "`" + c + "`").join(", ")} | ${s.count} |`).join("\n");
  const note = key === "solidity" ? "Descriptions are the NatSpec comments of the official contracts." : "Descriptions come from the port's own comments; a function without one shows the NatSpec of the Solidity function it ports (from the port's PARITY.md), marked *Solidity*.";
  write(
    path.join(dir, "index.md"),
    frontMatter({ title: `${CHAINS[key].name} API reference`, sidebar_label: "API reference", custom_edit_url: null }) +
      `Every public function of the ${CHAINS[key].label} implementation, generated from ${SOURCES_NOTE[key]}. ${note}\n\n` +
      `The areas are the same on every chain, so the same page of another chain's reference covers the same contracts.\n\n` +
      `| Area | ${key === "move" ? "Modules" : key === "python" ? "Applications" : "Contracts"} | Functions |\n|---|---|---|\n${rows}\n| **Total** | | **${total}** |\n`,
  );
  return { total, documented, fromSolidity };
}

// ------------------------------------------------------------------ 8. parity matrix

function writeParityMatrix(parity) {
  const order = [];
  const byPath = new Map();
  for (const key of ["python", "cairo", "move"]) {
    for (const s of parity[key].sections) {
      if (!byPath.has(s.path)) {
        byPath.set(s.path, {});
        order.push(s.path);
      }
      byPath.get(s.path)[key] = s;
    }
  }
  const cellOf = (r) => escText(oneLine(`${r.status} ${r.port}`), { table: true }) || "—";
  let body = "";
  let rowsTotal = 0;
  for (const p of order) {
    const secs = byPath.get(p);
    body += `## \`${p}\`\n\n`;
    const targets = PORTS.map((k) => (secs[k] ? `${CHAINS[k].name}: ${secs[k].target ? escText(secs[k].target) : "—"}` : `${CHAINS[k].name}: not listed`));
    body += targets.join(" · ") + "\n\n";
    for (const k of PORTS) for (const n of secs[k]?.notes ?? []) body += `> **${CHAINS[k].name}:** ${escText(n)}\n>\n`;
    if (PORTS.some((k) => secs[k]?.notes.length)) body = body.replace(/>\n$/, "") + "\n";
    const keys = [];
    const rows = {};
    for (const k of ["python", "cairo", "move"]) {
      const seen = {};
      for (const r of secs[k]?.rows ?? []) {
        const n = (seen[r.sol] = (seen[r.sol] ?? 0) + 1);
        const id = `${r.sol}#${n}`;
        if (!rows[id]) {
          rows[id] = {};
          keys.push(id);
        }
        rows[id][k] = r;
      }
    }
    if (!keys.length) continue;
    body += `| Solidity | Move | Cairo | Python (Algorand) |\n|---|---|---|---|\n`;
    for (const id of keys) {
      const r = rows[id];
      const sol = id.replace(/#\d+$/, "");
      body += `| \`${sol}\` | ${PORTS.map((k) => (r[k] ? cellOf(r[k]) : secs[k] ? "—" : "·")).join(" | ")} |\n`;
      rowsTotal++;
    }
    body += "\n";
  }
  const totals = PORTS.map((k) => `| ${CHAINS[k].label} | ${escText(parity[k].totals, { table: true })} | [${CHAINS[k].name} parity guide](../${k}/guides/PARITY.md) |`).join("\n");
  const page =
    frontMatter({ title: "Parity matrix", description: "Every Solidity function of T-REX v4.1.3 and ONCHAINID v2.2.1 and where it lives in Move, Cairo and Algorand Python", sidebar_position: 1, custom_edit_url: null }) +
    `Every public function of every non-interface Solidity contract in \`Solidity-TREX(3643)/contracts\`, and the function that implements it in each port. Generated by \`npm run generate\` from the three ports' \`Docs/PARITY.md\` files, merged by Solidity file and function.\n\n` +
    `**Legend:** ✅ same function (snake_case name) · 🔁 adapted: other name or signature, see the port's PARITY guide for the reason · ⛔ not applicable on that chain · — not mapped in that section · · the port's PARITY.md does not list this Solidity file\n\n` +
    `| Port | Totals reported by the port | Details |\n|---|---|---|\n${totals}\n\n` +
    `The ports count slightly differently: the Move table also lists the legacy-compliance test wrappers. The matrix has ${rowsTotal} rows in ${order.length} Solidity files.\n\n` +
    body;
  write(path.join(DOCS, "reference", "parity-matrix.md"), page);
  return rowsTotal;
}

// ------------------------------------------------------------------ 9. revert messages

function writeErrors() {
  const py = new Map();
  const pyFile = path.join(REPO, CHAINS.python.folder, "smart_contracts", "common", "errors.py");
  for (const m of read(pyFile).matchAll(/^([A-Z][A-Z0-9_]*)\s*=\s*"([^"]*)"/gm)) {
    if (!py.has(m[2])) py.set(m[2], []);
    py.get(m[2]).push(m[1]);
  }
  const ca = new Map();
  const caFile = path.join(REPO, CHAINS.cairo.folder, "src", "errors.cairo");
  for (const m of read(caFile).matchAll(/^pub const (\w+): felt252 = '([^']*)';[ \t]*(?:\/\/[ \t]*(.*))?$/gm)) {
    const msg = oneLine(m[3] || m[2]);
    if (!ca.has(msg)) ca.set(msg, []);
    ca.get(msg).push(m[3] ? `\`${m[1]}\` ('${m[2]}')` : `\`${m[1]}\``);
  }
  const mv = new Map();
  const moveRoot = path.join(REPO, CHAINS.move.folder, "sources");
  for (const file of walk(moveRoot, ".move")) {
    const text = read(file);
    const mod = (/module\s+[\w:]+::(\w+)/.exec(text) ?? [])[1] ?? path.basename(file, ".move");
    const lines = text.split("\n");
    lines.forEach((l, i) => {
      const m = /^\s*const (E_\w+): u64 = (\d+);/.exec(l);
      const d = i > 0 ? /^\s*\/\/\/\s?(.*)$/.exec(lines[i - 1]) : null;
      if (!m || !d) return;
      const msg = oneLine(d[1]);
      if (!mv.has(msg)) mv.set(msg, new Map());
      const byName = mv.get(msg);
      if (!byName.has(m[1])) byName.set(m[1], []);
      byName.get(m[1]).push(`${mod} ${m[2]}`);
    });
  }
  const messages = [...new Set([...py.keys(), ...ca.keys(), ...mv.keys()])];
  const moveCell = (msg) =>
    mv.has(msg)
      ? [...mv.get(msg)].map(([n, where]) => `\`${n}\` (${where.length > 6 ? where.slice(0, 6).join(", ") + `, +${where.length - 6}` : where.join(", ")})`).join("<br/>")
      : "—";
  const rows = messages.map(
    (msg) =>
      `| ${escText(msg, { table: true })} | ${moveCell(msg)} | ${ca.get(msg)?.map((x) => escText(x, { table: true })).join("<br/>") ?? "—"} | ${py.get(msg)?.map((n) => "`" + n + "`").join("<br/>") ?? "—"} |`,
  );
  const page =
    frontMatter({ title: "Revert messages", description: "T-REX revert reasons and their constants in Move, Cairo and Algorand Python", sidebar_position: 2, custom_edit_url: null }) +
    `The three ports reuse the T-REX 4.1.3 / ONCHAINID 2.2.1 revert strings, so one message identifies the same failure on every chain. Generated by \`npm run generate\` from \`Move-TREX(3643)/sources\` (the \`///\` comment above each abort code), \`Cairo-TREX(3643)/src/errors.cairo\` and \`Python-TREX(3643)/smart_contracts/common/errors.py\`.\n\n` +
    `## How each chain reports a failure\n\n` +
    `| Chain | What the caller sees | Where the text comes from |\n|---|---|---|\n` +
    `| Solidity | revert string, e.g. \`AgentRole: caller does not have the Agent role\` | \`require(cond, "...")\` in the contracts; ethers exposes it as \`reason\` |\n` +
    `| Move | abort code (u64) and module, e.g. \`token: 1\` | \`const E_*: u64\` per module; the comment above it is the Solidity string, and the integration's \`abortReason()\` maps codes back to it |\n` +
    `| Cairo | short string (felt252, at most 31 characters) in the panic data | \`src/errors.cairo\`; long Solidity strings are shortened, the original is in the comment |\n` +
    `| Python (Algorand) | the assert message | \`assert cond, MSG\` compiles to a TEAL \`assert\`; the ARC-56 spec maps its program counter to the message, which algokit-utils reports |\n\n` +
    `## Messages\n\n` +
    `${messages.length} distinct messages. Move columns list the constant and \`module code\` pairs.\n\n` +
    `| Message | Move | Cairo | Python (Algorand) |\n|---|---|---|---|\n${rows.join("\n")}\n`;
  write(path.join(DOCS, "reference", "errors.md"), page);
  return messages.length;
}

// ------------------------------------------------------------------ main

function main() {
  const stats = { pages: 0, rewritten: 0, unlinked: 0 };
  for (const key of Object.keys(CHAINS)) syncChain(key, stats);
  console.log(`guides: ${stats.pages} pages copied, ${stats.rewritten} links rewritten, ${stats.unlinked} links to source files kept as text`);

  const parity = Object.fromEntries(PORTS.map((k) => [k, parseParity(k)]));
  const all = loadSolidity();
  const natspec = makeNatspec(all);
  const apis = {
    solidity: writeApi("solidity", solidityContainers(all, natspec), null, natspec),
    move: writeApi("move", moveContainers(), parityLookup(parity.move), natspec),
    cairo: writeApi("cairo", cairoContainers(), parityLookup(parity.cairo), natspec),
    python: writeApi("python", pythonContainers(), parityLookup(parity.python), natspec),
  };
  for (const [k, a] of Object.entries(apis)) {
    console.log(`api ${k.padEnd(8)} ${String(a.total).padStart(4)} functions · ${a.documented} with their own comment · ${a.fromSolidity} described from Solidity NatSpec`);
  }
  console.log(`parity matrix: ${writeParityMatrix(parity)} rows`);
  console.log(`revert messages: ${writeErrors()} distinct`);
}

main();
