// Player TV — remote provisioning, reference implementation (Node.js, no dependencies).
// The Android, iOS and PC (PowerShell) clients must produce / accept exactly what this file does:
// see SPEC-RELAY.md and the vectors in vectors.json (node relay.mjs vectors).
import crypto from 'node:crypto';

export const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';   // Crockford base32 (no I, L, O, U)
export const SALT = 'playertv-relay-v1';
export const ITER = 100000;

/** A new device code: 8 symbols (40 bits), from the system's secure random generator. */
export function newCode() {
  const b = crypto.randomBytes(5);
  let n = 0n; for (const x of b) n = (n << 8n) | BigInt(x);
  let s = ''; for (let i = 0; i < 8; i++) { s = ALPHABET[Number(n & 31n)] + s; n >>= 5n; }
  return s;
}
/** As shown: « K7P2-9XQM ». */
export const display = (c) => c.slice(0, 4) + '-' + c.slice(4);
/** What a person typed → the 8 symbols, or null. Case, spaces and dashes ignored; O→0, I and L→1. */
export function normalize(t) {
  const s = t.toUpperCase().replace(/[\s\-_.]/g, '').replace(/O/g, '0').replace(/[IL]/g, '1');
  return /^[0-9A-HJKMNP-TV-Z]{8}$/.test(s) ? s : null;
}
/** PBKDF2-HMAC-SHA256(code, SALT, ITER) → 96 bytes: box id (32) | AES key (32) | HMAC key (32). */
export function keys(code) {
  const k = crypto.pbkdf2Sync(Buffer.from(code, 'utf8'), Buffer.from(SALT, 'utf8'), ITER, 96, 'sha256');
  return { id: k.subarray(0, 32).toString('hex'), enc: k.subarray(32, 64), mac: k.subarray(64, 96) };
}
/** Profile (object) → body (base64 text): 0x01 | IV (16) | AES-256-CBC/PKCS7(JSON UTF-8) | HMAC-SHA256(mac, 0x01|IV|CT). */
export function seal(code, profile, iv = crypto.randomBytes(16)) {
  const { enc, mac } = keys(code);
  const c = crypto.createCipheriv('aes-256-cbc', enc, iv);
  const ct = Buffer.concat([c.update(Buffer.from(JSON.stringify(profile), 'utf8')), c.final()]);
  const head = Buffer.concat([Buffer.from([1]), iv, ct]);
  const tag = crypto.createHmac('sha256', mac).update(head).digest();
  return Buffer.concat([head, tag]).toString('base64');
}
/** Body → profile, or throws (bad version, bad MAC, bad padding, bad JSON). The MAC is checked first, in constant time. */
export function open(code, body) {
  const { enc, mac } = keys(code);
  const b = Buffer.from(body.trim(), 'base64');
  if (b.length < 1 + 16 + 16 + 32 || b[0] !== 1) throw new Error('format');
  const head = b.subarray(0, b.length - 32), tag = b.subarray(b.length - 32);
  if (!crypto.timingSafeEqual(tag, crypto.createHmac('sha256', mac).update(head).digest())) throw new Error('mac');
  const d = crypto.createDecipheriv('aes-256-cbc', enc, head.subarray(1, 17));
  return JSON.parse(Buffer.concat([d.update(head.subarray(17)), d.final()]).toString('utf8'));
}

if (process.argv[2] === 'vectors') {
  const iv = Buffer.from('000102030405060708090a0b0c0d0e0f', 'hex');
  const cases = [
    { code: 'K7P29XQM', profile: { v: 1, type: 'xtream', name: 'Maison', host: 'http://10.0.2.2:8766', user: 'test', pass: 'test', sent: 1764950400 } },
    { code: '00000000', profile: { v: 1, type: 'm3u', name: 'Liste é ع', url: 'http://10.0.2.2:8766/get.php?username=test&password=test&type=m3u_plus', sent: 1764950400 } },
  ];
  const out = cases.map(({ code, profile }) => {
    const k = keys(code);
    const body = seal(code, profile, iv);
    if (JSON.stringify(open(code, body)) !== JSON.stringify(profile)) throw new Error('round trip');
    return { code, display: display(code), boxId: k.id, encKey: k.enc.toString('hex'), macKey: k.mac.toString('hex'),
             iv: iv.toString('hex'), json: JSON.stringify(profile), body };
  });
  const norm = [['k7p2-9xqm', 'K7P29XQM'], [' K7P2 9XQM ', 'K7P29XQM'], ['oiL00000', '01100000'], ['K7P2-9XQ', null], ['K7P2-9XQU', null]];
  for (const [a, b] of norm) if (normalize(a) !== b) throw new Error('normalize ' + a);
  console.log(JSON.stringify({ alphabet: ALPHABET, salt: SALT, iterations: ITER, cases: out, normalize: norm }, null, 2));
}
