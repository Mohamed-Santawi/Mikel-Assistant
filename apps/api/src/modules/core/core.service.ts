import { Inject, Injectable } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';

/** Platform data (core schema): companies, branches, users. */
@Injectable()
export class CoreService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  me(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => {
      const companies = await tx
        .selectFrom('core.companies')
        .select(['company_id', 'legal_name_en', 'legal_name_ar', 'country', 'base_currency', 'time_zone'])
        .where('company_id', 'in', ctx.companyIds)
        .execute();
      const user = await tx
        .selectFrom('core.users')
        .select(['user_id', 'display_name', 'language', 'kind', 'email', 'mobile', 'status'])
        .where('user_id', '=', ctx.userId)
        .executeTakeFirst();
      return {
        user_id: ctx.userId,
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        actor_kind: ctx.actorKind,
        roles: ctx.roles ?? [],
        user: user ?? null,
        companies,
      };
    });
  }

  branches(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => ({
      items: await tx
        .selectFrom('core.branches')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .orderBy('code')
        .execute(),
    }));
  }

  async defaultBranchTx(tx: Tx, ctx: TenantContext): Promise<string> {
    const b = await tx
      .selectFrom('core.branches')
      .select('branch_id')
      .where('company_id', '=', ctx.companyId)
      .where('status', '=', 'ACTIVE')
      .orderBy('code')
      .executeTakeFirst();
    if (!b)
      throw new AppError(422, 'GEN-E020', 'The company has no active branch.', 'الشركة ليس لها فرع نشط.', 'branch_id');
    return b.branch_id;
  }

  async companyTx(tx: Tx, ctx: TenantContext) {
    return tx
      .selectFrom('core.companies')
      .selectAll()
      .where('company_id', '=', ctx.companyId)
      .executeTakeFirstOrThrow();
  }
}
