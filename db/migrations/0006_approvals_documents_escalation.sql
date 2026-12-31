-- 0006 M31 approvals and delegations, task escalation, M30 document storage.
BEGIN;

-- ----------------------------------------------------------------------
-- M31 approvals (FR-WF-011..015). levels = the route fixed at submit time:
--   [{"level":1,"role":"AFM","mode":"ANY"}, {"level":2,"role":"OPM","mode":"ANY"}]
-- ----------------------------------------------------------------------
ALTER TABLE m31.wf_approvals
  ADD COLUMN approval_no varchar(30),
  ADD COLUMN title varchar(300),
  ADD COLUMN source_module text,
  ADD COLUMN record_type text,
  ADD COLUMN current_level integer NOT NULL DEFAULT 1,
  ADD COLUMN resolved_at timestamptz,
  ADD COLUMN details jsonb NOT NULL DEFAULT '{}'::jsonb;   -- what is being approved (e.g. the cancel reason)
ALTER TABLE m31.wf_approvals ALTER COLUMN fx_rate SET DEFAULT 1;
ALTER TABLE m31.wf_approvals ALTER COLUMN excluded_users SET DEFAULT '{}';
CREATE UNIQUE INDEX wf_approvals_no_uq ON m31.wf_approvals (tenant_id, approval_no) WHERE approval_no IS NOT NULL;
CREATE INDEX wf_approvals_record_idx ON m31.wf_approvals (record_id);

-- matrix: one row per approval type and amount band (in the company's base currency); branch NULL = all branches
ALTER TABLE m31.wf_matrix ALTER COLUMN branch DROP NOT NULL;
ALTER TABLE m31.wf_matrix ALTER COLUMN company DROP NOT NULL;
ALTER TABLE m31.wf_matrix ADD COLUMN active boolean NOT NULL DEFAULT true;
ALTER TABLE m31.wf_matrix ADD COLUMN name_ar varchar(200);
ALTER TABLE m31.wf_matrix ADD CONSTRAINT wf_matrix_band_check CHECK (band_to > band_from);
COMMENT ON COLUMN m31.wf_matrix.company IS 'Duplicate of company_id in the FRD package; kept NULL. Use company_id.';

ALTER TABLE m31.wf_decisions ALTER COLUMN device SET DEFAULT 'WEB';
ALTER TABLE m31.wf_decisions ALTER COLUMN comment SET DEFAULT '';

-- delegations end early by setting revoked_at (no deletes)
ALTER TABLE m31.wf_delegations ADD COLUMN revoked_at timestamptz;
ALTER TABLE m31.wf_delegations ADD COLUMN reason text;
CREATE INDEX wf_delegations_delegate_idx ON m31.wf_delegations (delegate, valid_from, valid_to);

-- task escalation
ALTER TABLE m31.wf_tasks ADD COLUMN escalated_at timestamptz;
CREATE INDEX wf_tasks_due_open_idx ON m31.wf_tasks (due_at) WHERE status IN ('OPEN','IN_PROGRESS') AND NOT escalated;

-- ----------------------------------------------------------------------
-- Background jobs (escalation) need each tenant's companies before a tenant context exists.
-- ----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION core.scheduler_scopes()
RETURNS TABLE (tenant_id uuid, company_ids uuid[])
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, core AS $$
  SELECT c.tenant_id, array_agg(c.company_id) FROM core.companies c GROUP BY c.tenant_id
$$;
GRANT CREATE ON SCHEMA core TO ea_auth;
ALTER FUNCTION core.scheduler_scopes() OWNER TO ea_auth;
REVOKE CREATE ON SCHEMA core FROM ea_auth;
REVOKE ALL ON FUNCTION core.scheduler_scopes() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.scheduler_scopes() TO ea_app;

-- ----------------------------------------------------------------------
-- M30 documents: the file lives in object storage (Supabase Storage, private bucket); the row keeps where and what.
-- ----------------------------------------------------------------------
ALTER TABLE m30.doc_documents
  ADD COLUMN title varchar(300),
  ADD COLUMN file_name varchar(255),
  ADD COLUMN mime_type varchar(100),
  ADD COLUMN size_bytes bigint,
  ADD COLUMN storage_path text,
  ADD COLUMN source text NOT NULL DEFAULT 'UPLOAD' CHECK (source IN ('UPLOAD','WHATSAPP','EMAIL','SYSTEM'));
ALTER TABLE m30.doc_documents ALTER COLUMN version_no SET DEFAULT 1;
ALTER TABLE m30.doc_documents ALTER COLUMN legal_hold SET DEFAULT false;
ALTER TABLE m30.doc_documents ALTER COLUMN confidentiality SET DEFAULT 'INTERNAL';
ALTER TABLE m30.doc_documents ALTER COLUMN language SET DEFAULT 'AR';
-- the development store (Supabase) is in the EU; production must be SA (open point)
ALTER TABLE m30.doc_documents DROP CONSTRAINT IF EXISTS doc_documents_storage_region_check;
ALTER TABLE m30.doc_documents ADD CONSTRAINT doc_documents_storage_region_check CHECK (storage_region IN ('SA','EG','AE','JO','EU'));
CREATE UNIQUE INDEX doc_documents_path_uq ON m30.doc_documents (tenant_id, storage_path) WHERE storage_path IS NOT NULL;
CREATE INDEX doc_documents_record_idx ON m30.doc_documents (record_type, record_id);

COMMIT;
