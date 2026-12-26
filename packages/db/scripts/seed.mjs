// Loads db/seed/demo.sql as the database owner. Development and demos only.
import { readFileSync, existsSync } from 'node:fs';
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
if (process.env.NODE_ENV === 'production') throw new Error('Refusing to load demo data in production');
const client = new pg.Client({ connectionString: process.env.DATABASE_URL_OWNER });
await client.connect();
await client.query(readFileSync(join(root, 'db/seed/demo.sql'), 'utf8'));
await client.end();
console.log('demo data loaded');
