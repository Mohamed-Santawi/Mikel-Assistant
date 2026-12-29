import { CanActivate, ExecutionContext, Global, Inject, Injectable, Module, SetMetadata } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { withTenant, sql, type DB, type Kysely, type TenantContext } from '@ea/db';
import { env } from '../config/env';
import { DB_TOKEN } from '../db/db.module';
import { AppError } from '../errors/app-error';
import { IdentityResolver } from './identity';
import { findIntegrationClient } from './integration-clients';
import { createTokenVerifier } from './token-verifier';

export const Public = () => SetMetadata('public', true);
/** Route may be called by integration clients (X-Api-Key) that hold this scope. */
export const IntegrationScope = (scope: string) => SetMetadata('integrationScope', scope);
/** Route needs one of these roles in the current company. ADM (system administrator) passes every check. */
export const Roles = (...roles: string[]) => SetMetadata('roles', roles);

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

@Global()
@Module({
  providers: [
    { provide: IdentityResolver, useFactory: (db: Kysely<DB>) => new IdentityResolver(db), inject: [DB_TOKEN] },
  ],
  exports: [IdentityResolver],
})
export class AuthModule {}

/**
 * Builds the tenant context from, in order:
 *  1. an integration API key (only on routes marked @IntegrationScope) — n8n and other systems;
 *  2. in development with AUTH_DEV_BYPASS, the X-Dev-* headers (demo mode);
 *  3. the sign-in token (Supabase Auth or OIDC). The token proves who the person is; tenant, companies and
 *     roles are read from core.users / core.user_roles, so access is managed inside the ERP.
 * The company comes from X-Company-Id (default: the user's first company) and must be one the user may use.
 */
@Injectable()
export class AuthGuard implements CanActivate {
  private verify = createTokenVerifier(env);

  constructor(
    private readonly reflector: Reflector,
    private readonly identities: IdentityResolver,
    @Inject(DB_TOKEN) private readonly db: Kysely<DB>,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const targets = [context.getHandler(), context.getClass()];
    if (this.reflector.getAllAndOverride<boolean>('public', targets)) return true;
    const req = context.switchToHttp().getRequest();
    const h = req.headers as Record<string, string | undefined>;
    let tenant: TenantContext;

    const apiKey = h['x-api-key'];
    if (apiKey) {
      const scope = this.reflector.getAllAndOverride<string>('integrationScope', targets);
      const client = findIntegrationClient(apiKey);
      if (!client) throw new AppError(401, 'AUTH-E005', 'Unknown API key.', 'مفتاح الربط غير معروف.');
      if (!scope || !client.scopes.includes(scope)) {
        throw new AppError(
          403,
          'AUTH-E006',
          'This API key cannot call this route.',
          'مفتاح الربط غير مسموح له بهذا المسار.',
        );
      }
      tenant = {
        tenantId: client.tenant_id,
        companyIds: client.company_ids,
        companyId: pickCompany(h['x-company-id'], client.company_ids),
        userId: client.user_id,
        actorKind: 'SYSTEM',
        roles: [],
      };
    } else if (env.AUTH_DEV_BYPASS && h['x-dev-tenant']) {
      const companyIds = (h['x-dev-companies'] ?? '').split(',').filter(Boolean);
      if (!UUID.test(h['x-dev-tenant'])) {
        throw new AppError(401, 'AUTH-E003', 'Token has no tenant.', 'الرمز لا يحتوي على المستأجر.');
      }
      tenant = {
        tenantId: h['x-dev-tenant'],
        companyIds,
        companyId: pickCompany(h['x-company-id'], companyIds),
        userId: h['x-dev-user'] ?? '00000000-0000-0000-0000-000000000001',
        actorKind: 'USER',
      };
      tenant.roles = h['x-dev-roles'] ? h['x-dev-roles'].split(',').filter(Boolean) : await this.rolesOf(tenant);
    } else {
      const token = h.authorization?.replace(/^Bearer /i, '');
      if (!token || !this.verify) {
        throw new AppError(401, 'AUTH-E001', 'Sign-in required.', 'يلزم تسجيل الدخول.');
      }
      let sub: string;
      try {
        ({ sub } = await this.verify(token));
      } catch {
        throw new AppError(401, 'AUTH-E002', 'The sign-in token is not valid.', 'رمز الدخول غير صالح أو منتهي.');
      }
      const who = await this.identities.resolve(sub);
      if (!who) {
        throw new AppError(
          403,
          'AUTH-E007',
          'This account is not registered in the ERP. Ask the administrator to invite you.',
          'هذا الحساب غير مسجّل في النظام. اطلب من مدير النظام إضافتك.',
        );
      }
      if (who.status === 'LOCKED' || who.status === 'REMOVED') {
        throw new AppError(403, 'AUTH-E008', 'This account is locked.', 'هذا الحساب موقوف. راجع مدير النظام.');
      }
      if (who.kind !== 'STAFF') {
        throw new AppError(403, 'AUTH-E009', 'Staff sign-in only.', 'الدخول هنا للموظفين فقط.');
      }
      const companyId = pickCompany(h['x-company-id'], who.companyIds);
      tenant = {
        tenantId: who.tenantId,
        companyIds: who.companyIds,
        companyId,
        userId: who.userId,
        actorKind: 'USER',
        roles: who.roles.filter((r) => r.company_id === companyId).map((r) => r.role),
      };
      if (who.fresh) void this.touch(tenant, sub, who.status === 'INVITED');
    }

    const need = this.reflector.getAllAndOverride<string[]>('roles', targets);
    if (need?.length && !tenant.roles?.some((r) => r === 'ADM' || need.includes(r))) {
      throw new AppError(
        403,
        'AUTH-E010',
        `This needs one of the roles: ${need.join(', ')}.`,
        `هذه العملية تحتاج صلاحية: ${need.join('، ')}.`,
      );
    }
    req.tenant = tenant;
    return true;
  }

  private async rolesOf(ctx: TenantContext): Promise<string[]> {
    if (!UUID.test(ctx.userId) || !ctx.companyIds.length) return [];
    return withTenant(this.db, ctx, async (tx) => {
      const { rows } = await sql<{ role_code: string }>`
        SELECT role_code FROM core.user_roles
        WHERE user_id = ${ctx.userId} AND company_id = ${ctx.companyId}
          AND valid_from <= current_date AND (valid_to IS NULL OR valid_to >= current_date)`.execute(tx);
      return rows.map((r) => r.role_code);
    });
  }

  /** Records activity (at most every 30 s per user); the first sign-in after an invitation makes the user ACTIVE. */
  private async touch(ctx: TenantContext, sub: string, firstSignIn: boolean) {
    try {
      await withTenant(this.db, ctx, (tx) =>
        firstSignIn
          ? sql`UPDATE core.users SET status = 'ACTIVE', last_sign_in_at = now(), updated_at = now(),
                       row_version = row_version + 1
                WHERE user_id = ${ctx.userId} AND status = 'INVITED'`.execute(tx)
          : sql`UPDATE core.users SET last_sign_in_at = now() WHERE user_id = ${ctx.userId}`.execute(tx),
      );
      if (firstSignIn) this.identities.forget(sub);
    } catch {
      /* best effort */
    }
  }
}

function pickCompany(requested: string | undefined, allowed: string[]): string {
  const id = requested || allowed[0];
  if (!id || !allowed.includes(id)) {
    throw new AppError(
      403,
      'AUTH-E004',
      'X-Company-Id is missing or not allowed.',
      'الشركة غير محددة أو غير مسموحة.',
      'X-Company-Id',
    );
  }
  return id;
}
