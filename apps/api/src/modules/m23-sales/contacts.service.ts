import { Inject, Injectable } from '@nestjs/common';
import { sql, withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { writeEvent } from '../../platform/outbox/outbox';
import { audit } from '../../platform/audit/audit';

export interface CustomerContactMatch {
  contact_id: string;
  customer_id: string;
  name: string;
  language: string;
  customer_name_ar: string;
  customer_name_en: string;
  whatsapp_consent: boolean;
}

@Injectable()
export class ContactsService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  list(ctx: TenantContext, customerId: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const { rows } = await sql`
        SELECT c.contact_id, c.name, c.role, c.email, c.mobile, c.language,
               (SELECT consent_status FROM m23.contact_consents k WHERE k.contact_id = c.contact_id AND k.channel = 'WHATSAPP' ORDER BY changed_at DESC LIMIT 1) AS whatsapp_consent
        FROM m23.contacts c WHERE c.customer_id = ${customerId} ORDER BY c.name`.execute(tx);
      return { items: rows };
    });
  }

  create(
    ctx: TenantContext,
    customerId: string,
    b: {
      name: string;
      role?: string;
      email?: string;
      mobile?: string;
      language: 'AR' | 'EN';
      whatsapp_consent: boolean;
    },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const cust = await tx
        .selectFrom('m23.customers')
        .select('customer_id')
        .where('customer_id', '=', customerId)
        .executeTakeFirst();
      if (!cust) throw new AppError(404, 'CRM-E404', 'Customer not found.', 'العميل غير موجود.');
      const c = await tx
        .insertInto('m23.contacts')
        .values({
          customer_id: customerId,
          name: b.name,
          role: b.role ?? null,
          email: b.email?.toLowerCase() ?? null,
          mobile: b.mobile ?? null,
          language: b.language,
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      for (const [channel, granted] of [
        ['WHATSAPP', b.whatsapp_consent],
        ['EMAIL', !!b.email],
      ] as const) {
        await tx
          .insertInto('m23.contact_consents')
          .values({
            contact_id: c.contact_id,
            channel,
            consent_status: granted ? 'GRANTED' : 'NOT_ASKED',
            consent_text_version: 'v1',
            source: 'STAFF_ENTRY',
            changed_at: new Date(),
            tenant_id: ctx.tenantId,
            company_id: ctx.companyId,
            created_by: ctx.userId,
          })
          .execute();
      }
      await audit(tx, ctx, {
        module: 'M23',
        table: 'contacts',
        recordId: c.contact_id,
        action: 'CREATE',
        new: { name: c.name },
      });
      await writeEvent(tx, 'm23', ctx, 'crm.consent.changed', {
        contact_id: c.contact_id,
        channel: 'WHATSAPP',
        consent_status: b.whatsapp_consent ? 'GRANTED' : 'NOT_ASKED',
      });
      return c;
    });
  }

  /** Customer contact owning this phone (E.164) or email, with WhatsApp consent. */
  async findByAddressTx(
    tx: Tx,
    channel: 'WHATSAPP' | 'EMAIL',
    address: string,
  ): Promise<CustomerContactMatch | undefined> {
    const { rows } = await sql<CustomerContactMatch>`
      SELECT c.contact_id, c.customer_id, c.name, c.language, cu.legal_name_ar AS customer_name_ar, cu.legal_name_en AS customer_name_en,
             coalesce((SELECT consent_status = 'GRANTED' FROM m23.contact_consents k WHERE k.contact_id = c.contact_id AND k.channel = 'WHATSAPP' ORDER BY changed_at DESC LIMIT 1), false) AS whatsapp_consent
      FROM m23.contacts c JOIN m23.customers cu ON cu.customer_id = c.customer_id
      WHERE ${channel === 'WHATSAPP' ? sql`c.mobile = ${address}` : sql`lower(c.email) = ${address.toLowerCase()}`}
      ORDER BY c.created_at LIMIT 1`.execute(tx);
    return rows[0];
  }
}
