import { Injectable, Module } from '@nestjs/common';
import { sql, type Tx } from '@ea/db';
import { ACTIVE_EXCLUDED, type ShipmentSummary } from '../shipment-summary';

/** M03 Road Freight — tracking read model for now (job number). ETA from the delivery stop. Full module in milestone 3. */
@Injectable()
export class RoadTrackingService {
  async findForCustomerTx(tx: Tx, customerId: string, ref?: string): Promise<ShipmentSummary[]> {
    const { rows } = await sql<{
      job_id: string;
      job_no: string;
      status: string;
      origin: string | null;
      destination: string | null;
      eta: Date | null;
      atd: Date | null;
      ata: Date | null;
      delivered_at: Date | null;
    }>`
      SELECT j.job_id, j.job_no, j.status, j.atd, j.ata, j.delivered_at,
             (SELECT country_code FROM m03.rf_job_stops s WHERE s.job_id = j.job_id AND s.stop_type = 'PICKUP' ORDER BY seq LIMIT 1) AS origin,
             (SELECT country_code FROM m03.rf_job_stops s WHERE s.job_id = j.job_id AND s.stop_type = 'DELIVERY' ORDER BY seq DESC LIMIT 1) AS destination,
             (SELECT eta FROM m03.rf_job_stops s WHERE s.job_id = j.job_id AND s.stop_type = 'DELIVERY' ORDER BY seq DESC LIMIT 1) AS eta
      FROM m03.road_freight_jobs j
      WHERE j.customer_id = ${customerId} AND ${ref ? sql`j.job_no = ${ref}` : sql`j.status <> ALL (${ACTIVE_EXCLUDED}::text[])`}
      ORDER BY j.created_at DESC LIMIT 5`.execute(tx);
    return rows.map((r) => ({
      module: 'M03',
      mode: 'ROAD',
      ...r,
      origin: r.origin ?? '',
      destination: r.destination ?? '',
      etd: null,
      reference: ref ?? r.job_no,
    }));
  }
}

@Module({ providers: [RoadTrackingService], exports: [RoadTrackingService] })
export class M03Module {}
