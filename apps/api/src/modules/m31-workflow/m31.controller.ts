import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { parse } from '../../platform/http/zod';
import { Roles } from '../../platform/auth/auth.guard';
import { QueuesService } from './queues.service';
import { TasksService } from './tasks.service';

const INTENTS = [
  'SHIPMENT_STATUS',
  'INVOICE',
  'QUOTE_REQUEST',
  'QUOTE_STATUS',
  'BOOKING_REQUEST',
  'COMPLAINT',
  'DOCUMENTS',
  'HUMAN',
  'OTHER',
  'SUPPLIER_QUOTE',
] as const;
const CreateQueue = z.object({
  code: z.string().regex(/^[A-Z_]{2,30}$/),
  name_ar: z.string().min(1),
  name_en: z.string().min(1),
  intents: z.array(z.enum(INTENTS)).default([]),
  first_response_minutes: z.number().int().min(1).optional(),
  escalate_after_minutes: z.number().int().min(1).optional(),
});
const AddMember = z.object({
  user_id: z.string().uuid(),
  display_name: z.string().min(1),
  mobile: z
    .string()
    .regex(/^\+[1-9]\d{7,14}$/)
    .optional(),
  email: z.string().email().optional(),
  notify_whatsapp: z.boolean().optional(),
  notify_email: z.boolean().optional(),
  is_lead: z.boolean().optional(),
});
const Transition = z.object({
  to: z.enum(['IN_PROGRESS', 'WAITING', 'DONE', 'CANCELLED']),
  reason: z.string().max(300).optional(),
  row_version: z.number().int(),
});

@Controller('v1/m31')
export class M31Controller {
  constructor(
    private readonly queues: QueuesService,
    private readonly tasks: TasksService,
  ) {}

  @Get('queues') listQueues(@Tenant() ctx: TenantContext) {
    return this.queues.list(ctx);
  }
  @Post('queues') @HttpCode(201) @Roles('ADM', 'OPM', 'CXM') createQueue(
    @Tenant() ctx: TenantContext,
    @Body() b: unknown,
  ) {
    return this.queues.create(ctx, parse(CreateQueue, b));
  }
  @Post('queues/:queue_id/members')
  @HttpCode(201)
  @Roles('ADM', 'OPM', 'CXM')
  addMember(@Tenant() ctx: TenantContext, @Param('queue_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.queues.addMember(ctx, id, parse(AddMember, b));
  }

  @Get('tasks')
  listTasks(@Tenant() ctx: TenantContext, @Query() q: Record<string, string>) {
    return this.tasks.list(ctx, { status: q.status, queue_id: q.queue_id, mine: q.mine === 'true' });
  }
  @Post('tasks/:task_id/transitions')
  transition(@Tenant() ctx: TenantContext, @Param('task_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.tasks.transition(ctx, id, parse(Transition, b));
  }
}
