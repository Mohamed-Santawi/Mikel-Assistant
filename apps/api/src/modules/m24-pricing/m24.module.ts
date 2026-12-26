import { Body, Controller, Get, HttpCode, Module, Param, ParseUUIDPipe, Post } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { IntegrationScope } from '../../platform/auth/auth.guard';
import { parse } from '../../platform/http/zod';
import { M25Module } from '../m25-procurement/m25.module';
import { M31Module } from '../m31-workflow/m31.module';
import { RfqService } from './rfq.service';

const Loc = z.string().regex(/^[A-Za-z]{3,5}$/, 'IATA (3) or UN/LOCODE (5) code');
const CreateRfq = z.object({
  mode: z.enum(['AIR', 'OCEAN', 'ROAD', 'CUSTOMS', 'WAREHOUSE']),
  origin: Loc,
  destination: Loc,
  shipment: z.object({
    commodity: z.string().min(1).max(200),
    pieces: z.number().int().positive().optional(),
    weight_kg: z.number().positive().optional(),
    volume_m3: z.number().positive().optional(),
    containers: z.string().max(60).optional(),
    incoterm: z.string().length(3).optional(),
    ready_date: z.string().date().optional(),
    dg: z.boolean().optional(),
  }),
  due_hours: z.number().int().min(1).max(240).default(24),
  validity_hours: z.number().int().min(1).default(72),
  notes: z.string().max(500).optional(),
  customer_id: z.string().uuid().optional(),
  supplier_ids: z.array(z.string().uuid()).optional(),
});
const Select = z.object({
  amount: z.number().positive().optional(),
  currency: z.string().length(3).optional(),
  transit_days: z.number().int().min(0).optional(),
});
const RecipientStatus = z.object({ status: z.enum(['SENT', 'FAILED']) });

@Controller('v1/m24')
class RfqController {
  constructor(private readonly svc: RfqService) {}
  @Get('spot-requests') list(@Tenant() ctx: TenantContext) {
    return this.svc.list(ctx);
  }
  @Post('spot-requests') @HttpCode(201) create(@Tenant() ctx: TenantContext, @Body() b: unknown) {
    return this.svc.create(ctx, parse(CreateRfq, b, 'PRC-E001'));
  }
  @Get('spot-requests/:spot_id') get(@Tenant() ctx: TenantContext, @Param('spot_id', ParseUUIDPipe) id: string) {
    return this.svc.get(ctx, id);
  }
  @Post('spot-requests/:spot_id/responses/:response_id/select')
  select(
    @Tenant() ctx: TenantContext,
    @Param('spot_id', ParseUUIDPipe) id: string,
    @Param('response_id', ParseUUIDPipe) rid: string,
    @Body() b: unknown,
  ) {
    return this.svc.select(ctx, id, rid, parse(Select, b ?? {}));
  }
  @IntegrationScope('automation')
  @Post('spot-recipients/:recipient_id/status')
  status(@Tenant() ctx: TenantContext, @Param('recipient_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.svc.setRecipientStatus(ctx, id, parse(RecipientStatus, b).status);
  }
}

/** M24 Pricing: spot requests (RFQs) to suppliers and agents, their offers and the selected rate. */
@Module({
  imports: [M25Module, M31Module],
  controllers: [RfqController],
  providers: [RfqService],
  exports: [RfqService],
})
export class M24Module {}
