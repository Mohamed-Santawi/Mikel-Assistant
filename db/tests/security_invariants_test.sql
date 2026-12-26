-- Rules every table must follow, so a new migration cannot quietly break tenant isolation.
BEGIN;
DO $$
DECLARE bad text;
BEGIN
  SELECT string_agg(n.nspname || '.' || c.relname, ', ') INTO bad
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE c.relkind = 'r' AND n.nspname ~ '^m[0-9]{2}$'
    AND (NOT c.relforcerowsecurity OR NOT EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid AND p.polwithcheck IS NOT NULL));
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'Tables without forced RLS and a WITH CHECK policy (use core.secure_table): %', bad; END IF;

  SELECT string_agg(schemaname || '.' || tablename, ', ') INTO bad FROM pg_tables
  WHERE (schemaname ~ '^m[0-9]{2}$' OR schemaname = 'core') AND tableowner <> 'ea_owner';
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'Tables not owned by ea_owner: %', bad; END IF;

  SELECT string_agg(DISTINCT table_schema || '.' || table_name, ', ') INTO bad FROM information_schema.role_table_grants
  WHERE grantee = 'ea_app' AND privilege_type = 'DELETE';
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'ea_app may DELETE from: %', bad; END IF;

  SELECT string_agg(n.nspname || '.' || c.relname, ', ') INTO bad
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE c.relkind = 'r' AND n.nspname ~ '^m[0-9]{2}$' AND c.relname NOT IN ('outbox', 'inbox')
    AND NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'tenant_id' AND a.attnotnull);
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'Tables without tenant_id NOT NULL: %', bad; END IF;

  SELECT string_agg(conrelid::regclass::text || ' → ' || confrelid::regclass::text, ', ') INTO bad FROM pg_constraint
  WHERE contype = 'f' AND connamespace::regnamespace::text ~ '^m[0-9]{2}$'
    AND (SELECT relnamespace FROM pg_class WHERE oid = confrelid) <> connamespace;
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'Foreign keys across module schemas: %', bad; END IF;
END $$;

-- Conversations are isolated like everything else
INSERT INTO core.tenants (tenant_id, name) VALUES ('00000000-0000-0000-0000-0000000000a1', 'A'), ('00000000-0000-0000-0000-0000000000b1', 'B');
SET LOCAL ROLE ea_app;
SELECT set_config('app.tenant_id', '00000000-0000-0000-0000-0000000000a1', true), set_config('app.company_ids', '{00000000-0000-0000-0000-0000000000a2}', true);
INSERT INTO m35.conversations (channel, external_party, tenant_id, company_id, created_by)
VALUES ('WHATSAPP', '+966500000000', '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2', gen_random_uuid());
SELECT set_config('app.tenant_id', '00000000-0000-0000-0000-0000000000b1', true), set_config('app.company_ids', '{00000000-0000-0000-0000-0000000000b2}', true);
DO $$ BEGIN
  IF (SELECT count(*) FROM m35.conversations WHERE external_party = '+966500000000') <> 0 THEN RAISE EXCEPTION 'tenant B sees tenant A conversations'; END IF;
END $$;
RESET ROLE;
SELECT 'security invariants passed' AS result;
ROLLBACK;
