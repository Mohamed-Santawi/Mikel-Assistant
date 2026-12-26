import { Injectable } from '@nestjs/common';
import type { Tx } from '@ea/db';

@Injectable()
export class QuotationsService {
  /** Latest version of a quotation, only if it belongs to the customer. */
  async findForCustomerTx(tx: Tx, customerId: string, quotationNo: string) {
    return tx
      .selectFrom('m23.quotations')
      .select([
        'quotation_id',
        'quotation_no',
        'version',
        'status',
        'valid_until',
        'total_excl_vat',
        'vat_amount',
        'currency_code',
      ])
      .where('customer_id', '=', customerId)
      .where('quotation_no', '=', quotationNo)
      .orderBy('version', 'desc')
      .executeTakeFirst();
  }
}
