import { Body, Controller, Get, HttpCode, Module, Param, ParseUUIDPipe, Post } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { parse } from '../../platform/http/zod';
import { SuppliersService } from './suppliers.service';

const CreateSupplier = z.object({
  legal_name_en: z.string().min(1).max(150),
  legal_name_ar: z.string().min(1).max(150),
  country_code: z.string().length(2),
  category: z.enum(['CARRIER', 'BROKER', 'WH_SUPP', 'SPARE', 'IT', 'FACILITY', 'CONSULT', 'OTHER']),
  currency: z.string().length(3).default('SAR'),
  payment_terms_days: z.number().int().min(0).default(30),
  vat_number: z.string().max(15).optional(),
});
const AddContact = z
  .object({
    name: z.string().min(1).max(120),
    role: z.string().max(60).optional(),
    email: z.string().email().optional(),
    mobile: z
      .string()
      .regex(/^\+[1-9]\d{7,14}$/)
      .optional(),
    language: z.enum(['AR', 'EN']).default('EN'),
    rfq_modes: z.array(z.enum(['AIR', 'OCEAN', 'ROAD', 'CUSTOMS', 'WAREHOUSE'])).min(1),
    preferred_channel: z.enum(['WHATSAPP', 'EMAIL']).default('EMAIL'),
    whatsapp_consent: z.boolean().default(false),
  })
  .refine((c) => c.email || c.mobile, { message: 'email or mobile is required' });

@Controller('v1/m25/suppliers')
class SuppliersController {
  constructor(private readonly svc: SuppliersService) {}
  @Get() list(@Tenant() ctx: TenantContext) {
    return this.svc.list(ctx);
  }
  @Post() @HttpCode(201) create(@Tenant() ctx: TenantContext, @Body() b: unknown) {
    return this.svc.create(ctx, parse(CreateSupplier, b, 'PRO-E001'));
  }
  @Post(':supplier_id/contacts')
  @HttpCode(201)
  addContact(@Tenant() ctx: TenantContext, @Param('supplier_id', ParseUUIDPipe) id: string, @Body() b: unknown) {
    return this.svc.addContact(ctx, id, parse(AddContact, b, 'PRO-E002'));
  }
}

/** M25 Procurement: suppliers, carriers and agents, with the contacts who receive RFQs. */
@Module({ controllers: [SuppliersController], providers: [SuppliersService], exports: [SuppliersService] })
export class M25Module {}
