-- Row-level security and key tests. Runs inside a transaction and rolls back.
--   psql -v ON_ERROR_STOP=1 -f db/tests/rls_test.sql
-- Any failed assertion raises an exception and stops the script.
BEGIN;
SET client_min_messages = warning;

-- Fixture rows are created as the owner of the data (superuser in dev), then every check runs as ea_app.
INSERT INTO core.tenants (tenant_id, name) VALUES
  ('00000000-0000-0000-0000-0000000000a1', 'Tenant A'),
  ('00000000-0000-0000-0000-0000000000b1', 'Tenant B');

SET LOCAL ROLE ea_app;

-- ---------- Tenant A writes ----------
SELECT set_config('app.tenant_id', '00000000-0000-0000-0000-0000000000a1', true);
SELECT set_config('app.company_ids', '{00000000-0000-0000-0000-0000000000a2}', true);
INSERT INTO core.companies (company_id, tenant_id, legal_name_en, legal_name_ar, country, base_currency)
VALUES ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-0000000000a1', 'A Co', 'شركة أ', 'SA', 'SAR');
INSERT INTO m23.customers (customer_id, customer_code, legal_name_ar, legal_name_en, country_code, lifecycle_status, flags,
  payment_type, account_owner_id, preferred_language, tenant_id, company_id, created_by)
VALUES ('00000000-0000-0000-0000-0000000000c1', 'CUST-00001', 'عميل أ', 'Customer A', 'SA', 'ACTIVE', '{}', 'CREDIT',
  gen_random_uuid(), 'AR', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2', gen_random_uuid());

DO $$ BEGIN
  IF (SELECT count(*) FROM m23.customers) <> 1 THEN RAISE EXCEPTION 'tenant A should see its customer'; END IF;
END $$;

INSERT INTO m25.suppliers (supplier_id, legal_name_en, legal_name_ar, country_code, category, tax_residency, payment_terms_days,
  currency, is_preferred, performance_score, status, flags, tenant_id, company_id, created_by)
VALUES ('00000000-0000-0000-0000-0000000000d1', 'Carrier A', 'ناقل أ', 'SA', 'CARRIER', 'SAUDI_RESIDENT', 30, 'SAR', true, 0,
  'ACTIVE', '{}', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2', gen_random_uuid());

-- Two invoices from the same supplier must be allowed (FX-01) …
INSERT INTO m25.supplier_invoices (supplier_id, supplier_invoice_no, date, vat_number, net, vat, total, tax_fields_ok,
  tenant_id, company_id, created_by)
SELECT '00000000-0000-0000-0000-0000000000d1', n, current_date, '300000000000003', 100, 15, 115, true,
  '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2', gen_random_uuid()
FROM unnest(ARRAY['INV-1', 'INV-2', 'INV-3']) AS n;
-- … but the same number twice must not.
DO $$ BEGIN
  BEGIN
    INSERT INTO m25.supplier_invoices (supplier_id, supplier_invoice_no, date, vat_number, net, vat, total, tax_fields_ok,
      tenant_id, company_id, created_by)
    VALUES ('00000000-0000-0000-0000-0000000000d1', 'INV-1', current_date, '300000000000003', 1, 0, 1, true,
      '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2', gen_random_uuid());
    RAISE EXCEPTION 'duplicate supplier invoice number was accepted';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;
END $$;

-- Number series
DO $$ BEGIN
  IF core.next_number('EA-AF', '2027') <> 1 OR core.next_number('EA-AF', '2027') <> 2 THEN
    RAISE EXCEPTION 'number series is not sequential';
  END IF;
END $$;

-- ---------- Tenant B reads and writes ----------
SELECT set_config('app.tenant_id', '00000000-0000-0000-0000-0000000000b1', true);
SELECT set_config('app.company_ids', '{00000000-0000-0000-0000-0000000000b2}', true);
DO $$ BEGIN
  IF (SELECT count(*) FROM m23.customers) <> 0 THEN RAISE EXCEPTION 'tenant B can see tenant A customers'; END IF;
  IF (SELECT count(*) FROM m25.supplier_invoices) <> 0 THEN RAISE EXCEPTION 'tenant B can see tenant A invoices'; END IF;
  IF (SELECT count(*) FROM core.companies) <> 0 THEN RAISE EXCEPTION 'tenant B can see tenant A companies'; END IF;
END $$;
-- Writing a row for another tenant must fail (WITH CHECK)
DO $$ BEGIN
  BEGIN
    INSERT INTO m23.customers (customer_code, legal_name_ar, legal_name_en, country_code, lifecycle_status, flags,
      payment_type, account_owner_id, preferred_language, tenant_id, company_id, created_by)
    VALUES ('CUST-X', 'x', 'x', 'SA', 'ACTIVE', '{}', 'CASH', gen_random_uuid(), 'AR',
      '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2', gen_random_uuid());
    RAISE EXCEPTION 'tenant B wrote a row into tenant A';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;
-- Updating tenant A rows must change nothing
UPDATE m23.customers SET legal_name_en = 'hacked';

-- ---------- No context: nothing is visible ----------
SELECT set_config('app.tenant_id', '', true);
SELECT set_config('app.company_ids', '', true);
DO $$ BEGIN
  IF (SELECT count(*) FROM m23.customers) <> 0 THEN RAISE EXCEPTION 'rows visible without tenant context'; END IF;
END $$;

-- ---------- Back to A: data unchanged ----------
SELECT set_config('app.tenant_id', '00000000-0000-0000-0000-0000000000a1', true);
SELECT set_config('app.company_ids', '{00000000-0000-0000-0000-0000000000a2}', true);
DO $$ BEGIN
  IF (SELECT legal_name_en FROM m23.customers) <> 'Customer A' THEN RAISE EXCEPTION 'tenant B changed tenant A data'; END IF;
END $$;

-- Audit log is append-only for the API
DO $$ BEGIN
  INSERT INTO core.audit_log (tenant_id, module, table_name, record_id, action, actor_kind, actor_id)
  VALUES (core.current_tenant(), 'M23', 'customers', gen_random_uuid(), 'CREATE', 'USER', gen_random_uuid());
  BEGIN
    UPDATE core.audit_log SET reason = 'x';
    RAISE EXCEPTION 'audit_log accepted an UPDATE';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;

RESET ROLE;
SELECT 'RLS and key tests passed' AS result;
ROLLBACK;
