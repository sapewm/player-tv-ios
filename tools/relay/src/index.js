// Player TV relay — Cloudflare Worker + Durable Object. A mailbox of sealed profiles, keyed by a box id derived from
// a device's code. It never sees a code, a server, a user name or a password: only the box id (64 hex) and an encrypted
// body.
//   PUT    /v1/box/<id>   Authorization: Bearer <ADMIN_TOKEN>   body = sealed profile (base64 text, ≤ 8 KB) → 204
//   GET    /v1/box/<id>   → 200 body, or 404                    (the device polls while it waits)
//   DELETE /v1/box/<id>   → 204                                 (the device, once the profile is handled)
//   GET    /v1/ping       → 200 « ok »
// One Durable Object per box (strongly consistent: a PUT is seen by the next GET, a DELETE is final — unlike KV, whose
// edge caches can hide a new value or show a deleted one for about a minute). Each body expires after 24 h (alarm).
const TTL_MS = 24 * 3600 * 1000;
const MAX = 8192;
const ID = /^[0-9a-f]{64}$/;

function res(status, body = null, extra = {}) {
  return new Response(body, { status, headers: { 'cache-control': 'no-store', 'content-type': 'text/plain; charset=utf-8', ...extra } });
}

async function same(a, b) {
  // Constant-time comparison of two strings (via their SHA-256).
  const enc = new TextEncoder();
  const [x, y] = await Promise.all([crypto.subtle.digest('SHA-256', enc.encode(a)), crypto.subtle.digest('SHA-256', enc.encode(b))]);
  const u = new Uint8Array(x), v = new Uint8Array(y);
  let d = 0; for (let i = 0; i < u.length; i++) d |= u[i] ^ v[i];
  return d === 0;
}

/** One box. Storage: « body » and « expires » (ms). */
export class Box {
  constructor(state) { this.state = state; }
  async fetch(request) {
    const s = this.state.storage;
    if (request.method === 'GET') {
      const [body, expires] = [await s.get('body'), await s.get('expires')];
      if (body == null || (expires && expires < Date.now())) return res(404);
      return res(200, body);
    }
    if (request.method === 'PUT') {
      const expires = Date.now() + TTL_MS;
      await s.put({ body: await request.text(), expires });
      await s.setAlarm(expires);
      return res(204);
    }
    if (request.method === 'DELETE') { await s.deleteAlarm(); await s.deleteAll(); return res(204); }
    return res(405);
  }
  async alarm() { await this.state.storage.deleteAll(); }
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/v1/ping') return res(200, 'ok');
    const m = url.pathname.match(/^\/v1\/box\/([^/]+)$/);
    if (!m) return res(404);
    const id = m[1];
    if (!ID.test(id)) return res(400, 'bad id');
    if (!['GET', 'PUT', 'DELETE'].includes(request.method)) return res(405, null, { allow: 'GET, PUT, DELETE' });

    let body = null;
    if (request.method === 'PUT') {
      const auth = request.headers.get('authorization') || '';
      if (!env.ADMIN_TOKEN || env.ADMIN_TOKEN.length < 24 || !(await same(auth, 'Bearer ' + env.ADMIN_TOKEN))) return res(401);
      body = (await request.text()).trim();
      if (body.length === 0 || body.length > MAX || !/^[A-Za-z0-9+/=]+$/.test(body)) return res(400, 'bad body');
    }
    const stub = env.BOX.get(env.BOX.idFromName(id));
    return stub.fetch(new Request('https://box/' + id, { method: request.method, body }));
  },
};
