// Dev-only stand-in for the Adena wallet, for testing the frontend against a local gnodev chain.
// The page loads web/dev-wallet.js (only on localhost with ?devwallet=1), which forwards DoContract
// calls here; this server signs them with a throwaway local test key through gnokey.
//
//   DEV_KEY=player1 DEV_HOME=/tmp/ows-dev-keys DEV_PASSWORD=devpass node scripts/dev-wallet.mjs
//
// It refuses any chain other than gnodev's "dev" and only listens on 127.0.0.1. Never point it at real keys.
import http from 'node:http';
import { execFile } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';

const KEY = process.env.DEV_KEY ?? 'player1';
const HOME = process.env.DEV_HOME ?? '/tmp/ows-dev-keys';
const PASSWORD = process.env.DEV_PASSWORD ?? '';
const REMOTE = process.env.DEV_REMOTE ?? '127.0.0.1:26657';
const PORT = Number(process.env.DEV_PORT ?? 5199);
const GNOKEY = process.env.DEV_GNOKEY ?? path.join(os.homedir(), 'go/bin/gnokey');

function gnokey(args, input) {
  return new Promise((resolve) => {
    const p = execFile(GNOKEY, args, { timeout: 30_000 }, (err, stdout, stderr) => resolve({ ok: !err, out: `${stdout}${stderr}` }));
    if (input !== undefined) { p.stdin.write(input); p.stdin.end(); }
  });
}

const address = (await gnokey(['list', '-home', HOME])).out
  .split('\n').find((l) => l.includes(`. ${KEY} (`))?.match(/addr: (g1\w+)/)?.[1];
if (!address) { console.error(`key ${KEY} not found in ${HOME}`); process.exit(1); }

const send = (res, code, body) => {
  res.writeHead(code, { 'content-type': 'application/json', 'access-control-allow-origin': '*', 'access-control-allow-headers': 'content-type' });
  res.end(JSON.stringify(body));
};

http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') return send(res, 204, {});
  if (req.url === '/account') return send(res, 200, { address, chainId: 'dev' });
  if (req.url !== '/call' || req.method !== 'POST') return send(res, 404, {});
  let body = '';
  for await (const c of req) body += c;
  const { pkg_path: pkg, func, args = [], gasWanted = 20_000_000, gasFee = 20_000 } = JSON.parse(body);
  const argv = ['maketx', 'call', '-pkgpath', pkg, '-func', func, ...args.flatMap((a) => ['-args', String(a)]),
    '-gas-fee', `${gasFee}ugnot`, '-gas-wanted', String(gasWanted), '-broadcast', '-chainid', 'dev',
    '-remote', REMOTE, '-home', HOME, '-insecure-password-stdin', KEY];
  const r = await gnokey(argv, `${PASSWORD}\n`);
  const clean = r.out.replace(/Enter password\.\s*/g, '');
  console.log(`${func}(${args.join(', ')}) → ${r.ok ? 'ok' : 'FAILED'}`);
  if (!r.ok) return send(res, 200, { status: 'failure', type: 'TRANSACTION_FAILED', message: clean.slice(0, 2000) });
  send(res, 200, { status: 'success', data: { hash: clean.match(/TX HASH:\s+(\S+)/)?.[1], height: clean.match(/HEIGHT:\s+(\d+)/)?.[1] } });
}).listen(PORT, '127.0.0.1', () => console.log(`dev wallet for ${KEY} (${address}) on http://127.0.0.1:${PORT}`));
