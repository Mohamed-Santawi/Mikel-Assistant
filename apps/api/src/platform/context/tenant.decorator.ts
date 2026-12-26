import { createParamDecorator, ExecutionContext } from '@nestjs/common';
import type { TenantContext } from '@ea/db';

/** The verified tenant context, set by AuthGuard. */
export const Tenant = createParamDecorator((_: unknown, ctx: ExecutionContext): TenantContext => {
  return ctx.switchToHttp().getRequest().tenant as TenantContext;
});
