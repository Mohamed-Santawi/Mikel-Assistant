import { CanActivate, ExecutionContext, Injectable, SetMetadata } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { createRemoteJWKSet, jwtVerify, type JWTPayload } from 'jose';
import type { TenantContext } from '@ea/db';
import { env } from '../config/env';
import { AppError } from '../errors/app-error';
import { findIntegrationClient } from './integration-clients';

export const Public = () => SetMetadata('public', true);
/** Route may be called by integration clients (X-Api-Key) that hold this scope. */
export const IntegrationScope = (scope: string) => SetMetadata('integrationScope', scope);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

interface EaClaims extends JWTPayload {
  tenant_id?: string;
  company_ids?: string[];
  user_id?: string;
}

/**
 * Builds the tenant context from, in order: an integration API key (only on routes marked @IntegrationScope),
 * the OIDC token (claims tenant_id, company_ids, user_id), or — in development with AUTH_DEV_BYPASS — X-Dev-* headers.
 * The company comes from X-Company-Id and must be one of the allowed companies.
 */
@Injectable()
export class AuthGuard implements CanActivate {
  private jwks = env.OIDC_ISSUER
    ? createRemoteJWKSet(new URL(`${env.OIDC_ISSUER}/protocol/openid-connect/certs`))
    : null;

  constructor(private readonly reflector: Reflector) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const targets = [context.getHandler(), context.getClass()];
    if (this.reflector.getAllAndOverride<boolean>('public', targets)) return true;
    const req = context.switchToHttp().getRequest();
    const h = req.headers as Record<string, string | undefined>;
    let claims: EaClaims;
    let actorKind: TenantContext['actorKind'] = 'USER';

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
      claims = { tenant_id: client.tenant_id, company_ids: client.company_ids, user_id: client.user_id };
      actorKind = 'SYSTEM';
      h['x-company-id'] ??= client.company_ids[0];
    } else if (env.AUTH_DEV_BYPASS && h['x-dev-tenant']) {
      claims = {
        tenant_id: h['x-dev-tenant'],
        company_ids: (h['x-dev-companies'] ?? '').split(',').filter(Boolean),
        user_id: h['x-dev-user'] ?? '00000000-0000-0000-0000-000000000001',
      };
    } else {
      const token = h.authorization?.replace(/^Bearer /i, '');
      if (!token || !this.jwks) throw new AppError(401, 'AUTH-E001', 'Sign-in required.', 'يلزم تسجيل الدخول.');
      try {
        ({ payload: claims } = await jwtVerify<EaClaims>(token, this.jwks, {
          issuer: env.OIDC_ISSUER,
          audience: env.OIDC_AUDIENCE,
        }));
      } catch {
        throw new AppError(401, 'AUTH-E002', 'The sign-in token is not valid.', 'رمز الدخول غير صالح.');
      }
    }

    const companyId = h['x-company-id'];
    if (!claims.tenant_id || !UUID.test(claims.tenant_id) || !claims.user_id) {
      throw new AppError(401, 'AUTH-E003', 'Token has no tenant.', 'الرمز لا يحتوي على المستأجر.');
    }
    if (!companyId || !claims.company_ids?.includes(companyId)) {
      throw new AppError(
        403,
        'AUTH-E004',
        'X-Company-Id is missing or not allowed.',
        'الشركة غير محددة أو غير مسموحة.',
        'X-Company-Id',
      );
    }
    req.tenant = {
      tenantId: claims.tenant_id,
      companyIds: claims.company_ids,
      companyId,
      userId: claims.user_id,
      actorKind,
    } satisfies TenantContext;
    return true;
  }
}
