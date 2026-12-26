import { Inject, Injectable } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { nextNumber } from '../../platform/db/numbering';
import { audit } from '../../platform/audit/audit';

export type QueryTopic =
  | 'SHIPMENT_STATUS'
  | 'INVOICE'
  | 'QUOTE_REQUEST'
  | 'QUOTE_STATUS'
  | 'BOOKING_REQUEST'
  | 'COMPLAINT'
  | 'DOCUMENTS'
  | 'OTHER';

/** M27 customer queries (Q-YYYY-NNNNNN): every request a person must handle, from any channel. */
@Injectable()
export class QueriesService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  async createTx(
    tx: Tx,
    ctx: TenantContext,
    q: {
      topic: QueryTopic;
      channel: 'PORTAL' | 'WHATSAPP' | 'EMAIL' | 'PHONE';
      subject: string;
      customer_id?: string | null;
      contact_id?: string | null;
      conversation_id?: string;
      linked_ref?: string | null;
      first_response_minutes: number;
    },
  ) {
    const query_no = await nextNumber(tx, 'Q', 6);
    const row = await tx
      .insertInto('m27.cp_queries')
      .values({
        query_no,
        topic: q.topic,
        channel: q.channel,
        subject: q.subject.slice(0, 300),
        customer_id: q.customer_id ?? null,
        contact_id: q.contact_id ?? null,
        conversation_id: q.conversation_id ?? null,
        linked_ref: q.linked_ref ?? null,
        status: 'OPEN',
        first_response_due: new Date(Date.now() + q.first_response_minutes * 60_000),
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        created_by: ctx.userId,
      })
      .returningAll()
      .executeTakeFirstOrThrow();
    await audit(tx, ctx, {
      module: 'M27',
      table: 'cp_queries',
      recordId: row.cp_query_id,
      action: 'CREATE',
      new: { query_no, topic: q.topic, channel: q.channel },
    });
    return row;
  }

  async linkTaskTx(tx: Tx, queryId: string, taskId: string, assignedTo: string | null) {
    await tx
      .updateTable('m27.cp_queries')
      .set({ task_id: taskId, assigned_to: assignedTo, updated_at: new Date() })
      .where('cp_query_id', '=', queryId)
      .execute();
  }

  async openForConversationTx(tx: Tx, conversationId: string) {
    return tx
      .selectFrom('m27.cp_queries')
      .selectAll()
      .where('conversation_id', '=', conversationId)
      .where('status', 'in', ['OPEN', 'IN_PROGRESS', 'WAITING_CUSTOMER', 'REOPENED'])
      .orderBy('created_at', 'desc')
      .executeTakeFirst();
  }

  list(ctx: TenantContext, status?: string) {
    return withTenant(this.db, ctx, async (tx) => {
      let q = tx
        .selectFrom('m27.cp_queries')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .orderBy('created_at', 'desc')
        .limit(200);
      if (status) q = q.where('status', '=', status);
      return { items: await q.execute() };
    });
  }
}
