import { Inject, Injectable } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { writeEvent } from '../../platform/outbox/outbox';
import { ContactsService, type CustomerContactMatch } from '../m23-sales/contacts.service';
import { QuotationsService } from '../m23-sales/quotations.service';
import { SuppliersService } from '../m25-procurement/suppliers.service';
import { RfqService } from '../m24-pricing/rfq.service';
import { QueuesService } from '../m31-workflow/queues.service';
import { TasksService } from '../m31-workflow/tasks.service';
import { QueriesService, type QueryTopic } from '../m27-portal/queries.service';
import { AirJobsService } from '../m01-air/air-jobs.service';
import { OceanTrackingService } from '../m02-ocean/m02.module';
import { RoadTrackingService } from '../m03-road/m03.module';
import { InvoicesReadService } from '../m20-billing/m20.module';
import type { ShipmentSummary } from '../shipment-summary';
import { classify, type Classification, type Intent } from './classifier';
import { R, saidSalam, type Lang } from './replies';
import { normalizeAddress } from './address';

export interface InboundMessage {
  channel: 'WHATSAPP' | 'EMAIL';
  from: string;
  from_name?: string;
  text: string;
  subject?: string;
  external_message_id: string;
  received_at?: string;
  attachments?: { name: string; url?: string; mime?: string }[];
}

/** What the decision step returns: the reply text and, when a person must act, the query and task it opened. */
interface Decision {
  text: string;
  routed?: boolean;
  query_no?: string;
  task_id?: string;
  queue_id?: string;
  owner?: string | null;
}

export interface InboundResult {
  action: 'REPLY' | 'ROUTED' | 'DUPLICATE';
  conversation_id?: string;
  message_id?: string;
  intent?: Intent;
  party_type?: string;
  query_no?: string;
  task_id?: string;
  /** What n8n must send back now (null for duplicates). Report the result to POST /v1/automation/messages/{id}/status. */
  reply: null | {
    message_id: string;
    channel: 'WHATSAPP' | 'EMAIL';
    to: string;
    subject?: string;
    text: string;
    language: Lang;
  };
}

const INTENT_AR: Record<string, string> = {
  SHIPMENT_STATUS: 'حالة شحنة',
  INVOICE: 'فواتير',
  QUOTE_REQUEST: 'طلب عرض سعر',
  QUOTE_STATUS: 'متابعة عرض سعر',
  BOOKING_REQUEST: 'طلب حجز',
  COMPLAINT: 'شكوى',
  DOCUMENTS: 'مستندات',
  HUMAN: 'طلب التحدث مع موظف',
  OTHER: 'استفسار',
};

const TOPIC: Partial<Record<Intent, QueryTopic>> = {
  SHIPMENT_STATUS: 'SHIPMENT_STATUS',
  INVOICE: 'INVOICE',
  QUOTE_REQUEST: 'QUOTE_REQUEST',
  QUOTE_STATUS: 'QUOTE_STATUS',
  BOOKING_REQUEST: 'BOOKING_REQUEST',
  COMPLAINT: 'COMPLAINT',
  DOCUMENTS: 'DOCUMENTS',
};

@Injectable()
export class InboundService {
  constructor(
    @Inject(DB_TOKEN) private readonly db: Kysely<DB>,
    private readonly contacts: ContactsService,
    private readonly quotations: QuotationsService,
    private readonly suppliers: SuppliersService,
    private readonly rfq: RfqService,
    private readonly queues: QueuesService,
    private readonly tasks: TasksService,
    private readonly queries: QueriesService,
    private readonly air: AirJobsService,
    private readonly ocean: OceanTrackingService,
    private readonly road: RoadTrackingService,
    private readonly invoices: InvoicesReadService,
  ) {}

  /** One transaction: store the message, decide, store the reply, create query/task if a person must act. */
  handle(ctx: TenantContext, m: InboundMessage): Promise<InboundResult> {
    return withTenant(this.db, ctx, async (tx) => {
      const dup = await tx
        .selectFrom('m35.conversation_messages')
        .select(['message_id', 'conversation_id'])
        .where('external_message_id', '=', m.external_message_id)
        .executeTakeFirst();
      if (dup)
        return { action: 'DUPLICATE', conversation_id: dup.conversation_id, message_id: dup.message_id, reply: null };

      const address = normalizeAddress(m.channel, m.from);
      const customer = await this.contacts.findByAddressTx(tx, m.channel, address);
      const supplier = customer ? undefined : await this.suppliers.findContactByAddressTx(tx, m.channel, address);
      const fullText = [m.subject, m.text].filter(Boolean).join('\n');
      const c = classify(fullText, { isSupplier: !!supplier });
      const lang: Lang = (customer?.language as Lang) ?? (supplier?.language as Lang) ?? c.language;

      const conv = await this.conversationTx(tx, ctx, m, address, lang, customer, supplier);
      const inMsg = await tx
        .insertInto('m35.conversation_messages')
        .values({
          conversation_id: conv.conversation_id,
          direction: 'IN',
          external_message_id: m.external_message_id,
          body: m.text,
          subject: m.subject ?? null,
          attachments: JSON.stringify(m.attachments ?? []),
          intent: c.intent,
          refs: JSON.stringify(c.refs),
          delivery_status: 'RECEIVED',
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();

      const decision: Decision = supplier
        ? await this.fromSupplierTx(tx, ctx, lang, supplier, m, fullText, c, inMsg.message_id)
        : customer
          ? await this.fromCustomerTx(tx, ctx, lang, customer, m, c, conv.conversation_id, conv.status)
          : await this.fromUnknownTx(tx, ctx, lang, m, c, conv.conversation_id);

      const out = await tx
        .insertInto('m35.conversation_messages')
        .values({
          conversation_id: conv.conversation_id,
          direction: 'OUT',
          body: decision.text,
          subject: m.channel === 'EMAIL' ? `Re: ${m.subject ?? 'Early Arrive'}` : null,
          is_auto: true,
          delivery_status: 'QUEUED',
          intent: c.intent,
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();

      await tx
        .updateTable('m35.conversations')
        .set({
          last_intent: c.intent,
          last_message_at: new Date(),
          updated_at: new Date(),
          status: decision.routed ? 'WAITING_STAFF' : conv.status === 'WAITING_STAFF' ? 'WAITING_STAFF' : 'OPEN',
          assigned_queue_id: decision.queue_id ?? conv.assigned_queue_id,
          assigned_user_id: decision.owner ?? conv.assigned_user_id,
          window_expires_at: m.channel === 'WHATSAPP' ? new Date(Date.now() + 24 * 3_600_000) : null,
        })
        .where('conversation_id', '=', conv.conversation_id)
        .execute();

      await writeEvent(
        tx,
        'm35',
        ctx,
        'api.message.received',
        {
          conversation_id: conv.conversation_id,
          message_id: inMsg.message_id,
          channel: m.channel,
          party_type: conv.party_type,
          intent: c.intent,
          routed: !!decision.routed,
        },
        { correlationId: conv.conversation_id, idempotencyKey: m.external_message_id },
      );

      return {
        action: decision.routed ? 'ROUTED' : 'REPLY',
        conversation_id: conv.conversation_id,
        message_id: inMsg.message_id,
        intent: c.intent,
        party_type: conv.party_type,
        query_no: decision.query_no,
        task_id: decision.task_id,
        reply: {
          message_id: out.message_id,
          channel: m.channel,
          to: address,
          subject: out.subject ?? undefined,
          text: decision.text,
          language: lang,
        },
      };
    });
  }

  private async conversationTx(
    tx: Tx,
    ctx: TenantContext,
    m: InboundMessage,
    address: string,
    lang: Lang,
    customer?: CustomerContactMatch,
    supplier?: { contact_id: string; supplier_id: string; name: string },
  ) {
    const open = await tx
      .selectFrom('m35.conversations')
      .selectAll()
      .where('channel', '=', m.channel)
      .where('external_party', '=', address)
      .where('status', '<>', 'CLOSED')
      .orderBy('last_message_at', 'desc')
      .forUpdate()
      .executeTakeFirst();
    if (open) return open;
    return tx
      .insertInto('m35.conversations')
      .values({
        channel: m.channel,
        external_party: address,
        display_name: m.from_name ?? customer?.name ?? supplier?.name ?? null,
        party_type: customer ? 'CUSTOMER' : supplier ? 'SUPPLIER' : 'UNKNOWN',
        customer_id: customer?.customer_id ?? null,
        contact_id: customer?.contact_id ?? supplier?.contact_id ?? null,
        supplier_id: supplier?.supplier_id ?? null,
        language: lang,
        subject: m.subject ?? null,
        tenant_id: ctx.tenantId,
        company_id: ctx.companyId,
        created_by: ctx.userId,
      })
      .returningAll()
      .executeTakeFirstOrThrow();
  }

  // ---------------------------------------------------------------- customers
  private async fromCustomerTx(
    tx: Tx,
    ctx: TenantContext,
    lang: Lang,
    who: CustomerContactMatch,
    m: InboundMessage,
    c: Classification,
    convId: string,
    convStatus: string,
  ): Promise<Decision> {
    const name = who.name.split(' ')[0];
    switch (c.intent) {
      case 'GREETING':
        return { text: R.menu(lang, name, saidSalam(m.text ?? '')) };
      case 'SHIPMENT_STATUS': {
        const refs = [...c.refs.jobNos, ...c.refs.awbs, ...c.refs.containers, ...c.refs.bls];
        if (!refs.length) {
          const active = await this.shipmentsTx(tx, who.customer_id);
          return { text: active.length ? R.shipments(lang, active) : R.noActiveShipments(lang) };
        }
        const found: ShipmentSummary[] = [];
        const missing: string[] = [];
        for (const ref of refs) {
          const hit = await this.shipmentsTx(tx, who.customer_id, ref);
          if (hit.length) found.push(...hit);
          else missing.push(ref);
        }
        if (found.length && !missing.length) return { text: R.shipments(lang, dedupe(found)) };
        const routed = await this.routeTx(
          tx,
          ctx,
          lang,
          'SHIPMENT_STATUS',
          m,
          who.customer_id,
          who.contact_id,
          convId,
          missing[0]!,
          c,
        );
        const text = found.length
          ? R.shipments(lang, dedupe(found)) +
            '\n\n' +
            R.refNotFound(lang, missing.join(', '), routed.query_no, routed.minutes)
          : R.refNotFound(lang, missing.join(', '), routed.query_no, routed.minutes);
        return { ...routed, text };
      }
      case 'INVOICE': {
        if (c.refs.invoiceNos.length) {
          const inv = await this.invoices.findForCustomerTx(tx, who.customer_id, c.refs.invoiceNos[0]!);
          if (inv) return { text: R.invoice(lang, inv) };
          const routed = await this.routeTx(
            tx,
            ctx,
            lang,
            'INVOICE',
            m,
            who.customer_id,
            who.contact_id,
            convId,
            c.refs.invoiceNos[0]!,
            c,
          );
          return { ...routed, text: R.refNotFound(lang, c.refs.invoiceNos[0]!, routed.query_no, routed.minutes) };
        }
        return { text: R.openInvoices(lang, await this.invoices.openForCustomerTx(tx, who.customer_id)) };
      }
      case 'QUOTE_STATUS': {
        const no = c.refs.quotationNos[0];
        const q = no ? await this.quotations.findForCustomerTx(tx, who.customer_id, no) : undefined;
        if (q) return { text: R.quotation(lang, q) };
        break;
      }
    }
    // Everything else needs a person; do not open a second request while one is open in this conversation.
    if (convStatus === 'WAITING_STAFF') {
      const open = await this.queries.openForConversationTx(tx, convId);
      if (open && c.intent !== 'COMPLAINT') return { text: R.alreadyWithTeam(lang, open.query_no) };
    }
    const intent = c.intent === 'QUOTE_STATUS' ? 'QUOTE_REQUEST' : c.intent;
    const routed = await this.routeTx(
      tx,
      ctx,
      lang,
      intent,
      m,
      who.customer_id,
      who.contact_id,
      convId,
      c.refs.quotationNos[0] ?? null,
      c,
      who.customer_name_ar,
    );
    return { ...routed, text: R.routed(lang, intent, routed.query_no, routed.minutes) };
  }

  private async shipmentsTx(tx: Tx, customerId: string, ref?: string): Promise<ShipmentSummary[]> {
    // One connection per transaction: query the modules one after another.
    const a = await this.air.findForCustomerTx(tx, customerId, ref);
    const o = await this.ocean.findForCustomerTx(tx, customerId, ref);
    const r = await this.road.findForCustomerTx(tx, customerId, ref);
    return [...a, ...o, ...r];
  }

  // ---------------------------------------------------------------- unknown senders
  private async fromUnknownTx(
    tx: Tx,
    ctx: TenantContext,
    lang: Lang,
    m: InboundMessage,
    c: Classification,
    convId: string,
  ): Promise<Decision> {
    // a plain greeting is answered, not turned into a request for the sales team
    if (c.intent === 'GREETING') return { text: R.welcomeUnknown(lang, saidSalam(m.text ?? '')) };
    const sensitive = ['SHIPMENT_STATUS', 'INVOICE', 'QUOTE_STATUS', 'DOCUMENTS'].includes(c.intent);
    const intent: Intent = sensitive ? 'HUMAN' : c.intent === 'COMPLAINT' ? 'COMPLAINT' : 'QUOTE_REQUEST';
    const open = await this.queries.openForConversationTx(tx, convId);
    if (open) return { text: R.alreadyWithTeam(lang, open.query_no) };
    const routed = await this.routeTx(
      tx,
      ctx,
      lang,
      intent,
      m,
      null,
      null,
      convId,
      [...c.refs.jobNos, ...c.refs.invoiceNos][0] ?? null,
      c,
      m.from_name ?? m.from,
    );
    return {
      ...routed,
      text: sensitive ? R.verifyFirst(lang, routed.query_no) : R.unknownSender(lang, routed.query_no),
    };
  }

  // ---------------------------------------------------------------- suppliers and agents
  private async fromSupplierTx(
    tx: Tx,
    ctx: TenantContext,
    lang: Lang,
    s: { contact_id: string; supplier_id: string; supplier_name: string },
    m: InboundMessage,
    text: string,
    c: Classification,
    messageId: string,
  ): Promise<Decision> {
    const rec = await this.rfq.recordResponseTx(tx, ctx, {
      supplier_id: s.supplier_id,
      supplier_contact_id: s.contact_id,
      supplier_name: s.supplier_name,
      rfq_no: c.refs.rfqNos[0],
      raw_text: text,
      message_id: messageId,
    });
    if (rec) return { text: R.supplierThanks(lang, rec.rfq_no) };
    const queue = await this.queues.queueForIntentTx(tx, ctx, 'SUPPLIER_QUOTE');
    const task = await this.tasks.createTx(tx, ctx, {
      task_type: 'SUPPLIER_MESSAGE',
      source_module: 'M35',
      record_type: 'conversation_messages',
      record_id: messageId,
      queue_id: queue.queue_id,
      title: `رسالة من ${s.supplier_name}`,
      due_minutes: queue.first_response_minutes,
      details: { channel: m.channel, from: m.from, preview: m.text.slice(0, 300) },
      alert_text: `رسالة جديدة من المورد ${s.supplier_name}: ${m.text.slice(0, 80)}`,
    });
    return {
      text: R.supplierNoRfq(lang),
      routed: true,
      task_id: task.task_id,
      queue_id: queue.queue_id,
      owner: task.owner_user_id,
    };
  }

  // ---------------------------------------------------------------- hand-over to a person
  private async routeTx(
    tx: Tx,
    ctx: TenantContext,
    lang: Lang,
    intent: Intent,
    m: InboundMessage,
    customerId: string | null,
    contactId: string | null,
    convId: string,
    linkedRef: string | null,
    c: Classification,
    partyName?: string,
  ) {
    const queue = await this.queues.queueForIntentTx(tx, ctx, intent);
    const minutes = queue.first_response_minutes;
    const query = await this.queries.createTx(tx, ctx, {
      topic: TOPIC[intent] ?? 'OTHER',
      channel: m.channel,
      subject: m.subject ?? m.text.slice(0, 120),
      customer_id: customerId,
      contact_id: contactId,
      conversation_id: convId,
      linked_ref: linkedRef,
      first_response_minutes: minutes,
    });
    const who = partyName ?? m.from_name ?? m.from;
    const task = await this.tasks.createTx(tx, ctx, {
      task_type: 'CUSTOMER_QUERY',
      source_module: 'M27',
      record_type: 'cp_queries',
      record_id: query.cp_query_id,
      queue_id: queue.queue_id,
      title: `${query.query_no} · ${who}`,
      priority: intent === 'COMPLAINT' ? 'HIGH' : 'NORMAL',
      due_minutes: minutes,
      details: {
        query_no: query.query_no,
        conversation_id: convId,
        channel: m.channel,
        from: m.from,
        intent,
        refs: c.refs,
        preview: m.text.slice(0, 300),
        language: lang,
      },
      alert_text: `طلب جديد ${query.query_no} (${INTENT_AR[intent] ?? intent}) من ${who} عبر ${m.channel === 'WHATSAPP' ? 'واتساب' : 'الإيميل'}: ${m.text.slice(0, 80)}`,
    });
    await this.queries.linkTaskTx(tx, query.cp_query_id, task.task_id, task.owner_user_id);
    return {
      routed: true as const,
      query_no: query.query_no,
      task_id: task.task_id,
      queue_id: queue.queue_id,
      owner: task.owner_user_id,
      minutes,
    };
  }
}

function dedupe(list: ShipmentSummary[]) {
  return [...new Map(list.map((s) => [s.job_id, s])).values()];
}
