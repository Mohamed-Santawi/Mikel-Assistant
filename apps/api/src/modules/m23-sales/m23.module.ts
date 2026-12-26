import { Body, Controller, Get, HttpCode, Module, Param, ParseUUIDPipe, Post } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { parse } from '../../platform/http/zod';
import { CustomersController } from './customers/customers.controller';
import { CustomersService } from './customers/customers.service';
import { ContactsService } from './contacts.service';
import { QuotationsService } from './quotations.service';

const CreateContact = z
  .object({
    name: z.string().min(1).max(120),
    role: z.string().max(60).optional(),
    email: z.string().email().optional(),
    mobile: z
      .string()
      .regex(/^\+[1-9]\d{7,14}$/, 'E.164, e.g. +966501234567')
      .optional(),
    language: z.enum(['AR', 'EN']).default('AR'),
    whatsapp_consent: z.boolean().default(false),
  })
  .refine((c) => c.email || c.mobile, { message: 'email or mobile is required' });

@Controller('v1/m23/customers/:customer_id/contacts')
class ContactsController {
  constructor(private readonly svc: ContactsService) {}
  @Get() list(@Tenant() ctx: TenantContext, @Param('customer_id', ParseUUIDPipe) id: string) {
    return this.svc.list(ctx, id);
  }
  @Post()
  @HttpCode(201)
  create(@Tenant() ctx: TenantContext, @Param('customer_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.svc.create(ctx, id, parse(CreateContact, b, 'CRM-E002'));
  }
}

/** M23 Sales and CRM. Writes only schema m23; other modules are reached through their API or events. */
@Module({
  controllers: [CustomersController, ContactsController],
  providers: [CustomersService, ContactsService, QuotationsService],
  exports: [CustomersService, ContactsService, QuotationsService],
})
export class M23Module {}
