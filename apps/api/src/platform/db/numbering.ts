import { sql, type Tx } from '@ea/db';

/**
 * Next readable number, never reused: nextNumber(tx, 'EA-AF', 5) → 'EA-AF-2027-00042'.
 * yearly=false gives 'CUST-00042' style numbers.
 */
export async function nextNumber(tx: Tx, series: string, width = 5, yearly = true): Promise<string> {
  const period = yearly ? String(new Date().getUTCFullYear()) : 'ALL';
  const { rows } = await sql<{ n: string }>`SELECT core.next_number(${series}, ${period}) AS n`.execute(tx);
  const n = String(rows[0]!.n).padStart(width, '0');
  return yearly ? `${series}-${period}-${n}` : `${series}-${n}`;
}

/** Records an Idempotency-Key for this tenant; throws 409 when it was already used. */
export async function claimIdempotencyKey(
  tx: Tx,
  schema: string,
  tenantId: string,
  key: string,
  what: string,
): Promise<boolean> {
  if (!/^m\d{2}$/.test(schema)) throw new Error(`bad schema ${schema}`);
  const res = await sql`INSERT INTO ${sql.table(`${schema}.inbox`)} (idempotency_key, event_name, tenant_id, consumer)
                        VALUES (${key}, ${what}, ${tenantId}, 'api') ON CONFLICT DO NOTHING`.execute(tx);
  return Number(res.numAffectedRows ?? 0) === 1;
}
