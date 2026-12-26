import { Body, Controller, Get, Headers, HttpCode, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../../platform/context/tenant.decorator';
import { AppError } from '../../../platform/errors/app-error';
import { CreateCustomer, ListQuery } from './customers.schema';
import { CustomersService } from './customers.service';

/** M23 customers — reference implementation of the module pattern (see docs/conventions.md). */
@Controller('v1/m23/customers')
export class CustomersController {
  constructor(private readonly svc: CustomersService) {}

  @Get()
  list(@Tenant() ctx: TenantContext, @Query() q: unknown) {
    return this.svc.list(ctx, ListQuery.parse(q));
  }

  @Get(':customer_id')
  get(@Tenant() ctx: TenantContext, @Param('customer_id', ParseUUIDPipe) id: string) {
    return this.svc.get(ctx, id);
  }

  @Post()
  @HttpCode(201)
  create(@Tenant() ctx: TenantContext, @Body() body: unknown, @Headers('idempotency-key') key?: string) {
    if (!key)
      throw new AppError(
        422,
        'GEN-E011',
        'Idempotency-Key header is required.',
        'ترويسة Idempotency-Key مطلوبة.',
        'Idempotency-Key',
      );
    const parsed = CreateCustomer.safeParse(body);
    if (!parsed.success) {
      const issue = parsed.error.issues[0]!;
      throw new AppError(
        422,
        'CRM-E001',
        `${issue.path.join('.')}: ${issue.message}`,
        `قيمة غير صحيحة في ${issue.path.join('.')}`,
        issue.path.join('.'),
      );
    }
    return this.svc.create(ctx, parsed.data, key);
  }
}
