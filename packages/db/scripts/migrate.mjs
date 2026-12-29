// Applies db/migrations/*.sql in order, once each, as the database owner.
// Usage: pnpm db:migrate   (reads DATABASE_URL_OWNER from .env or the environment)
import { readdirSync, readFileSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
if (existsSync(join(root, '.env'))) {
  for (const line of readFileSync(join(root, '.env'), 'utf8').split('\n')) {
    const m = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/);
    if (m && !process.env[m[1]]) process.env[m[1]] = m[2];
  }
}
const url = process.env.DATABASE_URL_OWNER;
if (!url) throw new Error('DATABASE_URL_OWNER is not set');

const client = new pg.Client({ connectionString: url });
await client.connect();
await client.query(`CREATE TABLE IF NOT EXISTS public.schema_migrations (
  file text PRIMARY KEY, sha256 char(64) NOT NULL, applied_at timestamptz NOT NULL DEFAULT now())`);
const done = new Map(
  (await client.query('SELECT file, sha256 FROM public.schema_migrations')).rows.map((r) => [r.file, r.sha256]),
);
const dir = join(root, 'db/migrations');
for (const file of readdirSync(dir)
  .filter((f) => f.endsWith('.sql'))
  .sort()) {
  const sql = readFileSync(join(dir, file), 'utf8');
  const sha = createHash('sha256').update(sql).digest('hex');
  if (done.has(file)) {
    if (done.get(file) !== sha) throw new Error(`${file} changed after it was applied. Add a new migration instead.`);
    continue;
  }
  process.stdout.write(`applying ${file} … `);
  await client.query(sql);
  await client.query('INSERT INTO public.schema_migrations (file, sha256) VALUES ($1, $2)', [file, sha]);
  console.log('done');
}
// Passwords for the login roles: EA_APP_PASSWORD / EA_RELAY_PASSWORD from .env, or the local defaults.
// On a database reachable from the internet (Supabase) ALWAYS set strong values in .env.
const pw = { ea_app: process.env.EA_APP_PASSWORD, ea_relay: process.env.EA_RELAY_PASSWORD };
if (process.env.NODE_ENV === 'production' && (!pw.ea_app || !pw.ea_relay))
  throw new Error('Set EA_APP_PASSWORD and EA_RELAY_PASSWORD');
for (const [role, value] of Object.entries(pw)) {
  const password = value || `${role}_dev`;
  await client.query(`ALTER ROLE ${role} PASSWORD '${password.replace(/'/g, "''")}'`);
}
await client.end();
console.log('migrations up to date');
