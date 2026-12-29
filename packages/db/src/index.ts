import { Kysely, PostgresDialect, sql, type Transaction } from 'kysely';
import pg, { Pool } from 'pg';

// DATE columns stay 'YYYY-MM-DD' strings: converting them to JS Date shifts the day in non-UTC time zones.
pg.types.setTypeParser(1082, (v: string) => v);
import type { DB } from './schema';

export type { DB } from './schema';
export { sql };
export type { Kysely } from 'kysely';
export type Tx = Transaction<DB>;

/** Who is acting and where. Comes from the verified token, never from the request body. */
export interface TenantContext {
  tenantId: string;
  companyIds: string[];
  /** Company this request works in (X-Company-Id); must be one of companyIds. */
  companyId: string;
  userId: string;
  actorKind: 'USER' | 'SYSTEM' | 'PARTNER' | 'CUSTOMER';
  /** Role codes the user holds in companyId (core.user_roles), e.g. ['OPS', 'AFM']. */
  roles?: string[];
}

export function createDb(connectionString: string, max = 10): Kysely<DB> {
  return new Kysely<DB>({ dialect: new PostgresDialect({ pool: new Pool({ connectionString, max }) }) });
}

/**
 * Runs fn in one transaction with the row-level security context set (SET LOCAL),
 * so the settings end with the transaction and never leak to the next pooled request.
 * Every API database call goes through here.
 */
export async function withTenant<T>(db: Kysely<DB>, ctx: TenantContext, fn: (tx: Tx) => Promise<T>): Promise<T> {
  return db.transaction().execute(async (tx) => {
    await sql`SELECT set_config('app.tenant_id', ${ctx.tenantId}, true),
                     set_config('app.company_ids', ${'{' + ctx.companyIds.join(',') + '}'}, true)`.execute(tx);
    return fn(tx);
  });
}
