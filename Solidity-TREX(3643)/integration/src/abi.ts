import fs from "node:fs";
import path from "node:path";
import type { InterfaceAbi } from "ethers";

const ABI_DIR = path.resolve(import.meta.dirname, "../abi");

export type ContractName =
  | "Token" | "IdentityRegistry" | "IdentityRegistryStorage" | "ClaimTopicsRegistry" | "TrustedIssuersRegistry"
  | "ModularCompliance" | "TREXImplementationAuthority" | "TREXFactory" | "TREXGateway" | "Identity" | "ClaimIssuer"
  | "IdentityProxy" | "IdFactory";

const cache = new Map<string, { abi: InterfaceAbi; bytecode?: string }>();

/** ABI (and for IdentityProxy the bytecode) copied from the Hardhat build by `npm run sync-abi`. */
export function artifact(name: ContractName): { abi: InterfaceAbi; bytecode?: string } {
  if (!cache.has(name)) cache.set(name, JSON.parse(fs.readFileSync(path.join(ABI_DIR, `${name}.json`), "utf8")));
  return cache.get(name)!;
}

export const abi = (name: ContractName): InterfaceAbi => artifact(name).abi;
