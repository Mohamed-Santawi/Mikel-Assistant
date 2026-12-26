# Module map (phases 0 and 1)

Generated from `spec/original/model.json` and `spec/fixed/*`. One row per module, in build order (`docs/roadmap.md`).

| Module | Name | Schema | Phase | Tables | API ops | Events out | Listens to | References outside its schema |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| M31 | Workflow and Automation | `m31` | 0 | 8 | 25 | 5 | M01, M02, M03, M04, M05, M06, M07, M28, M30, M32, M33, M34, M35, M36, M37, M41 | M06, M19, core |
| M30 | Corporate Documents and Correspondence | `m30` | 0 | 7 | 25 | 7 | M01, M02, M03, M04, M05, M06, M09, M11, M13, M26, M38, M39 | core |
| M35 | API Integration Gateway | `m35` | 0 | 9 | 29 | 7 | M27, M36 | M23, core |
| M23 | Sales and CRM | `m23` | 1 | 9 | 25 | 6 | M05, M07, M22, M24, M26, M27, M40 | M26 |
| M24 | Pricing and Rates | `m24` | 1 | 6 | 17 | 3 | M06, M08, M23, M25, M26 | M23, M26 |
| M22 | Credit and Collection | `m22` | 1 | 12 | 25 | 7 | M03, M04, M06, M07, M19, M20, M23, M26, M27, M43 | M19, M20, M23 |
| M25 | Procurement | `m25` | 1 | 10 | 25 | 4 | M26, M28 | M08, M26, M38 |
| M01 | Air Freight | `m01` | 1 | 14 | 49 | 12 | M04, M05, M06, M07, M22, M23, M27, M29, M43 | M23, M25, M26, M30, M31, M35, core |
| M02 | Ocean Freight | `m02` | 1 | 14 | 49 | 17 | M04, M05, M06, M07, M13.2, M14, M22, M23, M27, M43 | M23, M25, M26, M35, core |
| M03 | Road Freight | `m03` | 1 | 14 | 57 | 17 | M04, M05, M06, M07, M08, M12, M13, M22, M23, M27, M29, M43 | M09, M11, M12, M23, M25, M31, core |
| M06 | Customs Clearance | `m06` | 1 | 17 | 69 | 17 | M01, M02, M03, M04, M07, M13, M13.1, M13.2, M15, M22, M23 | M01, M23, core |
| M07 | Trade Compliance | `m07` | 1 | 21 | 85 | 13 | M06, M22, M23, M30 | core |
| M20 | Billing and Invoicing | `m20` | 1 | 9 | 29 | 5 | M01, M02, M03, M04, M19, M21, M26, M27, M43 | M19, M26, core |
| M19 | Finance and Accounting | `m19` | 1 | 15 | 29 | 6 | M06, M08, M09, M13.1, M17, M18, M20, M22, M25, M27, M28, M37, M38, M43 | — |
| M21 | Cost and Profitability | `m21` | 1 | 6 | 25 | 5 | M01, M02, M03, M04, M05, M06, M08, M09, M10, M19, M20, M24, M25, M37, M38 | M23, M26 |
| M27 | Customer Portal | `m27` | 1 | 10 | 29 | 8 | M01, M02, M03, M04, M05, M06, M07, M08, M13, M13.1, M13.2, M15, M16, M17, M18, M19, M20, M22, M23, M24, M26, M29, M30, M35, M40, M41, M42 | — |

## Tables per module

### M31 Workflow and Automation

`wf_tasks`, `wf_approvals`, `wf_matrix`, `wf_delegations`, `wf_rules`, `wf_rule_runs`, `wf_calendars`, `wf_decisions`

Events: `wf.approval.decided`, `wf.approval.restarted`, `wf.rule.paused`, `wf.task.created`, `wf.task.escalated`

### M30 Corporate Documents and Correspondence

`doc_documents`, `doc_letters`, `doc_retention_rules`, `doc_holds`, `doc_disposals`, `doc_access_log`, `doc_stamp_log`

Events: `doc.document.captured`, `doc.document.disposed`, `doc.document.expiring`, `doc.hold.changed`, `doc.letter.approved`, `doc.letter.registered`, `doc.letter.sent`

### M35 API Integration Gateway

`api_connectors`, `api_clients`, `api_messages`, `api_secrets`, `api_maps`, `api_code_lists`, `api_transfer_basis`, `api_devices`, `api_device_readings`

Events: `api.connector.changed`, `api.connector.circuit_changed`, `api.connector.versioned`, `api.device.health_changed`, `api.device.reading_received`, `api.message.dead_lettered`, `api.sla.breached`

### M23 Sales and CRM

`customers`, `contacts`, `contact_consents`, `leads`, `opportunities`, `rfqs`, `quotations`, `quotation_lines`, `complaints`

Events: `crm.consent.changed`, `crm.customer.changed`, `crm.job.requested`, `crm.quote.accepted`, `crm.quote.lost`, `crm.quote.sent`

### M24 Pricing and Rates

`rate_entries`, `surcharges`, `fuel_bands`, `surcharge_exemptions`, `rate_imports`, `spot_requests`

Events: `prc.margin.at_risk`, `prc.promo.approved`, `prc.rate.activated`

### M22 Credit and Collection

`customer_credit_profiles`, `credit_checks`, `credit_overrides`, `limit_requests`, `credit_applications`, `credit_securities`, `credit_groups`, `collection_tasks`, `collection_contacts`, `payment_plans`, `provisions`, `write_offs`

Events: `crd.band.changed`, `crd.check.done`, `crd.exposure.changed`, `crd.hold.set`, `crd.limit.changed`, `crd.provision.approved`, `crd.writeoff.approved`

### M25 Procurement

`suppliers`, `supplier_bank_accounts`, `requisitions`, `purchase_orders`, `receipts`, `supplier_invoices`, `invoice_matches`, `supplier_credit_notes`, `maverick_spend`, `supplier_quotes`

Events: `pro.bank.changed`, `pro.invoice.approved`, `pro.po.issued`, `pro.supplier.changed`

### M01 Air Freight

`air_freight_jobs`, `air_cargo_lines`, `air_bookings`, `awb_stock`, `awb_allocations`, `air_waybills`, `status_events`, `pre_alerts`, `arrival_notices`, `delivery_orders`, `free_time_terms`, `dg_declarations`, `ulds`, `job_cost_lines`

Events: `af.arrival_notice.sent`, `af.awb.issued`, `af.booking.confirmed`, `af.cargo.received`, `af.do.issued`, `af.exception.raised`, `af.job.arrived`, `af.job.closed`, `af.job.created`, `af.job.delivered`, `af.job.departed`, `af.job.ops_closed`

### M02 Ocean Freight

`ocean_freight_jobs`, `ocean_bookings`, `job_containers`, `container_events`, `bills_of_lading`, `bl_originals`, `shipping_instructions`, `free_time_terms`, `dd_accruals`, `dg_declarations`, `arrival_notices`, `delivery_orders`, `pre_alerts`, `job_cost_lines`

Events: `of.arrival_notice.sent`, `of.bl.issued`, `of.booking.confirmed`, `of.container.empty_returned`, `of.container.event`, `of.dd.alert`, `of.do.issued`, `of.exception.raised`, `of.freight.released`, `of.job.arrived`, `of.job.closed`, `of.job.created`, `of.job.delivered`, `of.job.departed`, `of.job.ops_closed`, `of.si.submitted`, `of.vgm.submitted`

### M03 Road Freight

`road_freight_jobs`, `rf_job_stops`, `rf_cargo_lines`, `rf_job_trips`, `rf_transport_documents`, `rf_tir_carnets`, `rf_border_events`, `rf_corridors`, `rf_dg_declarations`, `rf_pod`, `rf_exceptions`, `rf_reefer_readings`, `rf_cost_lines`, `rf_charge_lines`

Events: `rf.border.event`, `rf.costs.updated`, `rf.eta.changed`, `rf.exception.raised`, `rf.job.arrived`, `rf.job.cancelled`, `rf.job.changed`, `rf.job.closed`, `rf.job.confirmed`, `rf.job.created`, `rf.job.departed`, `rf.job.loaded`, `rf.job.ops_closed`, `rf.job.readiness`, `rf.pod.captured`, `rf.reefer.deviation`, `rf.trip.requested`

### M06 Customs Clearance

`customs_entries`, `customs_entry_lines`, `entry_documents`, `checklist_rules`, `tariff_versions`, `tariff_codes`, `trade_measures`, `hs_rulings`, `permits`, `declaration_versions`, `authority_messages`, `customs_bonds`, `duty_payments`, `regime_balances`, `drawback_claims`, `penalties`, `cc_legal_periods`

Events: `cc.bond.changed`, `cc.declaration.amended`, `cc.declaration.approved`, `cc.declaration.submitted`, `cc.docs.requested`, `cc.drawback.submitted`, `cc.duty.paid`, `cc.entry.cleared`, `cc.entry.closed`, `cc.entry.created`, `cc.estimate.shared`, `cc.examination.ordered`, `cc.penalty.recorded`, `cc.query.received`, `cc.regime.discharged`, `cc.saber.missing`, `cc.tariff.updated`

### M07 Trade Compliance

`saber_product_certs`, `saber_shipment_certs`, `goods_rules`, `goods_checks`, `screening_events`, `list_versions`, `screening_reports`, `country_measures`, `export_controls`, `agreements`, `origin_rules`, `coo_register`, `vat_classes`, `regulatory_changes`, `customer_platform_accounts`, `secret_access_log`, `customer_documents`, `agent_authorisations`, `customer_items`, `item_certificates`, `certificate_balances`

Events: `tc.authorisation.expiring`, `tc.change.due`, `tc.document.expiring`, `tc.goods.blocked`, `tc.lists.updated`, `tc.pcoc.expiring`, `tc.pcoc.registered`, `tc.rules.changed`, `tc.scoc.issued`, `tc.screening.confirmed`, `tc.screening.done`, `tc.screening.hit`, `tc.secret.revealed`

### M20 Billing and Invoicing

`charges`, `invoices`, `invoice_lines`, `charge_overrides`, `proformas`, `disputes`, `service_credits`, `billing_schedules`, `revenue_accruals`

Events: `bil.charge.ready`, `bil.dispute.opened`, `bil.estimate.exceeded`, `bil.invoice.issued`, `bil.note.issued`

### M19 Finance and Accounting

`gl_journals`, `gl_journal_lines`, `gl_periods`, `gl_rates`, `ar_items`, `ar_receipts`, `cod_liabilities`, `ap_invoices`, `ap_batches`, `einvoices`, `vat_returns`, `wht_returns`, `zakat_workings`, `bank_recs`, `gl_close_checklists`

Events: `fin.aging.updated`, `fin.batch.paid`, `fin.einvoice.cleared`, `fin.journal.posted`, `fin.period.closed`, `fin.receipt.allocated`

### M21 Cost and Profitability

`job_profitability`, `job_cost_lines`, `allocation_runs`, `allocation_drivers`, `dimension_profitability`, `cost_variances`

Events: `prf.allocation.published`, `prf.contract.summary`, `prf.job.low_margin`, `prf.job.unbilled_cost`, `prf.record.updated`

### M27 Customer Portal

`cp_users`, `cp_queries`, `cp_share_links`, `cp_uploads`, `cp_payments`, `cp_privacy_requests`, `cp_breach_cases`, `cp_audit_log`, `cp_driver_messages`, `cp_shop_receipts`

Events: `cp.booking.requested`, `cp.dispute.raised`, `cp.distribution.ordered`, `cp.fleet.changed`, `cp.payment.confirmed`, `cp.quote.accepted`, `cp.security.event`, `cp.user.changed`

