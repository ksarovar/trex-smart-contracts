/**
 * Read-only report of a deployed suite (works on any network: set RPC_URL and DEPLOYMENT_FILE).
 *   npm run status
 *   npm run status -- 0xWallet1 0xWallet2      (also report these wallets)
 */
import { formatUnits } from "ethers";
import { loadDeployment, provider } from "./config.js";
import { TrexClient } from "./trex-client.js";

async function main() {
  const record = loadDeployment();
  const { chainId } = await provider.getNetwork();
  if ((await provider.getCode(record.contracts.token)) === "0x") throw new Error(`No contract at ${record.contracts.token} on chain ${chainId}.`);
  const trex = new TrexClient(record.contracts, provider);

  const info = await trex.tokenInfo();
  console.log(`Chain ${chainId} · ${info.name} (${info.symbol}) v${info.version} at ${info.address}`);
  console.log(`  owner ${info.owner} · ONCHAINID ${info.onchainId} · paused ${info.paused}`);
  console.log(`  total supply ${formatUnits(info.totalSupply, info.decimals)}`);

  const cfg = await trex.claimConfig();
  console.log(`  required claim topics: ${cfg.requiredTopics.map((t) => "0x" + t.toString(16).slice(0, 8) + "…").join(", ") || "none"}`);
  for (const i of cfg.trustedIssuers) console.log(`  trusted issuer ${i.issuer} for ${i.topics.length} topic(s)`);
  console.log(`  compliance modules: ${cfg.modules.join(", ") || "none"}`);

  const wallets = process.argv.slice(2).length
    ? process.argv.slice(2).map((w) => [w, w] as const)
    : Object.entries(record.investors ?? {}).map(([name, v]) => [name, v.wallet] as const);
  if (wallets.length) console.log("\nInvestors");
  for (const [label, wallet] of wallets) {
    const s = await trex.investor(wallet);
    console.log(
      `  ${label.padEnd(10)} ${wallet}  registered ${String(s.registered).padEnd(5)} verified ${String(s.verified).padEnd(5)} ` +
        `country ${String(s.country).padEnd(3)} balance ${formatUnits(s.balance, info.decimals)}${s.frozen ? " FROZEN" : ""}` +
        `${s.frozenTokens ? ` (${s.frozenTokens} frozen)` : ""}`,
    );
  }
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
