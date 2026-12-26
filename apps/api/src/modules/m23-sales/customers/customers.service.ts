import { Inject, Injectable } from '@nestjs/common';
import { sql, withTenant, type DB, type Kysely, type TenantContext } from '@ea/db';
import { DB_TOKEN } from '../../../platform/db/db.module';
import { writeEvent } from '../../../platform/outbox/outbox';
import { AppError } from '../../../platform/errors/app-error';
import type { CreateCustomer } from './customers.schema';

const COLUMNS = [
  'customer_id',
  'customer_code',
  'legal_name_ar',
  'legal_name_en',
  'country_code',
  'cr_number',
  'vat_number',
  'lifecycle_status',
  'payment_type',
  'preferred_language',
  'account_owner_id',
  'party_id',
  'company_id',
  'created_at',
  'updated_at',
  'row_version',
] as const;

@Injectable()
export class CustomersService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  list(ctx: TenantContext, p: { cursor?: string; page_size: number; q?: string }) {
    return withTenant(this.db, ctx, async (tx) => {
      let query = tx
        .selectFrom('m23.customers')
        .select(COLUMNS)
        .where('company_id', '=', ctx.companyId)
        .orderBy('customer_id')
        .limit(p.page_size + 1);
      if (p.cursor) query = query.where('customer_id', '>', p.cursor);
      if (p.q)
        query = query.where((eb) =>
          eb.or([
            eb('legal_name_en', 'ilike', `%${p.q}%`),
            eb('legal_name_ar', 'ilike', `%${p.q}%`),
            eb('customer_code', '=', p.q!),
          ]),
        );
      const rows = await query.execute();
      const more = rows.length > p.page_size;
      const items = more ? rows.slice(0, p.page_size) : rows;
      return { items, next_cursor: more ? items[items.length - 1]!.customer_id : undefined };
    });
  }

  get(ctx: TenantContext, id: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const row = await tx.selectFrom('m23.customers').select(COLUMNS).where('customer_id', '=', id).executeTakeFirst();
      if (!row) throw new AppError(404, 'CRM-E404', 'Customer not found.', 'العميل غير موجود.');
      return row;
    });
  }

  /** Creates a PROSPECT customer, numbers it CUST-NNNNN and emits crm.customer.changed in the same transaction. */
  create(ctx: TenantContext, body: CreateCustomer, idempotencyKey: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const seen = await sql<{
        n: number;
      }>`SELECT 1 AS n FROM m23.inbox WHERE consumer = 'api' AND idempotency_key = ${idempotencyKey}`.execute(tx);
      if (seen.rows.length)
        throw new AppError(
          409,
          'GEN-E010',
          'This request was already processed.',
          'تم تنفيذ هذا الطلب من قبل.',
          'Idempotency-Key',
        );
      await sql`INSERT INTO m23.inbox (idempotency_key, event_name, tenant_id, consumer) VALUES (${idempotencyKey}, 'POST /v1/m23/customers', ${ctx.tenantId}, 'api')`.execute(
        tx,
      );

      const { rows } = await sql<{ n: string }>`SELECT core.next_number('CUST', 'ALL') AS n`.execute(tx);
      const code = `CUST-${String(rows[0]!.n).padStart(5, '0')}`;
      const created = await tx
        .insertInto('m23.customers')
        .values({
          ...body,
          customer_code: code,
          lifecycle_status: 'PROSPECT',
          flags: JSON.stringify({}),
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returning(COLUMNS)
        .executeTakeFirstOrThrow();
      await writeEvent(
        tx,
        'm23',
        ctx,
        'crm.customer.changed',
        { customer_id: created.customer_id, change: 'CREATED' },
        {
          correlationId: created.customer_id,
          idempotencyKey,
        },
      );
      return created;
    });
  }
}
