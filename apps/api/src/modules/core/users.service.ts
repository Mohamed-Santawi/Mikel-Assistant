import { Inject, Injectable } from '@nestjs/common';
import { sql, withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { IdentityResolver } from '../../platform/auth/identity';
import { SupabaseAdmin } from '../../platform/auth/supabase-admin';

export interface InviteInput {
  email: string;
  display_name: string;
  language: 'AR' | 'EN';
  mobile?: string;
  roles: string[];
  branch_id?: string;
  /** If given, the account is created with this first password and no e-mail is sent. */
  password?: string;
}

const ACTIVE_ROLE = sql<boolean>`valid_from <= current_date AND (valid_to IS NULL OR valid_to >= current_date)`;

/** Staff accounts and their roles per company (core.users, core.user_roles). */
@Injectable()
export class UsersService {
  constructor(
    @Inject(DB_TOKEN) private readonly db: Kysely<DB>,
    private readonly identities: IdentityResolver,
  ) {}

  roles() {
    return this.db
      .selectFrom('core.roles')
      .selectAll()
      .orderBy('module')
      .orderBy('role_code')
      .execute()
      .then((items) => ({ items }));
  }

  people(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => ({
      items: await tx
        .selectFrom('core.users')
        .select(['user_id', 'display_name'])
        .where('kind', '=', 'STAFF')
        .where('status', '=', 'ACTIVE')
        .orderBy('display_name')
        .execute(),
    }));
  }

  list(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => {
      const users = await tx
        .selectFrom('core.users')
        .select([
          'user_id',
          'display_name',
          'email',
          'mobile',
          'language',
          'kind',
          'status',
          'last_sign_in_at',
          'created_at',
          'row_version',
        ])
        .where('kind', '=', 'STAFF')
        .orderBy('display_name')
        .execute();
      const roles = await this.activeRoles(tx, ctx.companyId);
      return {
        items: users.map((u) => ({
          ...u,
          roles: roles.filter((r) => r.user_id === u.user_id).map((r) => r.role_code),
        })),
      };
    });
  }

  async invite(ctx: TenantContext, b: InviteInput) {
    const email = b.email.trim().toLowerCase();
    await this.assertRoles(b.roles);
    await withTenant(this.db, ctx, async (tx) => {
      const dup = await tx
        .selectFrom('core.users')
        .select('user_id')
        .where(sql`lower(email)`, '=', email)
        .executeTakeFirst();
      if (dup)
        throw new AppError(409, 'AUTH-E021', 'A user with this e-mail exists.', 'يوجد مستخدم بنفس البريد.', 'email');
    });

    const meta = { display_name: b.display_name, tenant_id: ctx.tenantId };
    const account = b.password
      ? await SupabaseAdmin.create(email, b.password, meta)
      : await SupabaseAdmin.invite(email, meta);

    return withTenant(this.db, ctx, async (tx) => {
      const user = await tx
        .insertInto('core.users')
        .values({
          tenant_id: ctx.tenantId,
          oidc_subject: account.id,
          kind: 'STAFF',
          display_name: b.display_name,
          language: b.language,
          email,
          mobile: b.mobile ?? null,
          status: b.password ? 'ACTIVE' : 'INVITED',
        })
        .returning(['user_id', 'display_name', 'email', 'status'])
        .executeTakeFirstOrThrow();
      await this.writeRoles(tx, ctx, user.user_id, b.roles, b.branch_id);
      await audit(tx, ctx, {
        module: 'CORE',
        table: 'core.users',
        recordId: user.user_id,
        action: 'CREATE',
        new: { email, roles: b.roles, invited: !b.password },
      });
      return { ...user, roles: b.roles, invitation_sent: !b.password };
    });
  }

  async setRoles(ctx: TenantContext, userId: string, roles: string[], branchId?: string) {
    await this.assertRoles(roles);
    if (userId === ctx.userId && !roles.includes('ADM') && ctx.roles?.includes('ADM')) {
      throw new AppError(
        422,
        'AUTH-E012',
        'You cannot remove your own administrator role.',
        'ما تقدر تشيل صلاحية مدير النظام عن نفسك.',
        'roles',
      );
    }
    return withTenant(this.db, ctx, async (tx) => {
      const user = await this.userTx(tx, userId);
      const before = (await this.activeRoles(tx, ctx.companyId, userId)).map((r) => r.role_code);
      // end roles that are no longer wanted (no DELETE: history stays for access reviews)
      const drop = before.filter((r) => !roles.includes(r));
      if (drop.length) {
        await sql`UPDATE core.user_roles SET valid_to = current_date - 1
                  WHERE user_id = ${userId} AND company_id = ${ctx.companyId}
                    AND role_code IN (${sql.join(drop)}) AND ${ACTIVE_ROLE}`.execute(tx);
      }
      await this.writeRoles(
        tx,
        ctx,
        userId,
        roles.filter((r) => !before.includes(r)),
        branchId,
      );
      await audit(tx, ctx, {
        module: 'CORE',
        table: 'core.user_roles',
        recordId: userId,
        action: 'UPDATE',
        old: before,
        new: roles,
      });
      this.identities.forget(user.oidc_subject);
      return { user_id: userId, roles };
    });
  }

  async setStatus(ctx: TenantContext, userId: string, status: 'ACTIVE' | 'LOCKED' | 'REMOVED') {
    if (userId === ctx.userId) {
      throw new AppError(422, 'AUTH-E013', 'You cannot lock your own account.', 'ما تقدر توقف حسابك بنفسك.');
    }
    const user = await withTenant(this.db, ctx, (tx) => this.userTx(tx, userId));
    if (SupabaseAdmin.configured()) await SupabaseAdmin.setBlocked(user.oidc_subject, status !== 'ACTIVE');
    return withTenant(this.db, ctx, async (tx) => {
      await tx
        .updateTable('core.users')
        .set({ status, updated_at: new Date(), row_version: sql`row_version + 1` })
        .where('user_id', '=', userId)
        .execute();
      if (status === 'REMOVED') {
        await sql`UPDATE core.user_roles SET valid_to = current_date - 1 WHERE user_id = ${userId} AND ${ACTIVE_ROLE}`.execute(
          tx,
        );
      }
      await audit(tx, ctx, {
        module: 'CORE',
        table: 'core.users',
        recordId: userId,
        action: 'UPDATE',
        old: { status: user.status },
        new: { status },
      });
      this.identities.forget(user.oidc_subject);
      return { user_id: userId, status };
    });
  }

  /** Name, mobile and language. A user edits their own; an admin edits anyone's. */
  async setProfile(
    ctx: TenantContext,
    userId: string,
    b: { display_name: string; mobile?: string | null; language?: 'AR' | 'EN' },
  ) {
    if (userId !== ctx.userId && !ctx.roles?.includes('ADM')) {
      throw new AppError(403, 'AUTH-E014', 'You can only edit your own profile.', 'تقدر تعدّل بياناتك أنت بس.');
    }
    return withTenant(this.db, ctx, async (tx) => {
      const before = await tx
        .selectFrom('core.users')
        .select(['oidc_subject', 'display_name', 'mobile', 'language'])
        .where('user_id', '=', userId)
        .executeTakeFirst();
      if (!before) throw new AppError(404, 'GEN-E404', 'User not found.', 'المستخدم غير موجود.');
      await tx
        .updateTable('core.users')
        .set({
          display_name: b.display_name.trim(),
          ...(b.mobile !== undefined ? { mobile: b.mobile || null } : {}),
          ...(b.language ? { language: b.language } : {}),
          updated_at: new Date(),
          row_version: sql`row_version + 1`,
        })
        .where('user_id', '=', userId)
        .execute();
      await audit(tx, ctx, {
        module: 'CORE',
        table: 'core.users',
        recordId: userId,
        action: 'UPDATE',
        old: { display_name: before.display_name, mobile: before.mobile, language: before.language },
        new: b,
      });
      if (before.oidc_subject) this.identities.forget(before.oidc_subject);
      return { user_id: userId, display_name: b.display_name.trim() };
    });
  }

  private async userTx(tx: Tx, userId: string) {
    const u = await tx
      .selectFrom('core.users')
      .select(['user_id', 'oidc_subject', 'status'])
      .where('user_id', '=', userId)
      .executeTakeFirst();
    if (!u) throw new AppError(404, 'GEN-E404', 'User not found.', 'المستخدم غير موجود.');
    return u;
  }

  private activeRoles(tx: Tx, companyId: string, userId?: string) {
    return tx
      .selectFrom('core.user_roles')
      .select(['user_id', 'role_code'])
      .where('company_id', '=', companyId)
      .where(ACTIVE_ROLE)
      .$if(!!userId, (q) => q.where('user_id', '=', userId!))
      .execute();
  }

  private async writeRoles(tx: Tx, ctx: TenantContext, userId: string, roles: string[], branchId?: string) {
    for (const role of roles) {
      await sql`INSERT INTO core.user_roles (user_id, role_code, company_id, branch_id, valid_from, granted_by)
                VALUES (${userId}, ${role}, ${ctx.companyId}, ${branchId ?? null}, current_date, ${ctx.userId})
                ON CONFLICT (user_id, role_code, company_id, valid_from)
                DO UPDATE SET valid_to = NULL, branch_id = EXCLUDED.branch_id, granted_by = EXCLUDED.granted_by`.execute(
        tx,
      );
    }
  }

  private async assertRoles(roles: string[]) {
    if (!roles.length) return;
    const known = await this.db.selectFrom('core.roles').select('role_code').where('role_code', 'in', roles).execute();
    const missing = roles.filter((r) => !known.some((k) => k.role_code === r));
    if (missing.length) {
      throw new AppError(
        422,
        'AUTH-E011',
        `Unknown role: ${missing.join(', ')}`,
        `صلاحية غير معروفة: ${missing.join('، ')}`,
        'roles',
      );
    }
  }
}
