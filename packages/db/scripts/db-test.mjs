// Runs db/tests/*.sql against DATABASE_URL_OWNER. Each test rolls back.
import { readdirSync, readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const env = { ...process.env };
try {
  for (const line of readFileSync(join(root, '.env'), 'utf8').split('\n')) {
    const m = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/);
    if (m && !env[m[1]]) env[m[1]] = m[2];
  }
} catch {}
for (const f of readdirSync(join(root, 'db/tests')).filter((x) => x.endsWith('.sql')).sort()) {
  process.stdout.write(`${f}: `);
  const out = execFileSync('psql', [env.DATABASE_URL_OWNER, '-v', 'ON_ERROR_STOP=1', '-q', '-t', '-f', join(root, 'db/tests', f)], { env, encoding: 'utf8' });
  console.log(out.split('\n').map((s) => s.trim()).filter((s) => s.includes('passed')).join(' ') || 'ok');
}
