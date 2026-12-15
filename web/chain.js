// Onchain adapter for One Wrong Step on Gno.land. The 3D game (main.js) calls these.
//
// Reads go straight to the chain's RPC (vm/qeval on the realm's JSON views), so they need no wallet.
// Writes (Start, Step, CashOut, Forfeit, ClaimTimeout) are signed and sent by the Adena wallet: one
// confirmation per move. The trap board is fixed before the run by a house hash-chain commitment; each
// step is resolved by the house's resolver bot revealing the next link, which the realm checks onchain.
// After the run the bot publishes the remaining links and this file re-derives every row in the browser.
import { CHAIN } from './chain-config.js';

export const STATUS = ['None', 'Active', 'Lost', 'CashedOut', 'Won', 'TimedOut', 'Forfeited'];
export const DECIMALS = 0;
export const MAX_STAKE = 0; // points only: there is no stake
export const ROWS = 9;
const EASY_ROWS = 4;
const COLS = 5;
const TIMEOUT_BLOCKS = 100; // the realm's TimeoutBlocks
export const toUnits = (v) => BigInt(Math.round(Number(v)));
export const fmt = (v) => Number(v).toLocaleString();

// Gas: measured on gnodev (Start 8.0M, Step 5.8M, CashOut 6.8M), ~2x headroom. Fee = 1 ugnot / 1000 gas.
const GAS = { Start: 16_000_000, Step: 12_000_000, CashOut: 12_000_000, Forfeit: 12_000_000, ClaimTimeout: 12_000_000 };

let me = null;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export const isConfigured = () => !!CHAIN.realm;
export const hasWallet = () => typeof window !== 'undefined' && !!window.adena;
export const account = () => me;
export const gameAddress = () => CHAIN.realm;
export const network = () => CHAIN;
export const autoPlay = () => false; // every move is confirmed in Adena
export const settled = () => Promise.resolve();
export const balanceUnlocked = () => true; // points are public

// ------------------------------------------------------------------ RPC reads

async function rpc(method, params) {
  let last;
  for (let i = 0; i < 4; i++) {
    try {
      const res = await fetch(CHAIN.rpc, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
      });
      if (!res.ok) throw new Error(`RPC ${res.status}`);
      const body = await res.json();
      if (body.error) throw new Error(body.error.data || body.error.message);
      return body.result;
    } catch (e) { last = e; await sleep(600 * (i + 1)); }
  }
  throw last;
}

const b64 = (s) => btoa(unescape(encodeURIComponent(s)));
const unb64 = (s) => decodeURIComponent(escape(atob(s)));

/** Evaluate an expression on the realm, e.g. qeval('GameJSON(3)'). Returns the raw `(value type)` text. */
async function qeval(expr) {
  const r = await rpc('abci_query', { path: 'vm/qeval', data: b64(`${CHAIN.realm}.${expr}`) });
  const base = r.response.ResponseBase;
  if (base.Error) {
    const log = base.Log || '';
    if (/package not found|not available/.test(log)) throw new Error('The game realm is not live on this network yet');
    throw new Error((log.match(/- (.+)/) || [, log])[1].slice(0, 160));
  }
  return unb64(base.Data || '');
}
// `("…json…" string)` → parsed JSON. Go's %q quoting of plain JSON is valid JSON string syntax.
const qjson = async (expr) => JSON.parse(JSON.parse((await qeval(expr)).match(/^\((".*") string\)/s)[1]));
const qint = async (expr) => Number((await qeval(expr)).match(/^\((-?\d+) int/)[1]);

export async function height() {
  const r = await rpc('status', {});
  return Number(r.sync_info.latest_block_height);
}

// ------------------------------------------------------------------ wallet

function adenaError(res, label) {
  const m = res?.data?.message || res?.message || res?.type || 'unknown error';
  if (/reject|denied|cancel/i.test(`${res?.type} ${m}`)) return new Error('TRANSACTION CANCELLED');
  // Surface the realm's panic message, not the whole tm2 error dump.
  const panic = String(m).match(/panic: ([^\n]+)/) || String(m).match(/Msg Traces:\s*\d+\s+\S+ - ([^\n]+)/);
  return new Error(`${label}: ${(panic ? panic[1] : m).slice(0, 160)}`);
}

/** Connect Adena, switch it to this network (adding it if needed). */
export async function connect(onStage = () => {}) {
  const local = ['localhost', '127.0.0.1'].includes(location.hostname);
  if (local && CHAIN.net === 'local' && new URLSearchParams(location.search).has('devwallet')) await import('./dev-wallet.js');
  if (!hasWallet()) throw new Error('No Adena wallet found. Install it from adena.app, then reload.');
  onStage('Connecting Adena…');
  const est = await window.adena.AddEstablish('One Wrong Step');
  if (est?.status === 'failure' && !/ALREADY_CONNECTED/i.test(est?.type)) throw adenaError(est, 'Connect');
  const net = await window.adena.GetNetwork?.();
  if (net?.data?.chainId !== CHAIN.chainId) {
    onStage(`Switching Adena to ${CHAIN.chainName}…`);
    let sw = await window.adena.SwitchNetwork(CHAIN.chainId);
    if (sw?.status === 'failure' && /UNADDED|not.*(found|added)/i.test(`${sw.type} ${sw.message}`)) {
      const add = await window.adena.AddNetwork({ chainId: CHAIN.chainId, chainName: CHAIN.chainName, rpcUrl: CHAIN.rpc });
      if (add?.status === 'failure') throw adenaError(add, 'Add network');
      sw = await window.adena.SwitchNetwork(CHAIN.chainId);
    }
    if (sw?.status === 'failure' && !/REDUNDANT/i.test(sw.type)) throw adenaError(sw, 'Switch network');
  }
  const acc = await window.adena.GetAccount();
  if (acc?.status !== 'success') throw adenaError(acc, 'Account');
  me = acc.data.address;
  // Make sure the realm exists before the player starts (it may still be waiting for package approval).
  await qint('GameCount()');
  window.adena.On?.('changedAccount', () => location.reload());
  window.adena.On?.('changedNetwork', () => location.reload());
  return me;
}

async function call(func, args, onStage, label) {
  onStage(`Confirm “${label}” in Adena…`);
  const res = await window.adena.DoContract({
    messages: [{ type: '/vm.m_call', value: { caller: me, send: '', pkg_path: CHAIN.realm, func, args: args.map(String) } }],
    gasFee: Math.ceil(GAS[func] / 1000),
    gasWanted: GAS[func],
  });
  if (res?.status !== 'success') throw adenaError(res, label);
  return res.data;
}

// ------------------------------------------------------------------ points (the "balance")

/** The player's total points (public, from StatsJSON). */
export async function balance() {
  const st = await qjson(`StatsJSON("${me}")`);
  return BigInt(st?.points ?? 0);
}
export async function stats() { return qjson(`StatsJSON("${me}")`); }

/** No token faucet: points need no funds. Opens the GNOT faucet for gas when the network has one. */
export async function faucet() {
  if (!CHAIN.faucet) throw new Error('No faucet on this network');
  window.open(CHAIN.faucet, '_blank', 'noopener');
}

// ------------------------------------------------------------------ game

// The realm reports statuses in snake_case (Status.String in game.gno).
const STATUS_NAME = { active: 'Active', lost: 'Lost', cashed_out: 'CashedOut', won: 'Won', timed_out: 'TimedOut', forfeited: 'Forfeited' };
async function rawGame(id) {
  const g = await qjson(`GameJSON(${Number(id)})`);
  if (!g) throw new Error(`Run #${id} not found`);
  g.status = STATUS_NAME[g.status] ?? g.status;
  return g;
}

export async function activeGameId() {
  return BigInt(await qint(`ActiveGameOf("${me}")`));
}

export async function getGame(id) {
  const g = await rawGame(id);
  return {
    id, status: g.status, row: g.row, pending: g.pending, pendingCol: g.pendingCol, pendingHeight: g.pendingHeight,
    peekUsed: true, peekCol: -1, multiplier: g.multiplierBps / 1e4, points: g.points, raw: g,
  };
}

export async function adopt() { return false; }

/** Columns stepped on so far with their revealed result, oldest first (a pending step is left out). */
export async function path(id) {
  const g = await rawGame(id);
  return g.masks.map((mask, row) => ({ row, col: g.path[row], trap: Boolean((mask >> g.path[row]) & 1) }));
}

function clientSeed() {
  const b = crypto.getRandomValues(new Uint8Array(12));
  return [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
}

/** Start a run. The client seed is mixed into every row, so the house can't pick a board for this player. */
export async function startGame(_stake, onStage = () => {}) {
  const decks = await qint('DecksAvailable()');
  if (decks === 0) throw new Error('The house has no boards ready. Try again in a minute.');
  await call('Start', [clientSeed()], onStage, 'Start run');
  onStage('Waiting for the run to appear onchain…');
  for (let i = 0; i < 20; i++) {
    const id = await activeGameId();
    if (id !== 0n) return id;
    await sleep(1000);
  }
  throw new Error('Run started, but it is not visible yet. Reload to resume it.');
}

/**
 * Step on `col`: the realm records the choice, then the house's resolver reveals this row's seed and
 * the realm decides trap or safe. We poll until the step is resolved.
 */
export async function step(id, col, onStage = () => {}) {
  await call('Step', [col], onStage, 'Step');
  try {
    return await waitResolved(id, onStage);
  } catch (e) {
    e.stepSent = true; // the step is onchain; resolvePending picks it up again
    throw e;
  }
}

export async function resolvePending(id, onStage = () => {}) {
  return waitResolved(id, onStage);
}

async function waitResolved(id, onStage) {
  onStage('The house is revealing this row…');
  const t0 = Date.now();
  for (;;) {
    const g = await rawGame(id);
    if (!g.pending) {
      const trap = g.status === 'Lost';
      if (g.status === 'TimedOut') onStage('The resolver missed its deadline: your run was cashed out');
      return { trap, game: { multiplier: g.multiplierBps / 1e4, row: g.row, status: g.status } };
    }
    if (Date.now() - t0 > 20_000) {
      const h = await height();
      const left = g.pendingHeight + TIMEOUT_BLOCKS - h;
      if (left < 0) {
        await call('ClaimTimeout', [], onStage, 'Claim timeout (counts as safe)');
        continue;
      }
      onStage(`Waiting for the house to reveal… (${left} blocks until you can claim it as safe)`);
    }
    await sleep(900);
  }
}

export async function peek() { throw new Error('No scout peek on Gno.land'); }

export async function cashOut(id, onStage = () => {}) {
  await call('CashOut', [], onStage, 'Cash out');
  return payout(id, onStage);
}

/** Points earned by this run (0 for a lost run). */
export async function payout(id) {
  for (let i = 0; i < 10; i++) {
    const g = await rawGame(id);
    if (g.status !== 'Active') return BigInt(g.points);
    await sleep(800);
  }
  return 0n;
}

export async function forfeit(id, onStage = () => {}) {
  await call('Forfeit', [], onStage, 'Forfeit run');
}

// ------------------------------------------------------------------ fairness check (in the browser)

const hex = (b) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, '0')).join('');
const unhex = (s) => Uint8Array.from(s.match(/../g) ?? [], (x) => parseInt(x, 16));
const sha = async (bytes) => new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));

/** Same formula as the realm's RowMask (rules.gno). */
export async function rowMask(seed, clientSeed, gameId, row) {
  const tail = new TextEncoder().encode(`|${clientSeed}|${gameId}|${row}`);
  const msg = new Uint8Array(seed.length + tail.length);
  msg.set(seed); msg.set(tail, seed.length);
  const h = await sha(msg);
  let mask = h[0];
  if (row < EASY_ROWS) mask &= h[1];
  mask &= 31;
  if (mask === 31) mask ^= 1 << (h[2] % COLS);
  return mask;
}

/**
 * After the run: wait for the house to publish every seed, then check in the browser that
 * (1) the seeds hash back, link by link, to the commitment fixed before the run, and
 * (2) each row's trap mask follows from its seed + this run's client seed.
 */
export async function revealBoard(id, onStage = () => {}) {
  let g;
  for (let i = 0; ; i++) {
    g = await rawGame(id);
    if (g.seeds.length >= ROWS) break;
    if (i > 90) throw new Error('The house has not published the full board yet. Try again shortly.');
    onStage(`Waiting for the house to publish the board (${g.seeds.length}/${ROWS} rows)…`);
    await sleep(2000);
  }
  onStage('Checking the hash chain in your browser…');
  let prev = g.commitment;
  const masks = [];
  for (let r = 0; r < ROWS; r++) {
    const seed = unhex(g.seeds[r]);
    if (hex(await sha(seed)) !== prev) throw new Error(`Row ${r + 1}: seed does not hash to the committed link`);
    prev = g.seeds[r];
    const m = await rowMask(seed, g.clientSeed, g.id, r);
    if (m !== g.masks[r]) throw new Error(`Row ${r + 1}: recomputed mask differs from the realm's`);
    masks.push(m);
  }
  return { masks, proof: { commitment: g.commitment, clientSeed: g.clientSeed, seeds: g.seeds } };
}

/** The board is already recorded onchain by the house (PublishBoard); nothing to send. */
export async function publishBoard() {}

export const explorer = (addr) => `${CHAIN.gnoweb}/${CHAIN.realm.replace(/^gno\.land\//, '')}:player/${addr}`;
export const gameLink = (id) => `${CHAIN.gnoweb}/${CHAIN.realm.replace(/^gno\.land\//, '')}:game/${id}`;
