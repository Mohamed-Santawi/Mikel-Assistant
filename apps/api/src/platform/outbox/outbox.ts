import { randomUUID } from 'node:crypto';
import { sql, type TenantContext, type Tx } from '@ea/db';

/**
 * Writes an event to the module's outbox in the caller's transaction (rule: same transaction as the change).
 * The relay publishes it later; receivers dedupe on idempotency_key.
 */
export async function writeEvent(
  tx: Tx,
  schema: string,
  ctx: TenantContext,
  eventName: string,
  data: Record<string, unknown>,
  opts: { correlationId?: string; idempotencyKey?: string; schemaVersion?: number } = {},
): Promise<string> {
  if (!/^m\d{2}$/.test(schema)) throw new Error(`bad schema ${schema}`);
  const eventId = randomUUID();
  const envelope = {
    event_name: eventName,
    event_id: eventId,
    idempotency_key: opts.idempotencyKey ?? eventId,
    schema_version: opts.schemaVersion ?? 1,
    tenant_id: ctx.tenantId,
    company_id: ctx.companyId,
    occurred_at: new Date().toISOString(),
    actor: { kind: ctx.actorKind, id: ctx.userId },
    correlation_id: opts.correlationId,
    data,
  };
  await sql`INSERT INTO ${sql.table(`${schema}.outbox`)} (event_id, event_name, correlation_id, envelope, tenant_id, company_id)
            VALUES (${eventId}, ${eventName}, ${opts.correlationId ?? null}, ${JSON.stringify(envelope)}::jsonb, ${ctx.tenantId}, ${ctx.companyId})`.execute(
    tx,
  );
  return eventId;
}
