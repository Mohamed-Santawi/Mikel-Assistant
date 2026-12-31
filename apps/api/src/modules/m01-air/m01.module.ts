import { Body, Controller, Get, Headers, HttpCode, Module, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { parse, requireKey } from '../../platform/http/zod';
import { AirJobsService } from './air-jobs.service';
import { M31Module } from '../m31-workflow/m31.module';

const Iata = z.string().regex(/^[A-Za-z]{3}$/, 'IATA airport code');
const CreateAirJob = z.object({
  customer_id: z.string().uuid(),
  shipper_id: z.string().uuid().optional(),
  consignee_id: z.string().uuid().optional(),
  direction: z.enum(['EXPORT', 'IMPORT', 'CROSS_TRADE']),
  origin_airport: Iata,
  dest_airport: Iata,
  service_scope: z.enum(['A2A', 'D2A', 'A2D', 'D2D']).default('A2A'),
  incoterm: z.string().length(3).optional(),
  ready_date: z.string().date(),
  commodity_en: z.string().min(1).max(200),
  commodity_ar: z.string().max(200).optional(),
  hs_code: z
    .string()
    .regex(/^\d{6,12}$/)
    .optional(),
  is_dg: z.boolean().default(false),
  pieces: z.number().int().min(1),
  gross_wt_kg: z.number().positive(),
  volume_cm3: z.number().int().positive(),
  payment_condition: z.enum(['CREDIT', 'PREPAY']),
  currency: z.string().length(3).optional(),
  etd: z.string().datetime({ offset: true }).optional(),
  eta: z.string().datetime({ offset: true }).optional(),
  quotation_id: z.string().uuid().optional(),
});
const Transition = z.object({
  to: z.string().regex(/^[A-Z_]+$/),
  reason: z.string().max(300).optional(),
  at: z.string().datetime({ offset: true }).optional(),
  row_version: z.number().int(),
  approval_id: z.string().uuid().optional(),
});
const CancelRequest = z.object({ reason: z.string().min(3).max(300), row_version: z.number().int() });

@Controller('v1/m01/air-freight-jobs')
class AirJobsController {
  constructor(private readonly svc: AirJobsService) {}
  @Get() list(@Tenant() ctx: TenantContext, @Query() q: Record<string, string>) {
    return this.svc.list(ctx, { status: q.status, customer_id: q.customer_id });
  }
  @Post()
  @HttpCode(201)
  create(@Tenant() ctx: TenantContext, @Body() b: unknown, @Headers('idempotency-key') key?: string) {
    return this.svc.create(ctx, parse(CreateAirJob, b, 'AF-E001'), requireKey(key));
  }
  @Get(':job_id') get(@Tenant() ctx: TenantContext, @Param('job_id', ParseUUIDPipe) id: string) {
    return this.svc.get(ctx, id);
  }
  @Post(':job_id/transitions')
  transition(@Tenant() ctx: TenantContext, @Param('job_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.svc.transition(ctx, id, parse(Transition, b));
  }
  @Post(':job_id/cancel-requests')
  @HttpCode(201)
  cancelRequest(@Tenant() ctx: TenantContext, @Param('job_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.svc.requestCancel(ctx, id, parse(CancelRequest, b));
  }
}

/** M01 Air Freight: jobs and their state machine (more entities — bookings, AWB, DG — in milestone 3). */
@Module({
  imports: [M31Module],
  controllers: [AirJobsController],
  providers: [AirJobsService],
  exports: [AirJobsService],
})
export class M01Module {}
