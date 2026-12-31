import { Inject, Injectable } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';
import { assertTransition, type StateMachine } from '../../platform/state/state-machine';
import { QueuesService } from './queues.service';

/** M31 task lifecycle (FRD M31: OPEN | IN_PROGRESS | WAITING | DONE | CANCELLED). */
export const TASK_MACHINE: StateMachine = {
  resource: 'm31/wf-tasks',
  edges: [
    { from: 'OPEN', to: 'IN_PROGRESS', event: 'Picked up', guard: '', by: 'Assignee or queue member', rules: '' },
    {
      from: 'IN_PROGRESS',
      to: 'WAITING',
      event: 'Waiting for customer or third party',
      guard: 'SLA paused',
      by: 'Assignee',
      rules: '',
    },
    { from: 'WAITING', to: 'IN_PROGRESS', event: 'Reply received', guard: '', by: 'Assignee or system', rules: '' },
    { from: 'OPEN', to: 'DONE', event: 'Resolved', guard: '', by: 'Assignee', rules: '' },
    { from: 'IN_PROGRESS', to: 'DONE', event: 'Resolved', guard: '', by: 'Assignee', rules: '' },
    { from: 'WAITING', to: 'DONE', event: 'Resolved', guard: '', by: 'Assignee', rules: '' },
    ...['OPEN', 'IN_PROGRESS', 'WAITING'].map((from) => ({
      from,
      to: 'CANCELLED',
      event: 'Not needed',
      guard: 'Reason required',
      by: 'Queue lead',
      rules: '',
    })),
  ],
};

export interface NewTask {
  task_type: string;
  source_module: string;
  record_type: string;
  record_id: string;
  queue_id: string;
  title: string;
  priority?: 'CRITICAL' | 'HIGH' | 'NORMAL' | 'LOW';
  due_minutes: number;
  details: Record<string, unknown>;
  /** Short Arabic text for the staff alert (WhatsApp template parameter). */
  alert_text: string;
}

@Injectable()
export class TasksService {
  constructor(
    @Inject(DB_TOKEN) private readonly db: Kysely<DB>,
    private readonly queues: QueuesService,
  ) {}

  /** Creates and assigns a task, then emits wf.task.created with who to alert (n8n sends the WhatsApp/email alert). */
  async createTx(tx: Tx, ctx: TenantContext, t: NewTask) {
    const assignee = await this.queues.pickAssigneeTx(tx, t.queue_id);
    const task = await tx
      .insertInto('m31.wf_tasks')
      .values({
        task_type: t.task_type,
        source_module: t.source_module,
        record_type: t.record_type,
        record_id: t.record_id,
        queue_id: t.queue_id,
        owner_user_id: assignee?.user_id ?? null,
        title: t.title,
        priority: t.priority ?? 'NORMAL',
        due_at: new Date(Date.now() + t.due_minutes * 60_000),
        details: JSON.stringify(t.details),
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        created_by: ctx.userId,
      })
      .returningAll()
      .executeTakeFirstOrThrow();
    await this.queues.adjustLoadTx(tx, t.queue_id, assignee?.user_id ?? null, +1);
    const targets = assignee ? [assignee] : await this.queues.membersTx(tx, t.queue_id);
    await writeEvent(
      tx,
      'm31',
      ctx,
      'wf.task.created',
      {
        task_id: task.task_id,
        task_type: task.task_type,
        title: task.title,
        priority: task.priority,
        due_at: task.due_at,
        queue_id: t.queue_id,
        owner_user_id: task.owner_user_id,
        alert_text: t.alert_text,
        notify: targets.map((m) => ({
          user_id: m.user_id,
          name: m.display_name,
          mobile: m.notify_whatsapp ? m.mobile : null,
          email: m.notify_email ? m.email : null,
        })),
        details: t.details,
      },
      { correlationId: task.task_id },
    );
    return task;
  }

  list(ctx: TenantContext, f: { status?: string; queue_id?: string; mine?: boolean }) {
    return withTenant(this.db, ctx, async (tx) => {
      let q = tx
        .selectFrom('m31.wf_tasks as t')
        .leftJoin('m31.wf_queues as q', 'q.queue_id', 't.queue_id')
        .select([
          't.task_id',
          't.task_type',
          't.title',
          't.status',
          't.priority',
          't.due_at',
          't.owner_user_id',
          't.queue_id',
          't.record_type',
          't.record_id',
          't.details',
          't.created_at',
          't.row_version',
          't.escalated',
          't.escalated_at',
          'q.code as queue_code',
          'q.name_ar as queue_name_ar',
        ])
        .where('t.company_id', '=', ctx.companyId)
        .orderBy('t.created_at', 'desc')
        .limit(200);
      if (f.status) q = q.where('t.status', '=', f.status);
      else q = q.where('t.status', 'not in', ['DONE', 'CANCELLED']);
      if (f.queue_id) q = q.where('t.queue_id', '=', f.queue_id);
      if (f.mine) q = q.where('t.owner_user_id', '=', ctx.userId);
      return { items: await q.execute() };
    });
  }

  transition(ctx: TenantContext, taskId: string, b: { to: string; reason?: string; row_version: number }) {
    return withTenant(this.db, ctx, async (tx) => {
      const t = await tx
        .selectFrom('m31.wf_tasks')
        .selectAll()
        .where('task_id', '=', taskId)
        .forUpdate()
        .executeTakeFirst();
      if (!t) throw new AppError(404, 'WF-E404', 'Task not found.', 'المهمة غير موجودة.');
      if (t.row_version !== b.row_version)
        throw new AppError(412, 'GEN-E412', 'The task changed; reload it.', 'المهمة اتعدلت، حدّث الصفحة.');
      assertTransition(TASK_MACHINE, t.status, b.to);
      if (b.to === 'CANCELLED' && !b.reason)
        throw new AppError(422, 'WF-E010', 'A reason is required to cancel.', 'السبب مطلوب للإلغاء.', 'reason');
      const updated = await tx
        .updateTable('m31.wf_tasks')
        .set({
          status: b.to,
          owner_user_id: t.owner_user_id ?? ctx.userId,
          updated_at: new Date(),
          row_version: t.row_version + 1,
        })
        .where('task_id', '=', taskId)
        .returningAll()
        .executeTakeFirstOrThrow();
      if (['DONE', 'CANCELLED'].includes(b.to)) await this.queues.adjustLoadTx(tx, t.queue_id, t.owner_user_id, -1);
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_tasks',
        recordId: taskId,
        action: 'TRANSITION',
        old: { status: t.status },
        new: { status: b.to },
        reason: b.reason,
      });
      await writeEvent(
        tx,
        'm31',
        ctx,
        `wf.task.${b.to.toLowerCase()}`,
        { task_id: taskId, from: t.status, to: b.to, record_type: t.record_type, record_id: t.record_id },
        { correlationId: taskId },
      );
      return updated;
    });
  }

  async openCountTx(tx: Tx, ctx: TenantContext) {
    const r = await tx
      .selectFrom('m31.wf_tasks')
      .select((eb) => eb.fn.countAll<string>().as('n'))
      .where('company_id', '=', ctx.companyId)
      .where('status', 'not in', ['DONE', 'CANCELLED'])
      .executeTakeFirstOrThrow();
    return Number(r.n);
  }
}
