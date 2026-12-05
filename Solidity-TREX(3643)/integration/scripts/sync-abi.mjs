// Copies the ABIs this package needs from the Hardhat build (../artifacts) into ./abi.
// Run after `npm run compile` in the parent folder:  npm run sync-abi
// IdentityProxy also keeps its bytecode (the client deploys investor identities with it).
import fs from "node:fs";
import path from "node:path";

const ART = path.resolve(import.meta.dirname, "../../artifacts/contracts");
const OUT = path.resolve(import.meta.dirname, "../abi");
const CONTRACTS = {
  Token: "erc3643/token/Token.sol",
  IdentityRegistry: "erc3643/registry/implementation/IdentityRegistry.sol",
  IdentityRegistryStorage: "erc3643/registry/implementation/IdentityRegistryStorage.sol",
  ClaimTopicsRegistry: "erc3643/registry/implementation/ClaimTopicsRegistry.sol",
  TrustedIssuersRegistry: "erc3643/registry/implementation/TrustedIssuersRegistry.sol",
  ModularCompliance: "erc3643/compliance/modular/ModularCompliance.sol",
  TREXImplementationAuthority: "erc3643/proxy/authority/TREXImplementationAuthority.sol",
  TREXFactory: "erc3643/factory/TREXFactory.sol",
  TREXGateway: "erc3643/factory/TREXGateway.sol",
  Identity: "onchainid/Identity.sol",
  ClaimIssuer: "onchainid/ClaimIssuer.sol",
  IdentityProxy: "onchainid/proxy/IdentityProxy.sol",
  IdFactory: "onchainid/factory/IdFactory.sol",
};
fs.mkdirSync(OUT, { recursive: true });
for (const [name, dir] of Object.entries(CONTRACTS)) {
  const art = JSON.parse(fs.readFileSync(path.join(ART, dir, `${name}.json`), "utf8"));
  const out = name === "IdentityProxy" ? { abi: art.abi, bytecode: art.bytecode } : { abi: art.abi };
  fs.writeFileSync(path.join(OUT, `${name}.json`), JSON.stringify(out, null, 1) + "\n");
  console.log(`abi/${name}.json  (${art.abi.length} entries)`);
}
