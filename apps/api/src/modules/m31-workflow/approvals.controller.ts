import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { parse } from '../../platform/http/zod';
import { Roles } from '../../platform/auth/auth.guard';
import { ApprovalsService } from './approvals.service';

const RoleCode = z.string().regex(/^[A-Z]{2,10}$/);
const Decide = z.object({
  decision: z.enum(['APPROVE', 'REJECT', 'RETURN']),
  comment: z.string().max(2000).optional(),
  row_version: z.number().int(),
});
const Cancel = z.object({ reason: z.string().min(2).max(500), row_version: z.number().int() });
const Resubmit = z.object({ row_version: z.number().int(), record_version: z.number().int().optional() });
const Matrix = z
  .object({
    approval_type: z.string().regex(/^[A-Z][A-Z0-9_]{2,40}$/),
    name_ar: z.string().min(2).max(200),
    band_from: z.number().min(0).default(0),
    band_to: z.number().positive().default(999_999_999_999),
    roles: z.array(RoleCode).min(1).max(5),
  })
  .refine((m) => m.band_to > m.band_from, { message: 'band_to must be above band_from', path: ['band_to'] });
const Delegation = z.object({
  delegate: z.string().uuid(),
  valid_from: z.string().datetime({ offset: true }).or(z.string().date()),
  valid_to: z.string().datetime({ offset: true }).or(z.string().date()),
  approval_types: z.array(z.string()).max(20).optional(),
  reason: z.string().max(500).optional(),
});

/** M31 approvals (FR-WF-011..015), approval matrix and delegations. Requests are started by the owning module. */
@Controller('v1/m31')
export class ApprovalsController {
  constructor(private readonly svc: ApprovalsService) {}

  @Get('wf-approvals') list(@Tenant() ctx: TenantContext, @Query() q: Record<string, string>) {
    const box = q.box === 'mine' ? 'mine' : q.box === 'all' ? 'all' : 'inbox';
    return this.svc.list(ctx, box, q.record_id);
  }
  @Get('wf-approvals/:id') get(@Tenant() ctx: TenantContext, @Param('id', ParseUUIDPipe) id: string) {
    return this.svc.get(ctx, id);
  }
  @Post('wf-approvals/:id/decisions') @HttpCode(200) decide(
    @Tenant() ctx: TenantContext,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() b: unknown,
  ) {
    return this.svc.decide(ctx, id, parse(Decide, b));
  }
  @Post('wf-approvals/:id/cancel') @HttpCode(200) cancel(
    @Tenant() ctx: TenantContext,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() b: unknown,
  ) {
    return this.svc.cancel(ctx, id, parse(Cancel, b));
  }
  @Post('wf-approvals/:id/resubmit') @HttpCode(200) resubmit(
    @Tenant() ctx: TenantContext,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() b: unknown,
  ) {
    return this.svc.resubmit(ctx, id, parse(Resubmit, b));
  }

  @Get('wf-matrix') matrix(@Tenant() ctx: TenantContext) {
    return this.svc.matrix(ctx);
  }
  @Post('wf-matrix') @HttpCode(201) @Roles('ADM', 'FMG', 'CFO') addMatrix(
    @Tenant() ctx: TenantContext,
    @Body() b: unknown,
  ) {
    return this.svc.addMatrix(ctx, parse(Matrix, b));
  }
  @Post('wf-matrix/:id/deactivate') @HttpCode(200) @Roles('ADM', 'FMG', 'CFO') deactivate(
    @Tenant() ctx: TenantContext,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return this.svc.setMatrixActive(ctx, id, false);
  }

  @Get('wf-delegations') delegations(@Tenant() ctx: TenantContext, @Query() q: Record<string, string>) {
    return this.svc.delegations(ctx, q.all === 'true' && !!ctx.roles?.includes('ADM'));
  }
  @Post('wf-delegations') @HttpCode(201) delegate(@Tenant() ctx: TenantContext, @Body() b: unknown) {
    return this.svc.delegate(ctx, parse(Delegation, b));
  }
  @Post('wf-delegations/:id/revoke') @HttpCode(200) revoke(
    @Tenant() ctx: TenantContext,
    @Param('id', ParseUUIDPipe) id: string,
  ) {
    return this.svc.revokeDelegation(ctx, id);
  }
}
