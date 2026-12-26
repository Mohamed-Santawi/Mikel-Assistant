import { Injectable, Module } from '@nestjs/common';
import type { Tx } from '@ea/db';

export interface InvoiceSummary {
  invoice_id: string;
  invoice_number: string;
  invoice_date: Date;
  due_date: Date;
  total_amount: string;
  currency_code: string;
  status: string;
  open: boolean;
}

/** M20 Billing — invoice read model for customer replies. Invoicing itself comes in milestone 5. */
@Injectable()
export class InvoicesReadService {
  private base(tx: Tx, customerId: string) {
    return tx
      .selectFrom('m20.invoices')
      .select(['invoice_id', 'invoice_number', 'invoice_date', 'due_date', 'total_amount', 'currency_code', 'status'])
      .where('customer_id', '=', customerId)
      .where('status', '<>', 'DRAFT');
  }
  async findForCustomerTx(tx: Tx, customerId: string, invoiceNo: string): Promise<InvoiceSummary | undefined> {
    const r = await this.base(tx, customerId).where('invoice_number', '=', invoiceNo).executeTakeFirst();
    return r && { ...r, open: r.status !== 'PAID' };
  }
  async openForCustomerTx(tx: Tx, customerId: string): Promise<InvoiceSummary[]> {
    const rows = await this.base(tx, customerId).where('status', '<>', 'PAID').orderBy('due_date').limit(5).execute();
    return rows.map((r) => ({ ...r, open: true }));
  }
}

@Module({ providers: [InvoicesReadService], exports: [InvoicesReadService] })
export class M20Module {}
