import { sql, type TenantContext, type Tx } from '@ea/db';

export type AuditAction = 'CREATE' | 'UPDATE' | 'APPROVE' | 'OVERRIDE' | 'VOID' | 'DELETE' | 'TRANSITION';

/** Appends to core.audit_log in the caller's transaction (append-only: ea_app has no UPDATE on it). */
export async function audit(
  tx: Tx,
  ctx: TenantContext,
  a: {
    module: string;
    table: string;
    recordId: string;
    action: AuditAction;
    old?: unknown;
    new?: unknown;
    reason?: string;
  },
): Promise<void> {
  await sql`INSERT INTO core.audit_log (tenant_id, company_id, module, table_name, record_id, action, actor_kind, actor_id, old_values, new_values, reason)
            VALUES (${ctx.tenantId}, ${ctx.companyId}, ${a.module}, ${a.table}, ${a.recordId}, ${a.action}, ${ctx.actorKind}, ${ctx.userId},
                    ${a.old === undefined ? null : JSON.stringify(a.old)}::jsonb, ${a.new === undefined ? null : JSON.stringify(a.new)}::jsonb,
                    ${a.reason ?? null})`.execute(tx);
}
