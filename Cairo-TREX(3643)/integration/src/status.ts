/**
 * Read-only report of a deployed suite (any network: set STARKNET_RPC_URL and DEPLOYMENT_FILE).
 *   npm run status
 *   npm run status -- 0xWallet1 0xWallet2
 */
import { shortString } from "starknet";
import { loadDeployment, provider } from "./config.js";
import { StarknetTrexClient } from "./trex-client.js";

async function main() {
  const { record, suite } = loadDeployment();
  const trex = new StarknetTrexClient(provider, suite, record.contracts.idFactory);
  const chain = shortString.decodeShortString(await provider.getChainId());
  const info = await trex.tokenInfo();
  console.log(`Chain ${chain} · ${info.name} (${info.symbol}) v${info.version} at ${info.address}`);
  console.log(`  owner ${info.owner} · ONCHAINID ${info.onchainId} · paused ${info.paused} · total supply ${info.totalSupply}`);
  const cfg = await trex.claimConfig();
  console.log(`  required claim topics: ${cfg.requiredTopics.join(", ") || "none"}`);
  console.log(`  trusted issuers: ${cfg.trustedIssuers.join(", ") || "none"}`);
  console.log(`  compliance modules: ${cfg.modules.join(", ") || "none"}`);
  console.log(`  infrastructure: TREXFactory ${record.contracts.trexFactory}, IdFactory ${record.contracts.idFactory}`);
  const wallets = process.argv.slice(2);
  if (wallets.length) console.log("\nWallets");
  for (const w of wallets) {
    const s = await trex.investor(w);
    console.log(`  ${w}  registered ${s.registered} verified ${s.verified} country ${s.country} balance ${s.balance}${s.frozen ? " FROZEN" : ""}${s.frozenTokens ? ` (${s.frozenTokens} frozen)` : ""}`);
  }
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
