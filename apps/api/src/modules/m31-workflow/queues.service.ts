import { Inject, Injectable } from '@nestjs/common';
import { sql, withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';

export interface QueueMember {
  user_id: string;
  display_name: string;
  mobile: string | null;
  email: string | null;
  notify_whatsapp: boolean;
  notify_email: boolean;
  is_lead: boolean;
}

@Injectable()
export class QueuesService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  list(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => {
      const queues = await tx
        .selectFrom('m31.wf_queues')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .orderBy('code')
        .execute();
      const members = await tx
        .selectFrom('m31.wf_queue_members')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .where('active', '=', true)
        .execute();
      return { items: queues.map((q) => ({ ...q, members: members.filter((m) => m.queue_id === q.queue_id) })) };
    });
  }

  create(
    ctx: TenantContext,
    b: {
      code: string;
      name_ar: string;
      name_en: string;
      intents: string[];
      first_response_minutes?: number;
      escalate_after_minutes?: number;
    },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const row = await tx
        .insertInto('m31.wf_queues')
        .values({ ...b, tenant_id: ctx.tenantId, company_id: ctx.companyId, created_by: ctx.userId })
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, { module: 'M31', table: 'wf_queues', recordId: row.queue_id, action: 'CREATE', new: row });
      return row;
    });
  }

  addMember(
    ctx: TenantContext,
    queueId: string,
    b: {
      user_id: string;
      display_name: string;
      mobile?: string;
      email?: string;
      notify_whatsapp?: boolean;
      notify_email?: boolean;
      is_lead?: boolean;
    },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const q = await tx
        .selectFrom('m31.wf_queues')
        .select('queue_id')
        .where('queue_id', '=', queueId)
        .executeTakeFirst();
      if (!q) throw new AppError(404, 'WF-E404', 'Queue not found.', 'الطابور غير موجود.');
      return tx
        .insertInto('m31.wf_queue_members')
        .values({ ...b, queue_id: queueId, tenant_id: ctx.tenantId, company_id: ctx.companyId, created_by: ctx.userId })
        .onConflict((oc) =>
          oc
            .columns(['queue_id', 'user_id'])
            .doUpdateSet({
              active: true,
              mobile: b.mobile ?? null,
              email: b.email ?? null,
              display_name: b.display_name,
            }),
        )
        .returningAll()
        .executeTakeFirstOrThrow();
    });
  }

  /** Queue whose intents include this intent; falls back to CUSTOMER_SERVICE, then any queue. */
  async queueForIntentTx(tx: Tx, ctx: TenantContext, intent: string) {
    const rows = await tx
      .selectFrom('m31.wf_queues')
      .selectAll()
      .where('company_id', '=', ctx.companyId)
      .where('active', '=', true)
      .execute();
    const q =
      rows.find((r) => r.intents.includes(intent)) ?? rows.find((r) => r.code === 'CUSTOMER_SERVICE') ?? rows[0];
    if (!q)
      throw new AppError(
        500,
        'WF-E001',
        'No work queue is set up for this company.',
        'لا يوجد طابور عمل مُعد لهذه الشركة.',
      );
    return q;
  }

  /** Least-loaded active member (leads last); locks the row so two messages cannot pick the same slot. */
  async pickAssigneeTx(tx: Tx, queueId: string) {
    const { rows } = await sql<QueueMember & { member_id: string }>`
      SELECT member_id, user_id, display_name, mobile, email, notify_whatsapp, notify_email, is_lead
      FROM m31.wf_queue_members WHERE queue_id = ${queueId} AND active
      ORDER BY open_tasks, is_lead, created_at LIMIT 1 FOR UPDATE SKIP LOCKED`.execute(tx);
    return rows[0];
  }

  async membersTx(tx: Tx, queueId: string): Promise<QueueMember[]> {
    return tx
      .selectFrom('m31.wf_queue_members')
      .select(['user_id', 'display_name', 'mobile', 'email', 'notify_whatsapp', 'notify_email', 'is_lead'])
      .where('queue_id', '=', queueId)
      .where('active', '=', true)
      .execute();
  }

  async adjustLoadTx(tx: Tx, queueId: string | null, userId: string | null, delta: number) {
    if (!queueId || !userId) return;
    await sql`UPDATE m31.wf_queue_members SET open_tasks = greatest(0, open_tasks + ${delta}) WHERE queue_id = ${queueId} AND user_id = ${userId}`.execute(
      tx,
    );
  }
}
