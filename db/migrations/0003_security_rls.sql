-- Early Arrive ERP: database security (FRD review findings FX-12 to FX-15)
-- Roles, row-level security on every table, write checks, outbox/inbox isolation, append-only logs.
-- Runs as a superuser (local Postgres) or as the admin user of a managed service (Supabase, RDS).
-- Passwords are never in migrations: set them at deploy time with ALTER ROLE ... PASSWORD.
BEGIN;

-- ======================================================================
-- FX-12  Roles: migrations run as owner; the API never connects as owner
-- ======================================================================
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ea_owner') THEN
    CREATE ROLE ea_owner NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ea_app') THEN
    CREATE ROLE ea_app LOGIN NOBYPASSRLS;           -- the API
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ea_relay') THEN
    CREATE ROLE ea_relay LOGIN NOBYPASSRLS;         -- outbox relay: reads every tenant's outbox through its own policy (below)
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ea_readonly') THEN
    CREATE ROLE ea_readonly LOGIN NOBYPASSRLS;      -- reporting
  END IF;
  -- Managed Postgres (Supabase, RDS, Azure) runs migrations as a non-superuser: it must be a member of the roles it
  -- hands objects to (ALTER … OWNER TO ea_owner) and switches to (tests use SET ROLE ea_app).
  IF NOT (SELECT rolsuper FROM pg_roles WHERE rolname = current_user) THEN
    EXECUTE format('GRANT ea_owner, ea_app, ea_relay, ea_readonly TO %I', current_user);
  END IF;
END $$;

-- ======================================================================
-- FX-13  Tenant-wide reference tables: company_id may be null (shared by all companies of the tenant)
-- ======================================================================
CREATE TEMP TABLE _tenant_wide(tbl text) ON COMMIT DROP;
INSERT INTO _tenant_wide VALUES
  ('m06.tariff_versions'), ('m06.tariff_codes'), ('m06.trade_measures'), ('m06.checklist_rules'), ('m06.cc_legal_periods'),
  ('m07.goods_rules'), ('m07.list_versions'), ('m07.country_measures'), ('m07.agreements'), ('m07.origin_rules'),
  ('m07.vat_classes'), ('m07.export_controls'), ('m07.regulatory_changes'),
  ('m24.fuel_bands'), ('m31.wf_calendars'), ('m35.api_code_lists'), ('m30.doc_retention_rules');

DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT tbl FROM _tenant_wide LOOP
    EXECUTE format('ALTER TABLE %s ALTER COLUMN company_id DROP NOT NULL', r.tbl);
  END LOOP;
END $$;

-- ======================================================================
-- FX-14  Outbox and inbox had no tenant column and no row-level security
-- ======================================================================
DO $$
DECLARE s text;
BEGIN
  FOR s IN SELECT nspname FROM pg_namespace WHERE nspname ~ '^m[0-9]{2}$' LOOP
    EXECUTE format('ALTER TABLE %I.outbox ADD COLUMN tenant_id uuid NOT NULL, ADD COLUMN company_id uuid, ADD COLUMN attempts integer NOT NULL DEFAULT 0, ADD COLUMN last_error text', s);
    EXECUTE format('ALTER TABLE %I.inbox ADD COLUMN tenant_id uuid NOT NULL, ADD COLUMN consumer varchar(40) NOT NULL DEFAULT %L', s, s);
    EXECUTE format('ALTER TABLE %I.inbox DROP CONSTRAINT inbox_pkey, ADD PRIMARY KEY (consumer, idempotency_key)', s);
  END LOOP;
END $$;

-- ======================================================================
-- FX-15  Row-level security everywhere, forced, with a write check
--   The baseline policy had USING only. FORCE makes the owner obey RLS too,
--   so a mistaken owner connection cannot leak data.
-- ======================================================================
DO $$
DECLARE r record; tenant_wide boolean;
BEGIN
  FOR r IN
    SELECT n.nspname, c.relname
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind = 'r' AND n.nspname ~ '^m[0-9]{2}$'
  LOOP
    tenant_wide := EXISTS (SELECT 1 FROM _tenant_wide WHERE tbl = r.nspname || '.' || r.relname);
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', r.nspname, r.relname);
    EXECUTE format('ALTER TABLE %I.%I FORCE ROW LEVEL SECURITY', r.nspname, r.relname);
    EXECUTE format('DROP POLICY IF EXISTS tenant_isolation ON %I.%I', r.nspname, r.relname);
    IF r.relname IN ('outbox', 'inbox') THEN
      EXECUTE format('CREATE POLICY tenant_isolation ON %I.%I USING (tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant())', r.nspname, r.relname);
      -- The relay works across tenants without BYPASSRLS (not allowed on managed Postgres): a policy for its role only.
      EXECUTE format('DROP POLICY IF EXISTS relay_all ON %I.%I', r.nspname, r.relname);
      EXECUTE format('CREATE POLICY relay_all ON %I.%I TO ea_relay USING (true) WITH CHECK (true)', r.nspname, r.relname);
    ELSIF tenant_wide THEN
      EXECUTE format('CREATE POLICY tenant_isolation ON %I.%I USING (tenant_id = core.current_tenant() AND (company_id IS NULL OR company_id = ANY (core.current_companies()))) WITH CHECK (tenant_id = core.current_tenant() AND (company_id IS NULL OR company_id = ANY (core.current_companies())))', r.nspname, r.relname);
    ELSE
      EXECUTE format('CREATE POLICY tenant_isolation ON %I.%I USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies())) WITH CHECK (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()))', r.nspname, r.relname);
    END IF;
  END LOOP;
END $$;

-- core: tenant tables get RLS; shared reference tables (currencies, tax_codes, roles) stay readable to all
ALTER TABLE core.companies     ENABLE ROW LEVEL SECURITY; ALTER TABLE core.companies     FORCE ROW LEVEL SECURITY;
ALTER TABLE core.branches      ENABLE ROW LEVEL SECURITY; ALTER TABLE core.branches      FORCE ROW LEVEL SECURITY;
ALTER TABLE core.users         ENABLE ROW LEVEL SECURITY; ALTER TABLE core.users         FORCE ROW LEVEL SECURITY;
ALTER TABLE core.parties       ENABLE ROW LEVEL SECURITY; ALTER TABLE core.parties       FORCE ROW LEVEL SECURITY;
ALTER TABLE core.number_series ENABLE ROW LEVEL SECURITY; ALTER TABLE core.number_series FORCE ROW LEVEL SECURITY;
ALTER TABLE core.audit_log     ENABLE ROW LEVEL SECURITY; ALTER TABLE core.audit_log     FORCE ROW LEVEL SECURITY;
ALTER TABLE core.locations     ENABLE ROW LEVEL SECURITY; ALTER TABLE core.locations     FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON core.companies     USING (tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant());
CREATE POLICY tenant_isolation ON core.branches      USING (tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant());
CREATE POLICY tenant_isolation ON core.users         USING (tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant());
CREATE POLICY tenant_isolation ON core.parties       USING (tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant());
CREATE POLICY tenant_isolation ON core.number_series USING (tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant());
CREATE POLICY tenant_isolation ON core.audit_log     USING (tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant());
CREATE POLICY shared_or_tenant ON core.locations     USING (tenant_id IS NULL OR tenant_id = core.current_tenant()) WITH CHECK (tenant_id = core.current_tenant());
-- user_roles has no tenant column; it is reached through users and companies, both isolated.

-- party_id link (open point in the package README)
ALTER TABLE m23.customers ADD COLUMN party_id uuid;
ALTER TABLE m25.suppliers ADD COLUMN party_id uuid;
CREATE UNIQUE INDEX customers_party_uq ON m23.customers (tenant_id, party_id) WHERE party_id IS NOT NULL;
CREATE UNIQUE INDEX suppliers_party_uq ON m25.suppliers (tenant_id, party_id) WHERE party_id IS NOT NULL;
COMMENT ON COLUMN m23.customers.party_id IS 'core.parties; checked by the API, not a cross-schema foreign key.';
COMMENT ON COLUMN m25.suppliers.party_id IS 'core.parties; checked by the API, not a cross-schema foreign key.';

-- Readable numbers: allocate without gaps from concurrent sessions
CREATE OR REPLACE FUNCTION core.next_number(p_series varchar, p_period varchar) RETURNS bigint
LANGUAGE sql VOLATILE AS $$
  INSERT INTO core.number_series AS ns (tenant_id, series_code, period, next_value)
  VALUES (core.current_tenant(), p_series, p_period, 2)
  ON CONFLICT (tenant_id, series_code, period) DO UPDATE SET next_value = ns.next_value + 1
  RETURNING next_value - 1
$$;
COMMENT ON FUNCTION core.next_number IS 'Next number of a series, e.g. core.next_number(''EA-AF'', ''2027'') -> 1, 2, 3 …; row lock makes it safe under concurrency.';

-- ======================================================================
-- Ownership and grants
-- ======================================================================
DO $$
DECLARE s text; r record;
BEGIN
  FOR s IN SELECT nspname FROM pg_namespace WHERE nspname = 'core' OR nspname ~ '^m[0-9]{2}$' LOOP
    EXECUTE format('ALTER SCHEMA %I OWNER TO ea_owner', s);
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO ea_app, ea_relay, ea_readonly', s);
    -- identity sequences follow their table's owner
    FOR r IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
             WHERE n.nspname = s AND c.relkind = 'r' LOOP
      EXECUTE format('ALTER TABLE %I.%I OWNER TO ea_owner', s, r.relname);
    END LOOP;
    EXECUTE format('GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA %I TO ea_app', s);
    EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA %I TO ea_readonly', s);
    EXECUTE format('GRANT USAGE ON ALL SEQUENCES IN SCHEMA %I TO ea_app', s);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE ea_owner IN SCHEMA %I GRANT SELECT, INSERT, UPDATE ON TABLES TO ea_app', s);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE ea_owner IN SCHEMA %I GRANT SELECT ON TABLES TO ea_readonly', s);
    IF s <> 'core' THEN
      EXECUTE format('GRANT SELECT, UPDATE ON %I.outbox TO ea_relay', s);
      EXECUTE format('GRANT DELETE ON %I.inbox TO ea_relay', s);
    END IF;
  END LOOP;
END $$;
ALTER FUNCTION core.current_tenant() OWNER TO ea_owner;
ALTER FUNCTION core.current_companies() OWNER TO ea_owner;
ALTER FUNCTION core.next_number(varchar, varchar) OWNER TO ea_owner;

-- No physical deletes from the API (records are cancelled, voided or disposed through transitions).
-- Append-only logs: insert and read only.
REVOKE UPDATE ON core.audit_log, m30.doc_access_log, m30.doc_stamp_log, m31.wf_decisions,
                 m07.screening_events, m07.secret_access_log, m27.cp_audit_log, m01.status_events,
                 m02.container_events FROM ea_app;

COMMIT;
