#!/usr/bin/env node
// A small stand-in for Supabase Auth (GoTrue) and Storage for offline tests and demos. NOT for production.
// Same REST paths and JWT shape as Supabase: ES256 tokens, iss <url>/auth/v1, aud "authenticated".
//
//   node tools/auth/mock-supabase-auth.mjs [port]        (default 54321)
//   Then: SUPABASE_URL=http://localhost:54321, any SUPABASE_PUBLISHABLE_KEY,
//         SUPABASE_SERVICE_KEY=mock-service-key-0123456789
// Invitation and recovery "e-mails" are printed to the console and kept at GET /_mock/mail.
import { createServer } from 'node:http';
import { randomUUID, randomBytes } from 'node:crypto';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(fileURLToPath(new URL('../../apps/api/package.json', import.meta.url)));
const { generateKeyPair, exportJWK, SignJWT } = require('jose');

const PORT = Number(process.argv[2] ?? process.env.MOCK_AUTH_PORT ?? 54321);
const BASE = `http://localhost:${PORT}`;
const ISS = `${BASE}/auth/v1`;
const SERVICE_KEY = process.env.MOCK_SERVICE_KEY ?? 'mock-service-key-0123456789';

const { privateKey, publicKey } = await generateKeyPair('ES256');
const jwk = { ...(await exportJWK(publicKey)), kid: 'mock-1', alg: 'ES256', use: 'sig' };

const users = new Map(); // id -> { id, email, password, confirmed, banned, user_metadata }
const refresh = new Map(); // token -> user id
const mail = [];
const buckets = new Set();
const objects = new Map(); // bucket/path -> { data, mime }
const signed = new Map(); // token -> bucket/path

async function session(u) {
  const access_token = await new SignJWT({
    email: u.email,
    role: 'authenticated',
    aal: 'aal1',
    session_id: randomUUID(),
  })
    .setProtectedHeader({ alg: 'ES256', kid: 'mock-1' })
    .setIssuer(ISS)
    .setAudience('authenticated')
    .setSubject(u.id)
    .setIssuedAt()
    .setExpirationTime(process.env.MOCK_TOKEN_TTL ?? '1h')
    .sign(privateKey);
  const refresh_token = randomBytes(16).toString('hex');
  refresh.set(refresh_token, u.id);
  return { access_token, refresh_token, token_type: 'bearer', expires_in: 3600, user: pub(u) };
}
const pub = (u) => ({ id: u.id, email: u.email, user_metadata: u.user_metadata, aud: 'authenticated' });
const byEmail = (e) => [...users.values()].find((u) => u.email === e?.toLowerCase());
async function bearerUser(req) {
  const t = req.headers.authorization?.replace(/^Bearer /, '');
  if (!t) return null;
  const { jwtVerify } = require('jose');
  try {
    const { payload } = await jwtVerify(t, publicKey, { issuer: ISS });
    return users.get(payload.sub) ?? null;
  } catch {
    return null;
  }
}
async function link(u, type, redirect) {
  const s = await session(u);
  const url = `${redirect}#access_token=${s.access_token}&refresh_token=${s.refresh_token}&expires_in=3600&token_type=bearer&type=${type}`;
  mail.push({ to: u.email, type, url, at: new Date().toISOString() });
  console.log(`[mock mail] ${type} → ${u.email}\n  ${url}`);
}

const send = (res, status, body) => {
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(JSON.stringify(body));
};

createServer(async (req, res) => {
  const url = new URL(req.url, BASE);
  const p = url.pathname;
  let body = {};
  let raw = Buffer.alloc(0);
  if (req.method !== 'GET') {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    raw = Buffer.concat(chunks);
    try {
      body = JSON.parse(raw.toString() || '{}');
    } catch {}
  }
  // ---- storage
  if (p.startsWith('/storage/v1/object/sign/') && req.method === 'GET') {
    const key = signed.get(url.searchParams.get('token'));
    const o = key && objects.get(key);
    if (!o) return send(res, 400, { message: 'Invalid signature' });
    res.writeHead(200, {
      'content-type': o.mime,
      'content-disposition': `attachment; filename="${encodeURIComponent(url.searchParams.get('download') ?? 'file')}"`,
    });
    return res.end(o.data);
  }
  if (p.startsWith('/storage/v1/')) {
    if (req.headers.apikey !== SERVICE_KEY)
      return send(res, 403, { statusCode: '403', message: 'service key required' });
    if (p === '/storage/v1/bucket' && req.method === 'POST') {
      if (buckets.has(body.id))
        return send(res, 400, { statusCode: '409', error: 'Duplicate', message: 'The resource already exists' });
      buckets.add(body.id);
      return send(res, 200, { name: body.id });
    }
    const sign = p.match(/^\/storage\/v1\/object\/sign\/([^/]+)\/(.+)$/);
    if (sign && req.method === 'POST') {
      const key = `${sign[1]}/${decodeURIComponent(sign[2])}`;
      if (!objects.has(key)) return send(res, 404, { message: 'Object not found' });
      const token = randomBytes(12).toString('hex');
      signed.set(token, key);
      return send(res, 200, { signedURL: `/object/sign/${sign[1]}/${sign[2]}?token=${token}` });
    }
    const put = p.match(/^\/storage\/v1\/object\/([^/]+)\/(.+)$/);
    if (put && req.method === 'POST') {
      if (!buckets.has(put[1])) return send(res, 404, { statusCode: '404', message: 'Bucket not found' });
      const key = `${put[1]}/${decodeURIComponent(put[2])}`;
      if (objects.has(key)) return send(res, 400, { statusCode: '409', message: 'The resource already exists' });
      objects.set(key, { data: raw, mime: req.headers['content-type'] });
      return send(res, 200, { Key: key });
    }
    return send(res, 404, { message: `mock storage: no route ${req.method} ${p}` });
  }
  const isService = req.headers.apikey === SERVICE_KEY;

  if (p === '/auth/v1/.well-known/jwks.json') return send(res, 200, { keys: [jwk] });
  if (p === '/_mock/mail') return send(res, 200, mail);
  if (!req.headers.apikey) return send(res, 401, { msg: 'No API key found in request' });

  if (p === '/auth/v1/token' && url.searchParams.get('grant_type') === 'password') {
    const u = byEmail(body.email);
    if (!u || u.password !== body.password)
      return send(res, 400, { error_code: 'invalid_credentials', msg: 'Invalid login credentials' });
    if (!u.confirmed) return send(res, 400, { error_code: 'email_not_confirmed', msg: 'Email not confirmed' });
    if (u.banned) return send(res, 400, { error_code: 'user_banned', msg: 'User is banned' });
    return send(res, 200, await session(u));
  }
  if (p === '/auth/v1/token' && url.searchParams.get('grant_type') === 'refresh_token') {
    const id = refresh.get(body.refresh_token);
    refresh.delete(body.refresh_token);
    const u = id && users.get(id);
    if (!u || u.banned) return send(res, 400, { error_code: 'refresh_token_not_found', msg: 'Invalid Refresh Token' });
    return send(res, 200, await session(u));
  }
  if (p === '/auth/v1/user' && req.method === 'GET') {
    const u = await bearerUser(req);
    return u ? send(res, 200, pub(u)) : send(res, 401, { msg: 'invalid JWT' });
  }
  if (p === '/auth/v1/user' && req.method === 'PUT') {
    const u = await bearerUser(req);
    if (!u) return send(res, 401, { msg: 'invalid JWT' });
    if (body.password) {
      if (body.password.length < 6) return send(res, 422, { msg: 'Password should be at least 6 characters' });
      u.password = body.password;
      u.confirmed = true;
    }
    return send(res, 200, pub(u));
  }
  if (p === '/auth/v1/logout') return send(res, 204, {});
  if (p === '/auth/v1/recover') {
    const u = byEmail(body.email);
    if (u) await link(u, 'recovery', url.searchParams.get('redirect_to') ?? BASE);
    return send(res, 200, {});
  }

  // admin (secret key)
  if (!isService && (p === '/auth/v1/invite' || p.startsWith('/auth/v1/admin/'))) {
    return send(res, 401, { msg: 'This endpoint requires a valid service key' });
  }
  if (p === '/auth/v1/invite') {
    if (byEmail(body.email))
      return send(res, 422, { msg: 'A user with this email address has already been registered' });
    const u = {
      id: randomUUID(),
      email: body.email.toLowerCase(),
      password: null,
      confirmed: false,
      banned: false,
      user_metadata: body.data ?? {},
    };
    users.set(u.id, u);
    await link(u, 'invite', url.searchParams.get('redirect_to') ?? BASE);
    return send(res, 200, pub(u));
  }
  if (p === '/auth/v1/admin/users' && req.method === 'POST') {
    if (byEmail(body.email))
      return send(res, 422, { msg: 'A user with this email address has already been registered' });
    const u = {
      id: body.id ?? randomUUID(),
      email: body.email.toLowerCase(),
      password: body.password,
      confirmed: !!body.email_confirm,
      banned: false,
      user_metadata: body.user_metadata ?? {},
    };
    users.set(u.id, u);
    return send(res, 200, pub(u));
  }
  if (p === '/auth/v1/admin/users' && req.method === 'GET') {
    return send(res, 200, { users: [...users.values()].map(pub) });
  }
  const m = p.match(/^\/auth\/v1\/admin\/users\/([0-9a-f-]+)$/);
  if (m && req.method === 'PUT') {
    const u = users.get(m[1]);
    if (!u) return send(res, 404, { msg: 'User not found' });
    if ('ban_duration' in body) u.banned = body.ban_duration !== 'none';
    if (body.password) u.password = body.password;
    return send(res, 200, pub(u));
  }
  send(res, 404, { msg: `mock: no route ${req.method} ${p}` });
}).listen(PORT, () => console.log(`mock Supabase Auth on ${BASE} (service key: ${SERVICE_KEY})`));
