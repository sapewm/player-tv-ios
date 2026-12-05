// Runs the real Worker (src/index.js) on this PC for tests, with in-memory Durable Objects.
//   node local.mjs [port] [host]   (default 8787, 127.0.0.1; the Android emulator reaches 127.0.0.1 as 10.0.2.2)
// ADMIN_TOKEN = « test-admin-token-0123456789abcdef » unless the environment variable RELAY_ADMIN_TOKEN is set.
// GET /__boxes lists the box ids holding a body (test helper, local only). Each request is logged (method, id, status).
import http from 'node:http';
import worker, { Box } from './src/index.js';

const port = Number(process.argv[2] || 8787), host = process.argv[3] || '127.0.0.1';

class Storage {   // the part of DurableObjectStorage the Box uses
  constructor() { this.m = new Map(); this.alarmAt = null; }
  async get(k) { return this.m.get(k); }
  async put(k, v) { if (typeof k === 'object') for (const [a, b] of Object.entries(k)) this.m.set(a, b); else this.m.set(k, v); }
  async deleteAll() { this.m.clear(); }
  async setAlarm(t) { this.alarmAt = t; }
  async deleteAlarm() { this.alarmAt = null; }
}
const objects = new Map();   // name -> Box
const BOX = {
  idFromName: (n) => n,
  get: (n) => {
    if (!objects.has(n)) { const st = new Storage(); const b = new Box({ storage: st }); b._st = st; objects.set(n, b); }
    const b = objects.get(n);
    return { fetch: async (req) => { if (b._st.alarmAt && b._st.alarmAt < Date.now()) { await b.alarm(); b._st.alarmAt = null; } return b.fetch(req); } };
  },
};
const env = { BOX, ADMIN_TOKEN: process.env.RELAY_ADMIN_TOKEN || 'test-admin-token-0123456789abcdef' };

http.createServer(async (req, res) => {
  const chunks = []; for await (const c of req) chunks.push(c);
  const t = new Date().toISOString().slice(11, 19);
  if (req.url === '/__boxes') { res.end(JSON.stringify([...objects].filter(([, b]) => b._st.m.has('body')).map(([n]) => n))); return; }
  const r = await worker.fetch(new Request(`http://${req.headers.host}${req.url}`, {
    method: req.method, headers: req.headers, body: ['GET', 'HEAD', 'DELETE'].includes(req.method) ? undefined : Buffer.concat(chunks) }), env);
  console.log(`${t} ${req.method} ${req.url.slice(0, 24)}… → ${r.status}`);
  res.writeHead(r.status, Object.fromEntries(r.headers)); res.end(Buffer.from(await r.arrayBuffer()));
}).listen(port, host, () => console.log(`relais local sur http://${host}:${port}`));
