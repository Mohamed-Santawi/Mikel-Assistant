import { Inject, Injectable, Logger, type OnApplicationBootstrap, type OnApplicationShutdown } from '@nestjs/common';
import { sql, withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';

export const SYSTEM_USER = '00000000-0000-0000-0000-000000000000';

/**
 * Escalates overdue tasks (FR-WF: SLA). Every ESCALATION_INTERVAL_MS (default 60 s) it looks for OPEN / IN_PROGRESS
 * tasks past due_at that were not escalated yet, marks them, raises NORMAL/LOW to HIGH and alerts the queue leads
 * (or, without leads, the company's operations managers and administrators). WAITING tasks are paused, not escalated.
 * Safe with several API instances: rows are taken with FOR UPDATE SKIP LOCKED.
 */
@Injectable()
export class EscalationService implements OnApplicationBootstrap, OnApplicationShutdown {
  private readonly log = new Logger('Escalation');
  private timer?: NodeJS.Timeout;
  private busy = false;

  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  onApplicationBootstrap() {
    if (process.env.ESCALATION_ENABLED === 'false' || process.env.NODE_ENV === 'test') return;
    const every = Number(process.env.ESCALATION_INTERVAL_MS || 60_000);
    this.timer = setInterval(() => void this.run(), every);
    this.log.log(`overdue tasks checked every ${every / 1000} s`);
  }

  onApplicationShutdown() {
    if (this.timer) clearInterval(this.timer);
  }

  /** One pass over every tenant. Returns how many tasks were escalated. */
  async run(): Promise<number> {
    if (this.busy) return 0;
    this.busy = true;
    let n = 0;
    try {
      const { rows } = await sql<{ tenant_id: string; company_ids: string[] }>`
        SELECT * FROM core.scheduler_scopes()`.execute(this.db);
      for (const s of rows) {
        for (const companyId of s.company_ids) {
          const ctx: TenantContext = {
            tenantId: s.tenant_id,
            companyIds: s.company_ids,
            companyId,
            userId: SYSTEM_USER,
            actorKind: 'SYSTEM',
            roles: [],
          };
          n += await withTenant(this.db, ctx, (tx) => this.escalateTx(tx, ctx));
        }
      }
      if (n) this.log.log(`escalated ${n} task(s)`);
    } catch (e) {
      this.log.error(String(e));
    } finally {
      this.busy = false;
    }
    return n;
  }

  async escalateTx(tx: Tx, ctx: TenantContext): Promise<number> {
    const due = await tx
      .selectFrom('m31.wf_tasks')
      .selectAll()
      .where('company_id', '=', ctx.companyId)
      .where('status', 'in', ['OPEN', 'IN_PROGRESS'])
      .where('escalated', '=', false)
      .where('due_at', '<', new Date())
      .orderBy('due_at')
      .limit(100)
      .forUpdate()
      .skipLocked()
      .execute();
    for (const t of due) {
      const priority = ['NORMAL', 'LOW'].includes(t.priority) ? 'HIGH' : t.priority;
      await tx
        .updateTable('m31.wf_tasks')
        .set({
          escalated: true,
          escalated_at: new Date(),
          priority,
          updated_at: new Date(),
          row_version: t.row_version + 1,
        })
        .where('task_id', '=', t.task_id)
        .execute();
      const notify = await this.whoToTellTx(tx, ctx, t.queue_id);
      const owner = t.owner_user_id
        ? await tx
            .selectFrom('core.users')
            .select('display_name')
            .where('user_id', '=', t.owner_user_id)
            .executeTakeFirst()
        : undefined;
      const late = Math.max(1, Math.round((Date.now() - new Date(t.due_at).getTime()) / 60_000));
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_tasks',
        recordId: t.task_id,
        action: 'UPDATE',
        old: { escalated: false, priority: t.priority },
        new: { escalated: true, priority },
        reason: 'SLA: past due',
      });
      await writeEvent(
        tx,
        'm31',
        ctx,
        'wf.task.escalated',
        {
          task_id: t.task_id,
          task_type: t.task_type,
          title: t.title,
          priority,
          due_at: t.due_at,
          queue_id: t.queue_id,
          owner_user_id: t.owner_user_id,
          subject: `مهمة متأخرة: ${t.title ?? t.task_type}`,
          alert_text: `⚠️ مهمة متأخرة ${late} دقيقة: ${t.title ?? t.task_type}${owner ? ` — مع ${owner.display_name}` : ' — لسه ماحدش استلمها'}`,
          notify,
        },
        { correlationId: t.task_id },
      );
    }
    return due.length;
  }

  /** Queue leads; if the queue has none (or the task has no queue), operations managers and administrators. */
  private async whoToTellTx(tx: Tx, ctx: TenantContext, queueId: string | null) {
    if (queueId) {
      const leads = await tx
        .selectFrom('m31.wf_queue_members')
        .select(['user_id', 'display_name', 'mobile', 'email', 'notify_whatsapp', 'notify_email'])
        .where('queue_id', '=', queueId)
        .where('is_lead', '=', true)
        .execute();
      if (leads.length) {
        return leads.map((m) => ({
          user_id: m.user_id,
          name: m.display_name,
          mobile: m.notify_whatsapp ? m.mobile : null,
          email: m.notify_email ? m.email : null,
        }));
      }
    }
    const { rows } = await sql<{ user_id: string; display_name: string; mobile: string | null; email: string | null }>`
      SELECT DISTINCT u.user_id, u.display_name, u.mobile, u.email FROM core.users u
      JOIN core.user_roles r ON r.user_id = u.user_id
      WHERE u.status = 'ACTIVE' AND r.company_id = ${ctx.companyId} AND r.role_code IN ('OPM', 'ADM')
        AND r.valid_from <= current_date AND (r.valid_to IS NULL OR r.valid_to >= current_date)`.execute(tx);
    return rows.map((u) => ({ user_id: u.user_id, name: u.display_name, mobile: u.mobile, email: u.email }));
  }
}
