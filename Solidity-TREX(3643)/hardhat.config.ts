import fs from "fs";
import path from "path";
import { HardhatUserConfig, task } from "hardhat/config";
import { TASK_COMPILE } from "hardhat/builtin-tasks/task-names";
import "@nomicfoundation/hardhat-ethers";
import "@nomicfoundation/hardhat-chai-matchers";
import "@typechain/hardhat";
import "@nomicfoundation/hardhat-verify";
import "solidity-coverage";

/**
 * TypeChain emits `export * as interface from "./interface"` for Solidity folders named `interface`
 * (both packages have one). `interface` is a reserved word in strict-mode TypeScript, so `tsc` rejects it.
 * After every compile, rename those namespace re-exports to `_interface`. Generated files only.
 */
task(TASK_COMPILE).setAction(async (args, hre, runSuper) => {
  const result = await runSuper(args);
  const root = path.join(hre.config.paths.root, "typechain-types");
  const walk = (dir: string): void => {
    if (!fs.existsSync(dir)) return;
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name === "index.ts") {
        const src = fs.readFileSync(full, "utf8");
        const patched = src
          .replace(/export \* as interface from/g, "export * as _interface from")
          .replace(/import type \* as interface from/g, "import type * as _interface from")
          .replace(/export type \{ interface \};/g, "export type { _interface };");
        if (patched !== src) fs.writeFileSync(full, patched);
      }
    }
  };
  walk(root);
  return result;
});

/**
 * Compiler: latest solc 0.8.x (0.8.39).
 * The official ERC-3643 v4.1.3 and ONCHAINID v2.2.1 releases pin `pragma solidity 0.8.17` (their audited build).
 * The vendored copies use `^0.8.17` instead (the only change besides import paths, checked by
 * `npm run verify:vendored`), so they build with 0.8.17 or any newer 0.8.x.
 * To reproduce the original audited build, set SOLC_VERSION=0.8.17 (and EVM_VERSION=london).
 * Optimizer settings match the official ERC-3643 hardhat config (enabled, 200 runs).
 */
// Optional local settings from .env (see .env.example). Uses Node's built-in loader (Node >= 20.12),
// so no dotenv dependency. Variables already set in the shell take precedence over the file.
if (fs.existsSync(path.join(__dirname, ".env"))) {
  process.loadEnvFile(path.join(__dirname, ".env"));
}

const SOLC_VERSION = process.env.SOLC_VERSION || "0.8.39";
const EVM_VERSION = process.env.EVM_VERSION || "osaka";
const HARDHAT_HARDFORK = process.env.HARDHAT_HARDFORK || "osaka";
const LOCALHOST_RPC_URL = process.env.LOCALHOST_RPC_URL || "http://127.0.0.1:8545";

// Public networks (used ONLY by scripts/deploy-production.ts and scripts/verify-etherscan.ts).
// The deployer key is read from .env and never logged. A malformed key is ignored (no accounts),
// so the production script stops with a clear error instead of signing with something unexpected.
const DEPLOYER_PRIVATE_KEY = process.env.DEPLOYER_PRIVATE_KEY || "";
const deployerAccounts = /^0x[0-9a-fA-F]{64}$/.test(DEPLOYER_PRIVATE_KEY) ? [DEPLOYER_PRIVATE_KEY] : [];
const SEPOLIA_RPC_URL = process.env.SEPOLIA_RPC_URL || "http://sepolia-rpc-url-not-set.invalid";
const MAINNET_RPC_URL = process.env.MAINNET_RPC_URL || "http://mainnet-rpc-url-not-set.invalid";

const config: HardhatUserConfig = {
  solidity: {
    version: SOLC_VERSION,
    settings: {
      optimizer: { enabled: true, runs: 200 },
      evmVersion: EVM_VERSION,
    },
  },
  defaultNetwork: "hardhat",
  networks: {
    hardhat: {
      chainId: 31337,
      hardfork: HARDHAT_HARDFORK, // must support every opcode the chosen evmVersion can emit
    },
    localhost: {
      url: LOCALHOST_RPC_URL,
      chainId: 31337,
    },
    sepolia: {
      url: SEPOLIA_RPC_URL,
      chainId: 11155111,
      accounts: deployerAccounts,
    },
    mainnet: {
      url: MAINNET_RPC_URL,
      chainId: 1,
      accounts: deployerAccounts,
    },
  },
  etherscan: {
    // Etherscan API v2: one key works for mainnet and Sepolia.
    apiKey: process.env.ETHERSCAN_API_KEY || "",
  },
  sourcify: {
    enabled: false,
  },
  paths: {
    sources: "./contracts",
    tests: "./test",
    cache: "./cache",
    artifacts: "./artifacts",
  },
  typechain: {
    outDir: "typechain-types",
    target: "ethers-v6",
  },
  mocha: {
    timeout: 120_000,
  },
};

export default config;
