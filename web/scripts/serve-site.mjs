// Serve the built site (or the source folder in dev mode) locally.
//   node scripts/serve-site.mjs [dir] [port]
// Dev mode (`DEV=1 node scripts/serve-site.mjs . 5173`): serves web/ as-is, never cached.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const dir = path.resolve(here, '..', process.argv[2] ?? 'dist');
const port = Number(process.argv[3] ?? process.env.PORT ?? 5180);
const dev = process.env.DEV === '1';
const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.json': 'application/json',
  '.wasm': 'application/wasm', '.glb': 'model/gltf-binary', '.woff2': 'font/woff2', '.woff': 'font/woff', '.png': 'image/png' };

http.createServer((req, res) => {
  const url = decodeURIComponent(new URL(req.url, 'http://x').pathname);
  let file = path.join(dir, url.endsWith('/') ? url + 'index.html' : url);
  if (!file.startsWith(dir) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) { res.writeHead(404); return res.end('not found'); }
  res.writeHead(200, {
    'Content-Type': TYPES[path.extname(file)] ?? 'application/octet-stream',
    ...(dev ? { 'Cache-Control': 'no-store' } : {}),
  });
  fs.createReadStream(file).pipe(res);
}).listen(port, '127.0.0.1', () => console.log(`serving ${dir} on http://localhost:${port}`));
