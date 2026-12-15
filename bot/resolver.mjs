#!/usr/bin/env node
// One Wrong Step resolver ("the house").
//
// - Keeps the realm's deck pool topped up: for each deck it picks a random secret s9, derives
//   s8..s1 (s_k = sha256(s_(k+1))) and commits C = sha256(s1) with AddDecks. Secrets are written to
//   disk BEFORE the commitment is sent, so a crash can never strand a deck.
// - Reveals the next link for every pending step (Reveal).
// - Publishes s9 for every ended game so its whole board becomes public (PublishBoard).
//
// It shells out to gnokey, so the key lives in gnokey's keybase, never in this repo.
//
// Env:
//   OWS_KEY        gnokey key name of the house (required)
//   OWS_PASSWORD   that key's password (piped to gnokey via -insecure-password-stdin; leave empty if none)
//   OWS_REALM      realm path, e.g. gno.land/r/g1abc.../onewrongstep (required)
//   OWS_CHAIN_ID   default onyx-1
//   OWS_REMOTE     default https://onyx.rpc.onbloc.xyz:443 (Adena's Onyx RPC; the official one is flaky)
//   OWS_MIN_DECKS  top up when fewer are queued (default 10)
//   OWS_BATCH      decks per AddDecks call (default 5, realm max 50; each deck locks ~3.4 KB of storage deposit)
//   OWS_GAS_PRICE  ugnot per 1000 gas (default 1, the network floor)
//   OWS_MAX_DEPOSIT max storage deposit per tx (default 5000000ugnot)
//   OWS_POLL_MS    default 1500
//   OWS_STORE      secrets file (default bot/data/decks.json, gitignored)
//   OWS_GNOKEY     gnokey binary (default gnokey)
//   OWS_GNOKEY_HOME gnokey home / keybase dir (default: gnokey's own)

import { execFile } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const ROWS = 9;
const cfg = {
  key: process.env.OWS_KEY,
  password: process.env.OWS_PASSWORD ?? "",
  realm: process.env.OWS_REALM,
  chainId: process.env.OWS_CHAIN_ID ?? "onyx-1",
  remote: process.env.OWS_REMOTE ?? "https://onyx.rpc.onbloc.xyz:443",
  minDecks: Number(process.env.OWS_MIN_DECKS ?? 10),
  batch: Math.min(Number(process.env.OWS_BATCH ?? 5), 50),
  gasPrice: Number(process.env.OWS_GAS_PRICE ?? 1),
  maxDeposit: process.env.OWS_MAX_DEPOSIT ?? "5000000ugnot",
  pollMs: Number(process.env.OWS_POLL_MS ?? 1500),
  store: resolve(process.env.OWS_STORE ?? `${here}/data/decks.json`),
  gnokey: process.env.OWS_GNOKEY ?? "gnokey",
  home: process.env.OWS_GNOKEY_HOME,
};
if (!cfg.key || !cfg.realm) {
  console.error("Set OWS_KEY and OWS_REALM (see the header of bot/resolver.mjs).");
  process.exit(1);
}

// ---------- hash chain ----------

const sha256 = (buf) => createHash("sha256").update(buf).digest();

/** seeds[0] = s1 ... seeds[8] = s9, commitment = sha256(s1) */
export function chainFrom(s9) {
  const seeds = new Array(ROWS);
  seeds[ROWS - 1] = s9;
  for (let k = ROWS - 2; k >= 0; k--) seeds[k] = sha256(seeds[k + 1]);
  return { seeds, commitment: sha256(seeds[0]) };
}

// ---------- secrets store: { commitmentHex: s9Hex } ----------

function loadStore() {
  if (!existsSync(cfg.store)) return {};
  return JSON.parse(readFileSync(cfg.store, "utf8"));
}
function saveStore(store) {
  mkdirSync(dirname(cfg.store), { recursive: true });
  const tmp = `${cfg.store}.tmp`;
  writeFileSync(tmp, JSON.stringify(store, null, 1), { mode: 0o600 });
  renameSync(tmp, cfg.store); // atomic replace
}

// ---------- gnokey ----------

const homeArgs = () => (cfg.home ? ["-home", cfg.home] : []);

function runOnce(args, stdin) {
  return new Promise((ok, fail) => {
    const p = execFile(cfg.gnokey, args, { maxBuffer: 16 << 20, timeout: 25_000 }, (err, stdout, stderr) => {
      if (!err) return ok(stdout);
      // gnokey prints its password prompt to stderr; keep only the real error lines.
      const msg = `${stderr}\n${stdout}`
        .split("\n")
        .filter((l) => l.trim() && !/^Enter password\.?$/.test(l.trim()))
        .join(" | ");
      fail(new Error(`${args[0]} ${args[1]} ${args.includes("-func") ? args[args.indexOf("-func") + 1] : ""}: ${msg || err.message}${err.killed ? " (killed: timeout SIGTERM)" : ""}`));
    });
    if (stdin !== undefined) p.stdin.end(stdin);
  });
}

/** Retries when the keybase is locked by another gnokey process (leveldb lock). */
async function run(args, stdin) {
  for (let attempt = 1; ; attempt++) {
    try {
      return await runOnce(args, stdin);
    } catch (e) {
      if (attempt >= 5 || !/resource temporarily unavailable|error initializing DB|deadline exceeded|ETIMEDOUT|SIGTERM|502|503/.test(e.message)) throw e;
      await new Promise((r) => setTimeout(r, 300 * attempt));
    }
  }
}

/** qeval returns e.g. `data: ("[...]" string)` — unwrap the Go-quoted string and parse it. */
async function qeval(expr) {
  const out = await run(["query", "vm/qeval", ...homeArgs(), "-remote", cfg.remote, "-data", `${cfg.realm}.${expr}`]);
  const m = out.match(/data:\s*\(([\s\S]*)\s+(string|int)\)\s*$/m);
  if (!m) throw new Error(`unexpected qeval output for ${expr}: ${out}`);
  return m[2] === "int" ? Number(m[1]) : JSON.parse(JSON.parse(m[1]));
}

/** The fee is paid in full whatever is used, so size it to gasWanted at the network's floor price. */
async function call(func, gasWanted, ...args) {
  const argv = ["maketx", "call", ...homeArgs(), "-pkgpath", cfg.realm, "-func", func];
  for (const a of args) argv.push("-args", String(a));
  const fee = Math.ceil((gasWanted / 1000) * cfg.gasPrice);
  argv.push(
    "-gas-fee", `${fee}ugnot`, "-gas-wanted", String(gasWanted),
    "-max-deposit", cfg.maxDeposit,
    "-broadcast", "-chainid", cfg.chainId, "-remote", cfg.remote,
    "-insecure-password-stdin", cfg.key,
  );
  return run(argv, `${cfg.password}\n`);
}

// ---------- loop ----------

const log = (...a) => console.log(new Date().toISOString(), ...a);

async function topUp(store) {
  const available = await qeval("DecksAvailable()");
  if (available >= cfg.minDecks) return;
  const fresh = [];
  for (let i = 0; i < cfg.batch; i++) {
    const s9 = randomBytes(32);
    const { commitment } = chainFrom(s9);
    store[commitment.toString("hex")] = s9.toString("hex");
    fresh.push(commitment.toString("hex"));
  }
  saveStore(store); // secrets on disk first
  await call("AddDecks", 6_000_000 + 4_000_000 * fresh.length, fresh.join(","));
  log(`added ${fresh.length} decks (had ${available})`);
}

async function revealPending(store) {
  const list = await qeval("PendingJSON()");
  for (const p of list) {
    const s9hex = store[p.commitment];
    if (!s9hex) {
      log(`game ${p.id}: unknown commitment ${p.commitment.slice(0, 12)}… (not ours?)`);
      continue;
    }
    const { seeds } = chainFrom(Buffer.from(s9hex, "hex"));
    const seed = seeds[p.known].toString("hex"); // next link: s_(known+1)
    try {
      await call("Reveal", 15_000_000, p.id, seed);
      log(`game ${p.id}: revealed row ${p.row + 1} (col ${p.col + 1})`);
    } catch (e) {
      log(`game ${p.id}: reveal failed: ${e.message.split("\n")[0]}`);
    }
  }
}

async function publishEnded(store) {
  const list = await qeval("UnpublishedJSON()");
  for (const g of list) {
    const s9hex = store[g.commitment];
    if (!s9hex) continue;
    try {
      await call("PublishBoard", 20_000_000, g.id, s9hex);
      log(`game ${g.id}: board published`);
    } catch (e) {
      log(`game ${g.id}: publish failed: ${e.message.split("\n")[0]}`);
    }
  }
}

async function main() {
  log(`resolver for ${cfg.realm} on ${cfg.chainId} as ${cfg.key}`);
  const store = loadStore();
  let lastTopUp = 0;
  for (;;) {
    try {
      await revealPending(store); // players are waiting: always first
      if (Date.now() - lastTopUp > 30_000) {
        await topUp(store);
        await publishEnded(store);
        lastTopUp = Date.now();
      }
    } catch (e) {
      log(`loop error: ${e.message.split("\n")[0]}`);
    }
    await new Promise((r) => setTimeout(r, cfg.pollMs));
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) main();
