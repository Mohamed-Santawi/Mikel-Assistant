import { Inject, Injectable } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { nextNumber } from '../../platform/db/numbering';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';
import { SuppliersService, type RfqContact } from '../m25-procurement/suppliers.service';
import { QueuesService } from '../m31-workflow/queues.service';
import { TasksService } from '../m31-workflow/tasks.service';
import { parseQuote } from './quote-parser';

export interface CreateRfq {
  mode: 'AIR' | 'OCEAN' | 'ROAD' | 'CUSTOMS' | 'WAREHOUSE';
  origin: string;
  destination: string;
  shipment: {
    commodity: string;
    pieces?: number;
    weight_kg?: number;
    volume_m3?: number;
    containers?: string;
    incoterm?: string;
    ready_date?: string;
    dg?: boolean;
  };
  due_hours: number;
  validity_hours: number;
  notes?: string;
  customer_id?: string;
  supplier_ids?: string[];
}

const MODE_AR: Record<string, string> = {
  AIR: 'جوي',
  OCEAN: 'بحري',
  ROAD: 'بري',
  CUSTOMS: 'تخليص جمركي',
  WAREHOUSE: 'تخزين',
};

export function rfqMessage(lang: string, name: string, rfqNo: string, r: CreateRfq, dueAt: Date) {
  const s = r.shipment;
  const due = dueAt.toISOString().slice(0, 16).replace('T', ' ') + ' UTC';
  const cargo = [
    s.commodity,
    s.pieces && `${s.pieces} pcs`,
    s.weight_kg && `${s.weight_kg} kg`,
    s.volume_m3 && `${s.volume_m3} cbm`,
    s.containers,
  ]
    .filter(Boolean)
    .join(', ');
  const summary =
    `${lang === 'AR' ? MODE_AR[r.mode] : r.mode} ${r.origin}-${r.destination}, ${cargo}${s.ready_date ? (lang === 'AR' ? '، جاهزة ' : ', ready ') + s.ready_date : ''}`.replace(
      /\s+/g,
      ' ',
    );
  if (lang === 'AR') {
    return {
      summary,
      subject: `طلب عرض سعر ${rfqNo} — ${MODE_AR[r.mode]} ${r.origin} ← ${r.destination}`,
      text: [
        `مرحباً ${name}،`,
        `نرجو تزويدنا بأفضل سعر لطلب ${rfqNo}:`,
        `النوع: ${MODE_AR[r.mode]}`,
        `من: ${r.origin} إلى: ${r.destination}`,
        `البضاعة: ${cargo}`,
        s.ready_date && `تاريخ الجاهزية: ${s.ready_date}`,
        s.incoterm && `شروط التسليم: ${s.incoterm}`,
        s.dg && 'بضاعة خطرة: نعم',
        r.notes && `ملاحظات: ${r.notes}`,
        `آخر موعد للرد: ${due}`,
        `نرجو الرد على هذه الرسالة بالسعر الإجمالي والعملة، ومدة الترانزيت بالأيام، وتاريخ صلاحية العرض، مع ذكر الرقم ${rfqNo}.`,
        'شكراً — إيرلي أرايف',
      ]
        .filter(Boolean)
        .join('\n'),
    };
  }
  return {
    summary,
    subject: `RFQ ${rfqNo} — ${r.mode} ${r.origin} → ${r.destination}`,
    text: [
      `Dear ${name},`,
      `Early Arrive requests your best rate for ${rfqNo}:`,
      `Mode: ${r.mode}`,
      `From: ${r.origin} To: ${r.destination}`,
      `Cargo: ${cargo}`,
      s.ready_date && `Ready date: ${s.ready_date}`,
      s.incoterm && `Incoterm: ${s.incoterm}`,
      s.dg && 'Dangerous goods: yes',
      r.notes && `Notes: ${r.notes}`,
      `Reply by: ${due}`,
      `Please reply to this message with the total price and currency, transit time in days and offer validity, quoting ${rfqNo}.`,
      'Thank you — Early Arrive',
    ]
      .filter(Boolean)
      .join('\n'),
  };
}

@Injectable()
export class RfqService {
  constructor(
    @Inject(DB_TOKEN) private readonly db: Kysely<DB>,
    private readonly suppliers: SuppliersService,
    private readonly queues: QueuesService,
    private readonly tasks: TasksService,
  ) {}

  /** Creates RFQ-YYYY-NNNNN, picks recipients and emits prc.spot.requested with one ready message per recipient (n8n sends them). */
  create(ctx: TenantContext, r: CreateRfq) {
    return withTenant(this.db, ctx, async (tx) => {
      const contacts: RfqContact[] = await this.suppliers.rfqContactsTx(tx, r.mode, r.supplier_ids);
      if (!contacts.length)
        throw new AppError(
          422,
          'PRC-E010',
          `No supplier contact receives ${r.mode} RFQs.`,
          `لا يوجد مورد مسجل لاستقبال طلبات ${MODE_AR[r.mode]}.`,
          'supplier_ids',
        );
      const rfq_no = await nextNumber(tx, 'RFQ');
      const dueAt = new Date(Date.now() + r.due_hours * 3_600_000);
      const spot = await tx
        .insertInto('m24.spot_requests')
        .values({
          rfq_no,
          mode: r.mode,
          origin: r.origin.toUpperCase(),
          destination: r.destination.toUpperCase(),
          lane: `${r.origin}-${r.destination}`.toUpperCase().slice(0, 11),
          shipment: JSON.stringify(r.shipment),
          validity_hours: r.validity_hours,
          due_at: dueAt,
          notes: r.notes ?? null,
          customer_id: r.customer_id ?? null,
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      const recipients = [];
      for (const c of contacts) {
        const rec = await tx
          .insertInto('m24.spot_recipients')
          .values({
            spot_id: spot.spot_id,
            supplier_id: c.supplier_id,
            supplier_contact_id: c.contact_id,
            supplier_name: c.supplier_name,
            channel: c.channel,
            address: c.address,
            language: c.language,
            tenant_id: ctx.tenantId,
            company_id: ctx.companyId,
            created_by: ctx.userId,
          })
          .returningAll()
          .executeTakeFirstOrThrow();
        recipients.push({
          recipient_id: rec.recipient_id,
          supplier_name: c.supplier_name,
          name: c.name,
          channel: c.channel,
          to: c.address,
          language: c.language,
          ...rfqMessage(c.language, c.name, rfq_no, r, dueAt),
        });
      }
      await audit(tx, ctx, {
        module: 'M24',
        table: 'spot_requests',
        recordId: spot.spot_id,
        action: 'CREATE',
        new: { rfq_no, recipients: recipients.length },
      });
      await writeEvent(
        tx,
        'm24',
        ctx,
        'prc.spot.requested',
        { spot_id: spot.spot_id, rfq_no, mode: r.mode, lane: spot.lane, due_at: dueAt, recipients },
        { correlationId: spot.spot_id },
      );
      return { ...spot, recipients };
    });
  }

  list(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => {
      const items = await tx
        .selectFrom('m24.spot_requests as s')
        .select([
          's.spot_id',
          's.rfq_no',
          's.mode',
          's.origin',
          's.destination',
          's.status',
          's.due_at',
          's.requested_at',
          's.shipment',
          's.selected_response_id',
        ])
        .select((eb) => [
          eb
            .selectFrom('m24.spot_recipients as r')
            .whereRef('r.spot_id', '=', 's.spot_id')
            .select(eb.fn.countAll<string>().as('n'))
            .as('recipients'),
          eb
            .selectFrom('m24.spot_responses as p')
            .whereRef('p.spot_id', '=', 's.spot_id')
            .select(eb.fn.countAll<string>().as('n'))
            .as('responses'),
        ])
        .where('s.company_id', '=', ctx.companyId)
        .where('s.rfq_no', 'is not', null)
        .orderBy('s.requested_at', 'desc')
        .limit(200)
        .execute();
      return { items };
    });
  }

  get(ctx: TenantContext, spotId: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const spot = await tx
        .selectFrom('m24.spot_requests')
        .selectAll()
        .where('spot_id', '=', spotId)
        .executeTakeFirst();
      if (!spot) throw new AppError(404, 'PRC-E404', 'RFQ not found.', 'طلب عرض السعر غير موجود.');
      const recipients = await tx
        .selectFrom('m24.spot_recipients')
        .selectAll()
        .where('spot_id', '=', spotId)
        .orderBy('supplier_name')
        .execute();
      const responses = await tx
        .selectFrom('m24.spot_responses')
        .selectAll()
        .where('spot_id', '=', spotId)
        .orderBy('amount')
        .execute();
      return { ...spot, recipients, responses };
    });
  }

  /** n8n reports whether the RFQ message reached the recipient. */
  setRecipientStatus(ctx: TenantContext, recipientId: string, status: 'SENT' | 'FAILED') {
    return withTenant(this.db, ctx, async (tx) => {
      const r = await tx
        .updateTable('m24.spot_recipients')
        .set({ status, sent_at: status === 'SENT' ? new Date() : null, updated_at: new Date() })
        .where('recipient_id', '=', recipientId)
        .where('status', 'in', ['PENDING', 'FAILED'])
        .returningAll()
        .executeTakeFirst();
      if (!r)
        throw new AppError(
          404,
          'PRC-E405',
          'Recipient not found or already answered.',
          'المستلم غير موجود أو رد بالفعل.',
        );
      return r;
    });
  }

  /**
   * Stores a supplier's reply against the RFQ named in the text, or the latest open RFQ sent to this contact.
   * Returns undefined when no open RFQ matches.
   */
  async recordResponseTx(
    tx: Tx,
    ctx: TenantContext,
    a: {
      supplier_id: string;
      supplier_contact_id: string;
      supplier_name: string;
      rfq_no?: string;
      raw_text: string;
      message_id: string;
    },
  ) {
    let q = tx
      .selectFrom('m24.spot_recipients as r')
      .innerJoin('m24.spot_requests as s', 's.spot_id', 'r.spot_id')
      .select(['r.recipient_id', 's.spot_id', 's.rfq_no', 's.status'])
      .where('r.supplier_contact_id', '=', a.supplier_contact_id)
      .where('s.status', '=', 'REQUESTED')
      .orderBy('s.requested_at', 'desc');
    if (a.rfq_no) q = q.where('s.rfq_no', '=', a.rfq_no);
    let match = await q.executeTakeFirst();
    if (!match && a.rfq_no) {
      match = await tx
        .selectFrom('m24.spot_recipients as r')
        .innerJoin('m24.spot_requests as s', 's.spot_id', 'r.spot_id')
        .select(['r.recipient_id', 's.spot_id', 's.rfq_no', 's.status'])
        .where('r.supplier_id', '=', a.supplier_id)
        .where('s.rfq_no', '=', a.rfq_no)
        .where('s.status', '=', 'REQUESTED')
        .executeTakeFirst();
    }
    if (!match) return undefined;
    const p = parseQuote(a.raw_text);
    const resp = await tx
      .insertInto('m24.spot_responses')
      .values({
        spot_id: match.spot_id,
        recipient_id: match.recipient_id,
        supplier_id: a.supplier_id,
        raw_text: a.raw_text,
        amount: p.amount,
        currency: p.currency,
        transit_days: p.transit_days,
        valid_until: p.valid_until,
        parsed_by: 'RULES',
        parse_confidence: p.confidence,
        source_message_id: a.message_id,
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        created_by: ctx.userId,
      })
      .returningAll()
      .executeTakeFirstOrThrow();
    await tx
      .updateTable('m24.spot_recipients')
      .set({ status: 'RESPONDED', updated_at: new Date() })
      .where('recipient_id', '=', match.recipient_id)
      .execute();
    const queue = await this.queues.queueForIntentTx(tx, ctx, 'SUPPLIER_QUOTE');
    const price = p.amount ? `${p.amount} ${p.currency ?? ''}`.trim() : 'بدون سعر واضح';
    await this.tasks.createTx(tx, ctx, {
      task_type: 'SUPPLIER_OFFER_REVIEW',
      source_module: 'M24',
      record_type: 'spot_requests',
      record_id: match.spot_id,
      queue_id: queue.queue_id,
      title: `عرض ${a.supplier_name} على ${match.rfq_no}: ${price}`,
      due_minutes: queue.first_response_minutes,
      details: { rfq_no: match.rfq_no, response_id: resp.response_id, supplier: a.supplier_name, parsed: p },
      alert_text: `وصل عرض سعر من ${a.supplier_name} على ${match.rfq_no} (${price}). راجعه في النظام.`,
    });
    await writeEvent(
      tx,
      'm24',
      ctx,
      'prc.spot.responded',
      {
        spot_id: match.spot_id,
        rfq_no: match.rfq_no,
        response_id: resp.response_id,
        supplier_id: a.supplier_id,
        amount: p.amount,
        currency: p.currency,
      },
      { correlationId: match.spot_id },
    );
    return { rfq_no: match.rfq_no!, response: resp };
  }

  /** Staff pick the winning offer (REQUESTED → ANSWERED). Staff may correct the parsed figures first. */
  select(
    ctx: TenantContext,
    spotId: string,
    responseId: string,
    fix?: { amount?: number; currency?: string; transit_days?: number },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const spot = await tx
        .selectFrom('m24.spot_requests')
        .selectAll()
        .where('spot_id', '=', spotId)
        .forUpdate()
        .executeTakeFirst();
      if (!spot) throw new AppError(404, 'PRC-E404', 'RFQ not found.', 'طلب عرض السعر غير موجود.');
      if (spot.status !== 'REQUESTED')
        throw new AppError(409, 'PRC-E409', `RFQ is ${spot.status}.`, `طلب عرض السعر حالته ${spot.status}.`);
      let resp = await tx
        .selectFrom('m24.spot_responses')
        .selectAll()
        .where('response_id', '=', responseId)
        .where('spot_id', '=', spotId)
        .executeTakeFirst();
      if (!resp) throw new AppError(404, 'PRC-E406', 'Offer not found.', 'العرض غير موجود.');
      if (fix && Object.keys(fix).length) {
        resp = await tx
          .updateTable('m24.spot_responses')
          .set({ ...fix, parsed_by: 'STAFF', updated_at: new Date() })
          .where('response_id', '=', responseId)
          .returningAll()
          .executeTakeFirstOrThrow();
      }
      if (!resp.amount || !resp.currency)
        throw new AppError(
          422,
          'PRC-E011',
          'Enter the price and currency before selecting.',
          'ادخل السعر والعملة قبل الاختيار.',
          'amount',
        );
      const upd = await tx
        .updateTable('m24.spot_requests')
        .set({
          status: 'ANSWERED',
          selected_response_id: responseId,
          updated_at: new Date(),
          row_version: spot.row_version + 1,
        })
        .where('spot_id', '=', spotId)
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, {
        module: 'M24',
        table: 'spot_requests',
        recordId: spotId,
        action: 'TRANSITION',
        old: { status: 'REQUESTED' },
        new: { status: 'ANSWERED', response_id: responseId },
      });
      await writeEvent(
        tx,
        'm24',
        ctx,
        'prc.spot.answered',
        {
          spot_id: spotId,
          rfq_no: spot.rfq_no,
          response_id: responseId,
          supplier_id: resp.supplier_id,
          amount: resp.amount,
          currency: resp.currency,
          transit_days: resp.transit_days,
        },
        { correlationId: spotId },
      );
      return upd;
    });
  }

  async openCountTx(tx: Tx, ctx: TenantContext) {
    const r = await tx
      .selectFrom('m24.spot_requests')
      .select((eb) => eb.fn.countAll<string>().as('n'))
      .where('company_id', '=', ctx.companyId)
      .where('status', '=', 'REQUESTED')
      .where('rfq_no', 'is not', null)
      .executeTakeFirstOrThrow();
    return Number(r.n);
  }
}
