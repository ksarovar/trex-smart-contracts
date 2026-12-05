/**
 * Proves that the official contracts vendored under contracts/erc3643 and contracts/onchainid are
 * byte-identical to the pinned npm releases, except for TWO documented, mechanical changes:
 *  1. in contracts/erc3643, `import "@onchain-id/solidity/contracts/..."` is rewritten to a relative
 *     path that points at contracts/onchainid (so a single copy of ONCHAINID is compiled);
 *  2. `pragma solidity 0.8.17;` is relaxed to `pragma solidity ^0.8.17;` so the latest 0.8.x compiler
 *     (and IDE extensions bundling it) can build the sources.
 *
 *   npm run verify:vendored
 */
import fs from "fs";
import path from "path";

const ROOT = path.resolve(__dirname, "..");

interface Tree {
  name: string;
  vendored: string;
  upstream: string;
  /** Map a vendored line back to its upstream form. */
  normalize: (line: string, file: string) => string;
}

const relaxPragma = (line: string) => (line === "pragma solidity ^0.8.17;" ? "pragma solidity 0.8.17;" : line);

const ONCHAINID_DIR = path.join(ROOT, "contracts/onchainid");

const trees: Tree[] = [
  {
    name: "@erc3643org/erc-3643@4.1.3",
    vendored: path.join(ROOT, "contracts/erc3643"),
    upstream: path.join(ROOT, "node_modules/@erc3643org/erc-3643/contracts"),
    normalize: (line, file) => {
      let rel = path.relative(path.dirname(file), ONCHAINID_DIR).split(path.sep).join("/");
      if (!rel.startsWith(".")) rel = `./${rel}`;
      return relaxPragma(line.split(`"${rel}/`).join(`"@onchain-id/solidity/contracts/`));
    },
  },
  {
    name: "@onchain-id/solidity@2.2.1",
    vendored: ONCHAINID_DIR,
    upstream: path.join(ROOT, "node_modules/@onchain-id/solidity/contracts"),
    normalize: (line) => relaxPragma(line),
  },
];

function listSol(dir: string): string[] {
  const out: string[] = [];
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, e.name);
    if (e.isDirectory()) out.push(...listSol(full));
    else if (e.name.endsWith(".sol")) out.push(full);
  }
  return out.sort();
}

let failures = 0;
for (const t of trees) {
  if (!fs.existsSync(t.upstream)) {
    console.error(`✘ ${t.name}: upstream package not installed (run npm install)`);
    failures++;
    continue;
  }
  const vend = listSol(t.vendored).map((f) => path.relative(t.vendored, f));
  const up = listSol(t.upstream).map((f) => path.relative(t.upstream, f));
  const missing = up.filter((f) => !vend.includes(f));
  const extra = vend.filter((f) => !up.includes(f));
  let changed = 0;
  let importRewrites = 0;
  for (const rel of up.filter((f) => vend.includes(f))) {
    const vf = path.join(t.vendored, rel);
    const vLines = fs.readFileSync(vf, "utf8").split("\n");
    const uLines = fs.readFileSync(path.join(t.upstream, rel), "utf8").split("\n");
    const normalized = vLines.map((l) => t.normalize(l, vf));
    importRewrites += vLines.filter((l, i) => l !== normalized[i]).length;
    if (normalized.join("\n") !== uLines.join("\n")) {
      changed++;
      console.error(`  ✘ modified: ${rel}`);
    }
  }
  missing.forEach((f) => console.error(`  ✘ missing: ${f}`));
  extra.forEach((f) => console.error(`  ✘ unexpected file: ${f}`));
  const ok = changed === 0 && missing.length === 0 && extra.length === 0;
  if (!ok) failures++;
  console.log(
    `${ok ? "✔" : "✘"} ${t.name}: ${up.length} files compared, ${changed} modified, ${missing.length} missing, ${extra.length} extra, ${importRewrites} lines normalized (import paths + pragma)`,
  );
}
process.exit(failures === 0 ? 0 : 1);
