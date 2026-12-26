/** What a freight module tells other modules about a job (no internal ids beyond job_id). */
export interface ShipmentSummary {
  module: 'M01' | 'M02' | 'M03';
  mode: 'AIR' | 'OCEAN' | 'ROAD';
  job_id: string;
  job_no: string;
  status: string;
  origin: string;
  destination: string;
  etd: Date | null;
  eta: Date | null;
  atd: Date | null;
  ata: Date | null;
  delivered_at: Date | null;
  reference: string;
}
export const ACTIVE_EXCLUDED = ['CLOSED', 'CANCELLED', 'INVOICED', 'OPS_CLOSED'];
