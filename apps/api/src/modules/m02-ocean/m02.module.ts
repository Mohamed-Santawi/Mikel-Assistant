import { Injectable, Module } from '@nestjs/common';
import type { Tx } from '@ea/db';
import { ACTIVE_EXCLUDED, type ShipmentSummary } from '../shipment-summary';

/** M02 Ocean Freight — tracking read model for now (job number, B/L or container number). Full module in milestone 3. */
@Injectable()
export class OceanTrackingService {
  async findForCustomerTx(tx: Tx, customerId: string, ref?: string): Promise<ShipmentSummary[]> {
    let q = tx
      .selectFrom('m02.ocean_freight_jobs as j')
      .select(['j.job_id', 'j.job_no', 'j.status', 'j.pol', 'j.pod', 'j.etd', 'j.eta', 'j.atd', 'j.ata'])
      .where('j.customer_id', '=', customerId);
    if (ref) {
      q = q.where((eb) =>
        eb.or([
          eb('j.job_no', '=', ref),
          eb.exists(
            eb
              .selectFrom('m02.job_containers as c')
              .select('c.container_id')
              .whereRef('c.job_id', '=', 'j.job_id')
              .where('c.container_number', '=', ref),
          ),
          eb.exists(
            eb
              .selectFrom('m02.bills_of_lading as b')
              .select('b.bl_id')
              .whereRef('b.job_id', '=', 'j.job_id')
              .where('b.bl_number', '=', ref),
          ),
        ]),
      );
    } else q = q.where('j.status', 'not in', ACTIVE_EXCLUDED).orderBy('j.created_at', 'desc').limit(5);
    return (await q.execute()).map((r) => ({
      module: 'M02',
      mode: 'OCEAN',
      job_id: r.job_id,
      job_no: r.job_no,
      status: r.status,
      origin: r.pol,
      destination: r.pod,
      etd: r.etd,
      eta: r.eta,
      atd: r.atd,
      ata: r.ata,
      delivered_at: null,
      reference: ref ?? r.job_no,
    }));
  }
}

@Module({ providers: [OceanTrackingService], exports: [OceanTrackingService] })
export class M02Module {}
