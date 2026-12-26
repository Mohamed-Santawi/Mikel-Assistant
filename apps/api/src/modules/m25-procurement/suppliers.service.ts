import { Inject, Injectable } from '@nestjs/common';
import { sql, withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';

export interface RfqContact {
  supplier_id: string;
  supplier_name: string;
  contact_id: string;
  name: string;
  channel: 'WHATSAPP' | 'EMAIL';
  address: string;
  language: string;
}

@Injectable()
export class SuppliersService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  list(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => {
      const items = await tx
        .selectFrom('m25.suppliers')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .orderBy('legal_name_en')
        .execute();
      const contacts = await tx
        .selectFrom('m25.supplier_contacts')
        .selectAll()
        .where('company_id', '=', ctx.companyId)
        .where('active', '=', true)
        .execute();
      return { items: items.map((s) => ({ ...s, contacts: contacts.filter((c) => c.supplier_id === s.supplier_id) })) };
    });
  }

  create(
    ctx: TenantContext,
    b: {
      legal_name_en: string;
      legal_name_ar: string;
      country_code: string;
      category: string;
      currency: string;
      payment_terms_days: number;
      vat_number?: string;
    },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const s = await tx
        .insertInto('m25.suppliers')
        .values({
          ...b,
          vat_number: b.vat_number ?? null,
          tax_residency: b.country_code === 'SA' ? 'SAUDI_RESIDENT' : 'NON_RESIDENT',
          is_preferred: false,
          performance_score: 0,
          status: 'ACTIVE',
          flags: JSON.stringify({}),
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, {
        module: 'M25',
        table: 'suppliers',
        recordId: s.supplier_id,
        action: 'CREATE',
        new: { name: s.legal_name_en },
      });
      await writeEvent(tx, 'm25', ctx, 'pro.supplier.changed', { supplier_id: s.supplier_id, change: 'CREATED' });
      return s;
    });
  }

  addContact(
    ctx: TenantContext,
    supplierId: string,
    b: {
      name: string;
      role?: string;
      email?: string;
      mobile?: string;
      language: 'AR' | 'EN';
      rfq_modes: string[];
      preferred_channel: 'WHATSAPP' | 'EMAIL';
      whatsapp_consent: boolean;
    },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const s = await tx
        .selectFrom('m25.suppliers')
        .select('supplier_id')
        .where('supplier_id', '=', supplierId)
        .executeTakeFirst();
      if (!s) throw new AppError(404, 'PRO-E404', 'Supplier not found.', 'المورد غير موجود.');
      if (b.preferred_channel === 'WHATSAPP' && (!b.mobile || !b.whatsapp_consent)) {
        throw new AppError(
          422,
          'PRO-E010',
          'WhatsApp needs a mobile number and consent.',
          'الواتساب محتاج رقم موبايل وموافقة.',
          'preferred_channel',
        );
      }
      return tx
        .insertInto('m25.supplier_contacts')
        .values({
          ...b,
          email: b.email?.toLowerCase() ?? null,
          mobile: b.mobile ?? null,
          role: b.role ?? null,
          supplier_id: supplierId,
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
    });
  }

  /** Contacts who receive RFQs for this mode (optionally only for the chosen suppliers), on their preferred channel. */
  async rfqContactsTx(tx: Tx, mode: string, supplierIds?: string[]): Promise<RfqContact[]> {
    const { rows } = await sql<RfqContact>`
      SELECT s.supplier_id, s.legal_name_en AS supplier_name, c.contact_id, c.name, c.language,
             CASE WHEN c.preferred_channel = 'WHATSAPP' AND c.whatsapp_consent AND c.mobile IS NOT NULL THEN 'WHATSAPP' ELSE 'EMAIL' END AS channel,
             CASE WHEN c.preferred_channel = 'WHATSAPP' AND c.whatsapp_consent AND c.mobile IS NOT NULL THEN c.mobile ELSE c.email END AS address
      FROM m25.supplier_contacts c JOIN m25.suppliers s ON s.supplier_id = c.supplier_id
      WHERE c.active AND s.status = 'ACTIVE' AND ${mode} = ANY (c.rfq_modes)
        ${supplierIds?.length ? sql`AND s.supplier_id = ANY (${supplierIds}::uuid[])` : sql``}
        AND (c.email IS NOT NULL OR (c.preferred_channel = 'WHATSAPP' AND c.whatsapp_consent AND c.mobile IS NOT NULL))
      ORDER BY s.is_preferred DESC, s.performance_score DESC`.execute(tx);
    return rows;
  }

  async findContactByAddressTx(tx: Tx, channel: 'WHATSAPP' | 'EMAIL', address: string) {
    const { rows } = await sql<{
      contact_id: string;
      supplier_id: string;
      name: string;
      language: string;
      supplier_name: string;
    }>`
      SELECT c.contact_id, c.supplier_id, c.name, c.language, s.legal_name_en AS supplier_name
      FROM m25.supplier_contacts c JOIN m25.suppliers s ON s.supplier_id = c.supplier_id
      WHERE c.active AND ${channel === 'WHATSAPP' ? sql`c.mobile = ${address}` : sql`lower(c.email) = ${address.toLowerCase()}`} LIMIT 1`.execute(
      tx,
    );
    return rows[0];
  }
}
