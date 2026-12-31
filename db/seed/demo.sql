-- Demo data for development and client demos. Run as the database owner AFTER migrations:
--   pnpm db:seed
-- Safe to run twice (fixed ids, ON CONFLICT DO NOTHING). All phone numbers and emails are fictitious.
BEGIN;
SELECT set_config('app.tenant_id', '11111111-1111-1111-1111-111111111111', true),
       set_config('app.company_ids', '{22222222-2222-2222-2222-222222222222}', true);

-- Tenant, company, branches -------------------------------------------------------------
INSERT INTO core.tenants (tenant_id, name) VALUES ('11111111-1111-1111-1111-111111111111', 'Early Arrive Group') ON CONFLICT DO NOTHING;
INSERT INTO core.companies (company_id, tenant_id, legal_name_en, legal_name_ar, country, base_currency, vat_number, time_zone)
VALUES ('22222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111', 'Early Arrive Logistics KSA', 'إيرلي أرايف للخدمات اللوجستية', 'SA', 'SAR', '300000000000003', 'Asia/Riyadh')
ON CONFLICT DO NOTHING;
INSERT INTO core.branches (branch_id, tenant_id, company_id, code, name_en, name_ar) VALUES
  ('33333333-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', 'RUH', 'Riyadh', 'الرياض'),
  ('33333333-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', 'JED', 'Jeddah', 'جدة')
ON CONFLICT DO NOTHING;

-- Staff and the n8n system user --------------------------------------------------------
INSERT INTO core.users (user_id, tenant_id, oidc_subject, kind, display_name, language) VALUES
  ('44444444-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', 'demo-admin', 'STAFF', 'مدير النظام', 'AR'),
  ('44444444-0000-0000-0000-000000000002', '11111111-1111-1111-1111-111111111111', 'demo-sales', 'STAFF', 'فهد — المبيعات', 'AR'),
  ('44444444-0000-0000-0000-000000000003', '11111111-1111-1111-1111-111111111111', 'demo-ops', 'STAFF', 'نورة — العمليات', 'AR'),
  ('44444444-0000-0000-0000-000000000004', '11111111-1111-1111-1111-111111111111', 'demo-finance', 'STAFF', 'خالد — المالية', 'AR'),
  ('44444444-0000-0000-0000-000000000005', '11111111-1111-1111-1111-111111111111', 'demo-cs', 'STAFF', 'سارة — خدمة العملاء', 'AR'),
  ('44444444-0000-0000-0000-000000000006', '11111111-1111-1111-1111-111111111111', 'demo-pricing', 'STAFF', 'عمر — التسعير والمشتريات', 'AR'),
  ('44444444-0000-0000-0000-0000000000ff', '11111111-1111-1111-1111-111111111111', 'svc-n8n', 'SYSTEM', 'n8n automation', 'EN')
ON CONFLICT DO NOTHING;

-- Demo roles (who may do what, per company). Real users are invited from the Users screen.
INSERT INTO core.user_roles (user_id, role_code, company_id, granted_by, valid_from) VALUES
  ('44444444-0000-0000-0000-000000000001', 'ADM', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000001', 'AFM', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000002', 'SMG', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000003', 'OPS', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000003', 'AFM', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000004', 'FMG', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000004', 'BMG', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000005', 'CST', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000006', 'PRM', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01'),
  ('44444444-0000-0000-0000-000000000006', 'PMG', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001', '2026-01-01')
ON CONFLICT DO NOTHING;

-- Work queues and who gets the WhatsApp alert -------------------------------------------
INSERT INTO m31.wf_queues (queue_id, code, name_ar, name_en, intents, first_response_minutes, tenant_id, company_id, created_by) VALUES
  ('55555555-0000-0000-0000-000000000001', 'SALES', 'المبيعات', 'Sales', '{QUOTE_REQUEST,QUOTE_STATUS}', 30, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000002', 'OPERATIONS', 'العمليات', 'Operations', '{SHIPMENT_STATUS,BOOKING_REQUEST,DOCUMENTS}', 20, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000003', 'FINANCE', 'المالية', 'Finance', '{INVOICE}', 60, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000004', 'CUSTOMER_SERVICE', 'خدمة العملاء', 'Customer service', '{COMPLAINT,HUMAN,OTHER}', 15, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000005', 'PRICING', 'التسعير والمشتريات', 'Pricing and procurement', '{SUPPLIER_QUOTE}', 60, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;
INSERT INTO m31.wf_queue_members (queue_id, user_id, display_name, mobile, email, is_lead, tenant_id, company_id, created_by) VALUES
  ('55555555-0000-0000-0000-000000000001', '44444444-0000-0000-0000-000000000002', 'فهد', '+966500000102', 'fahad@early-arrive.example', true, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000002', '44444444-0000-0000-0000-000000000003', 'نورة', '+966500000103', 'noura@early-arrive.example', true, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000003', '44444444-0000-0000-0000-000000000004', 'خالد', '+966500000104', 'khalid@early-arrive.example', true, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000004', '44444444-0000-0000-0000-000000000005', 'سارة', '+966500000105', 'sara@early-arrive.example', true, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('55555555-0000-0000-0000-000000000005', '44444444-0000-0000-0000-000000000006', 'عمر', '+966500000106', 'omar@early-arrive.example', true, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;

-- Customers and their contacts (WhatsApp consent granted) ------------------------------
INSERT INTO m23.customers (customer_id, customer_code, legal_name_ar, legal_name_en, country_code, vat_number, lifecycle_status, flags, payment_type, account_owner_id, preferred_language, tenant_id, company_id, created_by) VALUES
  ('66666666-0000-0000-0000-000000000001', 'CUST-90001', 'شركة النخبة للتجارة', 'Elite Trading Co', 'SA', '310000000000003', 'ACTIVE', '{}', 'CREDIT', '44444444-0000-0000-0000-000000000002', 'AR', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('66666666-0000-0000-0000-000000000002', 'CUST-90002', 'شركة الخليج للتجزئة', 'Gulf Retail Co', 'SA', '320000000000003', 'ACTIVE', '{}', 'CREDIT', '44444444-0000-0000-0000-000000000002', 'EN', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;
INSERT INTO m23.contacts (contact_id, customer_id, name, role, email, mobile, language, tenant_id, company_id, created_by) VALUES
  ('77777777-0000-0000-0000-000000000001', '66666666-0000-0000-0000-000000000001', 'أحمد العتيبي', 'مدير المشتريات', 'ahmed@elite-trading.example', '+966501110001', 'AR', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('77777777-0000-0000-0000-000000000002', '66666666-0000-0000-0000-000000000002', 'Sarah Johnson', 'Logistics manager', 'sarah@gulfretail.example', '+966501110002', 'EN', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;
INSERT INTO m23.contact_consents (contact_id, channel, consent_status, consent_text_version, source, changed_at, tenant_id, company_id, created_by)
SELECT c, 'WHATSAPP', 'GRANTED', 'v1', 'DEMO', now(), '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'
FROM unnest(ARRAY['77777777-0000-0000-0000-000000000001', '77777777-0000-0000-0000-000000000002']::uuid[]) c
WHERE NOT EXISTS (SELECT 1 FROM m23.contact_consents k WHERE k.contact_id = c);

-- Suppliers and agents with RFQ contacts ------------------------------------------------
INSERT INTO m25.suppliers (supplier_id, legal_name_en, legal_name_ar, country_code, category, tax_residency, payment_terms_days, currency, is_preferred, performance_score, status, flags, tenant_id, company_id, created_by) VALUES
  ('88888888-0000-0000-0000-000000000001', 'Riyadh Air Cargo Agent', 'وكيل الرياض للشحن الجوي', 'SA', 'CARRIER', 'SAUDI_RESIDENT', 30, 'SAR', true, 4.5, 'ACTIVE', '{}', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('88888888-0000-0000-0000-000000000002', 'Dubai Forwarding Partners', 'شركاء دبي للشحن', 'AE', 'CARRIER', 'NON_RESIDENT', 30, 'USD', false, 4.0, 'ACTIVE', '{}', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('88888888-0000-0000-0000-000000000003', 'Najd Trucking', 'نجد للنقل البري', 'SA', 'CARRIER', 'SAUDI_RESIDENT', 15, 'SAR', true, 4.2, 'ACTIVE', '{}', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;
INSERT INTO m25.supplier_contacts (contact_id, supplier_id, name, email, mobile, language, rfq_modes, preferred_channel, whatsapp_consent, tenant_id, company_id, created_by) VALUES
  ('99999999-0000-0000-0000-000000000001', '88888888-0000-0000-0000-000000000001', 'محمد القحطاني', 'rates@riyadh-aircargo.example', '+966501220001', 'AR', '{AIR}', 'WHATSAPP', true, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('99999999-0000-0000-0000-000000000002', '88888888-0000-0000-0000-000000000002', 'Ravi Kumar', 'pricing@dubai-fwd.example', NULL, 'EN', '{AIR,OCEAN}', 'EMAIL', false, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001'),
  ('99999999-0000-0000-0000-000000000003', '88888888-0000-0000-0000-000000000003', 'سعد الدوسري', 'ops@najd-trucking.example', '+966501220003', 'AR', '{ROAD}', 'WHATSAPP', true, '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;

-- Shipments --------------------------------------------------------------------------------
INSERT INTO m01.air_freight_jobs (job_id, job_no, tenant_id, company_id, branch_id, direction, consol_role, customer_id, shipper_id, consignee_id, origin_airport, dest_airport, service_scope, ready_date, commodity_en, commodity_ar, is_dg, pieces, gross_wt_kg, volume_cm3, vol_wt_kg, chargeable_wt_kg, dim_factor, status, credit_hold, payment_condition, billing_milestone, currency, fx_rate, etd, atd, eta, created_by)
SELECT 'aaaaaaaa-0000-0000-0000-000000000001', 'EA-AF-' || to_char(now(), 'YYYY') || '-90001', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '33333333-0000-0000-0000-000000000001', 'EXPORT', 'DIRECT',
  '66666666-0000-0000-0000-000000000001', '66666666-0000-0000-0000-000000000001', '66666666-0000-0000-0000-000000000001', 'RUH', 'DXB', 'D2D', current_date - 2, 'Electronics', 'أجهزة إلكترونية', false, 12, 480, 2400000, 400, 480, 6000,
  'DEPARTED', false, 'CREDIT', 'ATD', 'SAR', 1, now() - interval '6 hours', now() - interval '5 hours', now() + interval '1 day', '44444444-0000-0000-0000-000000000003'
ON CONFLICT DO NOTHING;
INSERT INTO m01.air_freight_jobs (job_id, job_no, tenant_id, company_id, branch_id, direction, consol_role, customer_id, shipper_id, consignee_id, origin_airport, dest_airport, service_scope, ready_date, commodity_en, is_dg, pieces, gross_wt_kg, volume_cm3, vol_wt_kg, chargeable_wt_kg, dim_factor, status, credit_hold, payment_condition, billing_milestone, currency, fx_rate, etd, eta, created_by)
SELECT 'aaaaaaaa-0000-0000-0000-000000000002', 'EA-AF-' || to_char(now(), 'YYYY') || '-90002', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '33333333-0000-0000-0000-000000000002', 'EXPORT', 'DIRECT',
  '66666666-0000-0000-0000-000000000002', '66666666-0000-0000-0000-000000000002', '66666666-0000-0000-0000-000000000002', 'JED', 'CAI', 'A2A', current_date + 1, 'Garments', false, 40, 950, 6000000, 1000, 1000, 6000,
  'BOOKED', false, 'CREDIT', 'ATD', 'SAR', 1, now() + interval '2 days', now() + interval '2 days 4 hours', '44444444-0000-0000-0000-000000000003'
ON CONFLICT DO NOTHING;
INSERT INTO m02.ocean_freight_jobs (job_id, job_no, tenant_id, company_id, branch_id, service_type, direction, customer_id, shipper_id, consignee_id, por, pol, pod, fpd, commodity_en, is_dg, is_reefer, status, credit_hold, payment_condition, billing_milestone, currency, fx_rate, etd, atd, eta, created_by)
SELECT 'bbbbbbbb-0000-0000-0000-000000000001', 'EA-OF-' || to_char(now(), 'YYYY') || '-90001', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '33333333-0000-0000-0000-000000000002', 'FCL', 'IMPORT',
  '66666666-0000-0000-0000-000000000001', '66666666-0000-0000-0000-000000000001', '66666666-0000-0000-0000-000000000001', 'CNSHA', 'CNSHA', 'SAJED', 'SAJED', 'Furniture', false, false,
  'DEPARTED', false, 'CREDIT', 'ATD', 'USD', 3.75, now() - interval '10 days', now() - interval '10 days', now() + interval '6 days', '44444444-0000-0000-0000-000000000003'
ON CONFLICT DO NOTHING;
INSERT INTO m02.ocean_bookings (booking_id, job_id, carrier_id, booking_ref, vessel, voyage, service, equipment, si_cutoff, vgm_cutoff, cy_cutoff, status, tenant_id, company_id, created_by)
VALUES ('bbbbbbbb-1111-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', '88888888-0000-0000-0000-000000000002', 'SHA123456', 'MSC AURORA', '412W', 'AEX', '[{"type":"45G1","count":1}]',
  now() - interval '13 days', now() - interval '12 days', now() - interval '11 days', 'CONFIRMED', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000003')
ON CONFLICT DO NOTHING;
INSERT INTO m02.job_containers (container_id, job_id, booking_id, container_number, size_type, seal_numbers, tare_kg, max_gross_kg, load_status, tenant_id, company_id, created_by)
VALUES ('bbbbbbbb-2222-0000-0000-000000000001', 'bbbbbbbb-0000-0000-0000-000000000001', 'bbbbbbbb-1111-0000-0000-000000000001', 'MSCU1234567', '45G1', '{SL998877}', 3900, 32500, 'OK',
  '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000003')
ON CONFLICT DO NOTHING;

-- Invoices and a quotation -------------------------------------------------------------
INSERT INTO m20.invoices (invoice_id, invoice_number, invoice_type, company_id, customer_id, invoice_date, due_date, currency_code, subtotal, vat_total, total_amount, status, flags, prepared_by, approved_by, tenant_id, created_by) VALUES
  ('cccccccc-0000-0000-0000-000000000001', 'EA-INV-' || to_char(now(), 'YYYY') || '-90001', 'STANDARD', '22222222-2222-2222-2222-222222222222', '66666666-0000-0000-0000-000000000001', current_date - 10, current_date + 20, 'SAR', 10000, 1500, 11500, 'CLEARED', '{}', '44444444-0000-0000-0000-000000000004', '44444444-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', '44444444-0000-0000-0000-000000000004'),
  ('cccccccc-0000-0000-0000-000000000002', 'EA-INV-' || to_char(now(), 'YYYY') || '-90002', 'STANDARD', '22222222-2222-2222-2222-222222222222', '66666666-0000-0000-0000-000000000001', current_date - 40, current_date - 10, 'SAR', 4000, 600, 4600, 'PAID', '{}', '44444444-0000-0000-0000-000000000004', '44444444-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', '44444444-0000-0000-0000-000000000004')
ON CONFLICT DO NOTHING;
INSERT INTO m23.quotations (quotation_id, quotation_no, version, kind, customer_id, currency_code, fx_rate, total_excl_vat, vat_amount, lowest_line_margin_pct, valid_until, status, prepared_by, approved_by, tenant_id, company_id, created_by)
VALUES ('dddddddd-0000-0000-0000-000000000001', 'QT-SA-' || to_char(now(), 'YYYY') || '-90001', 1, 'ONE_OFF', '66666666-0000-0000-0000-000000000001', 'SAR', 1, 7800, 1170, 18.5, now() + interval '14 days', 'SENT',
  '44444444-0000-0000-0000-000000000002', '44444444-0000-0000-0000-000000000001', '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000002')
ON CONFLICT DO NOTHING;

-- Approval matrix: cancelling a booked air job needs the Air Freight Manager (FR-AF-016)
INSERT INTO m31.wf_matrix (matrix_id, version, approval_type, name_ar, band_from, band_to, levels, effective_from, approved_by,
                           tenant_id, company_id, created_by) VALUES
  ('77777777-0000-0000-0000-000000000001', 1, 'AF_JOB_CANCEL', 'إلغاء شحنة جوية بعد الحجز', 0, 999999999999,
   '[{"role":"AFM"}]', '2026-01-01', '{44444444-0000-0000-0000-000000000001}',
   '11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', '44444444-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;
-- demo staff contact details for alerts (fictional numbers)
UPDATE core.users SET email = 'ops@early-arrive.example', mobile = '+966500000103'
 WHERE user_id = '44444444-0000-0000-0000-000000000003' AND email IS NULL;

COMMIT;
SELECT 'demo data loaded' AS result;
