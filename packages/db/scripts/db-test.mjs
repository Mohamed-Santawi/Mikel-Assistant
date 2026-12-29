// Runs db/tests/*.sql against DATABASE_URL_OWNER (no psql needed). Each test file rolls itself back.
import { readdirSync, readFileSync, existsSync } from 'node:fs';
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
let failed = 0;
for (const f of readdirSync(join(root, 'db/tests'))
  .filter((x) => x.endsWith('.sql'))
  .sort()) {
  const client = new pg.Client({ connectionString: process.env.DATABASE_URL_OWNER });
  await client.connect();
  try {
    const res = await client.query(readFileSync(join(root, 'db/tests', f), 'utf8'));
    const rows = (Array.isArray(res) ? res : [res]).flatMap((r) => r.rows ?? []);
    console.log(
      `${f}: ${
        rows
          .map((r) => r.result)
          .filter(Boolean)
          .join(' ') || 'ok'
      }`,
    );
  } catch (e) {
    failed++;
    console.error(`${f}: FAILED — ${e.message}`);
    await client.query('ROLLBACK').catch(() => {});
  } finally {
    await client.end();
  }
}
process.exit(failed ? 1 : 0);
