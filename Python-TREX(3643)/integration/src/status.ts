/**
 * Read-only report of the deployment in ../deployments/<network>.json (any network; reads are simulations).
 *   npm run status                 (every suite in the deployment)
 *   npm run status -- ADDR1 ADDR2  (also report these wallets for each suite)
 */
import { algorand, loadDeployment, trex } from "./config.js";
import { TrexToken } from "./token.js";

async function main() {
  const d = loadDeployment();
  trex.reader = process.env.READER_ADDRESS ?? d.deployer;
  const { genesisID } = await algorand.client.algod.getTransactionParams().do();
  console.log(`Network ${genesisID} · deployment ${d.network} · deployer ${d.deployer}`);
  for (const [k, v] of Object.entries(d.apps)) if (typeof v === "number") console.log(`  ${k.padEnd(28)} app ${v}`);
  const ia = trex.client("TREXImplementationAuthority", BigInt(d.apps.trexImplementationAuthority));
  console.log(`  T-REX version in use: ${(await trex.view<number[]>(ia, "get_current_version")).join(".")}`);
  for (const [salt, s] of Object.entries(d.apps.suites ?? {})) {
    const tok = new TrexToken(trex, BigInt(s.token));
    const i = await tok.info();
    console.log(`\nSuite ${salt}: ${i.name} (${i.symbol}) token app ${i.appId}, ASA ${i.asset}, supply ${i.totalSupply}, paused ${i.paused}`);
    for (const w of process.argv.slice(2)) {
      const st = await tok.investor(w);
      console.log(`  ${w} registered ${st.registered} verified ${st.verified} balance ${st.balance}${st.frozen ? " FROZEN" : ""}`);
    }
  }
}

main().catch((e) => {
  console.error(e instanceof Error ? e.message : e);
  process.exitCode = 1;
});
