import { Inject, Injectable } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';

/** Staff side of conversations: read, reply by hand, close. Delivery reports come back from n8n. */
@Injectable()
export class ConversationsService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  list(ctx: TenantContext, f: { status?: string; mine?: boolean }) {
    return withTenant(this.db, ctx, async (tx) => {
      let q = tx
        .selectFrom('m35.conversations as c')
        .select([
          'c.conversation_id',
          'c.channel',
          'c.external_party',
          'c.display_name',
          'c.party_type',
          'c.customer_id',
          'c.supplier_id',
          'c.status',
          'c.last_intent',
          'c.last_message_at',
          'c.language',
          'c.window_expires_at',
          'c.assigned_user_id',
        ])
        .select((eb) =>
          eb
            .selectFrom('m35.conversation_messages as m')
            .whereRef('m.conversation_id', '=', 'c.conversation_id')
            .orderBy('m.created_at', 'desc')
            .limit(1)
            .select('m.body')
            .as('last_body'),
        )
        .where('c.company_id', '=', ctx.companyId)
        .orderBy('c.last_message_at', 'desc')
        .limit(200);
      if (f.status) q = q.where('c.status', '=', f.status);
      else q = q.where('c.status', '<>', 'CLOSED');
      if (f.mine) q = q.where('c.assigned_user_id', '=', ctx.userId);
      return { items: await q.execute() };
    });
  }

  get(ctx: TenantContext, id: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const conv = await tx
        .selectFrom('m35.conversations')
        .selectAll()
        .where('conversation_id', '=', id)
        .executeTakeFirst();
      if (!conv) throw new AppError(404, 'API-E404', 'Conversation not found.', 'المحادثة غير موجودة.');
      const messages = await tx
        .selectFrom('m35.conversation_messages')
        .selectAll()
        .where('conversation_id', '=', id)
        .orderBy('created_at')
        .execute();
      return {
        ...conv,
        messages,
        window_open: conv.channel !== 'WHATSAPP' || (!!conv.window_expires_at && conv.window_expires_at > new Date()),
      };
    });
  }

  /** A staff reply: stored as QUEUED and handed to n8n through api.message.outbound_requested. */
  reply(ctx: TenantContext, id: string, text: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const conv = await tx
        .selectFrom('m35.conversations')
        .selectAll()
        .where('conversation_id', '=', id)
        .forUpdate()
        .executeTakeFirst();
      if (!conv) throw new AppError(404, 'API-E404', 'Conversation not found.', 'المحادثة غير موجودة.');
      const windowOpen =
        conv.channel !== 'WHATSAPP' || (!!conv.window_expires_at && conv.window_expires_at > new Date());
      const msg = await tx
        .insertInto('m35.conversation_messages')
        .values({
          conversation_id: id,
          direction: 'OUT',
          body: text,
          subject: conv.channel === 'EMAIL' ? `Re: ${conv.subject ?? 'Early Arrive'}` : null,
          sent_by: ctx.userId,
          delivery_status: 'QUEUED',
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      await tx
        .updateTable('m35.conversations')
        .set({
          status: 'WAITING_CUSTOMER',
          assigned_user_id: conv.assigned_user_id ?? ctx.userId,
          last_message_at: new Date(),
          updated_at: new Date(),
        })
        .where('conversation_id', '=', id)
        .execute();
      await writeEvent(
        tx,
        'm35',
        ctx,
        'api.message.outbound_requested',
        {
          message_id: msg.message_id,
          conversation_id: id,
          channel: conv.channel,
          to: conv.external_party,
          subject: msg.subject,
          text,
          language: conv.language,
          whatsapp_window_open: windowOpen,
          template: windowOpen ? null : 'ea_followup_v1',
        },
        { correlationId: id, idempotencyKey: msg.message_id },
      );
      return msg;
    });
  }

  close(ctx: TenantContext, id: string, reason?: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const c = await tx
        .updateTable('m35.conversations')
        .set({ status: 'CLOSED', updated_at: new Date() })
        .where('conversation_id', '=', id)
        .returningAll()
        .executeTakeFirst();
      if (!c) throw new AppError(404, 'API-E404', 'Conversation not found.', 'المحادثة غير موجودة.');
      await audit(tx, ctx, {
        module: 'M35',
        table: 'conversations',
        recordId: id,
        action: 'TRANSITION',
        new: { status: 'CLOSED' },
        reason,
      });
      return c;
    });
  }

  /** n8n reports delivery of a reply (SENT, DELIVERED, READ, FAILED) and the channel's own message id. */
  setStatus(
    ctx: TenantContext,
    messageId: string,
    b: { status: 'SENT' | 'DELIVERED' | 'READ' | 'FAILED'; external_message_id?: string; error?: string },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const m = await tx
        .updateTable('m35.conversation_messages')
        .set({
          delivery_status: b.status,
          external_message_id: b.external_message_id ?? undefined,
          delivery_error: b.error ?? null,
          updated_at: new Date(),
        })
        .where('message_id', '=', messageId)
        .where('direction', '=', 'OUT')
        .returning(['message_id', 'delivery_status'])
        .executeTakeFirst();
      if (!m) throw new AppError(404, 'API-E405', 'Outgoing message not found.', 'الرسالة الصادرة غير موجودة.');
      return m;
    });
  }

  /** WhatsApp delivery receipts arrive with Meta's message id (wamid), not ours. Only moves forward (SENT → DELIVERED → READ). */
  setStatusByExternal(ctx: TenantContext, externalId: string, status: 'DELIVERED' | 'READ' | 'FAILED', error?: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const order = ['QUEUED', 'SENT', 'DELIVERED', 'READ'];
      const m = await tx
        .selectFrom('m35.conversation_messages')
        .select(['message_id', 'delivery_status'])
        .where('external_message_id', '=', externalId)
        .where('direction', '=', 'OUT')
        .executeTakeFirst();
      if (!m) return { updated: false };
      if (status !== 'FAILED' && order.indexOf(status) <= order.indexOf(m.delivery_status)) return { updated: false };
      await tx
        .updateTable('m35.conversation_messages')
        .set({ delivery_status: status, delivery_error: error ?? null, updated_at: new Date() })
        .where('message_id', '=', m.message_id)
        .execute();
      return { updated: true, message_id: m.message_id, status };
    });
  }

  async statsTx(tx: Tx, ctx: TenantContext) {
    const rows = await tx
      .selectFrom('m35.conversations')
      .select(['status', (eb) => eb.fn.countAll<string>().as('n')])
      .where('company_id', '=', ctx.companyId)
      .groupBy('status')
      .execute();
    const today = await tx
      .selectFrom('m35.conversation_messages')
      .select([
        (eb) => eb.fn.countAll<string>().filterWhere('direction', '=', 'IN').as('n'),
        (eb) => eb.fn.countAll<string>().filterWhere('is_auto', '=', true).as('auto'),
      ])
      .where('company_id', '=', ctx.companyId)
      .where('created_at', '>', new Date(Date.now() - 86_400_000))
      .executeTakeFirstOrThrow();
    return {
      by_status: Object.fromEntries(rows.map((r) => [r.status, Number(r.n)])),
      inbound_24h: Number(today.n),
      auto_replies_24h: Number(today.auto),
    };
  }
}
