import { Inject, Injectable } from '@nestjs/common';
import { sql, withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';
import { nextNumber } from '../../platform/db/numbering';
import { assertTransition } from '../../platform/state/state-machine';
import { M31_WF_APPROVALS } from '../../generated/state-machines';

/** Built-in routes used until the company sets its own (same as create-admin.mjs). */
const DEFAULT_ROUTES: Record<string, { name_ar: string; roles: string[] }> = {
  AF_JOB_CANCEL: { name_ar: 'إلغاء شحنة جوية بعد الحجز', roles: ['AFM'] },
};

/** FRD M31 approval state table (FR-WF-011..015), generated from the spec. */
export const APPROVAL_MACHINE = M31_WF_APPROVALS;

export interface Level {
  level: number;
  role: string;
  mode: 'ANY';
  decided_by?: string;
  on_behalf_of?: string | null;
  decision?: string;
  at?: string;
  comment?: string;
}

export interface ApprovalRequest {
  approval_type: string;
  source_module: string;
  record_type: string;
  record_id: string;
  record_version: number;
  /** 0 when the request has no amount (e.g. a cancellation). */
  amount: number;
  currency?: string;
  fx_rate?: number;
  title: string;
  details?: Record<string, unknown>;
}

type Approval = Awaited<ReturnType<ApprovalsService['lockTx']>>;

/**
 * Runs when the last level approves, in the same transaction: the owning module applies the change through its own
 * service (e.g. M01 cancels the job). Registered by that module; M31 never writes another module's tables.
 */
export type OnApproved = (tx: Tx, ctx: TenantContext, a: Approval) => Promise<void>;

@Injectable()
export class ApprovalsService {
  private hooks = new Map<string, OnApproved>();

  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  onApproved(approvalType: string, fn: OnApproved) {
    this.hooks.set(approvalType, fn);
  }

  // ------------------------------------------------------------------ requests
  /** Starts an approval for a record. Earlier open requests for the same record and type are superseded. */
  async requestTx(tx: Tx, ctx: TenantContext, r: ApprovalRequest) {
    const company = await tx
      .selectFrom('core.companies')
      .select('base_currency')
      .where('company_id', '=', ctx.companyId)
      .executeTakeFirstOrThrow();
    const currency = r.currency ?? company.base_currency;
    if (currency !== company.base_currency && !r.fx_rate) {
      throw new AppError(
        422,
        'WF-E031',
        'fx_rate is required for a foreign-currency amount.',
        'سعر الصرف مطلوب للمبالغ بعملة أجنبية.',
        'fx_rate',
      );
    }
    const fx = currency === company.base_currency ? 1 : r.fx_rate!;
    const amountBase = Math.round(r.amount * fx * 100) / 100;

    await this.ensureDefaultRouteTx(tx, ctx, r.approval_type);
    const matrix = await tx
      .selectFrom('m31.wf_matrix')
      .selectAll()
      .where('approval_type', '=', r.approval_type)
      .where('company_id', '=', ctx.companyId)
      .where('active', '=', true)
      .where('effective_from', '<=', sql<Date>`current_date`)
      .where('band_from', '<=', String(amountBase))
      .where('band_to', '>', String(amountBase))
      .where('branch', 'is', null) // branch-specific routes: later, when branches are on the token
      .orderBy('version', 'desc')
      .executeTakeFirst();
    if (!matrix) {
      throw new AppError(
        422,
        'WF-E030',
        `No approval route is set up for ${r.approval_type} at this amount.`,
        'مفيش مسار موافقة متظبط لهذا النوع من الطلبات. راجع مدير النظام (الإعدادات ← مصفوفة الموافقات).',
      );
    }
    const levels: Level[] = (matrix.levels as unknown as { role: string }[]).map((l, i) => ({
      level: i + 1,
      role: l.role,
      mode: 'ANY',
    }));

    // a new request replaces open ones for the same record (FR-WF-011)
    const open = await tx
      .selectFrom('m31.wf_approvals')
      .select(['approval_id', 'status'])
      .where('record_id', '=', r.record_id)
      .where('approval_type', '=', r.approval_type)
      .where('status', 'in', ['PENDING', 'RETURNED'])
      .execute();
    for (const o of open) {
      await tx
        .updateTable('m31.wf_approvals')
        .set({
          status: 'SUPERSEDED',
          resolved_at: new Date(),
          updated_at: new Date(),
          row_version: sql`row_version + 1`,
        })
        .where('approval_id', '=', o.approval_id)
        .execute();
      await this.closeTasksTx(tx, ctx, o.approval_id, 'CANCELLED');
    }

    const approval = await tx
      .insertInto('m31.wf_approvals')
      .values({
        approval_no: await nextNumber(tx, 'APR'),
        approval_type: r.approval_type,
        source_module: r.source_module,
        record_type: r.record_type,
        record_id: r.record_id,
        record_version: r.record_version,
        matrix_version: matrix.version,
        title: r.title,
        details: JSON.stringify(r.details ?? {}),
        amount: String(r.amount),
        currency,
        fx_rate: String(fx),
        amount_base: String(amountBase),
        requested_by: ctx.userId,
        excluded_users: [ctx.userId], // separation of duties: never approve your own request
        levels: JSON.stringify(levels),
        status: 'PENDING',
        current_level: 1,
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        created_by: ctx.userId,
      })
      .returningAll()
      .executeTakeFirstOrThrow();
    await audit(tx, ctx, {
      module: 'M31',
      table: 'wf_approvals',
      recordId: approval.approval_id,
      action: 'CREATE',
      new: { approval_type: r.approval_type, record_id: r.record_id, amount_base: amountBase },
    });
    await writeEvent(
      tx,
      'm31',
      ctx,
      'wf.approval.requested',
      {
        approval_id: approval.approval_id,
        approval_no: approval.approval_no,
        approval_type: r.approval_type,
        record_id: r.record_id,
        title: r.title,
      },
      { correlationId: approval.approval_id },
    );
    await this.openLevelTaskTx(tx, ctx, approval, levels[0]!);
    return approval;
  }

  // ------------------------------------------------------------------ decisions
  decide(
    ctx: TenantContext,
    id: string,
    b: { decision: 'APPROVE' | 'REJECT' | 'RETURN'; comment?: string; row_version: number },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const a = await this.lockTx(tx, id);
      if (a.row_version !== b.row_version)
        throw new AppError(412, 'GEN-E412', 'The request changed; reload it.', 'الطلب اتعدل، حدّث الصفحة.');
      if (a.status !== 'PENDING')
        throw new AppError(
          409,
          'WF-E032',
          'This request is no longer waiting for a decision.',
          'الطلب ده مش مستني قرار.',
        );
      const comment = b.comment?.trim() ?? '';
      if (b.decision !== 'APPROVE' && !comment)
        throw new AppError(422, 'WF-E033', 'A comment is required.', 'اكتب سبب القرار.', 'comment');

      const levels = a.levels as unknown as Level[];
      const level = levels[a.current_level - 1]!;
      const who = await this.eligibilityTx(tx, ctx, a, ctx.userId);
      if (!who.ok) throw new AppError(403, 'WF-E034', who.why_en, who.why_ar);

      const decision = b.decision === 'APPROVE' ? 'APPROVED' : b.decision === 'REJECT' ? 'REJECTED' : 'RETURNED';
      await tx
        .insertInto('m31.wf_decisions')
        .values({
          approval_id: id,
          level: level.level,
          user_id: ctx.userId,
          on_behalf_of: who.onBehalfOf,
          decision,
          comment,
          at: new Date(),
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .execute();
      Object.assign(level, {
        decided_by: ctx.userId,
        on_behalf_of: who.onBehalfOf,
        decision,
        at: new Date().toISOString(),
        comment,
      });
      await this.closeTasksTx(tx, ctx, id, 'DONE');

      const last = a.current_level >= levels.length;
      const to = decision === 'APPROVED' ? (last ? 'APPROVED' : 'PENDING') : decision;
      if (to !== 'PENDING') assertTransition(APPROVAL_MACHINE, a.status, to);
      const upd = await tx
        .updateTable('m31.wf_approvals')
        .set({
          status: to,
          levels: JSON.stringify(levels),
          current_level: to === 'PENDING' ? a.current_level + 1 : a.current_level,
          resolved_at: to === 'PENDING' ? null : new Date(),
          updated_at: new Date(),
          row_version: a.row_version + 1,
        })
        .where('approval_id', '=', id)
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_approvals',
        recordId: id,
        action: decision === 'APPROVED' ? 'APPROVE' : 'TRANSITION',
        old: { status: a.status, level: a.current_level },
        new: { status: to, decision, on_behalf_of: who.onBehalfOf },
        reason: comment || undefined,
      });
      const event = to === 'PENDING' ? 'wf.approval.level_approved' : `wf.approval.${to.toLowerCase()}`;
      await writeEvent(
        tx,
        'm31',
        ctx,
        event,
        {
          approval_id: id,
          approval_no: a.approval_no,
          approval_type: a.approval_type,
          record_id: a.record_id,
          level: level.level,
          decision,
          comment,
          requested_by: a.requested_by,
        },
        { correlationId: id },
      );
      if (to === 'PENDING') await this.openLevelTaskTx(tx, ctx, upd, levels[a.current_level]!);
      if (to === 'APPROVED') await this.hooks.get(a.approval_type)?.(tx, ctx, upd);
      return upd;
    });
  }

  /** Requester withdraws a pending request. */
  cancel(ctx: TenantContext, id: string, b: { reason: string; row_version: number }) {
    return withTenant(this.db, ctx, async (tx) => {
      const a = await this.lockTx(tx, id);
      if (a.row_version !== b.row_version)
        throw new AppError(412, 'GEN-E412', 'The request changed; reload it.', 'الطلب اتعدل، حدّث الصفحة.');
      if (a.requested_by !== ctx.userId)
        throw new AppError(403, 'WF-E035', 'Only the requester can withdraw it.', 'صاحب الطلب بس اللي يقدر يسحبه.');
      assertTransition(APPROVAL_MACHINE, a.status, 'CANCELLED');
      const levels = a.levels as unknown as Level[];
      if (levels[levels.length - 1]?.decision)
        throw new AppError(409, 'WF-E036', 'The last level already decided.', 'آخر مستوى أخد قراره خلاص.');
      await this.closeTasksTx(tx, ctx, id, 'CANCELLED');
      const upd = await this.setStatusTx(tx, a, 'CANCELLED');
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_approvals',
        recordId: id,
        action: 'TRANSITION',
        old: { status: a.status },
        new: { status: 'CANCELLED' },
        reason: b.reason,
      });
      await writeEvent(
        tx,
        'm31',
        ctx,
        'wf.approval.cancelled',
        { approval_id: id, record_id: a.record_id },
        { correlationId: id },
      );
      return upd;
    });
  }

  resubmit(ctx: TenantContext, id: string, b: { row_version: number; record_version?: number }) {
    return withTenant(this.db, ctx, async (tx) => {
      const a = await this.lockTx(tx, id);
      if (a.row_version !== b.row_version)
        throw new AppError(412, 'GEN-E412', 'The request changed; reload it.', 'الطلب اتعدل، حدّث الصفحة.');
      if (a.requested_by !== ctx.userId)
        throw new AppError(
          403,
          'WF-E035',
          'Only the requester can resubmit it.',
          'صاحب الطلب بس اللي يقدر يبعته تاني.',
        );
      assertTransition(APPROVAL_MACHINE, a.status, 'PENDING');
      return this.restartTx(tx, ctx, a, b.record_version ?? a.record_version + 1);
    });
  }

  private async restartTx(tx: Tx, ctx: TenantContext, a: Approval, recordVersion: number) {
    const levels = (a.levels as unknown as Level[]).map((l) => ({ level: l.level, role: l.role, mode: l.mode }));
    const upd = await tx
      .updateTable('m31.wf_approvals')
      .set({
        status: 'PENDING',
        current_level: 1,
        levels: JSON.stringify(levels),
        record_version: recordVersion,
        resolved_at: null,
        updated_at: new Date(),
        row_version: a.row_version + 1,
      })
      .where('approval_id', '=', a.approval_id)
      .returningAll()
      .executeTakeFirstOrThrow();
    await audit(tx, ctx, {
      module: 'M31',
      table: 'wf_approvals',
      recordId: a.approval_id,
      action: 'TRANSITION',
      old: { status: a.status },
      new: { status: 'PENDING' },
    });
    await writeEvent(
      tx,
      'm31',
      ctx,
      'wf.approval.resubmitted',
      { approval_id: a.approval_id, record_id: a.record_id },
      { correlationId: a.approval_id },
    );
    await this.openLevelTaskTx(tx, ctx, upd, levels[0]!);
    return upd;
  }

  /** For the owning module: is this approval APPROVED for this record and type? */
  async assertApprovedTx(tx: Tx, approvalId: string, approvalType: string, recordId: string) {
    const a = await tx
      .selectFrom('m31.wf_approvals')
      .selectAll()
      .where('approval_id', '=', approvalId)
      .executeTakeFirst();
    if (!a || a.approval_type !== approvalType || a.record_id !== recordId || a.status !== 'APPROVED') {
      throw new AppError(409, 'WF-E037', 'There is no approved request for this.', 'مفيش موافقة معتمدة على الطلب ده.');
    }
    return a;
  }

  // ------------------------------------------------------------------ reading
  list(ctx: TenantContext, box: 'inbox' | 'mine' | 'all', recordId?: string) {
    return withTenant(this.db, ctx, async (tx) => {
      let q = tx
        .selectFrom('m31.wf_approvals')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .orderBy('created_at', 'desc')
        .limit(200);
      if (recordId) q = q.where('record_id', '=', recordId);
      if (box === 'mine') q = q.where('requested_by', '=', ctx.userId);
      if (box === 'inbox') q = q.where('status', '=', 'PENDING');
      let items = await q.execute();
      if (box === 'inbox') {
        const ok = await Promise.all(items.map((a) => this.eligibilityTx(tx, ctx, a, ctx.userId)));
        items = items.filter((_, i) => ok[i]!.ok);
      }
      const names = await this.namesTx(
        tx,
        items.map((a) => a.requested_by),
      );
      return { items: items.map((a) => ({ ...a, requested_by_name: names.get(a.requested_by) ?? null })) };
    });
  }

  get(ctx: TenantContext, id: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const a = await tx.selectFrom('m31.wf_approvals').selectAll().where('approval_id', '=', id).executeTakeFirst();
      if (!a) throw new AppError(404, 'WF-E404', 'Approval not found.', 'طلب الموافقة غير موجود.');
      const decisions = await tx
        .selectFrom('m31.wf_decisions')
        .selectAll()
        .where('approval_id', '=', id)
        .orderBy('at')
        .execute();
      const names = await this.namesTx(tx, [
        a.requested_by,
        ...decisions.flatMap((d) => [d.user_id, d.on_behalf_of ?? '']),
      ]);
      const me = a.status === 'PENDING' ? await this.eligibilityTx(tx, ctx, a, ctx.userId) : { ok: false };
      return {
        ...a,
        requested_by_name: names.get(a.requested_by) ?? null,
        decisions: decisions.map((d) => ({
          ...d,
          user_name: names.get(d.user_id) ?? null,
          on_behalf_of_name: d.on_behalf_of ? (names.get(d.on_behalf_of) ?? null) : null,
        })),
        can_decide: me.ok,
        can_cancel: a.status === 'PENDING' && a.requested_by === ctx.userId,
        can_resubmit: a.status === 'RETURNED' && a.requested_by === ctx.userId,
      };
    });
  }

  // ------------------------------------------------------------------ internals
  lockTx(tx: Tx, id: string) {
    return tx
      .selectFrom('m31.wf_approvals')
      .selectAll()
      .where('approval_id', '=', id)
      .forUpdate()
      .executeTakeFirst()
      .then((a) => {
        if (!a) throw new AppError(404, 'WF-E404', 'Approval not found.', 'طلب الموافقة غير موجود.');
        return a;
      });
  }

  private setStatusTx(tx: Tx, a: Approval, status: string) {
    return tx
      .updateTable('m31.wf_approvals')
      .set({ status, resolved_at: new Date(), updated_at: new Date(), row_version: a.row_version + 1 })
      .where('approval_id', '=', a.approval_id)
      .returningAll()
      .executeTakeFirstOrThrow();
  }

  /**
   * May this user decide the current level? Needs the level's role in this company, or an active delegation from
   * someone who has it. Never the requester, and never someone who already decided an earlier level.
   */
  async eligibilityTx(
    tx: Tx,
    ctx: TenantContext,
    a: Pick<Approval, 'levels' | 'current_level' | 'excluded_users' | 'approval_type'>,
    userId: string,
  ): Promise<{ ok: true; onBehalfOf: string | null } | { ok: false; why_en: string; why_ar: string }> {
    const levels = a.levels as unknown as Level[];
    const level = levels[a.current_level - 1];
    if (!level) return { ok: false, why_en: 'No open level.', why_ar: 'مفيش مستوى مفتوح.' };
    if (a.excluded_users.includes(userId))
      return {
        ok: false,
        why_en: 'You cannot approve your own request.',
        why_ar: 'ما تقدرش توافق على طلب إنت اللي قدمته.',
      };
    if (levels.some((l) => l.level < level.level && (l.decided_by === userId || l.on_behalf_of === userId)))
      return {
        ok: false,
        why_en: 'You already decided an earlier level of this request.',
        why_ar: 'إنت اتخذت قرار في مستوى سابق في نفس الطلب؛ لازم حد تاني.',
      };
    if (await this.hasRoleTx(tx, ctx.companyId, userId, level.role)) return { ok: true, onBehalfOf: null };
    const { rows } = await sql<{ delegator: string; scope: { approval_types?: string[] } }>`
      SELECT d.delegator, d.scope FROM m31.wf_delegations d
      WHERE d.delegate = ${userId} AND d.company_id = ${ctx.companyId} AND d.revoked_at IS NULL
        AND d.valid_from <= now() AND d.valid_to > now()`.execute(tx);
    for (const d of rows) {
      const types = d.scope?.approval_types ?? [];
      if (types.length && !types.includes(a.approval_type)) continue;
      if (a.excluded_users.includes(d.delegator)) continue;
      if (await this.hasRoleTx(tx, ctx.companyId, d.delegator, level.role))
        return { ok: true, onBehalfOf: d.delegator };
    }
    return {
      ok: false,
      why_en: `This level needs the role ${level.role}.`,
      why_ar: `المستوى ده محتاج صلاحية ${level.role}.`,
    };
  }

  private async hasRoleTx(tx: Tx, companyId: string, userId: string, role: string) {
    const r = await tx
      .selectFrom('core.user_roles')
      .select('role_code')
      .where('user_id', '=', userId)
      .where('company_id', '=', companyId)
      .where('role_code', '=', role)
      .where(sql<boolean>`valid_from <= current_date AND (valid_to IS NULL OR valid_to >= current_date)`)
      .executeTakeFirst();
    return !!r;
  }

  /** People who can decide a level: role holders and their active delegates, minus excluded users. */
  private async approversTx(tx: Tx, ctx: TenantContext, a: Approval, role: string) {
    const { rows } = await sql<{ user_id: string; display_name: string; mobile: string | null; email: string | null }>`
      SELECT DISTINCT u.user_id, u.display_name, u.mobile, u.email FROM core.users u
      WHERE u.status = 'ACTIVE' AND NOT (u.user_id = ANY (${a.excluded_users}::uuid[])) AND (
        EXISTS (SELECT 1 FROM core.user_roles r WHERE r.user_id = u.user_id AND r.company_id = ${ctx.companyId}
                AND r.role_code = ${role} AND r.valid_from <= current_date AND (r.valid_to IS NULL OR r.valid_to >= current_date))
        OR EXISTS (SELECT 1 FROM m31.wf_delegations d JOIN core.user_roles r ON r.user_id = d.delegator
                   WHERE d.delegate = u.user_id AND d.company_id = ${ctx.companyId} AND d.revoked_at IS NULL
                     AND d.valid_from <= now() AND d.valid_to > now() AND r.company_id = ${ctx.companyId}
                     AND r.role_code = ${role} AND r.valid_from <= current_date AND (r.valid_to IS NULL OR r.valid_to >= current_date)
                     AND NOT (d.delegator = ANY (${a.excluded_users}::uuid[]))))`.execute(tx);
    return rows;
  }

  /** One task per level: assigned when a single person can decide, otherwise open to all of them. */
  private async openLevelTaskTx(tx: Tx, ctx: TenantContext, a: Approval, level: Level) {
    const people = await this.approversTx(tx, ctx, a, level.role);
    const task = await tx
      .insertInto('m31.wf_tasks')
      .values({
        task_type: 'APPROVAL',
        source_module: 'M31',
        record_type: 'APPROVAL',
        record_id: a.approval_id,
        queue_id: null,
        owner_user_id: people.length === 1 ? people[0]!.user_id : null,
        title: `موافقة: ${a.title ?? a.approval_type}`,
        priority: 'HIGH',
        due_at: new Date(Date.now() + 24 * 60 * 60_000),
        details: JSON.stringify({ approval_no: a.approval_no, level: level.level, role: level.role }),
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        created_by: ctx.userId,
      })
      .returningAll()
      .executeTakeFirstOrThrow();
    await writeEvent(
      tx,
      'm31',
      ctx,
      'wf.task.created',
      {
        task_id: task.task_id,
        task_type: 'APPROVAL',
        title: task.title,
        priority: task.priority,
        due_at: task.due_at,
        queue_id: null,
        owner_user_id: task.owner_user_id,
        subject: `طلب موافقة: ${a.title ?? a.approval_no}`,
        alert_text: `طلب موافقة رقم ${a.approval_no}: ${a.title ?? ''} — المستوى ${level.level} (${level.role})`,
        notify: people.map((p) => ({ user_id: p.user_id, name: p.display_name, mobile: p.mobile, email: p.email })),
        details: { approval_id: a.approval_id },
      },
      { correlationId: task.task_id },
    );
    if (!people.length) {
      // nobody can decide: tell the requester's admins through the task list (still created) — config problem
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_approvals',
        recordId: a.approval_id,
        action: 'UPDATE',
        new: { warning: `no active user holds role ${level.role}` },
      });
    }
    return task;
  }

  private async closeTasksTx(tx: Tx, ctx: TenantContext, approvalId: string, to: 'DONE' | 'CANCELLED') {
    const open = await tx
      .selectFrom('m31.wf_tasks')
      .select(['task_id', 'status'])
      .where('record_type', '=', 'APPROVAL')
      .where('record_id', '=', approvalId)
      .where('status', 'not in', ['DONE', 'CANCELLED'])
      .execute();
    for (const t of open) {
      await tx
        .updateTable('m31.wf_tasks')
        .set({
          status: to,
          owner_user_id: sql`coalesce(owner_user_id, ${ctx.userId}::uuid)`,
          updated_at: new Date(),
          row_version: sql`row_version + 1`,
        })
        .where('task_id', '=', t.task_id)
        .execute();
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_tasks',
        recordId: t.task_id,
        action: 'TRANSITION',
        old: { status: t.status },
        new: { status: to },
      });
    }
  }

  private async namesTx(tx: Tx, ids: string[]) {
    const uniq = [...new Set(ids.filter(Boolean))];
    if (!uniq.length) return new Map<string, string>();
    const rows = await tx
      .selectFrom('core.users')
      .select(['user_id', 'display_name'])
      .where('user_id', 'in', uniq)
      .execute();
    return new Map(rows.map((r) => [r.user_id, r.display_name]));
  }

  // ------------------------------------------------------------------ matrix and delegations
  /**
   * A company that never set up a route for a built-in approval type gets the default one (version 1),
   * so the feature works on day one. Once the admin edits the matrix, their versions win.
   */
  private async ensureDefaultRouteTx(tx: Tx, ctx: TenantContext, type: string) {
    const d = DEFAULT_ROUTES[type];
    if (!d) return;
    const any = await tx
      .selectFrom('m31.wf_matrix')
      .select('matrix_id')
      .where('approval_type', '=', type)
      .where('company_id', '=', ctx.companyId)
      .executeTakeFirst();
    if (any) return;
    const row = await tx
      .insertInto('m31.wf_matrix')
      .values({
        version: 1,
        approval_type: type,
        name_ar: d.name_ar,
        band_from: '0',
        band_to: '999999999999',
        levels: JSON.stringify(d.roles.map((role) => ({ role }))),
        effective_from: sql<Date>`current_date`,
        approved_by: [],
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        created_by: ctx.userId,
      })
      .returning('matrix_id')
      .executeTakeFirstOrThrow();
    await audit(tx, ctx, {
      module: 'M31',
      table: 'wf_matrix',
      recordId: row.matrix_id,
      action: 'CREATE',
      new: { approval_type: type, roles: d.roles, default: true },
    });
  }

  matrix(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => ({
      items: await tx
        .selectFrom('m31.wf_matrix')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .orderBy('approval_type')
        .orderBy('band_from')
        .orderBy('version', 'desc')
        .execute(),
    }));
  }

  addMatrix(
    ctx: TenantContext,
    b: { approval_type: string; name_ar: string; band_from: number; band_to: number; roles: string[] },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const prev = await tx
        .selectFrom('m31.wf_matrix')
        .select((eb) => eb.fn.max('version').as('v'))
        .where('approval_type', '=', b.approval_type)
        .where('company_id', '=', ctx.companyId)
        .executeTakeFirst();
      const row = await tx
        .insertInto('m31.wf_matrix')
        .values({
          version: Number(prev?.v ?? 0) + 1,
          approval_type: b.approval_type,
          name_ar: b.name_ar,
          band_from: String(b.band_from),
          band_to: String(b.band_to),
          levels: JSON.stringify(b.roles.map((role) => ({ role }))),
          effective_from: sql<Date>`current_date`,
          approved_by: [ctx.userId],
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, { module: 'M31', table: 'wf_matrix', recordId: row.matrix_id, action: 'CREATE', new: b });
      return row;
    });
  }

  setMatrixActive(ctx: TenantContext, id: string, active: boolean) {
    return withTenant(this.db, ctx, async (tx) => {
      const row = await tx
        .updateTable('m31.wf_matrix')
        .set({ active, updated_at: new Date(), row_version: sql`row_version + 1` })
        .where('matrix_id', '=', id)
        .returningAll()
        .executeTakeFirst();
      if (!row) throw new AppError(404, 'WF-E404', 'Matrix row not found.', 'السطر غير موجود.');
      await audit(tx, ctx, { module: 'M31', table: 'wf_matrix', recordId: id, action: 'UPDATE', new: { active } });
      return row;
    });
  }

  delegations(ctx: TenantContext, all: boolean) {
    return withTenant(this.db, ctx, async (tx) => {
      let q = tx
        .selectFrom('m31.wf_delegations')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .orderBy('valid_from', 'desc')
        .limit(200);
      if (!all) q = q.where((eb) => eb.or([eb('delegator', '=', ctx.userId), eb('delegate', '=', ctx.userId)]));
      const items = await q.execute();
      const names = await this.namesTx(
        tx,
        items.flatMap((d) => [d.delegator, d.delegate]),
      );
      return {
        items: items.map((d) => ({
          ...d,
          delegator_name: names.get(d.delegator) ?? null,
          delegate_name: names.get(d.delegate) ?? null,
          active: !d.revoked_at && new Date(d.valid_from) <= new Date() && new Date(d.valid_to) > new Date(),
        })),
      };
    });
  }

  delegate(
    ctx: TenantContext,
    b: { delegate: string; valid_from: string; valid_to: string; approval_types?: string[]; reason?: string },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      if (b.delegate === ctx.userId)
        throw new AppError(422, 'WF-E040', 'You cannot delegate to yourself.', 'ما ينفعش تفوّض نفسك.', 'delegate');
      const from = new Date(b.valid_from);
      const to = new Date(b.valid_to);
      if (!(to > from))
        throw new AppError(
          422,
          'WF-E041',
          'The end must be after the start.',
          'تاريخ النهاية لازم يكون بعد البداية.',
          'valid_to',
        );
      if (to.getTime() - from.getTime() > 90 * 86_400_000)
        throw new AppError(
          422,
          'WF-E042',
          'A delegation can last at most 90 days.',
          'أقصى مدة للتفويض 90 يوم.',
          'valid_to',
        );
      const target = await tx
        .selectFrom('core.users')
        .select(['user_id', 'status', 'kind'])
        .where('user_id', '=', b.delegate)
        .executeTakeFirst();
      if (!target || target.status !== 'ACTIVE' || target.kind !== 'STAFF')
        throw new AppError(422, 'WF-E043', 'Pick an active staff member.', 'اختار موظف حسابه نشط.', 'delegate');
      const row = await tx
        .insertInto('m31.wf_delegations')
        .values({
          delegator: ctx.userId,
          delegate: b.delegate,
          scope: JSON.stringify({ approval_types: b.approval_types ?? [] }),
          valid_from: from,
          valid_to: to,
          reason: b.reason ?? null,
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_delegations',
        recordId: row.delegation_id,
        action: 'CREATE',
        new: b,
      });
      await writeEvent(
        tx,
        'm31',
        ctx,
        'wf.delegation.created',
        { delegation_id: row.delegation_id, delegator: ctx.userId, delegate: b.delegate, valid_to: to },
        { correlationId: row.delegation_id },
      );
      return row;
    });
  }

  revokeDelegation(ctx: TenantContext, id: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const d = await tx
        .selectFrom('m31.wf_delegations')
        .selectAll()
        .where('delegation_id', '=', id)
        .forUpdate()
        .executeTakeFirst();
      if (!d) throw new AppError(404, 'WF-E404', 'Delegation not found.', 'التفويض غير موجود.');
      if (d.delegator !== ctx.userId && !ctx.roles?.includes('ADM'))
        throw new AppError(
          403,
          'WF-E044',
          'Only the delegator or an administrator can end it.',
          'صاحب التفويض أو مدير النظام بس اللي يقدر يلغيه.',
        );
      if (d.revoked_at) return d;
      const row = await tx
        .updateTable('m31.wf_delegations')
        .set({ revoked_at: new Date(), updated_at: new Date(), row_version: d.row_version + 1 })
        .where('delegation_id', '=', id)
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, {
        module: 'M31',
        table: 'wf_delegations',
        recordId: id,
        action: 'UPDATE',
        new: { revoked: true },
      });
      return row;
    });
  }
}
