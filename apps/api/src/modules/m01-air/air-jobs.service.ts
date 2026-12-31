import { Inject, Injectable, type OnModuleInit } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { nextNumber, claimIdempotencyKey } from '../../platform/db/numbering';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';
import { assertTransition, allowedTargets } from '../../platform/state/state-machine';
import { M01_AIR_FREIGHT_JOBS } from '../../generated/state-machines';
import { CoreService } from '../core/core.service';
import { ApprovalsService } from '../m31-workflow/approvals.service';
import { ACTIVE_EXCLUDED, type ShipmentSummary } from '../shipment-summary';

export interface CreateAirJob {
  customer_id: string;
  shipper_id?: string;
  consignee_id?: string;
  direction: 'EXPORT' | 'IMPORT' | 'CROSS_TRADE';
  origin_airport: string;
  dest_airport: string;
  service_scope: 'A2A' | 'D2A' | 'A2D' | 'D2D';
  incoterm?: string;
  ready_date: string;
  commodity_en: string;
  commodity_ar?: string;
  hs_code?: string;
  is_dg: boolean;
  pieces: number;
  gross_wt_kg: number;
  volume_cm3: number;
  payment_condition: 'CREDIT' | 'PREPAY';
  currency?: string;
  etd?: string;
  eta?: string;
  quotation_id?: string;
}

const EVENT_FOR: Record<string, string> = {
  BOOKED: 'af.booking.confirmed',
  RECEIVED: 'af.cargo.received',
  DEPARTED: 'af.job.departed',
  ARRIVED: 'af.job.arrived',
  DELIVERED: 'af.job.delivered',
  OPS_CLOSED: 'af.job.ops_closed',
  CLOSED: 'af.job.closed',
};
const half = (n: number) => Math.ceil(n * 2) / 2;

/** Cancelling after booking needs the Air Freight Manager's approval (FR-AF-016). */
export const CANCEL_APPROVAL = 'AF_JOB_CANCEL';
const CANCEL_NEEDS_APPROVAL = ['BOOKED', 'RECEIVED'];

@Injectable()
export class AirJobsService implements OnModuleInit {
  constructor(
    @Inject(DB_TOKEN) private readonly db: Kysely<DB>,
    private readonly core: CoreService,
    private readonly approvals: ApprovalsService,
  ) {}

  create(ctx: TenantContext, b: CreateAirJob, key: string) {
    return withTenant(this.db, ctx, async (tx) => {
      if (!(await claimIdempotencyKey(tx, 'm01', ctx.tenantId, key, 'POST air-freight-jobs'))) {
        throw new AppError(
          409,
          'GEN-E010',
          'This request was already processed.',
          'تم تنفيذ هذا الطلب من قبل.',
          'Idempotency-Key',
        );
      }
      const company = await this.core.companyTx(tx, ctx);
      const dim = 6000;
      const gross = half(b.gross_wt_kg);
      const vol = half(b.volume_cm3 / dim);
      const job = await tx
        .insertInto('m01.air_freight_jobs')
        .values({
          job_no: await nextNumber(tx, 'EA-AF'),
          branch_id: await this.core.defaultBranchTx(tx, ctx),
          direction: b.direction,
          consol_role: 'DIRECT',
          customer_id: b.customer_id,
          shipper_id: b.shipper_id ?? b.customer_id,
          consignee_id: b.consignee_id ?? b.customer_id,
          quotation_id: b.quotation_id ?? null,
          origin_airport: b.origin_airport.toUpperCase(),
          dest_airport: b.dest_airport.toUpperCase(),
          service_scope: b.service_scope,
          incoterm: b.incoterm ?? null,
          ready_date: b.ready_date,
          commodity_en: b.commodity_en,
          commodity_ar: b.commodity_ar ?? null,
          hs_code: b.hs_code ?? null,
          is_dg: b.is_dg,
          pieces: b.pieces,
          gross_wt_kg: gross,
          volume_cm3: b.volume_cm3,
          vol_wt_kg: vol,
          chargeable_wt_kg: Math.max(gross, vol),
          dim_factor: dim,
          status: 'DRAFT',
          credit_hold: false,
          payment_condition: b.payment_condition,
          billing_milestone: 'ATD',
          currency: b.currency ?? company.base_currency,
          fx_rate: 1,
          etd: b.etd ?? null,
          eta: b.eta ?? null,
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      await audit(tx, ctx, {
        module: 'M01',
        table: 'air_freight_jobs',
        recordId: job.job_id,
        action: 'CREATE',
        new: { job_no: job.job_no },
      });
      await writeEvent(
        tx,
        'm01',
        ctx,
        'af.job.created',
        {
          job_id: job.job_id,
          job_no: job.job_no,
          customer_id: job.customer_id,
          direction: job.direction,
          lane: `${job.origin_airport}-${job.dest_airport}`,
          payment_condition: job.payment_condition,
        },
        { correlationId: job.job_id, idempotencyKey: key },
      );
      return job;
    });
  }

  list(ctx: TenantContext, f: { status?: string; customer_id?: string }) {
    return withTenant(this.db, ctx, async (tx) => {
      let q = tx
        .selectFrom('m01.air_freight_jobs')
        .select([
          'job_id',
          'job_no',
          'customer_id',
          'direction',
          'origin_airport',
          'dest_airport',
          'status',
          'pieces',
          'chargeable_wt_kg',
          'etd',
          'eta',
          'atd',
          'ata',
          'credit_hold',
          'row_version',
          'created_at',
        ])
        .where('company_id', '=', ctx.companyId)
        .orderBy('created_at', 'desc')
        .limit(200);
      if (f.status) q = q.where('status', '=', f.status);
      if (f.customer_id) q = q.where('customer_id', '=', f.customer_id);
      return { items: await q.execute() };
    });
  }

  get(ctx: TenantContext, id: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const job = await tx.selectFrom('m01.air_freight_jobs').selectAll().where('job_id', '=', id).executeTakeFirst();
      if (!job) throw new AppError(404, 'AF-E404', 'Job not found.', 'الشحنة غير موجودة.');
      return { ...job, allowed_transitions: allowedTargets(M01_AIR_FREIGHT_JOBS, job.status) };
    });
  }

  onModuleInit() {
    // the last approval level runs the cancellation, in the same transaction as the decision
    this.approvals.onApproved(CANCEL_APPROVAL, async (tx, ctx, a) => {
      const job = await this.lockTx(tx, a.record_id);
      if (job.row_version !== a.record_version) {
        throw new AppError(
          409,
          'AF-E024',
          'The job changed after the cancel request; ask again.',
          'الشحنة اتعدلت بعد طلب الإلغاء؛ اطلب الإلغاء من جديد.',
        );
      }
      const d = a.details as { reason?: string };
      await this.applyTx(tx, ctx, job, { to: 'CANCELLED', reason: `${d.reason ?? ''} (${a.approval_no})` });
    });
  }

  /** FRD state table M01 (generated). Guards enforced: credit hold, cancel reason, AFM approval to cancel after booking. */
  transition(
    ctx: TenantContext,
    id: string,
    b: { to: string; reason?: string; at?: string; row_version: number; approval_id?: string },
  ) {
    return withTenant(this.db, ctx, async (tx) => {
      const job = await this.lockTx(tx, id);
      if (job.row_version !== b.row_version)
        throw new AppError(412, 'GEN-E412', 'The job changed; reload it.', 'الشحنة اتعدلت، حدّث الصفحة.');
      if (b.to === 'CANCELLED' && CANCEL_NEEDS_APPROVAL.includes(job.status)) {
        if (!b.approval_id) {
          throw new AppError(
            409,
            'AF-E023',
            'After booking, cancelling needs the Air Freight Manager approval: send a cancel request.',
            'إلغاء الشحنة بعد الحجز محتاج موافقة مدير الشحن الجوي: ابعت طلب إلغاء.',
          );
        }
        await this.approvals.assertApprovedTx(tx, b.approval_id, CANCEL_APPROVAL, id);
      }
      return this.applyTx(tx, ctx, job, b);
    });
  }

  /** Starts the approval for cancelling a booked job; the job is cancelled when the last level approves. */
  requestCancel(ctx: TenantContext, id: string, b: { reason: string; row_version: number }) {
    return withTenant(this.db, ctx, async (tx) => {
      const job = await this.lockTx(tx, id);
      if (job.row_version !== b.row_version)
        throw new AppError(412, 'GEN-E412', 'The job changed; reload it.', 'الشحنة اتعدلت، حدّث الصفحة.');
      assertTransition(M01_AIR_FREIGHT_JOBS, job.status, 'CANCELLED');
      if (!CANCEL_NEEDS_APPROVAL.includes(job.status)) {
        throw new AppError(
          422,
          'AF-E025',
          'This job can be cancelled directly.',
          'الشحنة دي ينفع تتلغي على طول من غير موافقة.',
        );
      }
      return this.approvals.requestTx(tx, ctx, {
        approval_type: CANCEL_APPROVAL,
        source_module: 'M01',
        record_type: 'AIR_JOB',
        record_id: id,
        record_version: job.row_version,
        amount: 0,
        title: `إلغاء الشحنة ${job.job_no}`,
        details: { reason: b.reason, job_no: job.job_no, status: job.status },
      });
    });
  }

  private async lockTx(tx: Tx, id: string) {
    const job = await tx
      .selectFrom('m01.air_freight_jobs')
      .selectAll()
      .where('job_id', '=', id)
      .forUpdate()
      .executeTakeFirst();
    if (!job) throw new AppError(404, 'AF-E404', 'Job not found.', 'الشحنة غير موجودة.');
    return job;
  }

  private async applyTx(
    tx: Tx,
    ctx: TenantContext,
    job: Awaited<ReturnType<AirJobsService['lockTx']>>,
    b: { to: string; reason?: string; at?: string },
  ) {
    const id = job.job_id;
    const edge = assertTransition(M01_AIR_FREIGHT_JOBS, job.status, b.to);
    if (b.to === 'BOOKED' && job.credit_hold)
      throw new AppError(
        409,
        'AF-E021',
        'Credit hold: booking is blocked until credit approves.',
        'الشحنة موقوفة ائتمانياً؛ لا يمكن الحجز قبل موافقة الائتمان.',
      );
    if (b.to === 'CANCELLED' && !b.reason)
      throw new AppError(422, 'AF-E022', 'A cancel reason is required.', 'سبب الإلغاء مطلوب.', 'reason');
    const at = b.at ? new Date(b.at) : new Date();
    const times =
      b.to === 'DEPARTED'
        ? { atd: at }
        : b.to === 'ARRIVED'
          ? { ata: at }
          : b.to === 'DELIVERED'
            ? { delivered_at: at }
            : {};
    const upd = await tx
      .updateTable('m01.air_freight_jobs')
      .set({
        status: b.to,
        ...times,
        cancel_reason: b.to === 'CANCELLED' ? b.reason! : job.cancel_reason,
        updated_at: new Date(),
        row_version: job.row_version + 1,
      })
      .where('job_id', '=', id)
      .returningAll()
      .executeTakeFirstOrThrow();
    await audit(tx, ctx, {
      module: 'M01',
      table: 'air_freight_jobs',
      recordId: id,
      action: 'TRANSITION',
      old: { status: job.status },
      new: { status: b.to, ...times },
      reason: b.reason ?? edge.rules,
    });
    await writeEvent(
      tx,
      'm01',
      ctx,
      EVENT_FOR[b.to] ?? `af.job.${b.to.toLowerCase()}`,
      { job_id: id, job_no: job.job_no, customer_id: job.customer_id, from: job.status, to: b.to, at },
      { correlationId: id },
    );
    return { ...upd, allowed_transitions: allowedTargets(M01_AIR_FREIGHT_JOBS, upd.status) };
  }

  /** Jobs of this customer matching a job number or a master/house AWB number; or its active jobs when ref is empty. */
  async findForCustomerTx(tx: Tx, customerId: string, ref?: string): Promise<ShipmentSummary[]> {
    let q = tx
      .selectFrom('m01.air_freight_jobs as j')
      .select([
        'j.job_id',
        'j.job_no',
        'j.status',
        'j.origin_airport',
        'j.dest_airport',
        'j.etd',
        'j.eta',
        'j.atd',
        'j.ata',
        'j.delivered_at',
      ])
      .where('j.customer_id', '=', customerId);
    if (ref) {
      const awb = ref.replace(/\D/g, '');
      q = q.where((eb) =>
        eb.or([
          eb('j.job_no', '=', ref),
          eb.exists(
            eb
              .selectFrom('m01.air_waybills as w')
              .select('w.awb_id')
              .whereRef('w.job_id', '=', 'j.job_id')
              .where('w.awb_number', 'in', [ref, awb]),
          ),
        ]),
      );
    } else q = q.where('j.status', 'not in', ACTIVE_EXCLUDED).orderBy('j.created_at', 'desc').limit(5);
    const rows = await q.execute();
    return rows.map((r) => ({
      module: 'M01',
      mode: 'AIR',
      job_id: r.job_id,
      job_no: r.job_no,
      status: r.status,
      origin: r.origin_airport,
      destination: r.dest_airport,
      etd: r.etd,
      eta: r.eta,
      atd: r.atd,
      ata: r.ata,
      delivered_at: r.delivered_at,
      reference: ref ?? r.job_no,
    }));
  }

  async activeCountTx(tx: Tx, ctx: TenantContext) {
    const r = await tx
      .selectFrom('m01.air_freight_jobs')
      .select((eb) => eb.fn.countAll<string>().as('n'))
      .where('company_id', '=', ctx.companyId)
      .where('status', 'not in', ACTIVE_EXCLUDED)
      .executeTakeFirstOrThrow();
    return Number(r.n);
  }
}
