/**
 * Outbox relay (ADR 0003). Runs as ea_relay (reads all tenants' outbox through the relay_all policy) and delivers every module's outbox in order:
 *   - to HTTP subscribers (n8n webhooks) whose pattern matches the event name, signed with HMAC-SHA256;
 *   - published_at is set when all matching subscribers accepted it (2xx); otherwise attempts/last_error grow
 *     and the event is retried with backoff. After MAX_ATTEMPTS it stays unpublished and is reported in the log.
 *
 * EVENT_WEBHOOKS='[{"match":"api.message.outbound_requested","url":"http://localhost:5678/webhook/ea-outbound"},
 *                  {"match":"wf.task.created","url":"http://localhost:5678/webhook/ea-staff-alert"},
 *                  {"match":"prc.spot.requested","url":"http://localhost:5678/webhook/ea-rfq-send"}]'
 * Run: pnpm --filter @ea/api relay
 */
import { createHmac } from 'node:crypto';
import { Pool } from 'pg';

interface Sub {
  match: string;
  url: string;
}
const MAX_ATTEMPTS = 10;
const subs: Sub[] = JSON.parse(process.env.EVENT_WEBHOOKS || '[]');
const secret = process.env.RELAY_SIGNING_SECRET || 'dev-secret-change-me';
const pool = new Pool({ connectionString: process.env.DATABASE_URL_RELAY, max: 2 });
const interval = Number(process.env.RELAY_INTERVAL_MS || 1000);

export const matches = (pattern: string, name: string) =>
  new RegExp(
    '^' +
      pattern
        .split('*')
        .map((p) => p.replace(/[.+?^${}()|[\]\\]/g, '\\$&'))
        .join('.*') +
      '$',
  ).test(name);

async function deliver(sub: Sub, body: string): Promise<void> {
  const ts = Math.floor(Date.now() / 1000).toString();
  const sig = createHmac('sha256', secret).update(`${ts}.${body}`).digest('hex');
  const res = await fetch(sub.url, {
    method: 'POST',
    body,
    signal: AbortSignal.timeout(10_000),
    headers: { 'content-type': 'application/json', 'x-ea-timestamp': ts, 'x-ea-signature': `sha256=${sig}` },
  });
  if (!res.ok) throw new Error(`${sub.url} → HTTP ${res.status}`);
}

export async function tick(): Promise<number> {
  const { rows: schemas } = await pool.query<{ nspname: string }>(
    "SELECT nspname FROM pg_namespace WHERE nspname ~ '^m[0-9]{2}$' ORDER BY 1",
  );
  let sent = 0;
  for (const { nspname: s } of schemas) {
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      // Oldest first; skip rows another relay holds; wait 2^attempts seconds between retries.
      const { rows } = await client.query(
        `SELECT event_id, event_name, envelope, attempts FROM ${s}.outbox
         WHERE published_at IS NULL AND attempts < $1 AND (attempts = 0 OR created_at + make_interval(secs => power(2, attempts)) < now())
         ORDER BY created_at LIMIT 50 FOR UPDATE SKIP LOCKED`,
        [MAX_ATTEMPTS],
      );
      for (const e of rows) {
        const targets = subs.filter((x) => matches(x.match, e.event_name));
        try {
          const body = JSON.stringify(e.envelope);
          for (const t of targets) await deliver(t, body);
          await client.query(`UPDATE ${s}.outbox SET published_at = now() WHERE event_id = $1`, [e.event_id]);
          if (targets.length) sent++;
        } catch (err) {
          await client.query(`UPDATE ${s}.outbox SET attempts = attempts + 1, last_error = $2 WHERE event_id = $1`, [
            e.event_id,
            String(err).slice(0, 500),
          ]);
          if (e.attempts + 1 >= MAX_ATTEMPTS)
            console.error(`[relay] giving up on ${s} ${e.event_name} ${e.event_id}: ${err}`);
        }
      }
      await client.query('COMMIT');
    } catch (err) {
      await client.query('ROLLBACK');
      console.error(`[relay] ${s}:`, err);
    } finally {
      client.release();
    }
  }
  return sent;
}

/** Starts the delivery loop. Runs on its own (pnpm relay) or inside the API when RELAY_IN_API=true. */
export function startRelay() {
  if (!process.env.DATABASE_URL_RELAY) throw new Error('DATABASE_URL_RELAY is not set');
  console.log(`[relay] ${subs.length} subscriber(s), every ${interval} ms`);
  let busy = false;
  setInterval(async () => {
    if (busy) return;
    busy = true;
    try {
      const n = await tick();
      if (n) console.log(`[relay] delivered ${n}`);
    } catch (err) {
      console.error('[relay]', String(err)); // e.g. database unreachable: try again next tick
    } finally {
      busy = false;
    }
  }, interval);
}

if (require.main === module) startRelay();
