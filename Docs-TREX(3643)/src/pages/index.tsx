import type { ReactNode } from "react";
import clsx from "clsx";
import Link from "@docusaurus/Link";
import useDocusaurusContext from "@docusaurus/useDocusaurusContext";
import Layout from "@theme/Layout";
import Heading from "@theme/Heading";
import styles from "./index.module.css";

type Chain = {
  key: "solidity" | "move" | "cairo" | "python";
  name: string;
  network: string;
  folder: string;
  summary: string;
  facts: string[];
};

const CHAINS: Chain[] = [
  {
    key: "solidity",
    name: "Solidity",
    network: "EVM",
    folder: "Solidity-TREX(3643)",
    summary: "The official T-REX v4.1.3 and ONCHAINID v2.2.1 contracts, vendored and verified unchanged, with a Hardhat test-bed.",
    facts: ["199 tests", "TREXFactory deployment (Sepolia / mainnet)", "ethers v6 integration"],
  },
  {
    key: "move",
    name: "Move",
    network: "Aptos",
    folder: "Move-TREX(3643)",
    summary: "A Move 2 port on the Fungible Asset standard. Dispatchable hooks put plain wallet transfers through the same checks.",
    facts: ["298 functions: 269 ported, 29 not applicable", "301 tests, 88.8 % coverage", "@aptos-labs/ts-sdk integration"],
  },
  {
    key: "cairo",
    name: "Cairo",
    network: "Starknet",
    folder: "Cairo-TREX(3643)",
    summary: "A Cairo 2 port. Contracts upgrade by replace_class, and KYC claims use the same secp256k1 signer as the EVM.",
    facts: ["287 / 287 functions mapped", "90 tests, 94.9 % coverage", "starknet.js v10 integration"],
  },
  {
    key: "python",
    name: "Python",
    network: "Algorand",
    folder: "Python-TREX(3643)",
    summary: "Algorand Python compiled to TEAL. The token is an ARC-20 Smart ASA that only the token application can move.",
    facts: ["287 / 287 functions mapped", "92 tests, 85.4 % coverage", "algokit-utils v9 integration"],
  },
];

const PATHS = [
  { title: "New to ERC-3643?", text: "Identities, claims, compliance and agents: how the pieces fit, on every chain.", to: "/docs/concepts/architecture" },
  { title: "Building an app?", text: "Task recipes with one tab per chain: onboard an investor, issue, freeze, recover, upgrade.", to: "/docs/cookbook/overview" },
  { title: "Porting or auditing?", text: "Every Solidity function and where it lives in Move, Cairo and Algorand Python.", to: "/docs/reference/parity-matrix" },
];

function ChainCard({ chain }: { chain: Chain }): ReactNode {
  return (
    <div className={clsx("col col--3", styles.cardCol)}>
      <Link to={`/docs/${chain.key}`} className={clsx(styles.card, styles[chain.key])}>
        <div className={styles.cardHead}>
          <Heading as="h3" className={styles.cardTitle}>
            {chain.name}
          </Heading>
          <span className={styles.network}>{chain.network}</span>
        </div>
        <p className={styles.summary}>{chain.summary}</p>
        <ul className={styles.facts}>
          {chain.facts.map((f) => (
            <li key={f}>{f}</li>
          ))}
        </ul>
        <code className={styles.folder}>{chain.folder}/</code>
      </Link>
    </div>
  );
}

export default function Home(): ReactNode {
  const { siteConfig } = useDocusaurusContext();
  return (
    <Layout title="Home" description="Developer documentation for ERC-3643 / T-REX on Solidity, Move, Cairo and Python (Algorand)">
      <header className={styles.hero}>
        <div className="container">
          <Heading as="h1" className={styles.heroTitle}>
            {siteConfig.title}
          </Heading>
          <p className={styles.heroTagline}>
            One permissioned-token standard, four implementations. ERC-3643 (T-REX v4.1.3) with ONCHAINID v2.2.1 identities,
            documented side by side.
          </p>
          <div className={styles.buttons}>
            <Link className="button button--primary button--lg" to="/docs/">
              Start here
            </Link>
            <Link className="button button--secondary button--lg" to="/docs/choose-a-chain">
              Compare the chains
            </Link>
          </div>
        </div>
      </header>
      <main>
        <section className={styles.section}>
          <div className="container">
            <div className="row">
              {CHAINS.map((c) => (
                <ChainCard key={c.key} chain={c} />
              ))}
            </div>
          </div>
        </section>
        <section className={clsx(styles.section, styles.paths)}>
          <div className="container">
            <div className="row">
              {PATHS.map((p) => (
                <div key={p.title} className="col col--4">
                  <Link to={p.to} className={styles.path}>
                    <Heading as="h3">{p.title}</Heading>
                    <p>{p.text}</p>
                  </Link>
                </div>
              ))}
            </div>
            <p className={styles.notice}>
              None of the implementations has been audited. Get an independent security review before deploying anything that
              holds real value.
            </p>
          </div>
        </section>
      </main>
    </Layout>
  );
}
