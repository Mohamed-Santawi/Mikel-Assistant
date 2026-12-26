import { Body, Controller, Get, HttpCode, Module, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { IntegrationScope } from '../../platform/auth/auth.guard';
import { parse } from '../../platform/http/zod';
import { M01Module } from '../m01-air/m01.module';
import { M02Module } from '../m02-ocean/m02.module';
import { M03Module } from '../m03-road/m03.module';
import { M20Module } from '../m20-billing/m20.module';
import { M23Module } from '../m23-sales/m23.module';
import { M24Module } from '../m24-pricing/m24.module';
import { M25Module } from '../m25-procurement/m25.module';
import { M27Module } from '../m27-portal/m27.module';
import { M31Module } from '../m31-workflow/m31.module';
import { ConversationsService } from './conversations.service';
import { InboundService } from './inbound.service';

const Inbound = z.object({
  channel: z.enum(['WHATSAPP', 'EMAIL']),
  from: z.string().min(3).max(200),
  from_name: z.string().max(200).optional(),
  text: z.string().min(1).max(20000),
  subject: z.string().max(300).optional(),
  external_message_id: z.string().min(1).max(200),
  received_at: z.string().optional(),
  attachments: z
    .array(z.object({ name: z.string(), url: z.string().optional(), mime: z.string().optional() }))
    .max(20)
    .optional(),
});
const Status = z.object({
  status: z.enum(['SENT', 'DELIVERED', 'READ', 'FAILED']),
  external_message_id: z.string().max(200).optional(),
  error: z.string().max(500).optional(),
});
const Reply = z.object({ text: z.string().min(1).max(4000) });

/** Called by n8n with X-Api-Key (scope "automation"). */
@Controller('v1/automation')
class AutomationController {
  constructor(
    private readonly inbound: InboundService,
    private readonly conv: ConversationsService,
  ) {}

  @IntegrationScope('automation')
  @Post('inbound')
  @HttpCode(200)
  receive(@Tenant() ctx: TenantContext, @Body() b: unknown) {
    return this.inbound.handle(ctx, parse(Inbound, b, 'API-E001'));
  }

  @IntegrationScope('automation')
  @Post('messages/by-external/:external_id/status')
  statusByExternal(@Tenant() ctx: TenantContext, @Param('external_id') ext: string, @Body() b: unknown) {
    const p = parse(
      z.object({ status: z.enum(['DELIVERED', 'READ', 'FAILED']), error: z.string().max(500).optional() }),
      b,
    );
    return this.conv.setStatusByExternal(ctx, ext, p.status, p.error);
  }

  @IntegrationScope('automation')
  @Post('messages/:message_id/status')
  status(@Tenant() ctx: TenantContext, @Param('message_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.conv.setStatus(ctx, id, parse(Status, b));
  }
}

/** Staff inbox. */
@Controller('v1/m35/conversations')
class ConversationsController {
  constructor(private readonly svc: ConversationsService) {}
  @Get() list(@Tenant() ctx: TenantContext, @Query() q: Record<string, string>) {
    return this.svc.list(ctx, { status: q.status, mine: q.mine === 'true' });
  }
  @Get(':id') get(@Tenant() ctx: TenantContext, @Param('id', ParseUUIDPipe) id: string) {
    return this.svc.get(ctx, id);
  }
  @Post(':id/reply') @HttpCode(201) reply(
    @Tenant() ctx: TenantContext,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() b: unknown,
  ) {
    return this.svc.reply(ctx, id, parse(Reply, b).text);
  }
  @Post(':id/close') close(
    @Tenant() ctx: TenantContext,
    @Param('id', ParseUUIDPipe) id: string,
    @Body() b: { reason?: string },
  ) {
    return this.svc.close(ctx, id, b?.reason);
  }
}

/** M35 messaging: WhatsApp and email conversations, automatic answers from ERP data, hand-over to staff. */
@Module({
  imports: [M01Module, M02Module, M03Module, M20Module, M23Module, M24Module, M25Module, M27Module, M31Module],
  controllers: [AutomationController, ConversationsController],
  providers: [InboundService, ConversationsService],
  exports: [ConversationsService],
})
export class M35Module {}
