// Test tool: seal a profile for a device code and drop it in a relay box.
//   node send.mjs <relay url> <code> <host> <user> <pass> [name] [admin token]
//   node send.mjs <relay url> <code> --m3u <url> [name] [admin token]
//   node send.mjs <relay url> <code> --raw <base64 body> [admin token]   (any body, e.g. sealed with another code)
import { normalize, keys, seal } from './relay.mjs';

const [relay, typed, a, b, c, d, e] = process.argv.slice(2);
const code = normalize(typed || '');
if (!relay || !code) { console.error('usage: node send.mjs <relay url> <code> <host> <user> <pass> [name] [token]'); process.exit(2); }
let body, token;
if (a === '--raw') { body = b; token = c; }
else if (a === '--m3u') { body = seal(code, { v: 1, type: 'm3u', name: c || 'Liste', url: b, sent: Math.floor(Date.now() / 1000) }); token = d; }
else { body = seal(code, { v: 1, type: 'xtream', name: d || 'Serveur', host: a, user: b, pass: c, sent: Math.floor(Date.now() / 1000) }); token = e; }
token = token || process.env.RELAY_ADMIN_TOKEN || 'test-admin-token-0123456789abcdef';
const id = keys(code).id;
const r = await fetch(`${relay.replace(/\/$/, '')}/v1/box/${id}`, { method: 'PUT', body, headers: { authorization: 'Bearer ' + token } });
console.log(`PUT boîte ${id.slice(0, 12)}… → ${r.status}`);
if (a === '--raw') process.exit(r.ok ? 0 : 1);
console.log('corps scellé (pour --raw) :', body);
process.exit(r.ok ? 0 : 1);
