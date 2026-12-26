-- ============================================================
-- Early Arrive platform: core schema (phase 0)
-- Owned by the platform team. Every module schema depends on it.
-- Draft V0.1, 26 Dec 2026, generated alongside the module DDL.
-- ============================================================
CREATE SCHEMA IF NOT EXISTS core;
COMMENT ON SCHEMA core IS 'Platform services: tenancy, users, parties, locations, reference data, audit, numbering.';

-- Session context set by the API layer from the OpenID Connect token, never from the request body.
CREATE OR REPLACE FUNCTION core.current_tenant() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT nullif(current_setting('app.tenant_id', true), '')::uuid $$;
CREATE OR REPLACE FUNCTION core.current_companies() RETURNS uuid[] LANGUAGE sql STABLE AS
$$ SELECT coalesce(nullif(current_setting('app.company_ids', true), '')::uuid[], '{}'::uuid[]) $$;

CREATE TABLE core.tenants (
  tenant_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name          varchar(200) NOT NULL,
  status        text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','INACTIVE')),
  created_at    timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE core.tenants IS 'One customer of the platform (a group of companies).';

CREATE TABLE core.companies (
  company_id    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL REFERENCES core.tenants,
  legal_name_en varchar(200) NOT NULL,
  legal_name_ar varchar(200) NOT NULL,
  country       char(2) NOT NULL,
  cr_number     varchar(20),
  vat_number    varchar(20),
  base_currency char(3) NOT NULL,
  working_days  smallint[] NOT NULL DEFAULT '{0,1,2,3,4}',
  time_zone     varchar(40) NOT NULL DEFAULT 'Asia/Riyadh',
  created_at    timestamptz NOT NULL DEFAULT now(),
  row_version   integer NOT NULL DEFAULT 1,
  UNIQUE (tenant_id, vat_number)
);
COMMENT ON TABLE core.companies IS 'Legal entity: VAT and CR numbers, base currency, working days (0 = Sunday; default Sunday to Thursday).';

CREATE TABLE core.branches (
  branch_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL REFERENCES core.tenants,
  company_id    uuid NOT NULL REFERENCES core.companies,
  code          varchar(10) NOT NULL,
  name_en       varchar(120) NOT NULL,
  name_ar       varchar(120) NOT NULL,
  location_id   uuid,
  status        text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','INACTIVE')),
  UNIQUE (company_id, code)
);

CREATE TABLE core.users (
  user_id       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL REFERENCES core.tenants,
  oidc_subject  varchar(200) NOT NULL UNIQUE,
  kind          text NOT NULL CHECK (kind IN ('STAFF','CUSTOMER','PARTNER','DRIVER','SYSTEM')),
  display_name  varchar(200) NOT NULL,
  language      text NOT NULL DEFAULT 'AR' CHECK (language IN ('AR','EN')),
  party_id      uuid,
  status        text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','LOCKED','REMOVED')),
  mfa_required  boolean NOT NULL DEFAULT true,
  created_at    timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE core.users IS 'Login identity. Credentials live in the identity provider, never here. Contact details stay in the identity provider or the owning module.';

CREATE TABLE core.roles (
  role_code     varchar(10) PRIMARY KEY,
  module        varchar(6) NOT NULL,
  name_en       varchar(120) NOT NULL,
  name_ar       varchar(120) NOT NULL
);
COMMENT ON TABLE core.roles IS 'Role keys from the FRD role tables, for example AFM (M01) or BMG (M20).';

CREATE TABLE core.user_roles (
  user_id       uuid NOT NULL REFERENCES core.users,
  role_code     varchar(10) NOT NULL REFERENCES core.roles,
  company_id    uuid NOT NULL REFERENCES core.companies,
  branch_id     uuid REFERENCES core.branches,
  valid_from    date NOT NULL DEFAULT current_date,
  valid_to      date,
  granted_by    uuid NOT NULL,
  PRIMARY KEY (user_id, role_code, company_id, valid_from)
);
COMMENT ON TABLE core.user_roles IS 'Who holds which role where. A null branch means every branch of the company.';

CREATE TABLE core.parties (
  party_id      uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid NOT NULL REFERENCES core.tenants,
  legal_name_en varchar(200) NOT NULL,
  legal_name_ar varchar(200),
  country       char(2) NOT NULL,
  cr_number     varchar(20),
  vat_number    varchar(20),
  is_customer   boolean NOT NULL DEFAULT false,
  is_supplier   boolean NOT NULL DEFAULT false,
  is_carrier    boolean NOT NULL DEFAULT false,
  is_agent      boolean NOT NULL DEFAULT false,
  status        text NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE','INACTIVE','MERGED')),
  merged_into   uuid REFERENCES core.parties,
  created_at    timestamptz NOT NULL DEFAULT now(),
  row_version   integer NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX parties_vat_uq ON core.parties (tenant_id, vat_number) WHERE vat_number IS NOT NULL;
COMMENT ON TABLE core.parties IS 'Party registry: one record per legal party. M23 owns customer details, M25 supplier, carrier and agent details and all bank accounts; both reference party_id.';

CREATE TABLE core.locations (
  location_id   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id     uuid REFERENCES core.tenants,
  kind          text NOT NULL CHECK (kind IN ('SEAPORT','AIRPORT','INLAND','BORDER','CUSTOMER_SITE','WAREHOUSE','BRANCH')),
  unlocode      char(5),
  iata_code     char(3),
  name_en       varchar(200) NOT NULL,
  name_ar       varchar(200),
  country       char(2) NOT NULL,
  time_zone     varchar(40) NOT NULL,
  geo           jsonb,
  party_id      uuid REFERENCES core.parties
);
COMMENT ON TABLE core.locations IS 'Ports, airports, inland points and customer sites. A null tenant means a shared reference row.';

CREATE TABLE core.currencies (
  code          char(3) PRIMARY KEY,
  minor_units   smallint NOT NULL,
  name_en       varchar(60) NOT NULL,
  name_ar       varchar(60) NOT NULL
);

CREATE TABLE core.tax_codes (
  tax_code      varchar(20) NOT NULL,
  country       char(2) NOT NULL,
  rate_pct      numeric(5,2) NOT NULL,
  category      varchar(10) NOT NULL,
  valid_from    date NOT NULL,
  valid_to      date,
  PRIMARY KEY (tax_code, country, valid_from)
);
COMMENT ON TABLE core.tax_codes IS 'VAT codes by country, for example standard 15% in Saudi Arabia, with the e-invoicing category.';

CREATE TABLE core.number_series (
  tenant_id     uuid NOT NULL REFERENCES core.tenants,
  series_code   varchar(20) NOT NULL,
  period        varchar(8) NOT NULL,
  next_value    bigint NOT NULL DEFAULT 1,
  PRIMARY KEY (tenant_id, series_code, period)
);
COMMENT ON TABLE core.number_series IS 'Readable numbers such as EA-AF-YYYY-NNNNN; a number is never reused.';

CREATE TABLE core.audit_log (
  audit_id      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  tenant_id     uuid NOT NULL,
  company_id    uuid,
  module        varchar(6) NOT NULL,
  table_name    varchar(80) NOT NULL,
  record_id     uuid NOT NULL,
  action        text NOT NULL CHECK (action IN ('CREATE','UPDATE','APPROVE','OVERRIDE','VOID','DELETE','TRANSITION')),
  actor_kind    text NOT NULL,
  actor_id      uuid NOT NULL,
  old_values    jsonb,
  new_values    jsonb,
  reason        varchar(300),
  at            timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX audit_log_record ON core.audit_log (table_name, record_id);
COMMENT ON TABLE core.audit_log IS 'Append-only: the application role has INSERT and SELECT only; no UPDATE or DELETE grant.';


-- ============================================================
-- M30 Corporate Documents and Correspondence (phase 0)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m30;
COMMENT ON SCHEMA m30 IS 'M30 Corporate Documents and Correspondence. Only this module writes here; others use its API and events.';

CREATE TABLE m30.doc_documents (
  document_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version_no integer NOT NULL,
  doc_class text NOT NULL CHECK (doc_class IN ('ACCOUNTING_TAX','CORRESPONDENCE','CONTRACT','SHIPMENT','LICENCE','PERSONNEL','WORKING')),
  record_type text NOT NULL,
  record_id uuid NOT NULL,
  confidentiality text NOT NULL,
  language text NOT NULL,
  file_hash varchar(64) NOT NULL,
  expiry_date date NOT NULL,
  retain_until date NOT NULL,
  legal_hold boolean NOT NULL,
  storage_region text NOT NULL CHECK (storage_region IN ('CAPTURED','CLASSIFIED','ACTIVE','SUPERSEDED','UNDER_REVIEW','DISPOSED')),
  status text NOT NULL CHECK (status IN ('CAPTURED','CLASSIFIED','ACTIVE','SUPERSEDED','UNDER_REVIEW','DISPOSED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m30.doc_documents IS 'Files. FRD M30 entity: doc_documents.';
COMMENT ON COLUMN m30.doc_documents.document_id IS 'ACCOUNTING_TAX | CORRESPONDENCE | CONTRACT | SHIPMENT | LICENCE | PERSONNEL | WORKING';
COMMENT ON COLUMN m30.doc_documents.version_no IS 'ACCOUNTING_TAX | CORRESPONDENCE | CONTRACT | SHIPMENT | LICENCE | PERSONNEL | WORKING';
COMMENT ON COLUMN m30.doc_documents.doc_class IS 'ACCOUNTING_TAX | CORRESPONDENCE | CONTRACT | SHIPMENT | LICENCE | PERSONNEL | WORKING';
COMMENT ON COLUMN m30.doc_documents.record_type IS 'ACCOUNTING_TAX | CORRESPONDENCE | CONTRACT | SHIPMENT | LICENCE | PERSONNEL | WORKING';
COMMENT ON COLUMN m30.doc_documents.record_id IS 'ACCOUNTING_TAX | CORRESPONDENCE | CONTRACT | SHIPMENT | LICENCE | PERSONNEL | WORKING';
COMMENT ON COLUMN m30.doc_documents.confidentiality IS 'AR | EN | AR_EN | OTHER; SHA-256';
COMMENT ON COLUMN m30.doc_documents.language IS 'AR | EN | AR_EN | OTHER; SHA-256';
COMMENT ON COLUMN m30.doc_documents.file_hash IS 'AR | EN | AR_EN | OTHER; SHA-256';
COMMENT ON COLUMN m30.doc_documents.expiry_date IS 'AR | EN | AR_EN | OTHER; SHA-256';
COMMENT ON COLUMN m30.doc_documents.retain_until IS 'AR | EN | AR_EN | OTHER; SHA-256';
COMMENT ON COLUMN m30.doc_documents.legal_hold IS 'CAPTURED | CLASSIFIED | ACTIVE | SUPERSEDED | UNDER_REVIEW | DISPOSED';
COMMENT ON COLUMN m30.doc_documents.storage_region IS 'CAPTURED | CLASSIFIED | ACTIVE | SUPERSEDED | UNDER_REVIEW | DISPOSED';
COMMENT ON COLUMN m30.doc_documents.status IS 'CAPTURED | CLASSIFIED | ACTIVE | SUPERSEDED | UNDER_REVIEW | DISPOSED';
CREATE INDEX ON m30.doc_documents (tenant_id, company_id);
CREATE INDEX ON m30.doc_documents (status);
ALTER TABLE m30.doc_documents ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m30.doc_documents USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m30.doc_letters (
  letter_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  direction text NOT NULL CHECK (direction IN ('IN','OUT')),
  letter_no varchar(30) NOT NULL,
  counterparty text NOT NULL,
  their_ref text NOT NULL,
  subject varchar(300) NOT NULL,
  owner_id uuid NOT NULL,
  reply_due date NOT NULL,
  drafted_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  channel text NOT NULL,
  delivery_proof uuid NOT NULL,
  status text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m30.doc_letters IS 'Official letters. FRD M30 entity: doc_letters.';
COMMENT ON COLUMN m30.doc_letters.letter_id IS 'IN | OUT';
COMMENT ON COLUMN m30.doc_letters.direction IS 'IN | OUT';
COMMENT ON COLUMN m30.doc_letters.letter_no IS 'IN | OUT';
COMMENT ON COLUMN m30.doc_letters.counterparty IS 'IN | OUT';
COMMENT ON COLUMN m30.doc_letters.their_ref IS 'IN | OUT';
COMMENT ON COLUMN m30.doc_letters.subject IS 'IN | OUT';
COMMENT ON COLUMN m30.doc_letters.owner_id IS 'drafted_by ≠ approved_by; REGISTERED … CANCELLED';
COMMENT ON COLUMN m30.doc_letters.reply_due IS 'drafted_by ≠ approved_by; REGISTERED … CANCELLED';
COMMENT ON COLUMN m30.doc_letters.drafted_by IS 'drafted_by ≠ approved_by; REGISTERED … CANCELLED';
COMMENT ON COLUMN m30.doc_letters.approved_by IS 'drafted_by ≠ approved_by; REGISTERED … CANCELLED';
COMMENT ON COLUMN m30.doc_letters.channel IS 'drafted_by ≠ approved_by; REGISTERED … CANCELLED';
COMMENT ON COLUMN m30.doc_letters.delivery_proof IS 'drafted_by ≠ approved_by; REGISTERED … CANCELLED';
COMMENT ON COLUMN m30.doc_letters.status IS 'drafted_by ≠ approved_by; REGISTERED … CANCELLED';
CREATE INDEX ON m30.doc_letters (tenant_id, company_id);
CREATE INDEX ON m30.doc_letters (status);
ALTER TABLE m30.doc_letters ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m30.doc_letters USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m30.doc_retention_rules (
  doc_retention_rule_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  doc_class text NOT NULL CHECK (doc_class IN ('DOC_DATE','END_OF_TAX_PERIOD','END_OF_FINANCIAL_YEAR','RECORD_CLOSED','CONTRACT_END','EXPIRY')),
  country varchar(3) NOT NULL,
  period_years integer NOT NULL,
  start_event text NOT NULL CHECK (start_event IN ('DOC_DATE','END_OF_TAX_PERIOD','END_OF_FINANCIAL_YEAR','RECORD_CLOSED','CONTRACT_END','EXPIRY')),
  source text NOT NULL,
  approved_by uuid NOT NULL,
  effective_from date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m30.doc_retention_rules IS 'Retention rules. FRD M30 entity: doc_retention_rules.';
COMMENT ON COLUMN m30.doc_retention_rules.doc_class IS 'DOC_DATE | END_OF_TAX_PERIOD | END_OF_FINANCIAL_YEAR | RECORD_CLOSED | CONTRACT_END | EXPIRY';
COMMENT ON COLUMN m30.doc_retention_rules.country IS 'DOC_DATE | END_OF_TAX_PERIOD | END_OF_FINANCIAL_YEAR | RECORD_CLOSED | CONTRACT_END | EXPIRY';
COMMENT ON COLUMN m30.doc_retention_rules.period_years IS 'DOC_DATE | END_OF_TAX_PERIOD | END_OF_FINANCIAL_YEAR | RECORD_CLOSED | CONTRACT_END | EXPIRY';
COMMENT ON COLUMN m30.doc_retention_rules.start_event IS 'DOC_DATE | END_OF_TAX_PERIOD | END_OF_FINANCIAL_YEAR | RECORD_CLOSED | CONTRACT_END | EXPIRY';
COMMENT ON COLUMN m30.doc_retention_rules.source IS 'DOC_DATE | END_OF_TAX_PERIOD | END_OF_FINANCIAL_YEAR | RECORD_CLOSED | CONTRACT_END | EXPIRY';
COMMENT ON COLUMN m30.doc_retention_rules.approved_by IS 'DOC_DATE | END_OF_TAX_PERIOD | END_OF_FINANCIAL_YEAR | RECORD_CLOSED | CONTRACT_END | EXPIRY';
COMMENT ON COLUMN m30.doc_retention_rules.effective_from IS 'DOC_DATE | END_OF_TAX_PERIOD | END_OF_FINANCIAL_YEAR | RECORD_CLOSED | CONTRACT_END | EXPIRY';
CREATE INDEX ON m30.doc_retention_rules (tenant_id, company_id);
ALTER TABLE m30.doc_retention_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m30.doc_retention_rules USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m30.doc_holds (
  hold_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  scope_type text NOT NULL CHECK (scope_type IN ('RECORD','PARTY','SEARCH')),
  scope_ref text NOT NULL,
  reason text NOT NULL,
  placed_by uuid NOT NULL,
  placed_at timestamptz NOT NULL,
  released_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m30.doc_holds IS 'Legal holds. FRD M30 entity: doc_holds.';
COMMENT ON COLUMN m30.doc_holds.hold_id IS 'RECORD | PARTY | SEARCH';
COMMENT ON COLUMN m30.doc_holds.scope_type IS 'RECORD | PARTY | SEARCH';
COMMENT ON COLUMN m30.doc_holds.scope_ref IS 'RECORD | PARTY | SEARCH';
COMMENT ON COLUMN m30.doc_holds.reason IS 'RECORD | PARTY | SEARCH';
COMMENT ON COLUMN m30.doc_holds.placed_by IS 'RECORD | PARTY | SEARCH';
COMMENT ON COLUMN m30.doc_holds.placed_at IS 'RECORD | PARTY | SEARCH';
COMMENT ON COLUMN m30.doc_holds.released_at IS 'RECORD | PARTY | SEARCH';
CREATE INDEX ON m30.doc_holds (tenant_id, company_id);
ALTER TABLE m30.doc_holds ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m30.doc_holds USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m30.doc_disposals (
  disposal_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  file_ids uuid[] NOT NULL,
  rule_id uuid NOT NULL,
  requested_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  certificate_no text NOT NULL,
  done_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m30.doc_disposals IS 'Disposals. FRD M30 entity: doc_disposals.';
COMMENT ON COLUMN m30.doc_disposals.disposal_id IS 'Certificate kept 10 years';
COMMENT ON COLUMN m30.doc_disposals.file_ids IS 'Certificate kept 10 years';
COMMENT ON COLUMN m30.doc_disposals.rule_id IS 'Certificate kept 10 years';
COMMENT ON COLUMN m30.doc_disposals.requested_by IS 'Certificate kept 10 years';
COMMENT ON COLUMN m30.doc_disposals.approved_by IS 'Certificate kept 10 years';
COMMENT ON COLUMN m30.doc_disposals.certificate_no IS 'Certificate kept 10 years';
COMMENT ON COLUMN m30.doc_disposals.done_at IS 'Certificate kept 10 years';
CREATE INDEX ON m30.doc_disposals (tenant_id, company_id);
ALTER TABLE m30.doc_disposals ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m30.doc_disposals USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m30.doc_access_log (
  doc_access_log_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id uuid,
  letter_id uuid,
  user_id uuid,
  action uuid,
  approver_id uuid,
  at uuid,
  channel uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m30.doc_access_log IS 'Logs. FRD M30 entity: doc_access_log, doc_stamp_log.';
COMMENT ON COLUMN m30.doc_access_log.document_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_access_log.letter_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_access_log.user_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_access_log.action IS 'Append-only';
COMMENT ON COLUMN m30.doc_access_log.approver_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_access_log.at IS 'Append-only';
COMMENT ON COLUMN m30.doc_access_log.channel IS 'Append-only';
COMMENT ON COLUMN m30.doc_access_log.user_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Append-only';
CREATE INDEX ON m30.doc_access_log (tenant_id, company_id);
CREATE INDEX ON m30.doc_access_log (document_id);
CREATE INDEX ON m30.doc_access_log (letter_id);
CREATE INDEX ON m30.doc_access_log (user_id);
ALTER TABLE m30.doc_access_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m30.doc_access_log USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m30.doc_stamp_log (
  doc_stamp_log_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id uuid,
  letter_id uuid,
  user_id uuid,
  action uuid,
  approver_id uuid,
  at uuid,
  channel uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m30.doc_stamp_log IS 'Logs. FRD M30 entity: doc_access_log, doc_stamp_log.';
COMMENT ON COLUMN m30.doc_stamp_log.document_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_stamp_log.letter_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_stamp_log.user_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_stamp_log.action IS 'Append-only';
COMMENT ON COLUMN m30.doc_stamp_log.approver_id IS 'Append-only';
COMMENT ON COLUMN m30.doc_stamp_log.at IS 'Append-only';
COMMENT ON COLUMN m30.doc_stamp_log.channel IS 'Append-only';
COMMENT ON COLUMN m30.doc_stamp_log.user_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Append-only';
CREATE INDEX ON m30.doc_stamp_log (tenant_id, company_id);
CREATE INDEX ON m30.doc_stamp_log (document_id);
CREATE INDEX ON m30.doc_stamp_log (letter_id);
CREATE INDEX ON m30.doc_stamp_log (user_id);
ALTER TABLE m30.doc_stamp_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m30.doc_stamp_log USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M30
ALTER TABLE m30.doc_access_log ADD FOREIGN KEY (document_id) REFERENCES m30.doc_documents;
ALTER TABLE m30.doc_access_log ADD FOREIGN KEY (letter_id) REFERENCES m30.doc_letters;
ALTER TABLE m30.doc_stamp_log ADD FOREIGN KEY (document_id) REFERENCES m30.doc_documents;
ALTER TABLE m30.doc_stamp_log ADD FOREIGN KEY (letter_id) REFERENCES m30.doc_letters;

CREATE TABLE m30.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m30.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m30.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m30.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m30.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M31 Workflow and Automation (phase 0)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m31;
COMMENT ON SCHEMA m31 IS 'M31 Workflow and Automation. Only this module writes here; others use its API and events.';

CREATE TABLE m31.wf_tasks (
  task_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  task_type text NOT NULL,
  source_module text NOT NULL,
  record_type text NOT NULL,
  record_id uuid NOT NULL,
  owner_user_id uuid NOT NULL,
  queue_id uuid NOT NULL,
  due_at timestamptz NOT NULL,
  calendar_id uuid NOT NULL,
  priority text NOT NULL CHECK (priority IN ('CRITICAL','HIGH','NORMAL','LOW')),
  sla_paused_minutes integer NOT NULL,
  escalated boolean NOT NULL,
  status text NOT NULL CHECK (status IN ('OPEN','IN_PROGRESS','WAITING','DONE','CANCELLED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_tasks IS 'Tasks. FRD M31 entity: wf_tasks.';
COMMENT ON COLUMN m31.wf_tasks.task_id IS 'e.g. M06 DOC_REQUEST';
COMMENT ON COLUMN m31.wf_tasks.task_type IS 'e.g. M06 DOC_REQUEST';
COMMENT ON COLUMN m31.wf_tasks.source_module IS 'e.g. M06 DOC_REQUEST';
COMMENT ON COLUMN m31.wf_tasks.record_type IS 'e.g. M06 DOC_REQUEST';
COMMENT ON COLUMN m31.wf_tasks.record_id IS 'e.g. M06 DOC_REQUEST';
COMMENT ON COLUMN m31.wf_tasks.owner_user_id IS 'CRITICAL | HIGH | NORMAL | LOW';
COMMENT ON COLUMN m31.wf_tasks.queue_id IS 'CRITICAL | HIGH | NORMAL | LOW';
COMMENT ON COLUMN m31.wf_tasks.due_at IS 'CRITICAL | HIGH | NORMAL | LOW';
COMMENT ON COLUMN m31.wf_tasks.calendar_id IS 'CRITICAL | HIGH | NORMAL | LOW';
COMMENT ON COLUMN m31.wf_tasks.priority IS 'CRITICAL | HIGH | NORMAL | LOW';
COMMENT ON COLUMN m31.wf_tasks.sla_paused_minutes IS 'CRITICAL | HIGH | NORMAL | LOW';
COMMENT ON COLUMN m31.wf_tasks.escalated IS 'OPEN | IN_PROGRESS | WAITING | DONE | CANCELLED';
COMMENT ON COLUMN m31.wf_tasks.status IS 'OPEN | IN_PROGRESS | WAITING | DONE | CANCELLED';
COMMENT ON COLUMN m31.wf_tasks.record_id IS 'References M06; not enforced across schemas, checked through the owner''s API or events. e.g. M06 DOC_REQUEST';
CREATE INDEX ON m31.wf_tasks (tenant_id, company_id);
CREATE INDEX ON m31.wf_tasks (calendar_id);
CREATE INDEX ON m31.wf_tasks (record_id);
CREATE INDEX ON m31.wf_tasks (status);
ALTER TABLE m31.wf_tasks ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_tasks USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m31.wf_approvals (
  approval_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  approval_type text NOT NULL,
  record_id uuid NOT NULL,
  record_version integer NOT NULL,
  matrix_version integer NOT NULL,
  amount numeric NOT NULL,
  currency varchar(3) NOT NULL,
  fx_rate numeric NOT NULL,
  amount_sar numeric NOT NULL,
  requested_by uuid NOT NULL,
  excluded_users uuid[] NOT NULL,
  levels jsonb NOT NULL,
  status text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_approvals IS 'Approval requests. FRD M31 entity: wf_approvals.';
COMMENT ON COLUMN m31.wf_approvals.approval_id IS 'Versions fixed at submission';
COMMENT ON COLUMN m31.wf_approvals.approval_type IS 'Versions fixed at submission';
COMMENT ON COLUMN m31.wf_approvals.record_id IS 'Versions fixed at submission';
COMMENT ON COLUMN m31.wf_approvals.record_version IS 'Versions fixed at submission';
COMMENT ON COLUMN m31.wf_approvals.matrix_version IS 'Versions fixed at submission';
COMMENT ON COLUMN m31.wf_approvals.amount IS 'Rate from M19';
COMMENT ON COLUMN m31.wf_approvals.currency IS 'Rate from M19';
COMMENT ON COLUMN m31.wf_approvals.fx_rate IS 'Rate from M19';
COMMENT ON COLUMN m31.wf_approvals.amount_sar IS 'Rate from M19';
COMMENT ON COLUMN m31.wf_approvals.requested_by IS 'Rate from M19';
COMMENT ON COLUMN m31.wf_approvals.excluded_users IS 'Rate from M19';
COMMENT ON COLUMN m31.wf_approvals.levels IS 'Level: mode ALL | ANY, approvers, on_behalf_of, decision, time, comment, escalated; PENDING | RETURNED | APPROVED | REJECTED | SUPERSEDED | CANCELLED';
COMMENT ON COLUMN m31.wf_approvals.status IS 'Level: mode ALL | ANY, approvers, on_behalf_of, decision, time, comment, escalated; PENDING | RETURNED | APPROVED | REJECTED | SUPERSEDED | CANCELLED';
COMMENT ON COLUMN m31.wf_approvals.requested_by IS 'References M19; not enforced across schemas, checked through the owner''s API or events. Rate from M19';
COMMENT ON COLUMN m31.wf_approvals.excluded_users IS 'References M19; not enforced across schemas, checked through the owner''s API or events. Rate from M19';
CREATE INDEX ON m31.wf_approvals (tenant_id, company_id);
CREATE INDEX ON m31.wf_approvals (requested_by);
CREATE INDEX ON m31.wf_approvals (excluded_users);
CREATE INDEX ON m31.wf_approvals (status);
ALTER TABLE m31.wf_approvals ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_approvals USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m31.wf_matrix (
  matrix_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version integer NOT NULL,
  approval_type text NOT NULL,
  company uuid NOT NULL,
  branch uuid NOT NULL,
  band_from numeric NOT NULL,
  band_to numeric NOT NULL,
  levels jsonb NOT NULL,
  effective_from date NOT NULL,
  approved_by uuid[] NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_matrix IS 'Approval matrix. FRD M31 entity: wf_matrix.';
COMMENT ON COLUMN m31.wf_matrix.matrix_id IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.version IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.approval_type IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.company IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.branch IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.band_from IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.band_to IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.levels IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.effective_from IS 'Money changes: Finance and Process Managers';
COMMENT ON COLUMN m31.wf_matrix.approved_by IS 'Money changes: Finance and Process Managers';
CREATE INDEX ON m31.wf_matrix (tenant_id, company_id);
ALTER TABLE m31.wf_matrix ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_matrix USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m31.wf_delegations (
  delegation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  delegator uuid NOT NULL,
  delegate uuid NOT NULL,
  scope jsonb NOT NULL,
  "from" timestamptz NOT NULL,
  "to" timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_delegations IS 'Delegations. FRD M31 entity: wf_delegations.';
COMMENT ON COLUMN m31.wf_delegations.delegation_id IS 'End date required';
COMMENT ON COLUMN m31.wf_delegations.delegator IS 'End date required';
COMMENT ON COLUMN m31.wf_delegations.delegate IS 'End date required';
COMMENT ON COLUMN m31.wf_delegations.scope IS 'End date required';
COMMENT ON COLUMN m31.wf_delegations."from" IS 'End date required';
COMMENT ON COLUMN m31.wf_delegations."to" IS 'End date required';
CREATE INDEX ON m31.wf_delegations (tenant_id, company_id);
ALTER TABLE m31.wf_delegations ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_delegations USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m31.wf_rules (
  rule_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version_no integer NOT NULL,
  trigger jsonb NOT NULL,
  actions jsonb NOT NULL,
  max_runs_per_record_hour integer NOT NULL,
  author_id uuid NOT NULL,
  approved_by uuid NOT NULL,
  status text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_rules IS 'Automation. FRD M31 entity: wf_rules, wf_rule_runs.';
COMMENT ON COLUMN m31.wf_rules.rule_id IS 'Default 10 runs; DRAFT … RETIRED';
COMMENT ON COLUMN m31.wf_rules.version_no IS 'Default 10 runs; DRAFT … RETIRED';
COMMENT ON COLUMN m31.wf_rules.trigger IS 'Default 10 runs; DRAFT … RETIRED';
COMMENT ON COLUMN m31.wf_rules.actions IS 'Default 10 runs; DRAFT … RETIRED';
COMMENT ON COLUMN m31.wf_rules.max_runs_per_record_hour IS 'Default 10 runs; DRAFT … RETIRED';
COMMENT ON COLUMN m31.wf_rules.author_id IS 'Default 10 runs; DRAFT … RETIRED';
COMMENT ON COLUMN m31.wf_rules.approved_by IS 'Default 10 runs; DRAFT … RETIRED';
COMMENT ON COLUMN m31.wf_rules.status IS 'Default 10 runs; DRAFT … RETIRED';
CREATE INDEX ON m31.wf_rules (tenant_id, company_id);
CREATE INDEX ON m31.wf_rules (status);
ALTER TABLE m31.wf_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_rules USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m31.wf_rule_runs (
  run_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rule_id uuid NOT NULL,
  record_id uuid NOT NULL,
  started_at timestamptz NOT NULL,
  result text NOT NULL CHECK (result IN ('OK','REFUSED','ERROR')),
  error text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_rule_runs IS 'Automation. FRD M31 entity: wf_rules, wf_rule_runs.';
COMMENT ON COLUMN m31.wf_rule_runs.run_id IS 'OK | REFUSED | ERROR';
COMMENT ON COLUMN m31.wf_rule_runs.rule_id IS 'OK | REFUSED | ERROR';
COMMENT ON COLUMN m31.wf_rule_runs.record_id IS 'OK | REFUSED | ERROR';
COMMENT ON COLUMN m31.wf_rule_runs.started_at IS 'OK | REFUSED | ERROR';
COMMENT ON COLUMN m31.wf_rule_runs.result IS 'OK | REFUSED | ERROR';
COMMENT ON COLUMN m31.wf_rule_runs.error IS 'OK | REFUSED | ERROR';
CREATE INDEX ON m31.wf_rule_runs (tenant_id, company_id);
CREATE INDEX ON m31.wf_rule_runs (rule_id);
ALTER TABLE m31.wf_rule_runs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_rule_runs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m31.wf_calendars (
  calendar_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country varchar(3) NOT NULL,
  branch uuid NOT NULL,
  working_days jsonb NOT NULL,
  hours jsonb NOT NULL,
  holidays date[] NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_calendars IS 'Calendars and decisions. FRD M31 entity: wf_calendars, wf_decisions.';
COMMENT ON COLUMN m31.wf_calendars.calendar_id IS 'Sun–Thu, 08:00–17:00 in Saudi Arabia';
COMMENT ON COLUMN m31.wf_calendars.country IS 'Sun–Thu, 08:00–17:00 in Saudi Arabia';
COMMENT ON COLUMN m31.wf_calendars.branch IS 'Sun–Thu, 08:00–17:00 in Saudi Arabia';
COMMENT ON COLUMN m31.wf_calendars.working_days IS 'Sun–Thu, 08:00–17:00 in Saudi Arabia';
COMMENT ON COLUMN m31.wf_calendars.hours IS 'Sun–Thu, 08:00–17:00 in Saudi Arabia';
COMMENT ON COLUMN m31.wf_calendars.holidays IS 'Sun–Thu, 08:00–17:00 in Saudi Arabia';
CREATE INDEX ON m31.wf_calendars (tenant_id, company_id);
ALTER TABLE m31.wf_calendars ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_calendars USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m31.wf_decisions (
  decision_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  approval_id uuid NOT NULL,
  level integer NOT NULL,
  user_id uuid NOT NULL,
  on_behalf_of uuid NOT NULL,
  decision text NOT NULL,
  comment text NOT NULL,
  device text NOT NULL,
  at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m31.wf_decisions IS 'Calendars and decisions. FRD M31 entity: wf_calendars, wf_decisions.';
COMMENT ON COLUMN m31.wf_decisions.decision_id IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.approval_id IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.level IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.user_id IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.on_behalf_of IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.decision IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.comment IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.device IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.at IS 'Append-only';
COMMENT ON COLUMN m31.wf_decisions.user_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Append-only';
CREATE INDEX ON m31.wf_decisions (tenant_id, company_id);
CREATE INDEX ON m31.wf_decisions (approval_id);
CREATE INDEX ON m31.wf_decisions (user_id);
ALTER TABLE m31.wf_decisions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m31.wf_decisions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M31
ALTER TABLE m31.wf_tasks ADD FOREIGN KEY (calendar_id) REFERENCES m31.wf_calendars;
ALTER TABLE m31.wf_rule_runs ADD FOREIGN KEY (rule_id) REFERENCES m31.wf_rules;
ALTER TABLE m31.wf_decisions ADD FOREIGN KEY (approval_id) REFERENCES m31.wf_approvals;

CREATE TABLE m31.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m31.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m31.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m31.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m31.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M35 API Integration Gateway (phase 0)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m35;
COMMENT ON SCHEMA m35 IS 'M35 API Integration Gateway. Only this module writes here; others use its API and events.';

CREATE TABLE m35.api_connectors (
  api_connector_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  connector_code varchar(40) NOT NULL,
  version_no integer NOT NULL,
  owner_module text NOT NULL,
  owner_id uuid NOT NULL,
  direction text NOT NULL,
  protocol text NOT NULL,
  hosting_country varchar(3) NOT NULL,
  data_classes text[] NOT NULL,
  transfer_basis_id uuid NOT NULL,
  built_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  circuit_open_until timestamptz NOT NULL,
  status text NOT NULL CHECK (status IN ('REQUESTED','DESIGNED','TESTED','REVIEWED','APPROVED','LIVE','DEPRECATED','RETIRED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_connectors IS 'Connectors. FRD M35 entity: api_connectors.';
COMMENT ON COLUMN m35.api_connectors.connector_code IS 'e.g. FASAH_DECLARATION v3';
COMMENT ON COLUMN m35.api_connectors.version_no IS 'e.g. FASAH_DECLARATION v3';
COMMENT ON COLUMN m35.api_connectors.owner_module IS 'e.g. FASAH_DECLARATION v3';
COMMENT ON COLUMN m35.api_connectors.owner_id IS 'e.g. FASAH_DECLARATION v3';
COMMENT ON COLUMN m35.api_connectors.direction IS 'e.g. FASAH_DECLARATION v3';
COMMENT ON COLUMN m35.api_connectors.protocol IS 'e.g. FASAH_DECLARATION v3';
COMMENT ON COLUMN m35.api_connectors.hosting_country IS 'Basis required for personal data abroad';
COMMENT ON COLUMN m35.api_connectors.data_classes IS 'Basis required for personal data abroad';
COMMENT ON COLUMN m35.api_connectors.transfer_basis_id IS 'Basis required for personal data abroad';
COMMENT ON COLUMN m35.api_connectors.built_by IS 'REQUESTED | DESIGNED | TESTED | REVIEWED | APPROVED | LIVE | DEPRECATED | RETIRED';
COMMENT ON COLUMN m35.api_connectors.approved_by IS 'REQUESTED | DESIGNED | TESTED | REVIEWED | APPROVED | LIVE | DEPRECATED | RETIRED';
COMMENT ON COLUMN m35.api_connectors.circuit_open_until IS 'REQUESTED | DESIGNED | TESTED | REVIEWED | APPROVED | LIVE | DEPRECATED | RETIRED';
COMMENT ON COLUMN m35.api_connectors.status IS 'REQUESTED | DESIGNED | TESTED | REVIEWED | APPROVED | LIVE | DEPRECATED | RETIRED';
CREATE INDEX ON m35.api_connectors (tenant_id, company_id);
CREATE INDEX ON m35.api_connectors (status);
ALTER TABLE m35.api_connectors ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_connectors USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_clients (
  api_client_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id text NOT NULL,
  party_type text NOT NULL CHECK (party_type IN ('CUSTOMER','PARTNER','INTERNAL')),
  party_id uuid NOT NULL,
  scopes text[] NOT NULL,
  rate_plan uuid NOT NULL,
  secret_ref text NOT NULL,
  expires_at date NOT NULL,
  ip_allow_list text[] NOT NULL,
  created_by uuid NOT NULL,
  last_used_at timestamptz NOT NULL,
  suspended boolean NOT NULL,
  status text NOT NULL CHECK (status IN ('ACTIVE','REVOKED','EXPIRED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_clients IS 'API clients. FRD M35 entity: api_clients.';
COMMENT ON COLUMN m35.api_clients.client_id IS 'CUSTOMER | PARTNER | INTERNAL';
COMMENT ON COLUMN m35.api_clients.party_type IS 'CUSTOMER | PARTNER | INTERNAL';
COMMENT ON COLUMN m35.api_clients.party_id IS 'CUSTOMER | PARTNER | INTERNAL';
COMMENT ON COLUMN m35.api_clients.scopes IS 'CUSTOMER | PARTNER | INTERNAL';
COMMENT ON COLUMN m35.api_clients.rate_plan IS 'CUSTOMER | PARTNER | INTERNAL';
COMMENT ON COLUMN m35.api_clients.secret_ref IS 'Vault reference only';
COMMENT ON COLUMN m35.api_clients.expires_at IS 'Vault reference only';
COMMENT ON COLUMN m35.api_clients.ip_allow_list IS 'Vault reference only';
COMMENT ON COLUMN m35.api_clients.created_by IS 'Vault reference only';
COMMENT ON COLUMN m35.api_clients.last_used_at IS 'Vault reference only';
COMMENT ON COLUMN m35.api_clients.suspended IS 'ACTIVE | REVOKED | EXPIRED';
COMMENT ON COLUMN m35.api_clients.status IS 'ACTIVE | REVOKED | EXPIRED';
COMMENT ON COLUMN m35.api_clients.party_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. CUSTOMER | PARTNER | INTERNAL';
CREATE INDEX ON m35.api_clients (tenant_id, company_id);
CREATE INDEX ON m35.api_clients (party_id);
CREATE INDEX ON m35.api_clients (status);
ALTER TABLE m35.api_clients ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_clients USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_messages (
  message_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  connector_code uuid NOT NULL,
  client_id uuid NOT NULL,
  record_type text NOT NULL,
  record_id uuid NOT NULL,
  idempotency_key varchar(80) NOT NULL,
  attempts integer NOT NULL,
  next_attempt_at timestamptz NOT NULL,
  http_status integer NOT NULL,
  error_code text NOT NULL,
  body_ref text NOT NULL,
  status text NOT NULL CHECK (status IN ('RECEIVED','SENT','DELIVERED','RETRYING','DEAD_LETTER','REPLAYED','DISCARDED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_messages IS 'Messages. FRD M35 entity: api_messages.';
COMMENT ON COLUMN m35.api_messages.message_id IS 'Key required on create calls';
COMMENT ON COLUMN m35.api_messages.connector_code IS 'Key required on create calls';
COMMENT ON COLUMN m35.api_messages.client_id IS 'Key required on create calls';
COMMENT ON COLUMN m35.api_messages.record_type IS 'Key required on create calls';
COMMENT ON COLUMN m35.api_messages.record_id IS 'Key required on create calls';
COMMENT ON COLUMN m35.api_messages.idempotency_key IS 'Key required on create calls';
COMMENT ON COLUMN m35.api_messages.attempts IS 'RECEIVED | SENT | DELIVERED | RETRYING | DEAD_LETTER | REPLAYED | DISCARDED';
COMMENT ON COLUMN m35.api_messages.next_attempt_at IS 'RECEIVED | SENT | DELIVERED | RETRYING | DEAD_LETTER | REPLAYED | DISCARDED';
COMMENT ON COLUMN m35.api_messages.http_status IS 'RECEIVED | SENT | DELIVERED | RETRYING | DEAD_LETTER | REPLAYED | DISCARDED';
COMMENT ON COLUMN m35.api_messages.error_code IS 'RECEIVED | SENT | DELIVERED | RETRYING | DEAD_LETTER | REPLAYED | DISCARDED';
COMMENT ON COLUMN m35.api_messages.body_ref IS 'RECEIVED | SENT | DELIVERED | RETRYING | DEAD_LETTER | REPLAYED | DISCARDED';
COMMENT ON COLUMN m35.api_messages.status IS 'RECEIVED | SENT | DELIVERED | RETRYING | DEAD_LETTER | REPLAYED | DISCARDED';
CREATE INDEX ON m35.api_messages (tenant_id, company_id);
CREATE INDEX ON m35.api_messages (status);
ALTER TABLE m35.api_messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_messages USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_secrets (
  api_secret_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  secret_ref text NOT NULL,
  kind text NOT NULL,
  owner_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  expires_at date NOT NULL,
  rotated_at date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_secrets IS 'Vault references. FRD M35 entity: api_secrets.';
COMMENT ON COLUMN m35.api_secrets.secret_ref IS 'Values never leave the vault';
COMMENT ON COLUMN m35.api_secrets.kind IS 'Values never leave the vault';
COMMENT ON COLUMN m35.api_secrets.owner_id IS 'Values never leave the vault';
COMMENT ON COLUMN m35.api_secrets.customer_id IS 'Values never leave the vault';
COMMENT ON COLUMN m35.api_secrets.expires_at IS 'Values never leave the vault';
COMMENT ON COLUMN m35.api_secrets.rotated_at IS 'Values never leave the vault';
COMMENT ON COLUMN m35.api_secrets.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. Values never leave the vault';
CREATE INDEX ON m35.api_secrets (tenant_id, company_id);
CREATE INDEX ON m35.api_secrets (customer_id);
ALTER TABLE m35.api_secrets ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_secrets USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_maps (
  map_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  connector_code uuid NOT NULL,
  version_no integer NOT NULL,
  from_format text NOT NULL CHECK (from_format IN ('JSON','XML','CSV','EDIFACT')),
  to_format text NOT NULL CHECK (to_format IN ('JSON','XML','CSV','EDIFACT')),
  tested boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_maps IS 'Mapping. FRD M35 entity: api_maps, api_code_lists.';
COMMENT ON COLUMN m35.api_maps.map_id IS 'JSON | XML | CSV | EDIFACT';
COMMENT ON COLUMN m35.api_maps.connector_code IS 'JSON | XML | CSV | EDIFACT';
COMMENT ON COLUMN m35.api_maps.version_no IS 'JSON | XML | CSV | EDIFACT';
COMMENT ON COLUMN m35.api_maps.from_format IS 'JSON | XML | CSV | EDIFACT';
COMMENT ON COLUMN m35.api_maps.to_format IS 'JSON | XML | CSV | EDIFACT';
COMMENT ON COLUMN m35.api_maps.tested IS 'JSON | XML | CSV | EDIFACT';
CREATE INDEX ON m35.api_maps (tenant_id, company_id);
ALTER TABLE m35.api_maps ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_maps USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_code_lists (
  api_code_list_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  list text NOT NULL CHECK (list IN ('UN','LOCODE','ISO','units')),
  code text NOT NULL,
  partner_id uuid NOT NULL,
  partner_code text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_code_lists IS 'Mapping. FRD M35 entity: api_maps, api_code_lists.';
COMMENT ON COLUMN m35.api_code_lists.list IS 'UN/LOCODE, ISO, units';
COMMENT ON COLUMN m35.api_code_lists.code IS 'UN/LOCODE, ISO, units';
COMMENT ON COLUMN m35.api_code_lists.partner_id IS 'UN/LOCODE, ISO, units';
COMMENT ON COLUMN m35.api_code_lists.partner_code IS 'UN/LOCODE, ISO, units';
CREATE INDEX ON m35.api_code_lists (tenant_id, company_id);
ALTER TABLE m35.api_code_lists ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_code_lists USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_transfer_basis (
  basis_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  connector_code uuid NOT NULL,
  country varchar(3) NOT NULL,
  basis_type text NOT NULL,
  risk_assessment_ref text NOT NULL,
  approved_by uuid NOT NULL,
  review_date date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_transfer_basis IS 'Transfer basis. FRD M35 entity: api_transfer_basis.';
COMMENT ON COLUMN m35.api_transfer_basis.basis_id IS 'Approved by the Data Protection Officer';
COMMENT ON COLUMN m35.api_transfer_basis.connector_code IS 'Approved by the Data Protection Officer';
COMMENT ON COLUMN m35.api_transfer_basis.country IS 'Approved by the Data Protection Officer';
COMMENT ON COLUMN m35.api_transfer_basis.basis_type IS 'Approved by the Data Protection Officer';
COMMENT ON COLUMN m35.api_transfer_basis.risk_assessment_ref IS 'Approved by the Data Protection Officer';
COMMENT ON COLUMN m35.api_transfer_basis.approved_by IS 'Approved by the Data Protection Officer';
COMMENT ON COLUMN m35.api_transfer_basis.review_date IS 'Approved by the Data Protection Officer';
CREATE INDEX ON m35.api_transfer_basis (tenant_id, company_id);
ALTER TABLE m35.api_transfer_basis ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_transfer_basis USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_devices (
  device_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  device_type text NOT NULL CHECK (device_type IN ('GPS_TRACKER','TEMPERATURE','HUMIDITY','DOOR','SHOCK','FUEL','MULTI')),
  serial varchar(40) NOT NULL,
  provider text NOT NULL,
  firmware text NOT NULL,
  owner_type text NOT NULL CHECK (owner_type IN ('GPS_TRACKER','TEMPERATURE','HUMIDITY','DOOR','SHOCK','FUEL','MULTI')),
  owner_id uuid NOT NULL,
  asset_type text NOT NULL CHECK (asset_type IN ('GPS_TRACKER','TEMPERATURE','HUMIDITY','DOOR','SHOCK','FUEL','MULTI')),
  asset_id uuid NOT NULL,
  certificate_ref text NOT NULL,
  approved_by uuid NOT NULL,
  last_seen_at timestamptz NOT NULL,
  battery_pct numeric NOT NULL,
  status text NOT NULL CHECK (status IN ('PENDING','ACTIVE','RETIRED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.api_devices IS 'Devices and readings. FRD M35 entity: api_devices, api_device_readings.';
COMMENT ON COLUMN m35.api_devices.device_id IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.device_type IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.serial IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.provider IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.firmware IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.owner_type IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.owner_id IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.asset_type IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.asset_id IS 'GPS_TRACKER | TEMPERATURE | HUMIDITY | DOOR | SHOCK | FUEL | MULTI';
COMMENT ON COLUMN m35.api_devices.certificate_ref IS 'PENDING | ACTIVE | RETIRED';
COMMENT ON COLUMN m35.api_devices.approved_by IS 'PENDING | ACTIVE | RETIRED';
COMMENT ON COLUMN m35.api_devices.last_seen_at IS 'PENDING | ACTIVE | RETIRED';
COMMENT ON COLUMN m35.api_devices.battery_pct IS 'PENDING | ACTIVE | RETIRED';
COMMENT ON COLUMN m35.api_devices.status IS 'PENDING | ACTIVE | RETIRED';
CREATE INDEX ON m35.api_devices (tenant_id, company_id);
CREATE INDEX ON m35.api_devices (status);
ALTER TABLE m35.api_devices ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_devices USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m35.api_device_readings (
  reading_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  device_id uuid NOT NULL,
  asset_id uuid NOT NULL,
  kind text NOT NULL,
  value numeric NOT NULL,
  unit text NOT NULL,
  seq integer NOT NULL,
  device_time_utc timestamptz NOT NULL,
  received_at timestamptz NOT NULL,
  late boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1,
  UNIQUE (tenant_id, device_id),
  UNIQUE (tenant_id, asset_id),
  UNIQUE (tenant_id, kind),
  UNIQUE (tenant_id, value),
  UNIQUE (tenant_id, unit),
  UNIQUE (tenant_id, seq),
  UNIQUE (tenant_id, device_time_utc),
  UNIQUE (tenant_id, received_at),
  UNIQUE (tenant_id, late)
);
COMMENT ON TABLE m35.api_device_readings IS 'Devices and readings. FRD M35 entity: api_devices, api_device_readings.';
COMMENT ON COLUMN m35.api_device_readings.reading_id IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.device_id IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.asset_id IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.kind IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.value IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.unit IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.seq IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.device_time_utc IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.received_at IS 'Unique on device_id + seq';
COMMENT ON COLUMN m35.api_device_readings.late IS 'Unique on device_id + seq';
CREATE INDEX ON m35.api_device_readings (tenant_id, company_id);
CREATE INDEX ON m35.api_device_readings (device_id);
ALTER TABLE m35.api_device_readings ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m35.api_device_readings USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M35
ALTER TABLE m35.api_device_readings ADD FOREIGN KEY (device_id) REFERENCES m35.api_devices;

CREATE TABLE m35.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m35.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m35.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m35.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m35.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M23 Sales and CRM (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m23;
COMMENT ON SCHEMA m23 IS 'M23 Sales and CRM. Only this module writes here; others use its API and events.';

CREATE TABLE m23.customers (
  customer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_code varchar(20) NOT NULL,
  legal_name_ar varchar(200) NOT NULL,
  legal_name_en varchar(200) NOT NULL,
  country_code varchar(2) NOT NULL,
  cr_number varchar(20),
  cr_status text CHECK (cr_status IN ('ACTIVE','SUSPENDED','STRUCK_OFF')),
  vat_number varchar(20),
  lifecycle_status text NOT NULL,
  flags jsonb NOT NULL,
  payment_type text NOT NULL,
  account_owner_id uuid NOT NULL,
  preferred_language text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.customers IS 'One per legal customer. FRD M23 entity: customers.';
COMMENT ON COLUMN m23.customers.customer_id IS 'e.g. CUST-00188';
COMMENT ON COLUMN m23.customers.customer_code IS 'e.g. CUST-00188';
COMMENT ON COLUMN m23.customers.legal_name_ar IS 'e.g. CUST-00188';
COMMENT ON COLUMN m23.customers.legal_name_en IS 'e.g. CUST-00188';
COMMENT ON COLUMN m23.customers.country_code IS 'e.g. CUST-00188';
COMMENT ON COLUMN m23.customers.cr_number IS 'ACTIVE | SUSPENDED | STRUCK_OFF';
COMMENT ON COLUMN m23.customers.cr_status IS 'ACTIVE | SUSPENDED | STRUCK_OFF';
COMMENT ON COLUMN m23.customers.vat_number IS 'ACTIVE | SUSPENDED | STRUCK_OFF';
COMMENT ON COLUMN m23.customers.lifecycle_status IS 'PROSPECT | ACTIVE | DORMANT; flag BLOCKED with reason; CASH | CREDIT; AR | EN';
COMMENT ON COLUMN m23.customers.flags IS 'PROSPECT | ACTIVE | DORMANT; flag BLOCKED with reason; CASH | CREDIT; AR | EN';
COMMENT ON COLUMN m23.customers.payment_type IS 'PROSPECT | ACTIVE | DORMANT; flag BLOCKED with reason; CASH | CREDIT; AR | EN';
COMMENT ON COLUMN m23.customers.account_owner_id IS 'PROSPECT | ACTIVE | DORMANT; flag BLOCKED with reason; CASH | CREDIT; AR | EN';
COMMENT ON COLUMN m23.customers.preferred_language IS 'PROSPECT | ACTIVE | DORMANT; flag BLOCKED with reason; CASH | CREDIT; AR | EN';
CREATE INDEX ON m23.customers (tenant_id, company_id);
ALTER TABLE m23.customers ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.customers USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.contacts (
  contact_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  name varchar(120) NOT NULL,
  role varchar(60) NOT NULL,
  email varchar(120) NOT NULL,
  mobile varchar(20) NOT NULL,
  language text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.contacts IS 'People and consent. FRD M23 entity: contacts and contact_consents.';
COMMENT ON COLUMN m23.contacts.contact_id IS '—';
COMMENT ON COLUMN m23.contacts.customer_id IS '—';
COMMENT ON COLUMN m23.contacts.name IS '—';
COMMENT ON COLUMN m23.contacts.role IS '—';
COMMENT ON COLUMN m23.contacts.email IS '—';
COMMENT ON COLUMN m23.contacts.mobile IS '—';
COMMENT ON COLUMN m23.contacts.language IS '—';
CREATE INDEX ON m23.contacts (tenant_id, company_id);
CREATE INDEX ON m23.contacts (customer_id);
ALTER TABLE m23.contacts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.contacts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.contact_consents (
  contact_consent_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  contact_id uuid NOT NULL,
  channel text NOT NULL,
  consent_status text NOT NULL,
  consent_text_version varchar(20) NOT NULL,
  source varchar(50) NOT NULL,
  changed_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.contact_consents IS 'People and consent. FRD M23 entity: contacts and contact_consents.';
COMMENT ON COLUMN m23.contact_consents.contact_id IS 'EMAIL | SMS | WHATSAPP | PHONE; NOT_ASKED | GRANTED | WITHDRAWN; each change a new row';
COMMENT ON COLUMN m23.contact_consents.channel IS 'EMAIL | SMS | WHATSAPP | PHONE; NOT_ASKED | GRANTED | WITHDRAWN; each change a new row';
COMMENT ON COLUMN m23.contact_consents.consent_status IS 'EMAIL | SMS | WHATSAPP | PHONE; NOT_ASKED | GRANTED | WITHDRAWN; each change a new row';
COMMENT ON COLUMN m23.contact_consents.consent_text_version IS 'EMAIL | SMS | WHATSAPP | PHONE; NOT_ASKED | GRANTED | WITHDRAWN; each change a new row';
COMMENT ON COLUMN m23.contact_consents.source IS 'EMAIL | SMS | WHATSAPP | PHONE; NOT_ASKED | GRANTED | WITHDRAWN; each change a new row';
COMMENT ON COLUMN m23.contact_consents.changed_at IS 'EMAIL | SMS | WHATSAPP | PHONE; NOT_ASKED | GRANTED | WITHDRAWN; each change a new row';
CREATE INDEX ON m23.contact_consents (tenant_id, company_id);
CREATE INDEX ON m23.contact_consents (contact_id);
ALTER TABLE m23.contact_consents ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.contact_consents USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.leads (
  lead_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source text NOT NULL,
  owner uuid NOT NULL,
  due_date date NOT NULL,
  status text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.leads IS 'Pipeline. FRD M23 entity: leads and opportunities.';
COMMENT ON COLUMN m23.leads.lead_id IS '—';
COMMENT ON COLUMN m23.leads.source IS '—';
COMMENT ON COLUMN m23.leads.owner IS '—';
COMMENT ON COLUMN m23.leads.due_date IS '—';
COMMENT ON COLUMN m23.leads.status IS '—';
CREATE INDEX ON m23.leads (tenant_id, company_id);
CREATE INDEX ON m23.leads (status);
ALTER TABLE m23.leads ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.leads USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.opportunities (
  opportunity_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  stage text NOT NULL,
  volumes jsonb NOT NULL,
  revenue numeric(16,2) NOT NULL,
  margin_pct numeric(5,2) NOT NULL,
  close_date date NOT NULL,
  next_action jsonb NOT NULL,
  loss_reason text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.opportunities IS 'Pipeline. FRD M23 entity: leads and opportunities.';
COMMENT ON COLUMN m23.opportunities.opportunity_id IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.customer_id IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.stage IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.volumes IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.revenue IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.margin_pct IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.close_date IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.next_action IS 'NEW … WON | LOST';
COMMENT ON COLUMN m23.opportunities.loss_reason IS 'NEW … WON | LOST';
CREATE INDEX ON m23.opportunities (tenant_id, company_id);
CREATE INDEX ON m23.opportunities (customer_id);
ALTER TABLE m23.opportunities ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.opportunities USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.rfqs (
  rfq_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  source text NOT NULL,
  service text NOT NULL,
  origin varchar(5) NOT NULL,
  destination varchar(5) NOT NULL,
  commodity varchar(200) NOT NULL,
  weight_kg numeric(12,3) NOT NULL,
  volume_m3 numeric(10,3) NOT NULL,
  containers jsonb NOT NULL,
  incoterm varchar(3) NOT NULL,
  ready_date date NOT NULL,
  dg boolean NOT NULL,
  temperature boolean NOT NULL,
  restricted boolean NOT NULL,
  due_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.rfqs IS 'Requests. FRD M23 entity: rfqs.';
COMMENT ON COLUMN m23.rfqs.rfq_id IS '—';
COMMENT ON COLUMN m23.rfqs.customer_id IS '—';
COMMENT ON COLUMN m23.rfqs.source IS '—';
COMMENT ON COLUMN m23.rfqs.service IS '—';
COMMENT ON COLUMN m23.rfqs.origin IS '—';
COMMENT ON COLUMN m23.rfqs.destination IS '—';
COMMENT ON COLUMN m23.rfqs.commodity IS '—';
COMMENT ON COLUMN m23.rfqs.weight_kg IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.volume_m3 IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.containers IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.incoterm IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.ready_date IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.dg IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.temperature IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.restricted IS 'Restricted goes to M07';
COMMENT ON COLUMN m23.rfqs.due_at IS 'Restricted goes to M07';
CREATE INDEX ON m23.rfqs (tenant_id, company_id);
CREATE INDEX ON m23.rfqs (customer_id);
ALTER TABLE m23.rfqs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.rfqs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.quotations (
  quotation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  quotation_no varchar(30) NOT NULL,
  version integer NOT NULL,
  kind text NOT NULL,
  customer_id uuid NOT NULL,
  rfq_id uuid NOT NULL,
  contract_id uuid NOT NULL,
  currency_code char(3) NOT NULL,
  fx_rate numeric(14,6) NOT NULL,
  total_excl_vat numeric(16,2) NOT NULL,
  vat_amount numeric(16,2) NOT NULL,
  lowest_line_margin_pct numeric(5,2) NOT NULL,
  valid_until timestamptz NOT NULL,
  status text NOT NULL,
  prepared_by uuid,
  approved_by uuid,
  approval_reason text,
  acceptance_evidence text,
  accepted_by varchar(120),
  accepted_at timestamptz,
  job_id uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.quotations IS 'Quotations. FRD M23 entity: quotations and quotation_lines.';
COMMENT ON COLUMN m23.quotations.quotation_id IS 'e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
COMMENT ON COLUMN m23.quotations.quotation_no IS 'e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
COMMENT ON COLUMN m23.quotations.version IS 'e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
COMMENT ON COLUMN m23.quotations.kind IS 'e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
COMMENT ON COLUMN m23.quotations.customer_id IS 'e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
COMMENT ON COLUMN m23.quotations.rfq_id IS 'e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
COMMENT ON COLUMN m23.quotations.contract_id IS 'e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
COMMENT ON COLUMN m23.quotations.currency_code IS 'Margin internal only';
COMMENT ON COLUMN m23.quotations.fx_rate IS 'Margin internal only';
COMMENT ON COLUMN m23.quotations.total_excl_vat IS 'Margin internal only';
COMMENT ON COLUMN m23.quotations.vat_amount IS 'Margin internal only';
COMMENT ON COLUMN m23.quotations.lowest_line_margin_pct IS 'Margin internal only';
COMMENT ON COLUMN m23.quotations.valid_until IS 'Margin internal only';
COMMENT ON COLUMN m23.quotations.status IS 'Margin internal only';
COMMENT ON COLUMN m23.quotations.prepared_by IS 'Approver differs from preparer; PORTAL | SIGNED_COPY | CUSTOMER_PO';
COMMENT ON COLUMN m23.quotations.approved_by IS 'Approver differs from preparer; PORTAL | SIGNED_COPY | CUSTOMER_PO';
COMMENT ON COLUMN m23.quotations.approval_reason IS 'Approver differs from preparer; PORTAL | SIGNED_COPY | CUSTOMER_PO';
COMMENT ON COLUMN m23.quotations.acceptance_evidence IS 'Approver differs from preparer; PORTAL | SIGNED_COPY | CUSTOMER_PO';
COMMENT ON COLUMN m23.quotations.accepted_by IS 'Approver differs from preparer; PORTAL | SIGNED_COPY | CUSTOMER_PO';
COMMENT ON COLUMN m23.quotations.accepted_at IS 'Approver differs from preparer; PORTAL | SIGNED_COPY | CUSTOMER_PO';
COMMENT ON COLUMN m23.quotations.job_id IS 'Approver differs from preparer; PORTAL | SIGNED_COPY | CUSTOMER_PO';
COMMENT ON COLUMN m23.quotations.contract_id IS 'References M26; not enforced across schemas, checked through the owner''s API or events. e.g. QT-SA-2027-00214; ONE_OFF | STANDING';
CREATE INDEX ON m23.quotations (tenant_id, company_id);
CREATE INDEX ON m23.quotations (customer_id);
CREATE INDEX ON m23.quotations (rfq_id);
CREATE INDEX ON m23.quotations (contract_id);
CREATE INDEX ON m23.quotations (status);
ALTER TABLE m23.quotations ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.quotations USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.quotation_lines (
  quotation_line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  line_no integer NOT NULL,
  service text NOT NULL,
  rate_ref varchar(30) NOT NULL,
  quantity numeric(12,3) NOT NULL,
  unit text NOT NULL,
  price numeric(14,2) NOT NULL,
  cost numeric(14,2) NOT NULL,
  margin_pct numeric(5,2) NOT NULL,
  tax_code varchar(10) NOT NULL,
  quotation_id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.quotation_lines IS 'Quotations. FRD M23 entity: quotations and quotation_lines.';
COMMENT ON COLUMN m23.quotation_lines.line_no IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.service IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.rate_ref IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.quantity IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.unit IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.price IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.cost IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.margin_pct IS 'Tax code from M19';
COMMENT ON COLUMN m23.quotation_lines.tax_code IS 'Tax code from M19';
CREATE INDEX ON m23.quotation_lines (tenant_id, company_id);
CREATE INDEX ON m23.quotation_lines (quotation_id);
ALTER TABLE m23.quotation_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.quotation_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m23.complaints (
  complaint_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  job_id uuid NOT NULL,
  category text NOT NULL,
  owner uuid NOT NULL,
  due_date date NOT NULL,
  root_cause text NOT NULL,
  resolution text NOT NULL,
  status text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m23.complaints IS 'Complaints. FRD M23 entity: complaints.';
COMMENT ON COLUMN m23.complaints.complaint_id IS '—';
COMMENT ON COLUMN m23.complaints.customer_id IS '—';
COMMENT ON COLUMN m23.complaints.job_id IS '—';
COMMENT ON COLUMN m23.complaints.category IS '—';
COMMENT ON COLUMN m23.complaints.owner IS '—';
COMMENT ON COLUMN m23.complaints.due_date IS '—';
COMMENT ON COLUMN m23.complaints.root_cause IS '—';
COMMENT ON COLUMN m23.complaints.resolution IS '—';
COMMENT ON COLUMN m23.complaints.status IS '—';
CREATE INDEX ON m23.complaints (tenant_id, company_id);
CREATE INDEX ON m23.complaints (customer_id);
CREATE INDEX ON m23.complaints (status);
ALTER TABLE m23.complaints ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m23.complaints USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M23
ALTER TABLE m23.contacts ADD FOREIGN KEY (customer_id) REFERENCES m23.customers;
ALTER TABLE m23.contact_consents ADD FOREIGN KEY (contact_id) REFERENCES m23.contacts;
ALTER TABLE m23.opportunities ADD FOREIGN KEY (customer_id) REFERENCES m23.customers;
ALTER TABLE m23.rfqs ADD FOREIGN KEY (customer_id) REFERENCES m23.customers;
ALTER TABLE m23.quotations ADD FOREIGN KEY (customer_id) REFERENCES m23.customers;
ALTER TABLE m23.quotations ADD FOREIGN KEY (rfq_id) REFERENCES m23.rfqs;
ALTER TABLE m23.quotation_lines ADD FOREIGN KEY (quotation_id) REFERENCES m23.quotations;
ALTER TABLE m23.complaints ADD FOREIGN KEY (customer_id) REFERENCES m23.customers;

CREATE TABLE m23.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m23.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m23.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m23.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m23.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M24 Pricing and Rates (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m24;
COMMENT ON SCHEMA m24 IS 'M24 Pricing and Rates. Only this module writes here; others use its API and events.';

CREATE TABLE m24.rate_entries (
  rate_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rate_code varchar(30) NOT NULL,
  rate_category text NOT NULL,
  rate_type text NOT NULL,
  version integer NOT NULL,
  customer_id uuid,
  tier text,
  origin_code varchar(5),
  destination_code varchar(5),
  commodity_code varchar(10),
  rate_amount numeric(16,4) NOT NULL,
  rate_uom text NOT NULL CHECK (rate_uom IN ('KG','CBM','TEU','FEU','TRIP','DECLARATION','PALLET_DAY','HOUR','PCT_FREIGHT')),
  min_charge numeric(16,2) NOT NULL,
  currency_code char(3) NOT NULL,
  effective_from date NOT NULL,
  effective_to date NOT NULL,
  min_margin_pct numeric(5,2) NOT NULL,
  cost_rate_id uuid NOT NULL,
  flags jsonb NOT NULL,
  status text NOT NULL CHECK (status IN ('DRAFT','REVIEW','APPROVED','ACTIVE','SUPERSEDED','EXPIRED')),
  source_ref varchar(40) NOT NULL,
  created_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  approval_reason text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m24.rate_entries IS 'Selling, cost and surcharge rates. FRD M24 entity: rate_entries.';
COMMENT ON COLUMN m24.rate_entries.rate_id IS 'SELLING | COST | SURCHARGE; AIR | OCN_FCL | OCN_LCL | ROAD_FTL | ROAD_LTL | CUS | WHF | SURCHARGE';
COMMENT ON COLUMN m24.rate_entries.rate_code IS 'SELLING | COST | SURCHARGE; AIR | OCN_FCL | OCN_LCL | ROAD_FTL | ROAD_LTL | CUS | WHF | SURCHARGE';
COMMENT ON COLUMN m24.rate_entries.rate_category IS 'SELLING | COST | SURCHARGE; AIR | OCN_FCL | OCN_LCL | ROAD_FTL | ROAD_LTL | CUS | WHF | SURCHARGE';
COMMENT ON COLUMN m24.rate_entries.rate_type IS 'SELLING | COST | SURCHARGE; AIR | OCN_FCL | OCN_LCL | ROAD_FTL | ROAD_LTL | CUS | WHF | SURCHARGE';
COMMENT ON COLUMN m24.rate_entries.version IS 'SELLING | COST | SURCHARGE; AIR | OCN_FCL | OCN_LCL | ROAD_FTL | ROAD_LTL | CUS | WHF | SURCHARGE';
COMMENT ON COLUMN m24.rate_entries.customer_id IS 'Null = all';
COMMENT ON COLUMN m24.rate_entries.tier IS 'Null = all';
COMMENT ON COLUMN m24.rate_entries.origin_code IS 'Null = all';
COMMENT ON COLUMN m24.rate_entries.destination_code IS 'Null = all';
COMMENT ON COLUMN m24.rate_entries.commodity_code IS 'Null = all';
COMMENT ON COLUMN m24.rate_entries.rate_amount IS 'KG | CBM | TEU | FEU | TRIP | DECLARATION | PALLET_DAY | HOUR | PCT_FREIGHT';
COMMENT ON COLUMN m24.rate_entries.rate_uom IS 'KG | CBM | TEU | FEU | TRIP | DECLARATION | PALLET_DAY | HOUR | PCT_FREIGHT';
COMMENT ON COLUMN m24.rate_entries.min_charge IS 'KG | CBM | TEU | FEU | TRIP | DECLARATION | PALLET_DAY | HOUR | PCT_FREIGHT';
COMMENT ON COLUMN m24.rate_entries.currency_code IS 'KG | CBM | TEU | FEU | TRIP | DECLARATION | PALLET_DAY | HOUR | PCT_FREIGHT';
COMMENT ON COLUMN m24.rate_entries.effective_from IS 'Flags MARGIN_AT_RISK';
COMMENT ON COLUMN m24.rate_entries.effective_to IS 'Flags MARGIN_AT_RISK';
COMMENT ON COLUMN m24.rate_entries.min_margin_pct IS 'Flags MARGIN_AT_RISK';
COMMENT ON COLUMN m24.rate_entries.cost_rate_id IS 'Flags MARGIN_AT_RISK';
COMMENT ON COLUMN m24.rate_entries.flags IS 'Flags MARGIN_AT_RISK';
COMMENT ON COLUMN m24.rate_entries.status IS 'DRAFT | REVIEW | APPROVED | ACTIVE | SUPERSEDED | EXPIRED';
COMMENT ON COLUMN m24.rate_entries.source_ref IS 'DRAFT | REVIEW | APPROVED | ACTIVE | SUPERSEDED | EXPIRED';
COMMENT ON COLUMN m24.rate_entries.created_by IS 'DRAFT | REVIEW | APPROVED | ACTIVE | SUPERSEDED | EXPIRED';
COMMENT ON COLUMN m24.rate_entries.approved_by IS 'DRAFT | REVIEW | APPROVED | ACTIVE | SUPERSEDED | EXPIRED';
COMMENT ON COLUMN m24.rate_entries.approval_reason IS 'DRAFT | REVIEW | APPROVED | ACTIVE | SUPERSEDED | EXPIRED';
CREATE INDEX ON m24.rate_entries (tenant_id, company_id);
CREATE INDEX ON m24.rate_entries (customer_id);
CREATE INDEX ON m24.rate_entries (status);
ALTER TABLE m24.rate_entries ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m24.rate_entries USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m24.surcharges (
  surcharge_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL CHECK (code IN ('FSC','PSS','DGS','RAS','CAF')),
  basis text NOT NULL CHECK (basis IN ('FSC','PSS','DGS','RAS','CAF')),
  amount numeric(10,4) NOT NULL,
  applies_to jsonb NOT NULL,
  effective_from date NOT NULL,
  effective_to date NOT NULL,
  version integer NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m24.surcharges IS 'Surcharges. FRD M24 entity: surcharges, fuel_bands and surcharge_exemptions.';
COMMENT ON COLUMN m24.surcharges.surcharge_id IS 'FSC | PSS | DGS | RAS | CAF';
COMMENT ON COLUMN m24.surcharges.code IS 'FSC | PSS | DGS | RAS | CAF';
COMMENT ON COLUMN m24.surcharges.basis IS 'FSC | PSS | DGS | RAS | CAF';
COMMENT ON COLUMN m24.surcharges.amount IS 'FSC | PSS | DGS | RAS | CAF';
COMMENT ON COLUMN m24.surcharges.applies_to IS 'FSC | PSS | DGS | RAS | CAF';
COMMENT ON COLUMN m24.surcharges.effective_from IS 'FSC | PSS | DGS | RAS | CAF';
COMMENT ON COLUMN m24.surcharges.effective_to IS 'FSC | PSS | DGS | RAS | CAF';
COMMENT ON COLUMN m24.surcharges.version IS 'FSC | PSS | DGS | RAS | CAF';
CREATE INDEX ON m24.surcharges (tenant_id, company_id);
ALTER TABLE m24.surcharges ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m24.surcharges USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m24.fuel_bands (
  fuel_band_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  band_from numeric(6,2) NOT NULL,
  band_to numeric(6,2) NOT NULL,
  fsc_pct numeric(5,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m24.fuel_bands IS 'Surcharges. FRD M24 entity: surcharges, fuel_bands and surcharge_exemptions.';
COMMENT ON COLUMN m24.fuel_bands.band_from IS 'Diesel SAR per litre';
COMMENT ON COLUMN m24.fuel_bands.band_to IS 'Diesel SAR per litre';
COMMENT ON COLUMN m24.fuel_bands.fsc_pct IS 'Diesel SAR per litre';
CREATE INDEX ON m24.fuel_bands (tenant_id, company_id);
ALTER TABLE m24.fuel_bands ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m24.fuel_bands USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m24.surcharge_exemptions (
  customer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  surcharge_code text NOT NULL,
  contract_id uuid NOT NULL,
  "from" date NOT NULL,
  "to" date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m24.surcharge_exemptions IS 'Surcharges. FRD M24 entity: surcharges, fuel_bands and surcharge_exemptions.';
COMMENT ON COLUMN m24.surcharge_exemptions.customer_id IS '—';
COMMENT ON COLUMN m24.surcharge_exemptions.surcharge_code IS '—';
COMMENT ON COLUMN m24.surcharge_exemptions.contract_id IS '—';
COMMENT ON COLUMN m24.surcharge_exemptions."from" IS '—';
COMMENT ON COLUMN m24.surcharge_exemptions."to" IS '—';
COMMENT ON COLUMN m24.surcharge_exemptions.contract_id IS 'References M26; not enforced across schemas, checked through the owner''s API or events. —';
CREATE INDEX ON m24.surcharge_exemptions (tenant_id, company_id);
CREATE INDEX ON m24.surcharge_exemptions (contract_id);
ALTER TABLE m24.surcharge_exemptions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m24.surcharge_exemptions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m24.rate_imports (
  import_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  file uuid NOT NULL,
  rows integer NOT NULL,
  valid integer NOT NULL,
  errors integer NOT NULL,
  below_minimum integer NOT NULL,
  selected jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m24.rate_imports IS 'Imports. FRD M24 entity: rate_imports.';
COMMENT ON COLUMN m24.rate_imports.import_id IS '—';
COMMENT ON COLUMN m24.rate_imports.file IS '—';
COMMENT ON COLUMN m24.rate_imports.rows IS '—';
COMMENT ON COLUMN m24.rate_imports.valid IS '—';
COMMENT ON COLUMN m24.rate_imports.errors IS '—';
COMMENT ON COLUMN m24.rate_imports.below_minimum IS '—';
COMMENT ON COLUMN m24.rate_imports.selected IS '—';
CREATE INDEX ON m24.rate_imports (tenant_id, company_id);
ALTER TABLE m24.rate_imports ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m24.rate_imports USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m24.spot_requests (
  spot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  quotation_id uuid NOT NULL,
  lane varchar(11) NOT NULL,
  shipment jsonb NOT NULL,
  validity_hours integer NOT NULL,
  requested_at timestamptz NOT NULL,
  due_at timestamptz NOT NULL,
  answer_rate_id uuid NOT NULL,
  status text NOT NULL CHECK (status IN ('REQUESTED','ANSWERED','LAPSED','PROMOTED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m24.spot_requests IS 'Spot rates. FRD M24 entity: spot_requests.';
COMMENT ON COLUMN m24.spot_requests.spot_id IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.quotation_id IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.lane IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.shipment IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.validity_hours IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.requested_at IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.due_at IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.answer_rate_id IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.status IS 'REQUESTED | ANSWERED | LAPSED | PROMOTED';
COMMENT ON COLUMN m24.spot_requests.quotation_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. REQUESTED | ANSWERED | LAPSED | PROMOTED';
CREATE INDEX ON m24.spot_requests (tenant_id, company_id);
CREATE INDEX ON m24.spot_requests (quotation_id);
CREATE INDEX ON m24.spot_requests (status);
ALTER TABLE m24.spot_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m24.spot_requests USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M24
ALTER TABLE m24.rate_entries ADD FOREIGN KEY (customer_id) REFERENCES m24.surcharge_exemptions;

CREATE TABLE m24.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m24.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m24.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m24.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m24.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M22 Credit and Collection (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m22;
COMMENT ON SCHEMA m22 IS 'M22 Credit and Collection. Only this module writes here; others use its API and events.';

CREATE TABLE m22.customer_credit_profiles (
  profile_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  credit_type text NOT NULL CHECK (credit_type IN ('CREDIT','CASH','PREPAID','LETTER_OF_CREDIT')),
  credit_limit_sar numeric(16,2) NOT NULL,
  payment_terms_days integer NOT NULL,
  exposure_sar numeric(16,2) NOT NULL,
  unapplied_cash_sar numeric(16,2) NOT NULL,
  utilisation_pct numeric(6,2) NOT NULL,
  band text NOT NULL,
  max_overdue_days integer NOT NULL,
  flags jsonb NOT NULL,
  hold_reason text NOT NULL,
  hold_by uuid NOT NULL,
  last_review_date date NOT NULL,
  group_id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.customer_credit_profiles IS 'One per customer. FRD M22 entity: customer_credit_profiles.';
COMMENT ON COLUMN m22.customer_credit_profiles.profile_id IS 'CREDIT | CASH | PREPAID | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.customer_credit_profiles.customer_id IS 'CREDIT | CASH | PREPAID | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.customer_credit_profiles.credit_type IS 'CREDIT | CASH | PREPAID | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.customer_credit_profiles.credit_limit_sar IS 'CREDIT | CASH | PREPAID | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.customer_credit_profiles.payment_terms_days IS 'CREDIT | CASH | PREPAID | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.customer_credit_profiles.exposure_sar IS 'GREEN | AMBER | RED; overdue excludes disputed lines';
COMMENT ON COLUMN m22.customer_credit_profiles.unapplied_cash_sar IS 'GREEN | AMBER | RED; overdue excludes disputed lines';
COMMENT ON COLUMN m22.customer_credit_profiles.utilisation_pct IS 'GREEN | AMBER | RED; overdue excludes disputed lines';
COMMENT ON COLUMN m22.customer_credit_profiles.band IS 'GREEN | AMBER | RED; overdue excludes disputed lines';
COMMENT ON COLUMN m22.customer_credit_profiles.max_overdue_days IS 'GREEN | AMBER | RED; overdue excludes disputed lines';
COMMENT ON COLUMN m22.customer_credit_profiles.flags IS 'Flags HOLD, WRITTEN_OFF; reason required with HOLD';
COMMENT ON COLUMN m22.customer_credit_profiles.hold_reason IS 'Flags HOLD, WRITTEN_OFF; reason required with HOLD';
COMMENT ON COLUMN m22.customer_credit_profiles.hold_by IS 'Flags HOLD, WRITTEN_OFF; reason required with HOLD';
COMMENT ON COLUMN m22.customer_credit_profiles.last_review_date IS 'Flags HOLD, WRITTEN_OFF; reason required with HOLD';
COMMENT ON COLUMN m22.customer_credit_profiles.group_id IS 'Flags HOLD, WRITTEN_OFF; reason required with HOLD';
COMMENT ON COLUMN m22.customer_credit_profiles.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. CREDIT | CASH | PREPAID | LETTER_OF_CREDIT';
CREATE INDEX ON m22.customer_credit_profiles (tenant_id, company_id);
CREATE INDEX ON m22.customer_credit_profiles (group_id);
CREATE INDEX ON m22.customer_credit_profiles (customer_id);
ALTER TABLE m22.customer_credit_profiles ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.customer_credit_profiles USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.credit_checks (
  check_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  exposure_before numeric(16,2) NOT NULL,
  job_estimate numeric(16,2) NOT NULL,
  utilisation_after numeric(6,2) NOT NULL,
  result text NOT NULL CHECK (result IN ('ALLOW','WARN','BLOCK')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.credit_checks IS 'Gate results. FRD M22 entity: credit_checks and credit_overrides.';
COMMENT ON COLUMN m22.credit_checks.check_id IS 'ALLOW | WARN | BLOCK';
COMMENT ON COLUMN m22.credit_checks.job_id IS 'ALLOW | WARN | BLOCK';
COMMENT ON COLUMN m22.credit_checks.customer_id IS 'ALLOW | WARN | BLOCK';
COMMENT ON COLUMN m22.credit_checks.exposure_before IS 'ALLOW | WARN | BLOCK';
COMMENT ON COLUMN m22.credit_checks.job_estimate IS 'ALLOW | WARN | BLOCK';
COMMENT ON COLUMN m22.credit_checks.utilisation_after IS 'ALLOW | WARN | BLOCK';
COMMENT ON COLUMN m22.credit_checks.result IS 'ALLOW | WARN | BLOCK';
COMMENT ON COLUMN m22.credit_checks.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. ALLOW | WARN | BLOCK';
CREATE INDEX ON m22.credit_checks (tenant_id, company_id);
CREATE INDEX ON m22.credit_checks (customer_id);
ALTER TABLE m22.credit_checks ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.credit_checks USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.credit_overrides (
  override_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  reason text NOT NULL,
  approved_by uuid NOT NULL,
  valid_until date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.credit_overrides IS 'Gate results. FRD M22 entity: credit_checks and credit_overrides.';
COMMENT ON COLUMN m22.credit_overrides.override_id IS 'At most 7 days';
COMMENT ON COLUMN m22.credit_overrides.job_id IS 'At most 7 days';
COMMENT ON COLUMN m22.credit_overrides.reason IS 'At most 7 days';
COMMENT ON COLUMN m22.credit_overrides.approved_by IS 'At most 7 days';
COMMENT ON COLUMN m22.credit_overrides.valid_until IS 'At most 7 days';
CREATE INDEX ON m22.credit_overrides (tenant_id, company_id);
ALTER TABLE m22.credit_overrides ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.credit_overrides USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.limit_requests (
  request_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  current_limit numeric(16,2) NOT NULL,
  requested_limit numeric(16,2) NOT NULL,
  requested_by uuid NOT NULL,
  status text NOT NULL CHECK (status IN ('REQUESTED','IN_APPROVAL','APPROVED','REJECTED')),
  approvals jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.limit_requests IS 'Limits. FRD M22 entity: limit_requests and credit_applications.';
COMMENT ON COLUMN m22.limit_requests.request_id IS 'REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
COMMENT ON COLUMN m22.limit_requests.customer_id IS 'REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
COMMENT ON COLUMN m22.limit_requests.current_limit IS 'REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
COMMENT ON COLUMN m22.limit_requests.requested_limit IS 'REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
COMMENT ON COLUMN m22.limit_requests.requested_by IS 'REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
COMMENT ON COLUMN m22.limit_requests.status IS 'REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
COMMENT ON COLUMN m22.limit_requests.approvals IS 'REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
COMMENT ON COLUMN m22.limit_requests.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. REQUESTED | IN_APPROVAL | APPROVED | REJECTED';
CREATE INDEX ON m22.limit_requests (tenant_id, company_id);
CREATE INDEX ON m22.limit_requests (customer_id);
CREATE INDEX ON m22.limit_requests (status);
ALTER TABLE m22.limit_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.limit_requests USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.credit_applications (
  application_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cr_number varchar(10) NOT NULL,
  vat_number varchar(15) NOT NULL,
  documents jsonb NOT NULL,
  "references" jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.credit_applications IS 'Limits. FRD M22 entity: limit_requests and credit_applications.';
COMMENT ON COLUMN m22.credit_applications.application_id IS 'From M23';
COMMENT ON COLUMN m22.credit_applications.cr_number IS 'From M23';
COMMENT ON COLUMN m22.credit_applications.vat_number IS 'From M23';
COMMENT ON COLUMN m22.credit_applications.documents IS 'From M23';
COMMENT ON COLUMN m22.credit_applications."references" IS 'From M23';
CREATE INDEX ON m22.credit_applications (tenant_id, company_id);
ALTER TABLE m22.credit_applications ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.credit_applications USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.credit_securities (
  security_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('BANK_GUARANTEE','LETTER_OF_CREDIT')),
  amount numeric(16,2) NOT NULL,
  bank varchar(80) NOT NULL,
  expiry date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.credit_securities IS 'Security and groups. FRD M22 entity: credit_securities and credit_groups.';
COMMENT ON COLUMN m22.credit_securities.security_id IS 'BANK_GUARANTEE | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.credit_securities.customer_id IS 'BANK_GUARANTEE | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.credit_securities.kind IS 'BANK_GUARANTEE | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.credit_securities.amount IS 'BANK_GUARANTEE | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.credit_securities.bank IS 'BANK_GUARANTEE | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.credit_securities.expiry IS 'BANK_GUARANTEE | LETTER_OF_CREDIT';
COMMENT ON COLUMN m22.credit_securities.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. BANK_GUARANTEE | LETTER_OF_CREDIT';
CREATE INDEX ON m22.credit_securities (tenant_id, company_id);
CREATE INDEX ON m22.credit_securities (customer_id);
ALTER TABLE m22.credit_securities ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.credit_securities USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.credit_groups (
  group_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name varchar(120) NOT NULL,
  group_limit numeric(16,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.credit_groups IS 'Security and groups. FRD M22 entity: credit_securities and credit_groups.';
COMMENT ON COLUMN m22.credit_groups.group_id IS '—';
COMMENT ON COLUMN m22.credit_groups.name IS '—';
COMMENT ON COLUMN m22.credit_groups.group_limit IS '—';
CREATE INDEX ON m22.credit_groups (tenant_id, company_id);
ALTER TABLE m22.credit_groups ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.credit_groups USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.collection_tasks (
  task_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  invoice_id uuid NOT NULL,
  step text NOT NULL CHECK (step IN ('DAY1','DAY15','DAY30','DAY46','PLAN','PROMISE')),
  owner uuid NOT NULL,
  due_date date NOT NULL,
  status text NOT NULL CHECK (status IN ('DAY1','DAY15','DAY30','DAY46','PLAN','PROMISE')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.collection_tasks IS 'Collection. FRD M22 entity: collection_tasks, contacts and payment_plans.';
COMMENT ON COLUMN m22.collection_tasks.task_id IS 'DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.customer_id IS 'DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.invoice_id IS 'DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.step IS 'DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.owner IS 'DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.due_date IS 'DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.status IS 'DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
COMMENT ON COLUMN m22.collection_tasks.invoice_id IS 'References M20; not enforced across schemas, checked through the owner''s API or events. DAY1 | DAY15 | DAY30 | DAY46 | PLAN | PROMISE';
CREATE INDEX ON m22.collection_tasks (tenant_id, company_id);
CREATE INDEX ON m22.collection_tasks (customer_id);
CREATE INDEX ON m22.collection_tasks (invoice_id);
CREATE INDEX ON m22.collection_tasks (status);
ALTER TABLE m22.collection_tasks ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.collection_tasks USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.collection_contacts (
  contact_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  at timestamptz NOT NULL,
  channel text NOT NULL,
  contact_name varchar(80) NOT NULL,
  outcome text NOT NULL,
  promise_amount numeric(16,2) NOT NULL,
  promise_date date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.collection_contacts IS 'Collection. FRD M22 entity: collection_tasks, contacts and payment_plans.';
COMMENT ON COLUMN m22.collection_contacts.contact_id IS '—';
COMMENT ON COLUMN m22.collection_contacts.at IS '—';
COMMENT ON COLUMN m22.collection_contacts.channel IS '—';
COMMENT ON COLUMN m22.collection_contacts.contact_name IS '—';
COMMENT ON COLUMN m22.collection_contacts.outcome IS '—';
COMMENT ON COLUMN m22.collection_contacts.promise_amount IS '—';
COMMENT ON COLUMN m22.collection_contacts.promise_date IS '—';
CREATE INDEX ON m22.collection_contacts (tenant_id, company_id);
ALTER TABLE m22.collection_contacts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.collection_contacts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.payment_plans (
  plan_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  instalments jsonb NOT NULL,
  approved_by uuid NOT NULL,
  status text NOT NULL CHECK (status IN ('ACTIVE','BROKEN','COMPLETED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.payment_plans IS 'Collection. FRD M22 entity: collection_tasks, contacts and payment_plans.';
COMMENT ON COLUMN m22.payment_plans.plan_id IS 'ACTIVE | BROKEN | COMPLETED';
COMMENT ON COLUMN m22.payment_plans.instalments IS 'ACTIVE | BROKEN | COMPLETED';
COMMENT ON COLUMN m22.payment_plans.approved_by IS 'ACTIVE | BROKEN | COMPLETED';
COMMENT ON COLUMN m22.payment_plans.status IS 'ACTIVE | BROKEN | COMPLETED';
CREATE INDEX ON m22.payment_plans (tenant_id, company_id);
CREATE INDEX ON m22.payment_plans (status);
ALTER TABLE m22.payment_plans ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.payment_plans USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.provisions (
  provision_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period varchar(7) NOT NULL,
  customer_id uuid NOT NULL,
  buckets jsonb NOT NULL,
  proposed numeric(16,2) NOT NULL,
  approved_by uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.provisions IS 'Bad debt. FRD M22 entity: provisions and write_offs.';
COMMENT ON COLUMN m22.provisions.provision_id IS 'Posted by M19';
COMMENT ON COLUMN m22.provisions.period IS 'Posted by M19';
COMMENT ON COLUMN m22.provisions.customer_id IS 'Posted by M19';
COMMENT ON COLUMN m22.provisions.buckets IS 'Posted by M19';
COMMENT ON COLUMN m22.provisions.proposed IS 'Posted by M19';
COMMENT ON COLUMN m22.provisions.approved_by IS 'Posted by M19';
COMMENT ON COLUMN m22.provisions.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. Posted by M19';
COMMENT ON COLUMN m22.provisions.approved_by IS 'References M19; not enforced across schemas, checked through the owner''s API or events. Posted by M19';
CREATE INDEX ON m22.provisions (tenant_id, company_id);
CREATE INDEX ON m22.provisions (customer_id);
CREATE INDEX ON m22.provisions (approved_by);
ALTER TABLE m22.provisions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.provisions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m22.write_offs (
  write_off_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  amount numeric(16,2) NOT NULL,
  reason text NOT NULL,
  legal_status text NOT NULL,
  approved_by uuid NOT NULL,
  recovered numeric(16,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m22.write_offs IS 'Bad debt. FRD M22 entity: provisions and write_offs.';
COMMENT ON COLUMN m22.write_offs.write_off_id IS 'CFO approval';
COMMENT ON COLUMN m22.write_offs.customer_id IS 'CFO approval';
COMMENT ON COLUMN m22.write_offs.amount IS 'CFO approval';
COMMENT ON COLUMN m22.write_offs.reason IS 'CFO approval';
COMMENT ON COLUMN m22.write_offs.legal_status IS 'CFO approval';
COMMENT ON COLUMN m22.write_offs.approved_by IS 'CFO approval';
COMMENT ON COLUMN m22.write_offs.recovered IS 'CFO approval';
COMMENT ON COLUMN m22.write_offs.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. CFO approval';
CREATE INDEX ON m22.write_offs (tenant_id, company_id);
CREATE INDEX ON m22.write_offs (customer_id);
ALTER TABLE m22.write_offs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m22.write_offs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M22
ALTER TABLE m22.customer_credit_profiles ADD FOREIGN KEY (group_id) REFERENCES m22.credit_groups;

CREATE TABLE m22.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m22.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m22.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m22.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m22.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M01 Air Freight (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m01;
COMMENT ON SCHEMA m01 IS 'M01 Air Freight. Only this module writes here; others use its API and events.';

CREATE TABLE m01.air_freight_jobs (
  job_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid NOT NULL,
  job_no varchar(16) NOT NULL,
  direction text NOT NULL CHECK (direction IN ('EXPORT','IMPORT','CROSS_TRADE')),
  consol_role text NOT NULL CHECK (consol_role IN ('DIRECT','HOUSE','MASTER')),
  customer_id uuid NOT NULL,
  quotation_id uuid,
  contract_id uuid,
  shipper_id uuid NOT NULL,
  consignee_id uuid NOT NULL,
  notify_id uuid,
  origin_airport varchar(3) NOT NULL,
  dest_airport varchar(3) NOT NULL,
  service_scope text NOT NULL CHECK (service_scope IN ('A2A','D2A','A2D','D2D')),
  incoterm varchar(3),
  ready_date date NOT NULL,
  commodity_en varchar(200) NOT NULL,
  commodity_ar varchar(200),
  hs_code varchar(12),
  shc_codes varchar(3)[],
  is_dg boolean NOT NULL,
  pieces integer NOT NULL,
  gross_wt_kg numeric(10,1) NOT NULL,
  volume_cm3 integer NOT NULL,
  vol_wt_kg numeric(10,1) NOT NULL,
  chargeable_wt_kg numeric(10,1) NOT NULL,
  dim_factor integer NOT NULL,
  status text NOT NULL,
  credit_gate_ref varchar(40),
  credit_hold boolean NOT NULL,
  payment_condition text NOT NULL CHECK (payment_condition IN ('CREDIT','PREPAY')),
  billing_milestone text NOT NULL,
  currency varchar(3) NOT NULL,
  fx_rate numeric(12,6) NOT NULL,
  customs_export_ref varchar(40),
  customs_import_ref varchar(40),
  etd timestamptz,
  atd timestamptz,
  eta timestamptz,
  ata timestamptz,
  delivered_at timestamptz,
  free_time_end timestamptz,
  cancel_reason varchar(300),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL,
  row_version integer NOT NULL,
  UNIQUE (tenant_id, job_no)
);
COMMENT ON TABLE m01.air_freight_jobs IS 'One row per job. FRD M01 entity: air_freight_jobs.';
COMMENT ON COLUMN m01.air_freight_jobs.job_id IS 'Key';
COMMENT ON COLUMN m01.air_freight_jobs.tenant_id IS 'Row-level isolation';
COMMENT ON COLUMN m01.air_freight_jobs.company_id IS 'Row-level isolation';
COMMENT ON COLUMN m01.air_freight_jobs.branch_id IS 'Row-level isolation';
COMMENT ON COLUMN m01.air_freight_jobs.job_no IS 'EA-AF-YYYY-NNNNN, unique per tenant, never reused';
COMMENT ON COLUMN m01.air_freight_jobs.direction IS 'EXPORT, IMPORT, CROSS_TRADE';
COMMENT ON COLUMN m01.air_freight_jobs.consol_role IS 'DIRECT, HOUSE, MASTER';
COMMENT ON COLUMN m01.air_freight_jobs.customer_id IS 'M23 customer';
COMMENT ON COLUMN m01.air_freight_jobs.quotation_id IS 'Source of rates';
COMMENT ON COLUMN m01.air_freight_jobs.contract_id IS 'Source of rates';
COMMENT ON COLUMN m01.air_freight_jobs.shipper_id IS 'Party master';
COMMENT ON COLUMN m01.air_freight_jobs.consignee_id IS 'Party master';
COMMENT ON COLUMN m01.air_freight_jobs.notify_id IS 'Party master';
COMMENT ON COLUMN m01.air_freight_jobs.origin_airport IS 'IATA location code';
COMMENT ON COLUMN m01.air_freight_jobs.dest_airport IS 'IATA location code';
COMMENT ON COLUMN m01.air_freight_jobs.service_scope IS 'A2A, D2A, A2D, D2D';
COMMENT ON COLUMN m01.air_freight_jobs.incoterm IS 'Incoterms 2020';
COMMENT ON COLUMN m01.air_freight_jobs.hs_code IS '6 to 12 digits';
COMMENT ON COLUMN m01.air_freight_jobs.shc_codes IS 'IATA special handling codes';
COMMENT ON COLUMN m01.air_freight_jobs.is_dg IS 'Set by FR-AF-051 or the operator';
COMMENT ON COLUMN m01.air_freight_jobs.pieces IS '≥ 1';
COMMENT ON COLUMN m01.air_freight_jobs.gross_wt_kg IS 'Rounded up to 0.5';
COMMENT ON COLUMN m01.air_freight_jobs.vol_wt_kg IS 'volume ÷ dim_factor, rounded up to 0.5';
COMMENT ON COLUMN m01.air_freight_jobs.chargeable_wt_kg IS 'Higher of gross and volumetric';
COMMENT ON COLUMN m01.air_freight_jobs.dim_factor IS 'Default 6000; source DEFAULT or CARRIER';
COMMENT ON COLUMN m01.air_freight_jobs.status IS 'Section 3';
COMMENT ON COLUMN m01.air_freight_jobs.credit_gate_ref IS 'From M23 or M22';
COMMENT ON COLUMN m01.air_freight_jobs.credit_hold IS 'True after a RED result until approved';
COMMENT ON COLUMN m01.air_freight_jobs.payment_condition IS 'CREDIT, PREPAY';
COMMENT ON COLUMN m01.air_freight_jobs.billing_milestone IS 'ATD or OPS_CLOSED, from the contract';
COMMENT ON COLUMN m01.air_freight_jobs.currency IS 'Locked at creation (BR-15)';
COMMENT ON COLUMN m01.air_freight_jobs.fx_rate IS 'Locked at creation (BR-15)';
COMMENT ON COLUMN m01.air_freight_jobs.customs_export_ref IS 'From M06';
COMMENT ON COLUMN m01.air_freight_jobs.customs_import_ref IS 'From M06';
COMMENT ON COLUMN m01.air_freight_jobs.etd IS 'Stored in UTC';
COMMENT ON COLUMN m01.air_freight_jobs.atd IS 'Stored in UTC';
COMMENT ON COLUMN m01.air_freight_jobs.eta IS 'Stored in UTC';
COMMENT ON COLUMN m01.air_freight_jobs.ata IS 'Stored in UTC';
COMMENT ON COLUMN m01.air_freight_jobs.delivered_at IS 'Stored in UTC';
COMMENT ON COLUMN m01.air_freight_jobs.free_time_end IS 'FR-AF-044';
COMMENT ON COLUMN m01.air_freight_jobs.cancel_reason IS 'Required when CANCELLED';
COMMENT ON COLUMN m01.air_freight_jobs.created_by IS 'Audit and optimistic locking';
COMMENT ON COLUMN m01.air_freight_jobs.created_at IS 'Audit and optimistic locking';
COMMENT ON COLUMN m01.air_freight_jobs.updated_at IS 'Audit and optimistic locking';
COMMENT ON COLUMN m01.air_freight_jobs.row_version IS 'Audit and optimistic locking';
COMMENT ON COLUMN m01.air_freight_jobs.tenant_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m01.air_freight_jobs.company_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m01.air_freight_jobs.branch_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m01.air_freight_jobs.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. M23 customer';
COMMENT ON COLUMN m01.air_freight_jobs.quotation_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. Source of rates';
COMMENT ON COLUMN m01.air_freight_jobs.contract_id IS 'References M26; not enforced across schemas, checked through the owner''s API or events. Source of rates';
CREATE INDEX ON m01.air_freight_jobs (tenant_id, company_id);
CREATE INDEX ON m01.air_freight_jobs (tenant_id);
CREATE INDEX ON m01.air_freight_jobs (company_id);
CREATE INDEX ON m01.air_freight_jobs (branch_id);
CREATE INDEX ON m01.air_freight_jobs (customer_id);
CREATE INDEX ON m01.air_freight_jobs (quotation_id);
CREATE INDEX ON m01.air_freight_jobs (contract_id);
CREATE INDEX ON m01.air_freight_jobs (status);
ALTER TABLE m01.air_freight_jobs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.air_freight_jobs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.air_cargo_lines (
  line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  kind text NOT NULL CHECK (kind IN ('BOOKED','MEASURED')),
  pieces integer NOT NULL,
  length_cm integer,
  width_cm integer,
  height_cm integer,
  volume_cm3 integer NOT NULL,
  weight_kg numeric(10,1) NOT NULL,
  stackable boolean NOT NULL,
  photo_doc_ids uuid[],
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.air_cargo_lines IS 'Booked and measured cargo lines. FRD M01 entity: air_cargo_lines.';
COMMENT ON COLUMN m01.air_cargo_lines.kind IS 'BOOKED, MEASURED';
COMMENT ON COLUMN m01.air_cargo_lines.pieces IS '≥ 1';
COMMENT ON COLUMN m01.air_cargo_lines.length_cm IS 'Whole cm; all three or none';
COMMENT ON COLUMN m01.air_cargo_lines.width_cm IS 'Whole cm; all three or none';
COMMENT ON COLUMN m01.air_cargo_lines.height_cm IS 'Whole cm; all three or none';
COMMENT ON COLUMN m01.air_cargo_lines.volume_cm3 IS 'Computed, or entered when no dimensions';
COMMENT ON COLUMN m01.air_cargo_lines.weight_kg IS '> 0, line total';
COMMENT ON COLUMN m01.air_cargo_lines.stackable IS 'Default true';
COMMENT ON COLUMN m01.air_cargo_lines.photo_doc_ids IS 'M30';
COMMENT ON COLUMN m01.air_cargo_lines.photo_doc_ids IS 'References M30; not enforced across schemas, checked through the owner''s API or events. M30';
CREATE INDEX ON m01.air_cargo_lines (tenant_id, company_id);
CREATE INDEX ON m01.air_cargo_lines (job_id);
CREATE INDEX ON m01.air_cargo_lines (photo_doc_ids);
ALTER TABLE m01.air_cargo_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.air_cargo_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.air_bookings (
  booking_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  carrier_prefix varchar(3) NOT NULL,
  booking_ref varchar(30) NOT NULL,
  status text NOT NULL CHECK (status IN ('REQUESTED','CONFIRMED','CANCELLED','SUPERSEDED')),
  latest_acceptance timestamptz,
  segments jsonb NOT NULL,
  evidence_doc_id uuid,
  superseded_by uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.air_bookings IS 'Airline bookings; superseded ones are kept. FRD M01 entity: air_bookings.';
COMMENT ON COLUMN m01.air_bookings.carrier_prefix IS 'Carrier master';
COMMENT ON COLUMN m01.air_bookings.booking_ref IS 'Airline''s reference';
COMMENT ON COLUMN m01.air_bookings.status IS 'REQUESTED, CONFIRMED, CANCELLED, SUPERSEDED';
COMMENT ON COLUMN m01.air_bookings.segments IS 'seq, flight_no, flight_date, from, to, aircraft (PAX or FRT), pieces, weight_kg, etd, eta';
COMMENT ON COLUMN m01.air_bookings.evidence_doc_id IS 'Needed when not confirmed by message';
COMMENT ON COLUMN m01.air_bookings.superseded_by IS 'Rebooking';
CREATE INDEX ON m01.air_bookings (tenant_id, company_id);
CREATE INDEX ON m01.air_bookings (job_id);
CREATE INDEX ON m01.air_bookings (status);
ALTER TABLE m01.air_bookings ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.air_bookings USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.awb_stock (
  range_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  carrier_prefix varchar(3) NOT NULL,
  first_serial integer NOT NULL,
  last_serial integer NOT NULL,
  stock_type text NOT NULL CHECK (stock_type IN ('CARRIER','NEUTRAL')),
  low_stock_threshold integer NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.awb_stock IS 'AWB ranges and every number taken from them. FRD M01 entity: awb_stock and awb_allocations.';
COMMENT ON COLUMN m01.awb_stock.first_serial IS 'first ≤ last; no overlap with other ranges of the prefix';
COMMENT ON COLUMN m01.awb_stock.last_serial IS 'first ≤ last; no overlap with other ranges of the prefix';
COMMENT ON COLUMN m01.awb_stock.stock_type IS 'CARRIER, NEUTRAL';
COMMENT ON COLUMN m01.awb_stock.low_stock_threshold IS 'Default 50';
CREATE INDEX ON m01.awb_stock (tenant_id, company_id);
ALTER TABLE m01.awb_stock ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.awb_stock USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.awb_allocations (
  awb_allocation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  awb_number varchar(11) NOT NULL,
  allocation_status text NOT NULL CHECK (allocation_status IN ('ALLOCATED','ISSUED','VOIDED')),
  allocated_by uuid NOT NULL,
  allocated_at timestamptz NOT NULL,
  job_id text NOT NULL,
  void_reason varchar(200),
  range_id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.awb_allocations IS 'AWB ranges and every number taken from them. FRD M01 entity: awb_stock and awb_allocations.';
COMMENT ON COLUMN m01.awb_allocations.awb_number IS 'Allocation key; prefix + serial + check digit';
COMMENT ON COLUMN m01.awb_allocations.allocation_status IS 'ALLOCATED, ISSUED, VOIDED';
COMMENT ON COLUMN m01.awb_allocations.void_reason IS 'Required when VOIDED';
CREATE INDEX ON m01.awb_allocations (tenant_id, company_id);
CREATE INDEX ON m01.awb_allocations (range_id);
ALTER TABLE m01.awb_allocations ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.awb_allocations USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.air_waybills (
  awb_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  awb_type text NOT NULL CHECK (awb_type IN ('MASTER','HOUSE')),
  awb_number varchar(20) NOT NULL,
  parent_awb_id uuid,
  e_awb boolean NOT NULL,
  parties jsonb NOT NULL,
  routing jsonb NOT NULL,
  wt_val_pp_cc text NOT NULL,
  other_pp_cc text NOT NULL,
  declared_value_carriage varchar(15) NOT NULL,
  declared_value_customs varchar(15) NOT NULL,
  rate_lines jsonb NOT NULL,
  other_charges jsonb,
  handling_info varchar(500),
  status text NOT NULL CHECK (status IN ('DRAFT','ISSUED','VOIDED')),
  version integer NOT NULL,
  frozen boolean NOT NULL,
  frozen_at timestamptz NOT NULL,
  message_status text NOT NULL CHECK (message_status IN ('NOT_SENT','SENT','ACCEPTED','REJECTED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.air_waybills IS 'Masters and houses, versioned. FRD M01 entity: air_waybills.';
COMMENT ON COLUMN m01.air_waybills.awb_type IS 'MASTER, HOUSE';
COMMENT ON COLUMN m01.air_waybills.awb_number IS 'Master: 11 digits (FR-AF-026); house: Early Arrive series';
COMMENT ON COLUMN m01.air_waybills.parent_awb_id IS 'Master of a house';
COMMENT ON COLUMN m01.air_waybills.e_awb IS 'Resolution 672 where the carrier accepts it';
COMMENT ON COLUMN m01.air_waybills.parties IS 'Snapshot of shipper, consignee, agent at issue';
COMMENT ON COLUMN m01.air_waybills.routing IS 'Airport and carrier per leg';
COMMENT ON COLUMN m01.air_waybills.wt_val_pp_cc IS 'PP or CC, each separately';
COMMENT ON COLUMN m01.air_waybills.other_pp_cc IS 'PP or CC, each separately';
COMMENT ON COLUMN m01.air_waybills.declared_value_carriage IS 'NVD or amount';
COMMENT ON COLUMN m01.air_waybills.declared_value_customs IS 'NCV or amount';
COMMENT ON COLUMN m01.air_waybills.rate_lines IS 'pieces, gross_wt, rate_class (M, N, Q, C, R, S, U, E), chargeable_wt, rate, total, goods';
COMMENT ON COLUMN m01.air_waybills.other_charges IS 'code, due agent or carrier, amount';
COMMENT ON COLUMN m01.air_waybills.status IS 'DRAFT, ISSUED, VOIDED';
COMMENT ON COLUMN m01.air_waybills.version IS 'Frozen is a flag set at ATD; a frozen AWB is changed only by an airline correction';
COMMENT ON COLUMN m01.air_waybills.frozen IS 'Frozen is a flag set at ATD; a frozen AWB is changed only by an airline correction';
COMMENT ON COLUMN m01.air_waybills.frozen_at IS 'Frozen is a flag set at ATD; a frozen AWB is changed only by an airline correction';
COMMENT ON COLUMN m01.air_waybills.message_status IS 'NOT_SENT, SENT, ACCEPTED, REJECTED';
CREATE INDEX ON m01.air_waybills (tenant_id, company_id);
CREATE INDEX ON m01.air_waybills (job_id);
CREATE INDEX ON m01.air_waybills (status);
ALTER TABLE m01.air_waybills ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.air_waybills USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.status_events (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid,
  awb_number varchar(11) NOT NULL,
  code varchar(3) NOT NULL,
  event_time timestamptz NOT NULL,
  airport varchar(3) NOT NULL,
  flight_no varchar(8),
  pieces integer,
  weight_kg numeric,
  source text NOT NULL CHECK (source IN ('FSU','XFSU','FEED','MANUAL')),
  raw_message_id uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.status_events IS 'Every airline status and milestone, in event-time order. FRD M01 entity: status_events.';
COMMENT ON COLUMN m01.status_events.event_id IS 'job_id empty while unmatched';
COMMENT ON COLUMN m01.status_events.job_id IS 'job_id empty while unmatched';
COMMENT ON COLUMN m01.status_events.code IS 'FSU code, e.g. BKD, RCS, MAN, DEP, ARR, RCF, NFD, AWD, DLV, DIS';
COMMENT ON COLUMN m01.status_events.event_time IS 'UTC; shown in local time of the airport';
COMMENT ON COLUMN m01.status_events.source IS 'FSU, XFSU, FEED, MANUAL';
COMMENT ON COLUMN m01.status_events.raw_message_id IS 'M35 message log';
COMMENT ON COLUMN m01.status_events.raw_message_id IS 'References M35; not enforced across schemas, checked through the owner''s API or events. M35 message log';
CREATE INDEX ON m01.status_events (tenant_id, company_id);
CREATE INDEX ON m01.status_events (job_id);
CREATE INDEX ON m01.status_events (raw_message_id);
ALTER TABLE m01.status_events ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.status_events USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.pre_alerts (
  pre_alert_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source text NOT NULL CHECK (source IN ('EMAIL','EDI','M28')),
  received_at timestamptz NOT NULL,
  mawb_number text,
  hawb_numbers text,
  match_status text NOT NULL CHECK (match_status IN ('MATCHED','SUGGESTED','UNMATCHED')),
  match_confidence numeric(5,2),
  job_id uuid,
  confirmed_by uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.pre_alerts IS 'Incoming pre-alerts. FRD M01 entity: pre_alerts.';
COMMENT ON COLUMN m01.pre_alerts.source IS 'EMAIL, EDI, M28';
COMMENT ON COLUMN m01.pre_alerts.mawb_number IS 'As read from the message';
COMMENT ON COLUMN m01.pre_alerts.hawb_numbers IS 'As read from the message';
COMMENT ON COLUMN m01.pre_alerts.match_status IS 'MATCHED, SUGGESTED, UNMATCHED';
COMMENT ON COLUMN m01.pre_alerts.match_confidence IS 'AI suggestion, 0 to 100';
COMMENT ON COLUMN m01.pre_alerts.job_id IS 'Set on confirmation';
COMMENT ON COLUMN m01.pre_alerts.confirmed_by IS 'Set on confirmation';
CREATE INDEX ON m01.pre_alerts (tenant_id, company_id);
CREATE INDEX ON m01.pre_alerts (job_id);
ALTER TABLE m01.pre_alerts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.pre_alerts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.arrival_notices (
  arrival_notice_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notice_id text NOT NULL,
  job_id text NOT NULL,
  version integer NOT NULL,
  deadline_at timestamptz NOT NULL,
  sent_at timestamptz,
  channels text[] NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.arrival_notices IS 'Import documents with their deadlines. FRD M01 entity: arrival_notices and delivery_orders.';
COMMENT ON COLUMN m01.arrival_notices.deadline_at IS 'Deadline = ATA + 2 h';
COMMENT ON COLUMN m01.arrival_notices.sent_at IS 'Deadline = ATA + 2 h';
COMMENT ON COLUMN m01.arrival_notices.channels IS 'EMAIL, PORTAL';
CREATE INDEX ON m01.arrival_notices (tenant_id, company_id);
ALTER TABLE m01.arrival_notices ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.arrival_notices USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.delivery_orders (
  delivery_order_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  do_number varchar(20) NOT NULL,
  valid_until date NOT NULL,
  collecting_party varchar(120) NOT NULL,
  release_ref varchar(40) NOT NULL,
  payment_check text NOT NULL CHECK (payment_check IN ('CREDIT_OK','PREPAID','COLLECT_PAID')),
  do_status text NOT NULL CHECK (do_status IN ('ISSUED','USED','EXPIRED','CANCELLED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.delivery_orders IS 'Import documents with their deadlines. FRD M01 entity: arrival_notices and delivery_orders.';
COMMENT ON COLUMN m01.delivery_orders.do_number IS 'EA-DO-YYYY-NNNNN';
COMMENT ON COLUMN m01.delivery_orders.valid_until IS 'Default issue date + 3 days';
COMMENT ON COLUMN m01.delivery_orders.collecting_party IS 'Checked against ID at release';
COMMENT ON COLUMN m01.delivery_orders.release_ref IS 'M06';
COMMENT ON COLUMN m01.delivery_orders.payment_check IS 'CREDIT_OK, PREPAID, COLLECT_PAID';
COMMENT ON COLUMN m01.delivery_orders.do_status IS 'ISSUED, USED, EXPIRED, CANCELLED';
CREATE INDEX ON m01.delivery_orders (tenant_id, company_id);
ALTER TABLE m01.delivery_orders ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.delivery_orders USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.free_time_terms (
  term_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  airport text NOT NULL,
  terminal_operator text NOT NULL,
  cargo_type text NOT NULL CHECK (cargo_type IN ('GENERAL','DG','PERISHABLE','VALUABLE')),
  starts_at text NOT NULL,
  free_hours integer NOT NULL,
  rate_per_kg_day numeric(10,2) NOT NULL,
  min_per_day numeric(10,2) NOT NULL,
  weight_basis text NOT NULL,
  source_doc_id text NOT NULL,
  verified_by uuid NOT NULL,
  verified_on text NOT NULL,
  valid_from date NOT NULL,
  valid_to date,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.free_time_terms IS 'Verified storage terms by airport and terminal. FRD M01 entity: free_time_terms.';
COMMENT ON COLUMN m01.free_time_terms.cargo_type IS 'GENERAL, DG, PERISHABLE, VALUABLE';
COMMENT ON COLUMN m01.free_time_terms.starts_at IS 'ATA or NFD';
COMMENT ON COLUMN m01.free_time_terms.weight_basis IS 'GROSS or CHARGEABLE';
COMMENT ON COLUMN m01.free_time_terms.source_doc_id IS 'No automatic charge without them';
COMMENT ON COLUMN m01.free_time_terms.verified_by IS 'No automatic charge without them';
COMMENT ON COLUMN m01.free_time_terms.verified_on IS 'No automatic charge without them';
CREATE INDEX ON m01.free_time_terms (tenant_id, company_id);
ALTER TABLE m01.free_time_terms ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.free_time_terms USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.dg_declarations (
  dg_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  un_number varchar(6) NOT NULL,
  proper_shipping_name varchar(200) NOT NULL,
  class_division varchar(4) NOT NULL,
  subsidiary_risk varchar(4),
  packing_group text CHECK (packing_group IN ('I','II','III')),
  packing_instruction varchar(4) NOT NULL,
  qty_per_package numeric NOT NULL,
  unit text NOT NULL,
  packages integer NOT NULL,
  pax_allowed boolean NOT NULL,
  shipper_decl_doc_id uuid NOT NULL,
  entered_by uuid NOT NULL,
  checked_by uuid,
  check_result text,
  checked_at timestamptz,
  checker_training_valid_to date,
  airline_acceptance text NOT NULL CHECK (airline_acceptance IN ('PENDING','ACCEPTED','REJECTED')),
  notoc_ref varchar(30),
  dgr_edition varchar(4) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.dg_declarations IS 'Dangerous goods lines, check and airline decision. FRD M01 entity: dg_declarations.';
COMMENT ON COLUMN m01.dg_declarations.un_number IS 'UN + 4 digits';
COMMENT ON COLUMN m01.dg_declarations.proper_shipping_name IS 'From the DG master';
COMMENT ON COLUMN m01.dg_declarations.packing_group IS 'I, II, III';
COMMENT ON COLUMN m01.dg_declarations.pax_allowed IS 'Computed from the DG master';
COMMENT ON COLUMN m01.dg_declarations.shipper_decl_doc_id IS 'Signed declaration';
COMMENT ON COLUMN m01.dg_declarations.entered_by IS 'Must differ';
COMMENT ON COLUMN m01.dg_declarations.checked_by IS 'Must differ';
COMMENT ON COLUMN m01.dg_declarations.check_result IS 'PASS or FAIL';
COMMENT ON COLUMN m01.dg_declarations.checked_at IS 'PASS or FAIL';
COMMENT ON COLUMN m01.dg_declarations.checker_training_valid_to IS 'Must be on or after checked_at';
COMMENT ON COLUMN m01.dg_declarations.airline_acceptance IS 'PENDING, ACCEPTED, REJECTED';
COMMENT ON COLUMN m01.dg_declarations.notoc_ref IS 'As given by the airline';
COMMENT ON COLUMN m01.dg_declarations.dgr_edition IS 'Edition in force on the flight date';
CREATE INDEX ON m01.dg_declarations (tenant_id, company_id);
CREATE INDEX ON m01.dg_declarations (job_id);
ALTER TABLE m01.dg_declarations ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.dg_declarations USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.ulds (
  uld_id varchar(10) PRIMARY KEY,
  tare_kg numeric(8,1) NOT NULL,
  max_gross_kg numeric(8,1) NOT NULL,
  custody_holder text NOT NULL,
  custody_since text NOT NULL,
  free_days integer NOT NULL,
  return_receipt_doc_id uuid,
  seal_no varchar(20),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.ulds IS 'ULDs in Early Arrive custody. FRD M01 entity: ulds.';
COMMENT ON COLUMN m01.ulds.uld_id IS 'Type, serial and owner code, e.g. PMC12345XX';
COMMENT ON COLUMN m01.ulds.tare_kg IS 'From the airline';
COMMENT ON COLUMN m01.ulds.max_gross_kg IS 'From the airline';
COMMENT ON COLUMN m01.ulds.free_days IS 'From the airline';
COMMENT ON COLUMN m01.ulds.return_receipt_doc_id IS 'Needed to mark returned';
CREATE INDEX ON m01.ulds (tenant_id, company_id);
ALTER TABLE m01.ulds ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.ulds USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m01.job_cost_lines (
  job_cost_line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  line_id uuid NOT NULL,
  job_id uuid NOT NULL,
  charge_code varchar(10) NOT NULL,
  supplier_id uuid,
  currency varchar(3) NOT NULL,
  fx_rate numeric(12,6) NOT NULL,
  estimate_amt numeric(14,2),
  actual_amt numeric(14,2),
  sell_amt numeric(14,2),
  pp_cc text NOT NULL,
  bill_to_id uuid NOT NULL,
  source_ref varchar(60) NOT NULL,
  variance_pct numeric(7,2),
  review_task_id uuid,
  line_status text NOT NULL CHECK (line_status IN ('ESTIMATE','ACTUAL','MATCHED','ADJUSTED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m01.job_cost_lines IS 'Estimate, actual and sell per charge. FRD M01 entity: job_cost_lines.';
COMMENT ON COLUMN m01.job_cost_lines.charge_code IS 'M24 charge code';
COMMENT ON COLUMN m01.job_cost_lines.supplier_id IS 'M25';
COMMENT ON COLUMN m01.job_cost_lines.pp_cc IS 'Prepaid or collect, and who pays';
COMMENT ON COLUMN m01.job_cost_lines.bill_to_id IS 'Prepaid or collect, and who pays';
COMMENT ON COLUMN m01.job_cost_lines.source_ref IS 'Rate id, supplier invoice (M25/M19) or CASS billing reference';
COMMENT ON COLUMN m01.job_cost_lines.variance_pct IS '(actual − estimate) ÷ estimate × 100';
COMMENT ON COLUMN m01.job_cost_lines.review_task_id IS 'M31';
COMMENT ON COLUMN m01.job_cost_lines.line_status IS 'ESTIMATE, ACTUAL, MATCHED, ADJUSTED';
COMMENT ON COLUMN m01.job_cost_lines.supplier_id IS 'References M25; not enforced across schemas, checked through the owner''s API or events. M25';
COMMENT ON COLUMN m01.job_cost_lines.review_task_id IS 'References M31; not enforced across schemas, checked through the owner''s API or events. M31';
CREATE INDEX ON m01.job_cost_lines (tenant_id, company_id);
CREATE INDEX ON m01.job_cost_lines (line_id);
CREATE INDEX ON m01.job_cost_lines (job_id);
CREATE INDEX ON m01.job_cost_lines (supplier_id);
CREATE INDEX ON m01.job_cost_lines (review_task_id);
ALTER TABLE m01.job_cost_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m01.job_cost_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M01
ALTER TABLE m01.air_cargo_lines ADD FOREIGN KEY (job_id) REFERENCES m01.air_freight_jobs;
ALTER TABLE m01.air_bookings ADD FOREIGN KEY (job_id) REFERENCES m01.air_freight_jobs;
ALTER TABLE m01.awb_allocations ADD FOREIGN KEY (range_id) REFERENCES m01.awb_stock;
ALTER TABLE m01.air_waybills ADD FOREIGN KEY (job_id) REFERENCES m01.air_freight_jobs;
ALTER TABLE m01.status_events ADD FOREIGN KEY (job_id) REFERENCES m01.air_freight_jobs;
ALTER TABLE m01.pre_alerts ADD FOREIGN KEY (job_id) REFERENCES m01.air_freight_jobs;
ALTER TABLE m01.dg_declarations ADD FOREIGN KEY (job_id) REFERENCES m01.air_freight_jobs;
ALTER TABLE m01.job_cost_lines ADD FOREIGN KEY (line_id) REFERENCES m01.air_cargo_lines;
ALTER TABLE m01.job_cost_lines ADD FOREIGN KEY (job_id) REFERENCES m01.air_freight_jobs;

CREATE TABLE m01.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m01.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m01.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m01.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m01.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M02 Ocean Freight (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m02;
COMMENT ON SCHEMA m02 IS 'M02 Ocean Freight. Only this module writes here; others use its API and events.';

CREATE TABLE m02.ocean_freight_jobs (
  job_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid NOT NULL,
  job_no varchar(16) NOT NULL,
  service_type text NOT NULL,
  direction text NOT NULL CHECK (direction IN ('EXPORT','IMPORT','CROSS_TRADE')),
  customer_id uuid NOT NULL,
  quotation_id uuid,
  contract_id uuid,
  shipper_id uuid NOT NULL,
  consignee_id uuid NOT NULL,
  notify_id uuid,
  por varchar(5) NOT NULL,
  pol varchar(5) NOT NULL,
  pod varchar(5) NOT NULL,
  fpd varchar(5) NOT NULL,
  incoterm varchar(3),
  commodity_en varchar(255) NOT NULL,
  commodity_ar varchar(255),
  hs_codes varchar(12)[],
  is_dg boolean NOT NULL,
  is_reefer boolean NOT NULL,
  status text NOT NULL,
  credit_gate_ref varchar(40),
  credit_hold boolean NOT NULL,
  payment_condition text NOT NULL CHECK (payment_condition IN ('CREDIT','PREPAY')),
  billing_milestone text NOT NULL,
  currency varchar(3) NOT NULL,
  fx_rate numeric(12,6) NOT NULL,
  nafeza_acid varchar(30),
  importer_tax_no varchar(30),
  exporter_id varchar(30),
  customs_export_ref varchar(40),
  customs_import_ref varchar(40),
  etd timestamptz,
  atd timestamptz,
  eta timestamptz,
  ata timestamptz,
  cancel_reason varchar(300),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL,
  updated_at timestamptz NOT NULL,
  row_version integer NOT NULL
);
COMMENT ON TABLE m02.ocean_freight_jobs IS 'One row per job. FRD M02 entity: ocean_freight_jobs.';
COMMENT ON COLUMN m02.ocean_freight_jobs.job_id IS 'Key';
COMMENT ON COLUMN m02.ocean_freight_jobs.tenant_id IS 'Row-level isolation';
COMMENT ON COLUMN m02.ocean_freight_jobs.company_id IS 'Row-level isolation';
COMMENT ON COLUMN m02.ocean_freight_jobs.branch_id IS 'Row-level isolation';
COMMENT ON COLUMN m02.ocean_freight_jobs.job_no IS 'EA-OF-YYYY-NNNNN, never reused';
COMMENT ON COLUMN m02.ocean_freight_jobs.service_type IS 'FCL, LCL, RORO, BREAKBULK, OOG; reefer and DG are flags';
COMMENT ON COLUMN m02.ocean_freight_jobs.direction IS 'EXPORT, IMPORT, CROSS_TRADE';
COMMENT ON COLUMN m02.ocean_freight_jobs.customer_id IS 'M23';
COMMENT ON COLUMN m02.ocean_freight_jobs.por IS 'UN/LOCODE';
COMMENT ON COLUMN m02.ocean_freight_jobs.pol IS 'UN/LOCODE';
COMMENT ON COLUMN m02.ocean_freight_jobs.pod IS 'UN/LOCODE';
COMMENT ON COLUMN m02.ocean_freight_jobs.fpd IS 'UN/LOCODE';
COMMENT ON COLUMN m02.ocean_freight_jobs.incoterm IS 'Incoterms 2020';
COMMENT ON COLUMN m02.ocean_freight_jobs.status IS 'Section 3';
COMMENT ON COLUMN m02.ocean_freight_jobs.payment_condition IS 'CREDIT, PREPAY';
COMMENT ON COLUMN m02.ocean_freight_jobs.billing_milestone IS 'ATD or OPS_CLOSED';
COMMENT ON COLUMN m02.ocean_freight_jobs.currency IS 'Locked at creation';
COMMENT ON COLUMN m02.ocean_freight_jobs.fx_rate IS 'Locked at creation';
COMMENT ON COLUMN m02.ocean_freight_jobs.nafeza_acid IS 'From the importer; length to confirm';
COMMENT ON COLUMN m02.ocean_freight_jobs.customs_export_ref IS 'M06';
COMMENT ON COLUMN m02.ocean_freight_jobs.customs_import_ref IS 'M06';
COMMENT ON COLUMN m02.ocean_freight_jobs.etd IS 'UTC';
COMMENT ON COLUMN m02.ocean_freight_jobs.atd IS 'UTC';
COMMENT ON COLUMN m02.ocean_freight_jobs.eta IS 'UTC';
COMMENT ON COLUMN m02.ocean_freight_jobs.ata IS 'UTC';
COMMENT ON COLUMN m02.ocean_freight_jobs.created_by IS 'Audit';
COMMENT ON COLUMN m02.ocean_freight_jobs.created_at IS 'Audit';
COMMENT ON COLUMN m02.ocean_freight_jobs.updated_at IS 'Audit';
COMMENT ON COLUMN m02.ocean_freight_jobs.row_version IS 'Audit';
COMMENT ON COLUMN m02.ocean_freight_jobs.tenant_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m02.ocean_freight_jobs.company_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m02.ocean_freight_jobs.branch_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m02.ocean_freight_jobs.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. M23';
COMMENT ON COLUMN m02.ocean_freight_jobs.quotation_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events.';
COMMENT ON COLUMN m02.ocean_freight_jobs.contract_id IS 'References M26; not enforced across schemas, checked through the owner''s API or events.';
CREATE INDEX ON m02.ocean_freight_jobs (tenant_id, company_id);
CREATE INDEX ON m02.ocean_freight_jobs (tenant_id);
CREATE INDEX ON m02.ocean_freight_jobs (company_id);
CREATE INDEX ON m02.ocean_freight_jobs (branch_id);
CREATE INDEX ON m02.ocean_freight_jobs (customer_id);
CREATE INDEX ON m02.ocean_freight_jobs (quotation_id);
CREATE INDEX ON m02.ocean_freight_jobs (contract_id);
CREATE INDEX ON m02.ocean_freight_jobs (status);
ALTER TABLE m02.ocean_freight_jobs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.ocean_freight_jobs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.ocean_bookings (
  booking_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  carrier_id uuid NOT NULL,
  booking_ref varchar(30) NOT NULL,
  vessel text NOT NULL,
  voyage text NOT NULL,
  service text NOT NULL,
  imo_number varchar(7),
  transship_ports varchar(5)[],
  equipment jsonb NOT NULL,
  si_cutoff timestamptz NOT NULL,
  vgm_cutoff timestamptz NOT NULL,
  cy_cutoff timestamptz NOT NULL,
  allocation_cbm numeric,
  allocation_kg numeric,
  status text NOT NULL CHECK (status IN ('REQUESTED','CONFIRMED','CANCELLED','SUPERSEDED')),
  superseded_by uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.ocean_bookings IS 'Carrier bookings; superseded ones are kept. FRD M02 entity: ocean_bookings.';
COMMENT ON COLUMN m02.ocean_bookings.imo_number IS 'Vessel IMO number';
COMMENT ON COLUMN m02.ocean_bookings.equipment IS 'size-type code and count';
COMMENT ON COLUMN m02.ocean_bookings.status IS 'REQUESTED, CONFIRMED, CANCELLED, SUPERSEDED';
COMMENT ON COLUMN m02.ocean_bookings.carrier_id IS 'References M25; not enforced across schemas, checked through the owner''s API or events.';
CREATE INDEX ON m02.ocean_bookings (tenant_id, company_id);
CREATE INDEX ON m02.ocean_bookings (job_id);
CREATE INDEX ON m02.ocean_bookings (carrier_id);
CREATE INDEX ON m02.ocean_bookings (status);
ALTER TABLE m02.ocean_bookings ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.ocean_bookings USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.job_containers (
  container_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  booking_id uuid NOT NULL,
  container_number varchar(11) NOT NULL,
  size_type varchar(4) NOT NULL,
  seal_numbers varchar(20)[] NOT NULL,
  tare_kg numeric(10,1) NOT NULL,
  max_gross_kg numeric(10,1) NOT NULL,
  vgm_kg numeric(10,1),
  vgm_method text CHECK (vgm_method IN ('METHOD_1','METHOD_2')),
  vgm_signatory varchar(120),
  vgm_doc_id uuid,
  load_status text NOT NULL CHECK (load_status IN ('OK','NOT_LOADABLE','OVERWEIGHT','ROLLED')),
  setpoint_c numeric,
  humidity_pct numeric,
  vent_cbm_h numeric,
  delivered_at timestamptz,
  empty_return_at timestamptz,
  eir_doc_id uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.job_containers IS 'Containers on a job. FRD M02 entity: job_containers.';
COMMENT ON COLUMN m02.job_containers.container_number IS 'ISO 6346 with check digit';
COMMENT ON COLUMN m02.job_containers.size_type IS 'ISO 6346 code, e.g. 45G1';
COMMENT ON COLUMN m02.job_containers.seal_numbers IS 'With change history';
COMMENT ON COLUMN m02.job_containers.tare_kg IS 'CSC plate or carrier';
COMMENT ON COLUMN m02.job_containers.max_gross_kg IS 'CSC plate or carrier';
COMMENT ON COLUMN m02.job_containers.vgm_method IS 'METHOD_1, METHOD_2';
COMMENT ON COLUMN m02.job_containers.vgm_doc_id IS 'Weighing certificate';
COMMENT ON COLUMN m02.job_containers.load_status IS 'OK, NOT_LOADABLE, OVERWEIGHT, ROLLED';
COMMENT ON COLUMN m02.job_containers.eir_doc_id IS 'Depot receipt';
CREATE INDEX ON m02.job_containers (tenant_id, company_id);
CREATE INDEX ON m02.job_containers (job_id);
CREATE INDEX ON m02.job_containers (booking_id);
ALTER TABLE m02.job_containers ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.job_containers USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.container_events (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  container_id uuid NOT NULL,
  code text NOT NULL CHECK (code IN ('EMPTY_RELEASED','GATED_IN','LOADED','TRANSSHIPPED','DISCHARGED','GATED_OUT','EMPTY_RETURNED')),
  event_time timestamptz NOT NULL,
  locode text NOT NULL,
  facility text NOT NULL,
  vessel text,
  voyage text,
  source text NOT NULL CHECK (source IN ('CARRIER_API','IFTSTA','TERMINAL','M29','MANUAL')),
  status text NOT NULL CHECK (status IN ('APPLIED','HELD')),
  raw_message_id uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.container_events IS 'Every container event in time order. FRD M02 entity: container_events.';
COMMENT ON COLUMN m02.container_events.code IS 'EMPTY_RELEASED, GATED_IN, LOADED, TRANSSHIPPED, DISCHARGED, GATED_OUT, EMPTY_RETURNED';
COMMENT ON COLUMN m02.container_events.event_time IS 'UTC';
COMMENT ON COLUMN m02.container_events.source IS 'CARRIER_API, IFTSTA, TERMINAL, M29, MANUAL';
COMMENT ON COLUMN m02.container_events.status IS 'APPLIED, HELD';
COMMENT ON COLUMN m02.container_events.raw_message_id IS 'M35';
COMMENT ON COLUMN m02.container_events.raw_message_id IS 'References M35; not enforced across schemas, checked through the owner''s API or events. M35';
CREATE INDEX ON m02.container_events (tenant_id, company_id);
CREATE INDEX ON m02.container_events (container_id);
CREATE INDEX ON m02.container_events (raw_message_id);
CREATE INDEX ON m02.container_events (status);
ALTER TABLE m02.container_events ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.container_events USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.bills_of_lading (
  bl_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  bl_type text NOT NULL CHECK (bl_type IN ('MASTER','HOUSE')),
  bl_number varchar(20) NOT NULL,
  parent_bl_id uuid,
  bl_form text NOT NULL CHECK (bl_form IN ('ORIGINAL','SEAWAY')),
  release_method text NOT NULL CHECK (release_method IN ('SURRENDER_AT_DEST','TELEX','SEAWAY')),
  originals_count integer,
  freight_terms text NOT NULL CHECK (freight_terms IN ('PREPAID','COLLECT')),
  version integer NOT NULL,
  approved_by uuid NOT NULL,
  approved_at timestamptz NOT NULL,
  on_board_date date,
  status text NOT NULL CHECK (status IN ('DRAFT','APPROVED','ISSUED','AMENDED','RELEASED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.bills_of_lading IS 'MBLs and HBLs, versions and originals. FRD M02 entity: bills_of_lading and bl_originals.';
COMMENT ON COLUMN m02.bills_of_lading.bl_type IS 'MASTER, HOUSE';
COMMENT ON COLUMN m02.bills_of_lading.bl_number IS 'Carrier''s or Early Arrive''s series';
COMMENT ON COLUMN m02.bills_of_lading.bl_form IS 'ORIGINAL, SEAWAY';
COMMENT ON COLUMN m02.bills_of_lading.release_method IS 'SURRENDER_AT_DEST, TELEX, SEAWAY';
COMMENT ON COLUMN m02.bills_of_lading.originals_count IS 'Usually 3';
COMMENT ON COLUMN m02.bills_of_lading.freight_terms IS 'PREPAID, COLLECT';
COMMENT ON COLUMN m02.bills_of_lading.on_board_date IS 'From the load event';
COMMENT ON COLUMN m02.bills_of_lading.status IS 'DRAFT, APPROVED, ISSUED, AMENDED, RELEASED';
CREATE INDEX ON m02.bills_of_lading (tenant_id, company_id);
CREATE INDEX ON m02.bills_of_lading (job_id);
CREATE INDEX ON m02.bills_of_lading (status);
ALTER TABLE m02.bills_of_lading ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.bills_of_lading USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.bl_originals (
  bl_original_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  original_no text,
  holder text,
  courier_ref text,
  surrendered_at timestamptz,
  surrendered_where text,
  bl_id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.bl_originals IS 'MBLs and HBLs, versions and originals. FRD M02 entity: bills_of_lading and bl_originals.';
COMMENT ON COLUMN m02.bl_originals.surrendered_at IS 'ORIGIN or DESTINATION; cannot be undone';
COMMENT ON COLUMN m02.bl_originals.surrendered_where IS 'ORIGIN or DESTINATION; cannot be undone';
CREATE INDEX ON m02.bl_originals (tenant_id, company_id);
CREATE INDEX ON m02.bl_originals (bl_id);
ALTER TABLE m02.bl_originals ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.bl_originals USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.shipping_instructions (
  si_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  booking_id uuid NOT NULL,
  submitted_by uuid NOT NULL,
  submitted_at timestamptz NOT NULL,
  late boolean NOT NULL,
  carrier_ack text NOT NULL CHECK (carrier_ack IN ('PENDING','ACCEPTED','REJECTED')),
  payload jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.shipping_instructions IS 'The shipper''s SI per booking. FRD M02 entity: shipping_instructions.';
COMMENT ON COLUMN m02.shipping_instructions.late IS 'After the SI cut-off';
COMMENT ON COLUMN m02.shipping_instructions.carrier_ack IS 'PENDING, ACCEPTED, REJECTED';
COMMENT ON COLUMN m02.shipping_instructions.payload IS 'Snapshot as sent';
CREATE INDEX ON m02.shipping_instructions (tenant_id, company_id);
CREATE INDEX ON m02.shipping_instructions (job_id);
CREATE INDEX ON m02.shipping_instructions (booking_id);
ALTER TABLE m02.shipping_instructions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.shipping_instructions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.free_time_terms (
  term_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  party text NOT NULL CHECK (party IN ('CARRIER','CUSTOMER','TERMINAL')),
  carrier_id uuid,
  customer_id uuid,
  locode text NOT NULL,
  equipment text NOT NULL,
  cargo_type text NOT NULL,
  clock text NOT NULL CHECK (clock IN ('DEM_IMPORT','DET_IMPORT','DET_EXPORT','DEM_EXPORT','COMBINED','STORAGE')),
  free_days integer NOT NULL,
  day_basis text NOT NULL CHECK (day_basis IN ('CALENDAR','WORKING')),
  start_rule text NOT NULL,
  slabs jsonb NOT NULL,
  source_doc_id text NOT NULL,
  verified_by uuid NOT NULL,
  verified_on text NOT NULL,
  valid_from date NOT NULL,
  valid_to date,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.free_time_terms IS 'Verified D&D and storage terms. FRD M02 entity: free_time_terms.';
COMMENT ON COLUMN m02.free_time_terms.party IS 'CARRIER, CUSTOMER, TERMINAL';
COMMENT ON COLUMN m02.free_time_terms.clock IS 'DEM_IMPORT, DET_IMPORT, DET_EXPORT, DEM_EXPORT, COMBINED, STORAGE';
COMMENT ON COLUMN m02.free_time_terms.day_basis IS 'CALENDAR, WORKING';
COMMENT ON COLUMN m02.free_time_terms.start_rule IS 'SAME_DAY or NEXT_DAY';
COMMENT ON COLUMN m02.free_time_terms.slabs IS 'from_day, to_day, rate, currency';
COMMENT ON COLUMN m02.free_time_terms.source_doc_id IS 'No automatic accrual without them';
COMMENT ON COLUMN m02.free_time_terms.verified_by IS 'No automatic accrual without them';
COMMENT ON COLUMN m02.free_time_terms.verified_on IS 'No automatic accrual without them';
COMMENT ON COLUMN m02.free_time_terms.carrier_id IS 'References M25; not enforced across schemas, checked through the owner''s API or events.';
COMMENT ON COLUMN m02.free_time_terms.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events.';
CREATE INDEX ON m02.free_time_terms (tenant_id, company_id);
CREATE INDEX ON m02.free_time_terms (carrier_id);
CREATE INDEX ON m02.free_time_terms (customer_id);
ALTER TABLE m02.free_time_terms ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.free_time_terms USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.dd_accruals (
  accrual_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  container_id uuid NOT NULL,
  term_id uuid NOT NULL,
  clock text NOT NULL,
  started_at timestamptz NOT NULL,
  free_until timestamptz NOT NULL,
  stopped_at timestamptz,
  chargeable_days integer NOT NULL,
  accrued_amt numeric(14,2) NOT NULL,
  currency varchar(3) NOT NULL,
  alerts_sent text[],
  responsibility text NOT NULL CHECK (responsibility IN ('CUSTOMER','CARRIER','EARLY_ARRIVE')),
  waived_amt numeric,
  waiver_type text,
  carrier_amt numeric,
  review_task_id uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.dd_accruals IS 'Running D&D per container and clock. FRD M02 entity: dd_accruals.';
COMMENT ON COLUMN m02.dd_accruals.clock IS 'As in free_time_terms';
COMMENT ON COLUMN m02.dd_accruals.alerts_sent IS 'T72, T24, T0';
COMMENT ON COLUMN m02.dd_accruals.responsibility IS 'CUSTOMER, CARRIER, EARLY_ARRIVE';
COMMENT ON COLUMN m02.dd_accruals.waived_amt IS 'CARRIER or COMMERCIAL';
COMMENT ON COLUMN m02.dd_accruals.waiver_type IS 'CARRIER or COMMERCIAL';
COMMENT ON COLUMN m02.dd_accruals.carrier_amt IS 'From the carrier''s invoice';
COMMENT ON COLUMN m02.dd_accruals.review_task_id IS 'From the carrier''s invoice';
CREATE INDEX ON m02.dd_accruals (tenant_id, company_id);
CREATE INDEX ON m02.dd_accruals (container_id);
CREATE INDEX ON m02.dd_accruals (term_id);
ALTER TABLE m02.dd_accruals ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.dd_accruals USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.dg_declarations (
  dg_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  container_id uuid NOT NULL,
  un_number varchar(6) NOT NULL,
  proper_shipping_name varchar(200) NOT NULL,
  class text NOT NULL,
  subsidiary_risk text,
  packing_group text,
  marine_pollutant boolean NOT NULL,
  limited_qty boolean NOT NULL,
  ems varchar(10) NOT NULL,
  qty numeric NOT NULL,
  unit text NOT NULL,
  packages integer NOT NULL,
  dgd_doc_id uuid NOT NULL,
  cpc_doc_id uuid NOT NULL,
  entered_by uuid NOT NULL,
  checked_by uuid,
  checker_training_valid_to date,
  carrier_acceptance text NOT NULL CHECK (carrier_acceptance IN ('PENDING','ACCEPTED','REJECTED')),
  carrier_ref text NOT NULL,
  class1_approval_doc_id uuid,
  imdg_amendment varchar(6) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.dg_declarations IS 'IMDG lines, documents, check and carrier decision. FRD M02 entity: dg_declarations.';
COMMENT ON COLUMN m02.dg_declarations.dgd_doc_id IS 'Declaration and packing certificate';
COMMENT ON COLUMN m02.dg_declarations.cpc_doc_id IS 'Declaration and packing certificate';
COMMENT ON COLUMN m02.dg_declarations.entered_by IS 'Must differ';
COMMENT ON COLUMN m02.dg_declarations.checked_by IS 'Must differ';
COMMENT ON COLUMN m02.dg_declarations.carrier_acceptance IS 'PENDING, ACCEPTED, REJECTED';
COMMENT ON COLUMN m02.dg_declarations.carrier_ref IS 'PENDING, ACCEPTED, REJECTED';
COMMENT ON COLUMN m02.dg_declarations.imdg_amendment IS 'e.g. 42-24';
CREATE INDEX ON m02.dg_declarations (tenant_id, company_id);
CREATE INDEX ON m02.dg_declarations (job_id);
CREATE INDEX ON m02.dg_declarations (container_id);
ALTER TABLE m02.dg_declarations ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.dg_declarations USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.arrival_notices (
  arrival_notice_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notice_id text NOT NULL,
  job_id text NOT NULL,
  version integer NOT NULL,
  deadline_at timestamptz NOT NULL,
  sent_at timestamptz,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.arrival_notices IS 'Import documents. FRD M02 entity: arrival_notices and delivery_orders.';
COMMENT ON COLUMN m02.arrival_notices.deadline_at IS 'Deadline = ATA + 4 h';
COMMENT ON COLUMN m02.arrival_notices.sent_at IS 'Deadline = ATA + 4 h';
CREATE INDEX ON m02.arrival_notices (tenant_id, company_id);
ALTER TABLE m02.arrival_notices ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.arrival_notices USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.delivery_orders (
  delivery_order_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  do_number varchar(20) NOT NULL,
  valid_until date NOT NULL,
  collecting_party varchar(120) NOT NULL,
  containers uuid[] NOT NULL,
  release_ref text NOT NULL,
  freight_release text NOT NULL,
  payment_check text NOT NULL CHECK (payment_check IN ('CREDIT_OK','PREPAID','COLLECT_PAID')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.delivery_orders IS 'Import documents. FRD M02 entity: arrival_notices and delivery_orders.';
COMMENT ON COLUMN m02.delivery_orders.do_number IS 'EA-DO-YYYY-NNNNN';
COMMENT ON COLUMN m02.delivery_orders.valid_until IS 'Issue date + 3 days (proposed)';
COMMENT ON COLUMN m02.delivery_orders.payment_check IS 'CREDIT_OK, PREPAID, COLLECT_PAID';
CREATE INDEX ON m02.delivery_orders (tenant_id, company_id);
ALTER TABLE m02.delivery_orders ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.delivery_orders USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.pre_alerts (
  pre_alert_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source text NOT NULL CHECK (source IN ('EMAIL','EDI','M28')),
  received_at timestamptz NOT NULL,
  mbl text,
  hbls text,
  containers text,
  vessel text,
  match_status text NOT NULL CHECK (match_status IN ('MATCHED','SUGGESTED','UNMATCHED')),
  match_confidence numeric(5,2),
  job_id uuid,
  confirmed_by uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.pre_alerts IS 'Incoming pre-alerts. FRD M02 entity: pre_alerts.';
COMMENT ON COLUMN m02.pre_alerts.source IS 'EMAIL, EDI, M28';
COMMENT ON COLUMN m02.pre_alerts.mbl IS 'As read';
COMMENT ON COLUMN m02.pre_alerts.hbls IS 'As read';
COMMENT ON COLUMN m02.pre_alerts.containers IS 'As read';
COMMENT ON COLUMN m02.pre_alerts.vessel IS 'As read';
COMMENT ON COLUMN m02.pre_alerts.match_status IS 'MATCHED, SUGGESTED, UNMATCHED';
COMMENT ON COLUMN m02.pre_alerts.match_confidence IS 'MATCHED, SUGGESTED, UNMATCHED';
CREATE INDEX ON m02.pre_alerts (tenant_id, company_id);
CREATE INDEX ON m02.pre_alerts (job_id);
ALTER TABLE m02.pre_alerts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.pre_alerts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m02.job_cost_lines (
  line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  charge_code varchar(10) NOT NULL,
  basis text NOT NULL CHECK (basis IN ('PER_CONTAINER','PER_BL','PER_RT','PER_SHIPMENT','PER_DAY')),
  quantity numeric(10,3) NOT NULL,
  supplier_id uuid,
  currency varchar(3) NOT NULL,
  fx_rate numeric(12,6) NOT NULL,
  estimate_amt numeric(14,2),
  actual_amt numeric(14,2),
  sell_amt numeric(14,2),
  freight_terms text NOT NULL,
  bill_to_id uuid NOT NULL,
  source_ref varchar(60) NOT NULL,
  variance_pct numeric(7,2),
  review_task_id uuid,
  line_status text NOT NULL CHECK (line_status IN ('ESTIMATE','ACTUAL','MATCHED','ADJUSTED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m02.job_cost_lines IS 'Estimate, actual and sell per charge. FRD M02 entity: job_cost_lines.';
COMMENT ON COLUMN m02.job_cost_lines.charge_code IS 'M24';
COMMENT ON COLUMN m02.job_cost_lines.basis IS 'PER_CONTAINER, PER_BL, PER_RT, PER_SHIPMENT, PER_DAY';
COMMENT ON COLUMN m02.job_cost_lines.supplier_id IS 'M25';
COMMENT ON COLUMN m02.job_cost_lines.source_ref IS 'Rate or invoice reference';
COMMENT ON COLUMN m02.job_cost_lines.line_status IS 'ESTIMATE, ACTUAL, MATCHED, ADJUSTED';
COMMENT ON COLUMN m02.job_cost_lines.supplier_id IS 'References M25; not enforced across schemas, checked through the owner''s API or events. M25';
CREATE INDEX ON m02.job_cost_lines (tenant_id, company_id);
CREATE INDEX ON m02.job_cost_lines (job_id);
CREATE INDEX ON m02.job_cost_lines (supplier_id);
ALTER TABLE m02.job_cost_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m02.job_cost_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M02
ALTER TABLE m02.ocean_bookings ADD FOREIGN KEY (job_id) REFERENCES m02.ocean_freight_jobs;
ALTER TABLE m02.job_containers ADD FOREIGN KEY (job_id) REFERENCES m02.ocean_freight_jobs;
ALTER TABLE m02.job_containers ADD FOREIGN KEY (booking_id) REFERENCES m02.ocean_bookings;
ALTER TABLE m02.container_events ADD FOREIGN KEY (container_id) REFERENCES m02.job_containers;
ALTER TABLE m02.bills_of_lading ADD FOREIGN KEY (job_id) REFERENCES m02.ocean_freight_jobs;
ALTER TABLE m02.bl_originals ADD FOREIGN KEY (bl_id) REFERENCES m02.bills_of_lading;
ALTER TABLE m02.shipping_instructions ADD FOREIGN KEY (job_id) REFERENCES m02.ocean_freight_jobs;
ALTER TABLE m02.shipping_instructions ADD FOREIGN KEY (booking_id) REFERENCES m02.ocean_bookings;
ALTER TABLE m02.dd_accruals ADD FOREIGN KEY (container_id) REFERENCES m02.job_containers;
ALTER TABLE m02.dd_accruals ADD FOREIGN KEY (term_id) REFERENCES m02.free_time_terms;
ALTER TABLE m02.dg_declarations ADD FOREIGN KEY (job_id) REFERENCES m02.ocean_freight_jobs;
ALTER TABLE m02.dg_declarations ADD FOREIGN KEY (container_id) REFERENCES m02.job_containers;
ALTER TABLE m02.pre_alerts ADD FOREIGN KEY (job_id) REFERENCES m02.ocean_freight_jobs;
ALTER TABLE m02.job_cost_lines ADD FOREIGN KEY (job_id) REFERENCES m02.ocean_freight_jobs;

CREATE TABLE m02.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m02.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m02.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m02.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m02.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M03 Road Freight (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m03;
COMMENT ON SCHEMA m03 IS 'M03 Road Freight. Only this module writes here; others use its API and events.';

CREATE TABLE m03.road_freight_jobs (
  job_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid NOT NULL,
  job_no varchar(16) NOT NULL,
  source text NOT NULL CHECK (source IN ('M23_QUOTE','CONTRACT','M08_DEMAND','PORTAL','MANUAL')),
  quotation_id uuid,
  customer_id uuid NOT NULL,
  payment_condition text NOT NULL CHECK (payment_condition IN ('CREDIT','CASH')),
  load_type text NOT NULL CHECK (load_type IN ('FTL','LTL')),
  equipment_type text NOT NULL,
  service_level text NOT NULL CHECK (service_level IN ('STANDARD','EXPRESS','SAME_DAY')),
  is_cross_border boolean NOT NULL,
  corridor_id uuid,
  is_dg boolean NOT NULL,
  is_reefer boolean NOT NULL,
  is_oog boolean NOT NULL,
  temp_setpoint_c numeric(4,1),
  temp_tolerance_c numeric(3,1),
  pcs integer NOT NULL,
  wt_gross_kg numeric(10,2) NOT NULL,
  volume_m3 numeric(9,3),
  wt_chargeable_kg numeric(10,0),
  distance_km numeric(8,1),
  status text NOT NULL CHECK (status IN ('DRAFT','CONFIRMED','PLANNED','LOADED','IN_TRANSIT','ARRIVED','DELIVERED','OPS_CLOSED','INVOICED','CLOSED','CANCELLED')),
  credit_hold boolean NOT NULL,
  prepayment_ref varchar(40),
  exception_open boolean NOT NULL,
  returned boolean NOT NULL,
  seal_no varchar(20),
  atd timestamptz,
  ata timestamptz,
  delivered_at timestamptz,
  tracking_token varchar(43),
  invoice_ref varchar(30),
  ops_closed_at timestamptz,
  closed_at timestamptz,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.road_freight_jobs IS 'One row per job. FRD M03 entity: road_freight_jobs.';
COMMENT ON COLUMN m03.road_freight_jobs.job_id IS 'Key';
COMMENT ON COLUMN m03.road_freight_jobs.tenant_id IS 'Row-level isolation';
COMMENT ON COLUMN m03.road_freight_jobs.company_id IS 'Row-level isolation';
COMMENT ON COLUMN m03.road_freight_jobs.branch_id IS 'Row-level isolation';
COMMENT ON COLUMN m03.road_freight_jobs.job_no IS 'EA-RF-YYYY-NNNNN, never reused';
COMMENT ON COLUMN m03.road_freight_jobs.source IS 'M23_QUOTE | CONTRACT | M08_DEMAND | PORTAL | MANUAL';
COMMENT ON COLUMN m03.road_freight_jobs.quotation_id IS 'M23 quotation; its credit result is reused';
COMMENT ON COLUMN m03.road_freight_jobs.customer_id IS 'M23 customer master';
COMMENT ON COLUMN m03.road_freight_jobs.payment_condition IS 'CREDIT | CASH';
COMMENT ON COLUMN m03.road_freight_jobs.load_type IS 'FTL | LTL';
COMMENT ON COLUMN m03.road_freight_jobs.equipment_type IS 'BOX | CURTAINSIDER | FLATBED | REEFER | TANKER | LOW_LOADER | VAN; list is configurable';
COMMENT ON COLUMN m03.road_freight_jobs.service_level IS 'STANDARD | EXPRESS | SAME_DAY';
COMMENT ON COLUMN m03.road_freight_jobs.is_cross_border IS 'True when any two stops are in different countries';
COMMENT ON COLUMN m03.road_freight_jobs.corridor_id IS 'rf_corridors; must be active';
COMMENT ON COLUMN m03.road_freight_jobs.is_dg IS 'Flags; is_reefer is true when equipment_type = REEFER';
COMMENT ON COLUMN m03.road_freight_jobs.is_reefer IS 'Flags; is_reefer is true when equipment_type = REEFER';
COMMENT ON COLUMN m03.road_freight_jobs.is_oog IS 'Flags; is_reefer is true when equipment_type = REEFER';
COMMENT ON COLUMN m03.road_freight_jobs.temp_setpoint_c IS '−30.0 to 30.0; required before release';
COMMENT ON COLUMN m03.road_freight_jobs.temp_tolerance_c IS 'Default 3.0';
COMMENT ON COLUMN m03.road_freight_jobs.pcs IS 'Sums of the cargo lines';
COMMENT ON COLUMN m03.road_freight_jobs.wt_gross_kg IS 'Sums of the cargo lines';
COMMENT ON COLUMN m03.road_freight_jobs.volume_m3 IS 'Sum of the cargo lines';
COMMENT ON COLUMN m03.road_freight_jobs.wt_chargeable_kg IS 'MAX(gross, volume × 333), rounded up to the whole kg';
COMMENT ON COLUMN m03.road_freight_jobs.distance_km IS 'Planned distance from M10';
COMMENT ON COLUMN m03.road_freight_jobs.status IS 'DRAFT | CONFIRMED | PLANNED | LOADED | IN_TRANSIT | ARRIVED | DELIVERED | OPS_CLOSED | INVOICED | CLOSED | CANCELLED';
COMMENT ON COLUMN m03.road_freight_jobs.credit_hold IS 'Set by a RED result in M22; blocks the trip request';
COMMENT ON COLUMN m03.road_freight_jobs.prepayment_ref IS 'Required before release';
COMMENT ON COLUMN m03.road_freight_jobs.exception_open IS 'Flags, not states';
COMMENT ON COLUMN m03.road_freight_jobs.returned IS 'Flags, not states';
COMMENT ON COLUMN m03.road_freight_jobs.seal_no IS 'Recorded at loading';
COMMENT ON COLUMN m03.road_freight_jobs.atd IS 'From geofence, driver or manual entry';
COMMENT ON COLUMN m03.road_freight_jobs.ata IS 'From geofence, driver or manual entry';
COMMENT ON COLUMN m03.road_freight_jobs.delivered_at IS 'From geofence, driver or manual entry';
COMMENT ON COLUMN m03.road_freight_jobs.tracking_token IS 'Random, at least 128 bits; expires 7 days after the last POD (proposed)';
COMMENT ON COLUMN m03.road_freight_jobs.invoice_ref IS 'From M20';
COMMENT ON COLUMN m03.road_freight_jobs.ops_closed_at IS 'Close times';
COMMENT ON COLUMN m03.road_freight_jobs.closed_at IS 'Close times';
COMMENT ON COLUMN m03.road_freight_jobs.tenant_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m03.road_freight_jobs.company_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m03.road_freight_jobs.branch_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m03.road_freight_jobs.quotation_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. M23 quotation; its credit result is reused';
COMMENT ON COLUMN m03.road_freight_jobs.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. M23 customer master';
CREATE INDEX ON m03.road_freight_jobs (tenant_id, company_id);
CREATE INDEX ON m03.road_freight_jobs (corridor_id);
CREATE INDEX ON m03.road_freight_jobs (tenant_id);
CREATE INDEX ON m03.road_freight_jobs (company_id);
CREATE INDEX ON m03.road_freight_jobs (branch_id);
CREATE INDEX ON m03.road_freight_jobs (quotation_id);
CREATE INDEX ON m03.road_freight_jobs (customer_id);
CREATE INDEX ON m03.road_freight_jobs (status);
ALTER TABLE m03.road_freight_jobs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.road_freight_jobs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_job_stops (
  stop_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  seq integer NOT NULL,
  stop_type text NOT NULL CHECK (stop_type IN ('PICKUP','DELIVERY','RETURN')),
  address_id uuid NOT NULL,
  country_code varchar(2) NOT NULL,
  tz varchar(40) NOT NULL,
  geofence_radius_m integer NOT NULL,
  window_from timestamptz NOT NULL,
  window_to timestamptz NOT NULL,
  contact_name varchar(80) NOT NULL,
  contact_phone varchar(20) NOT NULL,
  pcs_planned integer NOT NULL,
  pcs_actual integer NOT NULL,
  eta timestamptz,
  arrived_at timestamptz,
  departed_at timestamptz,
  time_source text CHECK (time_source IN ('GPS','DRIVER','MANUAL')),
  manual_reason varchar(200),
  status text NOT NULL CHECK (status IN ('PLANNED','ARRIVED','DONE','FAILED','SKIPPED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_job_stops IS 'One row per pickup, delivery or return stop. FRD M03 entity: rf_job_stops.';
COMMENT ON COLUMN m03.rf_job_stops.stop_id IS 'Key';
COMMENT ON COLUMN m03.rf_job_stops.job_id IS 'Parent job';
COMMENT ON COLUMN m03.rf_job_stops.seq IS 'Order on the job; pickup first';
COMMENT ON COLUMN m03.rf_job_stops.stop_type IS 'PICKUP | DELIVERY | RETURN';
COMMENT ON COLUMN m03.rf_job_stops.address_id IS 'Address book entry with latitude and longitude';
COMMENT ON COLUMN m03.rf_job_stops.country_code IS 'ISO 3166-1';
COMMENT ON COLUMN m03.rf_job_stops.tz IS 'IANA time zone, e.g. Asia/Riyadh';
COMMENT ON COLUMN m03.rf_job_stops.geofence_radius_m IS 'Default 300 (proposed)';
COMMENT ON COLUMN m03.rf_job_stops.window_from IS 'Agreed window';
COMMENT ON COLUMN m03.rf_job_stops.window_to IS 'Agreed window';
COMMENT ON COLUMN m03.rf_job_stops.contact_name IS 'Phone in E.164 format';
COMMENT ON COLUMN m03.rf_job_stops.contact_phone IS 'Phone in E.164 format';
COMMENT ON COLUMN m03.rf_job_stops.pcs_planned IS 'Planned per stop must add up to the job''s pieces';
COMMENT ON COLUMN m03.rf_job_stops.pcs_actual IS 'Planned per stop must add up to the job''s pieces';
COMMENT ON COLUMN m03.rf_job_stops.eta IS 'Latest ETA from M08';
COMMENT ON COLUMN m03.rf_job_stops.arrived_at IS 'Stop times';
COMMENT ON COLUMN m03.rf_job_stops.departed_at IS 'Stop times';
COMMENT ON COLUMN m03.rf_job_stops.time_source IS 'GPS | DRIVER | MANUAL';
COMMENT ON COLUMN m03.rf_job_stops.manual_reason IS 'Why the time was entered by hand';
COMMENT ON COLUMN m03.rf_job_stops.status IS 'PLANNED | ARRIVED | DONE | FAILED | SKIPPED';
CREATE INDEX ON m03.rf_job_stops (tenant_id, company_id);
CREATE INDEX ON m03.rf_job_stops (job_id);
CREATE INDEX ON m03.rf_job_stops (status);
ALTER TABLE m03.rf_job_stops ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_job_stops USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_cargo_lines (
  line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  pickup_stop_id uuid NOT NULL,
  delivery_stop_id uuid NOT NULL,
  description varchar(200) NOT NULL,
  package_type text NOT NULL CHECK (package_type IN ('PALLET','CARTON','CRATE','DRUM','BULK','PIECE')),
  pcs integer NOT NULL,
  length_cm numeric(6,1),
  width_cm numeric(6,1),
  height_cm numeric(6,1),
  gross_kg numeric(10,2) NOT NULL,
  volume_m3 numeric(9,3) NOT NULL,
  un_number varchar(6),
  hs_code varchar(12),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_cargo_lines IS 'One row per cargo line. FRD M03 entity: rf_cargo_lines.';
COMMENT ON COLUMN m03.rf_cargo_lines.line_id IS 'Key';
COMMENT ON COLUMN m03.rf_cargo_lines.job_id IS 'Parent job';
COMMENT ON COLUMN m03.rf_cargo_lines.pickup_stop_id IS 'Where it is loaded and delivered';
COMMENT ON COLUMN m03.rf_cargo_lines.delivery_stop_id IS 'Where it is loaded and delivered';
COMMENT ON COLUMN m03.rf_cargo_lines.description IS 'Plain goods description';
COMMENT ON COLUMN m03.rf_cargo_lines.package_type IS 'PALLET | CARTON | CRATE | DRUM | BULK | PIECE';
COMMENT ON COLUMN m03.rf_cargo_lines.pcs IS '1 or more';
COMMENT ON COLUMN m03.rf_cargo_lines.length_cm IS 'Per piece';
COMMENT ON COLUMN m03.rf_cargo_lines.width_cm IS 'Per piece';
COMMENT ON COLUMN m03.rf_cargo_lines.height_cm IS 'Per piece';
COMMENT ON COLUMN m03.rf_cargo_lines.gross_kg IS 'More than 0';
COMMENT ON COLUMN m03.rf_cargo_lines.volume_m3 IS 'L × W × H ÷ 1,000,000 × pcs';
COMMENT ON COLUMN m03.rf_cargo_lines.un_number IS 'UN and 4 digits, e.g. UN1203';
COMMENT ON COLUMN m03.rf_cargo_lines.hs_code IS 'Tariff code for M06';
CREATE INDEX ON m03.rf_cargo_lines (tenant_id, company_id);
CREATE INDEX ON m03.rf_cargo_lines (job_id);
ALTER TABLE m03.rf_cargo_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_cargo_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_job_trips (
  rf_job_trip_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  trip_id uuid NOT NULL,
  leg_seq integer NOT NULL,
  vehicle_id uuid NOT NULL,
  trailer_id uuid NOT NULL,
  driver_id uuid NOT NULL,
  driver_display varchar(40) NOT NULL,
  carrier_id uuid,
  plate_no varchar(20) NOT NULL,
  plate_country varchar(2) NOT NULL,
  is_foreign_truck boolean NOT NULL,
  tga_entry_doc_no varchar(40),
  buy_amount numeric(12,2),
  approval_ref varchar(30),
  released_at timestamptz,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_job_trips IS 'Links a job to the M12 trip or trips that carry it. FRD M03 entity: rf_job_trips.';
COMMENT ON COLUMN m03.rf_job_trips.job_id IS 'trip_id from M12';
COMMENT ON COLUMN m03.rf_job_trips.trip_id IS 'trip_id from M12';
COMMENT ON COLUMN m03.rf_job_trips.leg_seq IS 'Order when a job uses more than one trip';
COMMENT ON COLUMN m03.rf_job_trips.vehicle_id IS 'M09';
COMMENT ON COLUMN m03.rf_job_trips.trailer_id IS 'M09';
COMMENT ON COLUMN m03.rf_job_trips.driver_id IS 'M11';
COMMENT ON COLUMN m03.rf_job_trips.driver_display IS 'First name only, for customers';
COMMENT ON COLUMN m03.rf_job_trips.carrier_id IS 'M08 carrier master';
COMMENT ON COLUMN m03.rf_job_trips.plate_no IS 'As registered';
COMMENT ON COLUMN m03.rf_job_trips.plate_country IS 'As registered';
COMMENT ON COLUMN m03.rf_job_trips.is_foreign_truck IS 'plate_country is not SA on a Saudi leg';
COMMENT ON COLUMN m03.rf_job_trips.tga_entry_doc_no IS 'TGA electronic document for the shipment';
COMMENT ON COLUMN m03.rf_job_trips.buy_amount IS 'From M08';
COMMENT ON COLUMN m03.rf_job_trips.approval_ref IS 'From M08';
COMMENT ON COLUMN m03.rf_job_trips.released_at IS 'From M12';
COMMENT ON COLUMN m03.rf_job_trips.trip_id IS 'References M12; not enforced across schemas, checked through the owner''s API or events. trip_id from M12';
COMMENT ON COLUMN m03.rf_job_trips.vehicle_id IS 'References M09; not enforced across schemas, checked through the owner''s API or events. M09';
COMMENT ON COLUMN m03.rf_job_trips.trailer_id IS 'References M09; not enforced across schemas, checked through the owner''s API or events. M09';
COMMENT ON COLUMN m03.rf_job_trips.driver_id IS 'References M11; not enforced across schemas, checked through the owner''s API or events. M11';
COMMENT ON COLUMN m03.rf_job_trips.carrier_id IS 'References M25; not enforced across schemas, checked through the owner''s API or events. M08 carrier master';
CREATE INDEX ON m03.rf_job_trips (tenant_id, company_id);
CREATE INDEX ON m03.rf_job_trips (job_id);
CREATE INDEX ON m03.rf_job_trips (trip_id);
CREATE INDEX ON m03.rf_job_trips (vehicle_id);
CREATE INDEX ON m03.rf_job_trips (trailer_id);
CREATE INDEX ON m03.rf_job_trips (driver_id);
CREATE INDEX ON m03.rf_job_trips (carrier_id);
ALTER TABLE m03.rf_job_trips ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_job_trips USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_transport_documents (
  doc_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  doc_type text NOT NULL CHECK (doc_type IN ('SA_TGA_TRANSPORT_DOC','SA_LOAD_STATEMENT','EG_WAYBILL','CMR','GENERIC_CN')),
  doc_no varchar(40) NOT NULL,
  consignee_id uuid,
  version integer NOT NULL,
  status text NOT NULL CHECK (status IN ('DRAFT','ISSUED','NEEDS_REISSUE','CANCELLED')),
  platform_ref varchar(60),
  vehicle_plate varchar(20) NOT NULL,
  driver_id uuid NOT NULL,
  issued_at timestamptz,
  pdf_ar_url varchar(500),
  pdf_en_url varchar(500),
  qr_payload varchar(500),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_transport_documents IS 'Transport documents, load statements, CMRs and waybills, one row per version. FRD M03 entity: rf_transport_documents.';
COMMENT ON COLUMN m03.rf_transport_documents.doc_id IS 'Key';
COMMENT ON COLUMN m03.rf_transport_documents.job_id IS 'For a load statement, the trip''s first job; all jobs are listed in its lines';
COMMENT ON COLUMN m03.rf_transport_documents.doc_type IS 'SA_TGA_TRANSPORT_DOC | SA_LOAD_STATEMENT | EG_WAYBILL | CMR | GENERIC_CN';
COMMENT ON COLUMN m03.rf_transport_documents.doc_no IS 'Platform number, or EA-CN-YYYY-NNNNNN for documents issued here';
COMMENT ON COLUMN m03.rf_transport_documents.consignee_id IS 'One document per consignee';
COMMENT ON COLUMN m03.rf_transport_documents.version IS 'Plus 1 on each re-issue';
COMMENT ON COLUMN m03.rf_transport_documents.status IS 'DRAFT | ISSUED | NEEDS_REISSUE | CANCELLED';
COMMENT ON COLUMN m03.rf_transport_documents.platform_ref IS 'TGA request id';
COMMENT ON COLUMN m03.rf_transport_documents.vehicle_plate IS 'Snapshot at issue';
COMMENT ON COLUMN m03.rf_transport_documents.driver_id IS 'Snapshot at issue';
COMMENT ON COLUMN m03.rf_transport_documents.issued_at IS 'Issue time';
COMMENT ON COLUMN m03.rf_transport_documents.pdf_ar_url IS 'Files in M30';
COMMENT ON COLUMN m03.rf_transport_documents.pdf_en_url IS 'Files in M30';
COMMENT ON COLUMN m03.rf_transport_documents.qr_payload IS 'For roadside checks';
CREATE INDEX ON m03.rf_transport_documents (tenant_id, company_id);
CREATE INDEX ON m03.rf_transport_documents (job_id);
CREATE INDEX ON m03.rf_transport_documents (status);
ALTER TABLE m03.rf_transport_documents ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_transport_documents USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_tir_carnets (
  carnet_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  carnet_no varchar(12) NOT NULL,
  holder_id varchar(30) NOT NULL,
  issuing_association varchar(100) NOT NULL,
  valid_until date NOT NULL,
  vouchers_total integer NOT NULL,
  vouchers_used integer NOT NULL,
  status text NOT NULL CHECK (status IN ('AVAILABLE','IN_USE','FINISHED','EXPIRED','CANCELLED')),
  job_id uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_tir_carnets IS 'One row per TIR carnet. FRD M03 entity: rf_tir_carnets.';
COMMENT ON COLUMN m03.rf_tir_carnets.carnet_id IS 'Key';
COMMENT ON COLUMN m03.rf_tir_carnets.carnet_no IS 'As printed on the carnet';
COMMENT ON COLUMN m03.rf_tir_carnets.holder_id IS 'TIR holder id from the national association';
COMMENT ON COLUMN m03.rf_tir_carnets.issuing_association IS 'Issuer';
COMMENT ON COLUMN m03.rf_tir_carnets.valid_until IS 'Last day the departure office may accept it';
COMMENT ON COLUMN m03.rf_tir_carnets.vouchers_total IS '4, 6, 14 or 20';
COMMENT ON COLUMN m03.rf_tir_carnets.vouchers_used IS '0 to vouchers_total';
COMMENT ON COLUMN m03.rf_tir_carnets.status IS 'AVAILABLE | IN_USE | FINISHED | EXPIRED | CANCELLED';
COMMENT ON COLUMN m03.rf_tir_carnets.job_id IS 'The job using it';
CREATE INDEX ON m03.rf_tir_carnets (tenant_id, company_id);
CREATE INDEX ON m03.rf_tir_carnets (job_id);
CREATE INDEX ON m03.rf_tir_carnets (status);
ALTER TABLE m03.rf_tir_carnets ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_tir_carnets USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_border_events (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  trip_id uuid NOT NULL,
  crossing_point_id uuid NOT NULL,
  country_code varchar(2) NOT NULL,
  direction text NOT NULL CHECK (direction IN ('EXIT','ENTRY')),
  arrived_post_at timestamptz NOT NULL,
  stamped_at timestamptz,
  wait_minutes integer,
  customs_ref varchar(50),
  tir_vouchers_used integer,
  stamp_scan_url varchar(500),
  source text NOT NULL CHECK (source IN ('M29','GPS','MANUAL')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_border_events IS 'One row per exit or entry at a border post (the starter''s border_crossing_events). FRD M03 entity: rf_border_events.';
COMMENT ON COLUMN m03.rf_border_events.event_id IS 'Key; also the idempotency key from M29';
COMMENT ON COLUMN m03.rf_border_events.job_id IS 'Job and trip';
COMMENT ON COLUMN m03.rf_border_events.trip_id IS 'Job and trip';
COMMENT ON COLUMN m03.rf_border_events.crossing_point_id IS 'A post on the job''s corridor';
COMMENT ON COLUMN m03.rf_border_events.country_code IS 'Country of the post';
COMMENT ON COLUMN m03.rf_border_events.direction IS 'EXIT | ENTRY';
COMMENT ON COLUMN m03.rf_border_events.arrived_post_at IS 'Geofence or driver';
COMMENT ON COLUMN m03.rf_border_events.stamped_at IS 'Exit or entry stamp';
COMMENT ON COLUMN m03.rf_border_events.wait_minutes IS 'stamped_at − arrived_post_at';
COMMENT ON COLUMN m03.rf_border_events.customs_ref IS 'Declaration reference at this post';
COMMENT ON COLUMN m03.rf_border_events.tir_vouchers_used IS 'Vouchers taken at this post';
COMMENT ON COLUMN m03.rf_border_events.stamp_scan_url IS 'Driver''s scan';
COMMENT ON COLUMN m03.rf_border_events.source IS 'M29 | GPS | MANUAL';
CREATE INDEX ON m03.rf_border_events (tenant_id, company_id);
CREATE INDEX ON m03.rf_border_events (job_id);
ALTER TABLE m03.rf_border_events ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_border_events USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_corridors (
  corridor_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code varchar(20) NOT NULL,
  origin_country varchar(2) NOT NULL,
  destination_country varchar(2) NOT NULL,
  transit_countries varchar(20),
  crossings jsonb NOT NULL,
  ferry_route varchar(60),
  cmr_applies boolean NOT NULL,
  tir_used boolean NOT NULL,
  vouchers_needed integer,
  required_docs jsonb NOT NULL,
  border_wait_median_min integer,
  active boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_corridors IS 'One row per corridor. FRD M03 entity: rf_corridors.';
COMMENT ON COLUMN m03.rf_corridors.corridor_id IS 'Key';
COMMENT ON COLUMN m03.rf_corridors.code IS 'e.g. SA-AE-BATHA';
COMMENT ON COLUMN m03.rf_corridors.origin_country IS 'ISO 3166-1';
COMMENT ON COLUMN m03.rf_corridors.destination_country IS 'ISO 3166-1';
COMMENT ON COLUMN m03.rf_corridors.transit_countries IS 'e.g. JO';
COMMENT ON COLUMN m03.rf_corridors.crossings IS 'Ordered post pairs, each with country and IANA time zone';
COMMENT ON COLUMN m03.rf_corridors.ferry_route IS 'e.g. Duba–Safaga';
COMMENT ON COLUMN m03.rf_corridors.cmr_applies IS 'Set by the owner (section 13)';
COMMENT ON COLUMN m03.rf_corridors.tir_used IS 'TIR carnet required';
COMMENT ON COLUMN m03.rf_corridors.vouchers_needed IS 'Proposed 2 per country on the route';
COMMENT ON COLUMN m03.rf_corridors.required_docs IS 'Checklist items and their source modules';
COMMENT ON COLUMN m03.rf_corridors.border_wait_median_min IS 'Used for ETA and delay flags';
COMMENT ON COLUMN m03.rf_corridors.active IS 'Only active corridors are offered';
CREATE INDEX ON m03.rf_corridors (tenant_id, company_id);
ALTER TABLE m03.rf_corridors ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_corridors USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_dg_declarations (
  decl_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  un_number varchar(6) NOT NULL,
  proper_shipping_name varchar(200) NOT NULL,
  class varchar(4) NOT NULL,
  subsidiary_risk varchar(10) NOT NULL,
  packing_group text CHECK (packing_group IN ('I','II','III')),
  quantity numeric(10,2) NOT NULL,
  unit text NOT NULL CHECK (unit IN ('KG','L')),
  emergency_contact varchar(100) NOT NULL,
  rule_set varchar(20) NOT NULL,
  prepared_by uuid NOT NULL,
  driver_signed_at timestamptz,
  status text NOT NULL CHECK (status IN ('DRAFT','SIGNED','CANCELLED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_dg_declarations IS 'One row per dangerous goods declaration. FRD M03 entity: rf_dg_declarations.';
COMMENT ON COLUMN m03.rf_dg_declarations.decl_id IS 'Key';
COMMENT ON COLUMN m03.rf_dg_declarations.job_id IS 'Parent job';
COMMENT ON COLUMN m03.rf_dg_declarations.un_number IS 'From the configured list';
COMMENT ON COLUMN m03.rf_dg_declarations.proper_shipping_name IS 'From the list';
COMMENT ON COLUMN m03.rf_dg_declarations.class IS 'Must match the list';
COMMENT ON COLUMN m03.rf_dg_declarations.subsidiary_risk IS 'Must match the list';
COMMENT ON COLUMN m03.rf_dg_declarations.packing_group IS 'I | II | III';
COMMENT ON COLUMN m03.rf_dg_declarations.quantity IS 'KG | L';
COMMENT ON COLUMN m03.rf_dg_declarations.unit IS 'KG | L';
COMMENT ON COLUMN m03.rf_dg_declarations.emergency_contact IS '24-hour phone';
COMMENT ON COLUMN m03.rf_dg_declarations.rule_set IS 'Country rule set and edition';
COMMENT ON COLUMN m03.rf_dg_declarations.prepared_by IS 'DG-trained user';
COMMENT ON COLUMN m03.rf_dg_declarations.driver_signed_at IS 'Signature in M29';
COMMENT ON COLUMN m03.rf_dg_declarations.status IS 'DRAFT | SIGNED | CANCELLED';
CREATE INDEX ON m03.rf_dg_declarations (tenant_id, company_id);
CREATE INDEX ON m03.rf_dg_declarations (job_id);
CREATE INDEX ON m03.rf_dg_declarations (status);
ALTER TABLE m03.rf_dg_declarations ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_dg_declarations USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_pod (
  pod_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  stop_id uuid NOT NULL,
  receiver_name varchar(80) NOT NULL,
  signature_url varchar(500),
  delivery_code_status text NOT NULL CHECK (delivery_code_status IN ('NONE','OK','FAILED')),
  captured_at timestamptz NOT NULL,
  synced_at timestamptz NOT NULL,
  lat numeric(9,6) NOT NULL,
  lon numeric(9,6) NOT NULL,
  distance_from_stop_m integer NOT NULL,
  pcs_delivered integer NOT NULL,
  photos jsonb,
  remarks varchar(500),
  review_flag boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_pod IS 'One row per POD at a stop. FRD M03 entity: rf_pod.';
COMMENT ON COLUMN m03.rf_pod.pod_id IS 'Key; idempotency key from M29';
COMMENT ON COLUMN m03.rf_pod.job_id IS 'Job and stop';
COMMENT ON COLUMN m03.rf_pod.stop_id IS 'Job and stop';
COMMENT ON COLUMN m03.rf_pod.receiver_name IS 'As given';
COMMENT ON COLUMN m03.rf_pod.signature_url IS 'Signature image';
COMMENT ON COLUMN m03.rf_pod.delivery_code_status IS 'NONE | OK | FAILED';
COMMENT ON COLUMN m03.rf_pod.captured_at IS 'Device time and receipt time';
COMMENT ON COLUMN m03.rf_pod.synced_at IS 'Device time and receipt time';
COMMENT ON COLUMN m03.rf_pod.lat IS 'Location at capture';
COMMENT ON COLUMN m03.rf_pod.lon IS 'Location at capture';
COMMENT ON COLUMN m03.rf_pod.distance_from_stop_m IS 'Computed; over 500 sets review_flag (proposed)';
COMMENT ON COLUMN m03.rf_pod.pcs_delivered IS 'Fewer than planned opens a SHORTAGE exception';
COMMENT ON COLUMN m03.rf_pod.photos IS 'As captured';
COMMENT ON COLUMN m03.rf_pod.remarks IS 'As captured';
COMMENT ON COLUMN m03.rf_pod.review_flag IS 'Cleared when Operations reviews it';
CREATE INDEX ON m03.rf_pod (tenant_id, company_id);
CREATE INDEX ON m03.rf_pod (job_id);
CREATE INDEX ON m03.rf_pod (stop_id);
ALTER TABLE m03.rf_pod ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_pod USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_exceptions (
  exception_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  stop_id uuid NOT NULL,
  type text NOT NULL CHECK (type IN ('DAMAGE','SHORTAGE','REFUSED','NO_ANSWER','WRONG_ADDRESS','TEMPERATURE','OTHER')),
  description varchar(500) NOT NULL,
  photos jsonb,
  raised_by uuid NOT NULL,
  raised_at timestamptz NOT NULL,
  task_id uuid NOT NULL,
  attempt_no integer,
  decision text CHECK (decision IN ('REDELIVER','RETURN','CUSTOMER_COLLECT','CLAIM','ACCEPTED')),
  decision_due timestamptz,
  resolved_at timestamptz,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_exceptions IS 'One row per exception. FRD M03 entity: rf_exceptions.';
COMMENT ON COLUMN m03.rf_exceptions.exception_id IS 'Key';
COMMENT ON COLUMN m03.rf_exceptions.job_id IS 'Job and stop';
COMMENT ON COLUMN m03.rf_exceptions.stop_id IS 'Job and stop';
COMMENT ON COLUMN m03.rf_exceptions.type IS 'DAMAGE | SHORTAGE | REFUSED | NO_ANSWER | WRONG_ADDRESS | TEMPERATURE | OTHER';
COMMENT ON COLUMN m03.rf_exceptions.description IS 'What happened';
COMMENT ON COLUMN m03.rf_exceptions.photos IS 'At least one';
COMMENT ON COLUMN m03.rf_exceptions.raised_by IS 'Who and when';
COMMENT ON COLUMN m03.rf_exceptions.raised_at IS 'Who and when';
COMMENT ON COLUMN m03.rf_exceptions.task_id IS 'M31 task';
COMMENT ON COLUMN m03.rf_exceptions.attempt_no IS '1, 2 …';
COMMENT ON COLUMN m03.rf_exceptions.decision IS 'REDELIVER | RETURN | CUSTOMER_COLLECT | CLAIM | ACCEPTED';
COMMENT ON COLUMN m03.rf_exceptions.decision_due IS 'raised_at + 24 h';
COMMENT ON COLUMN m03.rf_exceptions.resolved_at IS 'Clears the job''s flag when no other exception is open';
COMMENT ON COLUMN m03.rf_exceptions.task_id IS 'References M31; not enforced across schemas, checked through the owner''s API or events. M31 task';
CREATE INDEX ON m03.rf_exceptions (tenant_id, company_id);
CREATE INDEX ON m03.rf_exceptions (job_id);
CREATE INDEX ON m03.rf_exceptions (stop_id);
CREATE INDEX ON m03.rf_exceptions (task_id);
ALTER TABLE m03.rf_exceptions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_exceptions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_reefer_readings (
  reading_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  read_at timestamptz NOT NULL,
  temp_c numeric(4,1) NOT NULL,
  deviation_c numeric(4,1) NOT NULL,
  source text NOT NULL CHECK (source IN ('TELEMATICS','DRIVER')),
  alert_sent boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_reefer_readings IS 'One row per temperature reading. FRD M03 entity: rf_reefer_readings.';
COMMENT ON COLUMN m03.rf_reefer_readings.reading_id IS 'Key';
COMMENT ON COLUMN m03.rf_reefer_readings.job_id IS 'Parent job';
COMMENT ON COLUMN m03.rf_reefer_readings.read_at IS 'Reading time';
COMMENT ON COLUMN m03.rf_reefer_readings.temp_c IS 'Reading';
COMMENT ON COLUMN m03.rf_reefer_readings.deviation_c IS 'temp_c − set-point';
COMMENT ON COLUMN m03.rf_reefer_readings.source IS 'TELEMATICS | DRIVER';
COMMENT ON COLUMN m03.rf_reefer_readings.alert_sent IS 'True when outside the tolerance';
CREATE INDEX ON m03.rf_reefer_readings (tenant_id, company_id);
CREATE INDEX ON m03.rf_reefer_readings (job_id);
ALTER TABLE m03.rf_reefer_readings ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_reefer_readings USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_cost_lines (
  rf_cost_line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  line_id uuid NOT NULL,
  job_id uuid NOT NULL,
  cost_type text NOT NULL CHECK (cost_type IN ('FUEL','DRIVER_ALLOWANCE','TOLL','BORDER_FEE','FERRY','PERMIT','SUBCONTRACT','VEHICLE','OTHER')),
  basis varchar(100),
  estimate_amount numeric(12,2) NOT NULL,
  actual_amount numeric(12,2) NOT NULL,
  currency varchar(3) NOT NULL,
  supplier_id uuid,
  source text NOT NULL CHECK (source IN ('ESTIMATE','TELEMATICS','RECEIPT','M08_AUDIT','M19')),
  matched boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_cost_lines IS 'One row per cost. FRD M03 entity: rf_cost_lines.';
COMMENT ON COLUMN m03.rf_cost_lines.line_id IS 'Key';
COMMENT ON COLUMN m03.rf_cost_lines.job_id IS 'Parent job';
COMMENT ON COLUMN m03.rf_cost_lines.cost_type IS 'FUEL | DRIVER_ALLOWANCE | TOLL | BORDER_FEE | FERRY | PERMIT | SUBCONTRACT | VEHICLE | OTHER';
COMMENT ON COLUMN m03.rf_cost_lines.basis IS 'e.g. 412 km × 35 L/100 km × 1.66';
COMMENT ON COLUMN m03.rf_cost_lines.estimate_amount IS 'Estimate at planning; actual later';
COMMENT ON COLUMN m03.rf_cost_lines.actual_amount IS 'Estimate at planning; actual later';
COMMENT ON COLUMN m03.rf_cost_lines.currency IS 'ISO 4217';
COMMENT ON COLUMN m03.rf_cost_lines.supplier_id IS 'Supplier, when there is one';
COMMENT ON COLUMN m03.rf_cost_lines.source IS 'ESTIMATE | TELEMATICS | RECEIPT | M08_AUDIT | M19';
COMMENT ON COLUMN m03.rf_cost_lines.matched IS 'True when the supplier invoice is matched, or for own-fleet standard costs';
COMMENT ON COLUMN m03.rf_cost_lines.supplier_id IS 'References M25; not enforced across schemas, checked through the owner''s API or events. Supplier, when there is one';
CREATE INDEX ON m03.rf_cost_lines (tenant_id, company_id);
CREATE INDEX ON m03.rf_cost_lines (line_id);
CREATE INDEX ON m03.rf_cost_lines (job_id);
CREATE INDEX ON m03.rf_cost_lines (supplier_id);
ALTER TABLE m03.rf_cost_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_cost_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m03.rf_charge_lines (
  rf_charge_line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  line_id uuid NOT NULL,
  job_id uuid NOT NULL,
  charge_type text NOT NULL CHECK (charge_type IN ('FREIGHT','EXTRA_STOP','WAITING','REDELIVERY','RETURN','CANCELLATION','PERMIT','OTHER')),
  qty numeric(10,2) NOT NULL,
  rate numeric(12,4) NOT NULL,
  amount numeric(12,2) NOT NULL,
  currency varchar(3) NOT NULL,
  evidence_ref varchar(60),
  sent_to_m20_at timestamptz,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m03.rf_charge_lines IS 'One row per charge to the customer. FRD M03 entity: rf_charge_lines.';
COMMENT ON COLUMN m03.rf_charge_lines.line_id IS 'Key';
COMMENT ON COLUMN m03.rf_charge_lines.job_id IS 'Parent job';
COMMENT ON COLUMN m03.rf_charge_lines.charge_type IS 'FREIGHT | EXTRA_STOP | WAITING | REDELIVERY | RETURN | CANCELLATION | PERMIT | OTHER';
COMMENT ON COLUMN m03.rf_charge_lines.qty IS 'amount = qty × rate, rounded to 2 decimals';
COMMENT ON COLUMN m03.rf_charge_lines.rate IS 'amount = qty × rate, rounded to 2 decimals';
COMMENT ON COLUMN m03.rf_charge_lines.amount IS 'amount = qty × rate, rounded to 2 decimals';
COMMENT ON COLUMN m03.rf_charge_lines.currency IS 'ISO 4217';
COMMENT ON COLUMN m03.rf_charge_lines.evidence_ref IS 'M12 record';
COMMENT ON COLUMN m03.rf_charge_lines.sent_to_m20_at IS 'Set once; never sent twice';
CREATE INDEX ON m03.rf_charge_lines (tenant_id, company_id);
CREATE INDEX ON m03.rf_charge_lines (line_id);
CREATE INDEX ON m03.rf_charge_lines (job_id);
ALTER TABLE m03.rf_charge_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m03.rf_charge_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M03
ALTER TABLE m03.road_freight_jobs ADD FOREIGN KEY (corridor_id) REFERENCES m03.rf_corridors;
ALTER TABLE m03.rf_job_stops ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_cargo_lines ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_job_trips ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_transport_documents ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_tir_carnets ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_border_events ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_dg_declarations ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_pod ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_pod ADD FOREIGN KEY (stop_id) REFERENCES m03.rf_job_stops;
ALTER TABLE m03.rf_exceptions ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_exceptions ADD FOREIGN KEY (stop_id) REFERENCES m03.rf_job_stops;
ALTER TABLE m03.rf_reefer_readings ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_cost_lines ADD FOREIGN KEY (line_id) REFERENCES m03.rf_cargo_lines;
ALTER TABLE m03.rf_cost_lines ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;
ALTER TABLE m03.rf_charge_lines ADD FOREIGN KEY (line_id) REFERENCES m03.rf_cargo_lines;
ALTER TABLE m03.rf_charge_lines ADD FOREIGN KEY (job_id) REFERENCES m03.road_freight_jobs;

CREATE TABLE m03.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m03.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m03.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m03.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m03.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M06 Customs Clearance (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m06;
COMMENT ON SCHEMA m06 IS 'M06 Customs Clearance. Only this module writes here; others use its API and events.';

CREATE TABLE m06.customs_entries (
  entry_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid NOT NULL,
  entry_number varchar(20) NOT NULL,
  job_type text NOT NULL,
  parent_job_id uuid NOT NULL,
  country_code varchar(2) NOT NULL,
  port_code varchar(5) NOT NULL,
  direction text NOT NULL,
  regime text NOT NULL,
  importer_id uuid NOT NULL,
  exporter_id uuid NOT NULL,
  broker_licence_no varchar(30) NOT NULL,
  rate numeric(12,6) NOT NULL,
  rate_date date NOT NULL,
  rate_source text NOT NULL CHECK (rate_source IN ('AUTHORITY','MANUAL_APPROVED')),
  tariff_version_id uuid NOT NULL,
  cif_local numeric(16,2) NOT NULL,
  total_duty numeric(16,2) NOT NULL,
  total_add_cvd numeric(16,2) NOT NULL,
  total_excise numeric(16,2) NOT NULL,
  total_vat numeric(16,2) NOT NULL,
  total_payable numeric(16,2) NOT NULL,
  acid varchar(40),
  advance_refs jsonb,
  authority_decl_no varchar(30),
  submitted_at timestamptz,
  clearance_ref varchar(30),
  cleared_at timestamptz,
  status text NOT NULL CHECK (status IN ('DRAFT','DOCS_PENDING','READY','APPROVED','SUBMITTED','QUERY','EXAMINATION','DUTY_PENDING','CLEARED','CLOSED','REJECTED','CANCELLED')),
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.customs_entries IS 'One row per entry. FRD M06 entity: customs_entries.';
COMMENT ON COLUMN m06.customs_entries.entry_id IS 'Key';
COMMENT ON COLUMN m06.customs_entries.tenant_id IS 'Row-level isolation';
COMMENT ON COLUMN m06.customs_entries.company_id IS 'Row-level isolation';
COMMENT ON COLUMN m06.customs_entries.branch_id IS 'Row-level isolation';
COMMENT ON COLUMN m06.customs_entries.entry_number IS 'EA-CC-YYYY-NNNNN; never reused';
COMMENT ON COLUMN m06.customs_entries.job_type IS 'LINKED | CUSTOMS_ONLY; M01 to M04 job';
COMMENT ON COLUMN m06.customs_entries.parent_job_id IS 'LINKED | CUSTOMS_ONLY; M01 to M04 job';
COMMENT ON COLUMN m06.customs_entries.country_code IS 'IMPORT | EXPORT | TRANSIT; IM4 | EX1 | TR | IM6 | IM7 | IPR | DB | FZ';
COMMENT ON COLUMN m06.customs_entries.port_code IS 'IMPORT | EXPORT | TRANSIT; IM4 | EX1 | TR | IM6 | IM7 | IPR | DB | FZ';
COMMENT ON COLUMN m06.customs_entries.direction IS 'IMPORT | EXPORT | TRANSIT; IM4 | EX1 | TR | IM6 | IM7 | IPR | DB | FZ';
COMMENT ON COLUMN m06.customs_entries.regime IS 'IMPORT | EXPORT | TRANSIT; IM4 | EX1 | TR | IM6 | IM7 | IPR | DB | FZ';
COMMENT ON COLUMN m06.customs_entries.importer_id IS 'Importer of record from M23';
COMMENT ON COLUMN m06.customs_entries.exporter_id IS 'Importer of record from M23';
COMMENT ON COLUMN m06.customs_entries.broker_licence_no IS 'Importer of record from M23';
COMMENT ON COLUMN m06.customs_entries.rate IS 'AUTHORITY | MANUAL_APPROVED';
COMMENT ON COLUMN m06.customs_entries.rate_date IS 'AUTHORITY | MANUAL_APPROVED';
COMMENT ON COLUMN m06.customs_entries.rate_source IS 'AUTHORITY | MANUAL_APPROVED';
COMMENT ON COLUMN m06.customs_entries.tariff_version_id IS 'Version used';
COMMENT ON COLUMN m06.customs_entries.cif_local IS 'Sums of lines';
COMMENT ON COLUMN m06.customs_entries.total_duty IS 'Sums of lines';
COMMENT ON COLUMN m06.customs_entries.total_add_cvd IS 'Sums of lines';
COMMENT ON COLUMN m06.customs_entries.total_excise IS 'Sums of lines';
COMMENT ON COLUMN m06.customs_entries.total_vat IS 'Sums of lines';
COMMENT ON COLUMN m06.customs_entries.total_payable IS 'Sums of lines';
COMMENT ON COLUMN m06.customs_entries.acid IS 'Egypt ACID; other filing references';
COMMENT ON COLUMN m06.customs_entries.advance_refs IS 'Egypt ACID; other filing references';
COMMENT ON COLUMN m06.customs_entries.authority_decl_no IS 'From the platform';
COMMENT ON COLUMN m06.customs_entries.submitted_at IS 'From the platform';
COMMENT ON COLUMN m06.customs_entries.clearance_ref IS 'Only from the authority';
COMMENT ON COLUMN m06.customs_entries.cleared_at IS 'Only from the authority';
COMMENT ON COLUMN m06.customs_entries.status IS 'DRAFT | DOCS_PENDING | READY | APPROVED | SUBMITTED | QUERY | EXAMINATION | DUTY_PENDING | CLEARED | CLOSED | REJECTED | CANCELLED';
COMMENT ON COLUMN m06.customs_entries.tenant_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m06.customs_entries.company_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m06.customs_entries.branch_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Row-level isolation';
COMMENT ON COLUMN m06.customs_entries.parent_job_id IS 'References M01; not enforced across schemas, checked through the owner''s API or events. LINKED | CUSTOMS_ONLY; M01 to M04 job';
COMMENT ON COLUMN m06.customs_entries.importer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. Importer of record from M23';
COMMENT ON COLUMN m06.customs_entries.exporter_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. Importer of record from M23';
CREATE INDEX ON m06.customs_entries (tenant_id, company_id);
CREATE INDEX ON m06.customs_entries (tenant_id);
CREATE INDEX ON m06.customs_entries (company_id);
CREATE INDEX ON m06.customs_entries (branch_id);
CREATE INDEX ON m06.customs_entries (parent_job_id);
CREATE INDEX ON m06.customs_entries (importer_id);
CREATE INDEX ON m06.customs_entries (exporter_id);
CREATE INDEX ON m06.customs_entries (status);
ALTER TABLE m06.customs_entries ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.customs_entries USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.customs_entry_lines (
  line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id uuid NOT NULL,
  line_num integer NOT NULL,
  job_id uuid NOT NULL,
  hs_code varchar(12) NOT NULL,
  desc_en varchar(255) NOT NULL,
  desc_ar varchar(255) NOT NULL,
  origin varchar(2) NOT NULL,
  qty numeric(12,3) NOT NULL,
  qty_unit varchar(5) NOT NULL,
  fob numeric(14,2) NOT NULL,
  freight_share numeric(14,2) NOT NULL,
  insurance_share numeric(14,2) NOT NULL,
  adjustments numeric(14,2) NOT NULL,
  cif_local numeric(14,2) NOT NULL,
  duty_rate numeric(7,4) NOT NULL,
  duty_amount numeric(14,2) NOT NULL,
  preference text CHECK (preference IN ('NONE','GCC','FTA')),
  proof_doc_id uuid,
  add_cvd_amount numeric(14,2) NOT NULL,
  excise_amount numeric(14,2) NOT NULL,
  vat_class varchar(10) NOT NULL,
  vat_amount numeric(14,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.customs_entry_lines IS 'Commodity lines. FRD M06 entity: customs_entry_lines.';
COMMENT ON COLUMN m06.customs_entry_lines.line_id IS 'Key; source job';
COMMENT ON COLUMN m06.customs_entry_lines.entry_id IS 'Key; source job';
COMMENT ON COLUMN m06.customs_entry_lines.line_num IS 'Key; source job';
COMMENT ON COLUMN m06.customs_entry_lines.job_id IS 'Key; source job';
COMMENT ON COLUMN m06.customs_entry_lines.hs_code IS 'National length (Saudi and GCC 12)';
COMMENT ON COLUMN m06.customs_entry_lines.desc_en IS 'Arabic required for GCC';
COMMENT ON COLUMN m06.customs_entry_lines.desc_ar IS 'Arabic required for GCC';
COMMENT ON COLUMN m06.customs_entry_lines.origin IS 'Tariff unit';
COMMENT ON COLUMN m06.customs_entry_lines.qty IS 'Tariff unit';
COMMENT ON COLUMN m06.customs_entry_lines.qty_unit IS 'Tariff unit';
COMMENT ON COLUMN m06.customs_entry_lines.fob IS 'FR-CC-020';
COMMENT ON COLUMN m06.customs_entry_lines.freight_share IS 'FR-CC-020';
COMMENT ON COLUMN m06.customs_entry_lines.insurance_share IS 'FR-CC-020';
COMMENT ON COLUMN m06.customs_entry_lines.adjustments IS 'FR-CC-020';
COMMENT ON COLUMN m06.customs_entry_lines.cif_local IS 'FR-CC-020';
COMMENT ON COLUMN m06.customs_entry_lines.duty_rate IS 'From tariff or preference';
COMMENT ON COLUMN m06.customs_entry_lines.duty_amount IS 'From tariff or preference';
COMMENT ON COLUMN m06.customs_entry_lines.preference IS 'NONE | GCC | FTA';
COMMENT ON COLUMN m06.customs_entry_lines.proof_doc_id IS 'NONE | GCC | FTA';
COMMENT ON COLUMN m06.customs_entry_lines.add_cvd_amount IS 'VAT class from M07';
COMMENT ON COLUMN m06.customs_entry_lines.excise_amount IS 'VAT class from M07';
COMMENT ON COLUMN m06.customs_entry_lines.vat_class IS 'VAT class from M07';
COMMENT ON COLUMN m06.customs_entry_lines.vat_amount IS 'VAT class from M07';
CREATE INDEX ON m06.customs_entry_lines (tenant_id, company_id);
CREATE INDEX ON m06.customs_entry_lines (entry_id);
ALTER TABLE m06.customs_entry_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.customs_entry_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.entry_documents (
  entry_document_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id uuid NOT NULL,
  doc_type varchar(30) NOT NULL,
  required boolean NOT NULL,
  status text NOT NULL CHECK (status IN ('PENDING','RECEIVED','EXPIRED')),
  expiry_date date NOT NULL,
  file_id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.entry_documents IS 'Checklist items. FRD M06 entity: entry_documents.';
COMMENT ON COLUMN m06.entry_documents.entry_id IS 'Key';
COMMENT ON COLUMN m06.entry_documents.doc_type IS 'Key';
COMMENT ON COLUMN m06.entry_documents.required IS 'PENDING | RECEIVED | EXPIRED';
COMMENT ON COLUMN m06.entry_documents.status IS 'PENDING | RECEIVED | EXPIRED';
COMMENT ON COLUMN m06.entry_documents.expiry_date IS 'PENDING | RECEIVED | EXPIRED';
COMMENT ON COLUMN m06.entry_documents.file_id IS 'PENDING | RECEIVED | EXPIRED';
CREATE INDEX ON m06.entry_documents (tenant_id, company_id);
CREATE INDEX ON m06.entry_documents (entry_id);
CREATE INDEX ON m06.entry_documents (status);
ALTER TABLE m06.entry_documents ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.entry_documents USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.checklist_rules (
  checklist_rule_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country varchar(2) NOT NULL,
  regime text NOT NULL,
  hs_chapter varchar(2) NOT NULL,
  doc_type varchar(30) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.checklist_rules IS 'Which documents a regime needs. FRD M06 entity: checklist_rules.';
COMMENT ON COLUMN m06.checklist_rules.country IS 'Tenant table';
COMMENT ON COLUMN m06.checklist_rules.regime IS 'Tenant table';
COMMENT ON COLUMN m06.checklist_rules.hs_chapter IS 'Tenant table';
COMMENT ON COLUMN m06.checklist_rules.doc_type IS 'Tenant table';
CREATE INDEX ON m06.checklist_rules (tenant_id, company_id);
ALTER TABLE m06.checklist_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.checklist_rules USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.tariff_versions (
  version_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country varchar(2) NOT NULL,
  effective_from date NOT NULL,
  decision_ref varchar(60) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.tariff_versions IS 'Tariff by date. FRD M06 entity: tariff_versions.';
COMMENT ON COLUMN m06.tariff_versions.version_id IS 'Earlier versions kept';
COMMENT ON COLUMN m06.tariff_versions.country IS 'Earlier versions kept';
COMMENT ON COLUMN m06.tariff_versions.effective_from IS 'Earlier versions kept';
COMMENT ON COLUMN m06.tariff_versions.decision_ref IS 'Earlier versions kept';
CREATE INDEX ON m06.tariff_versions (tenant_id, company_id);
ALTER TABLE m06.tariff_versions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.tariff_versions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.tariff_codes (
  tariff_code_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version_id uuid NOT NULL,
  hs_code varchar(12) NOT NULL,
  desc_en varchar(255) NOT NULL,
  desc_ar varchar(255) NOT NULL,
  unit varchar(5) NOT NULL,
  import_rate numeric(7,4) NOT NULL,
  specific_rate varchar(40) NOT NULL,
  export_rate numeric(7,4) NOT NULL,
  status text NOT NULL CHECK (status IN ('ACTIVE','EXEMPT','PROHIBITED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.tariff_codes IS 'Codes in a version. FRD M06 entity: tariff_codes.';
COMMENT ON COLUMN m06.tariff_codes.version_id IS 'Key';
COMMENT ON COLUMN m06.tariff_codes.hs_code IS 'Key';
COMMENT ON COLUMN m06.tariff_codes.desc_en IS '—';
COMMENT ON COLUMN m06.tariff_codes.desc_ar IS '—';
COMMENT ON COLUMN m06.tariff_codes.unit IS '—';
COMMENT ON COLUMN m06.tariff_codes.import_rate IS 'ACTIVE | EXEMPT | PROHIBITED';
COMMENT ON COLUMN m06.tariff_codes.specific_rate IS 'ACTIVE | EXEMPT | PROHIBITED';
COMMENT ON COLUMN m06.tariff_codes.export_rate IS 'ACTIVE | EXEMPT | PROHIBITED';
COMMENT ON COLUMN m06.tariff_codes.status IS 'ACTIVE | EXEMPT | PROHIBITED';
CREATE INDEX ON m06.tariff_codes (tenant_id, company_id);
CREATE INDEX ON m06.tariff_codes (version_id);
CREATE INDEX ON m06.tariff_codes (status);
ALTER TABLE m06.tariff_codes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.tariff_codes USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.trade_measures (
  trade_measure_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country varchar(2) NOT NULL,
  hs_code varchar(12) NOT NULL,
  origin varchar(2) NOT NULL,
  producer varchar(80) NOT NULL,
  type text NOT NULL CHECK (type IN ('ADD','CVD','SAFEGUARD')),
  rate numeric(7,4) NOT NULL,
  valid_from date NOT NULL,
  valid_to date NOT NULL,
  decision_ref varchar(60) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.trade_measures IS 'Anti-dumping, countervailing and other measures. FRD M06 entity: trade_measures.';
COMMENT ON COLUMN m06.trade_measures.country IS 'Key';
COMMENT ON COLUMN m06.trade_measures.hs_code IS 'Key';
COMMENT ON COLUMN m06.trade_measures.origin IS 'Key';
COMMENT ON COLUMN m06.trade_measures.producer IS 'Key';
COMMENT ON COLUMN m06.trade_measures.type IS 'ADD | CVD | SAFEGUARD';
COMMENT ON COLUMN m06.trade_measures.rate IS 'ADD | CVD | SAFEGUARD';
COMMENT ON COLUMN m06.trade_measures.valid_from IS 'ADD | CVD | SAFEGUARD';
COMMENT ON COLUMN m06.trade_measures.valid_to IS 'ADD | CVD | SAFEGUARD';
COMMENT ON COLUMN m06.trade_measures.decision_ref IS 'ADD | CVD | SAFEGUARD';
CREATE INDEX ON m06.trade_measures (tenant_id, company_id);
ALTER TABLE m06.trade_measures ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.trade_measures USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.hs_rulings (
  customer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_ref varchar(60) NOT NULL,
  hs_code varchar(12) NOT NULL,
  ruling_ref varchar(40),
  valid_to date,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.hs_rulings IS 'Rulings and history. FRD M06 entity: hs_rulings.';
COMMENT ON COLUMN m06.hs_rulings.customer_id IS '—';
COMMENT ON COLUMN m06.hs_rulings.product_ref IS '—';
COMMENT ON COLUMN m06.hs_rulings.hs_code IS '—';
COMMENT ON COLUMN m06.hs_rulings.ruling_ref IS 'Formal ruling';
COMMENT ON COLUMN m06.hs_rulings.valid_to IS 'Formal ruling';
CREATE INDEX ON m06.hs_rulings (tenant_id, company_id);
ALTER TABLE m06.hs_rulings ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.hs_rulings USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.permits (
  permit_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  issuer varchar(30) NOT NULL,
  number varchar(40) NOT NULL,
  holder_id uuid NOT NULL,
  codes text[] NOT NULL,
  valid_from date NOT NULL,
  valid_to date NOT NULL,
  qty_authorised numeric(14,3),
  qty_used numeric(14,3),
  unit varchar(5),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.permits IS 'Permits and their use. FRD M06 entity: permits.';
COMMENT ON COLUMN m06.permits.permit_id IS '—';
COMMENT ON COLUMN m06.permits.issuer IS '—';
COMMENT ON COLUMN m06.permits.number IS '—';
COMMENT ON COLUMN m06.permits.holder_id IS '—';
COMMENT ON COLUMN m06.permits.codes IS '—';
COMMENT ON COLUMN m06.permits.valid_from IS '—';
COMMENT ON COLUMN m06.permits.valid_to IS '—';
COMMENT ON COLUMN m06.permits.qty_authorised IS 'Remaining = authorised − used';
COMMENT ON COLUMN m06.permits.qty_used IS 'Remaining = authorised − used';
COMMENT ON COLUMN m06.permits.unit IS 'Remaining = authorised − used';
CREATE INDEX ON m06.permits (tenant_id, company_id);
ALTER TABLE m06.permits ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.permits USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.declaration_versions (
  declaration_version_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id uuid NOT NULL,
  version_no integer NOT NULL,
  payload_hash varchar(64) NOT NULL,
  prepared_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  approved_at timestamptz NOT NULL,
  kind text NOT NULL CHECK (kind IN ('ORIGINAL','CORRECTION','AMENDMENT')),
  reason varchar(255) NOT NULL,
  sent_at timestamptz NOT NULL,
  reply jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.declaration_versions IS 'Every version sent or approved. FRD M06 entity: declaration_versions.';
COMMENT ON COLUMN m06.declaration_versions.entry_id IS 'Key';
COMMENT ON COLUMN m06.declaration_versions.version_no IS 'Key';
COMMENT ON COLUMN m06.declaration_versions.payload_hash IS 'Hash proves no change since approval';
COMMENT ON COLUMN m06.declaration_versions.prepared_by IS 'Hash proves no change since approval';
COMMENT ON COLUMN m06.declaration_versions.approved_by IS 'Hash proves no change since approval';
COMMENT ON COLUMN m06.declaration_versions.approved_at IS 'Hash proves no change since approval';
COMMENT ON COLUMN m06.declaration_versions.kind IS 'ORIGINAL | CORRECTION | AMENDMENT';
COMMENT ON COLUMN m06.declaration_versions.reason IS 'ORIGINAL | CORRECTION | AMENDMENT';
COMMENT ON COLUMN m06.declaration_versions.sent_at IS 'ORIGINAL | CORRECTION | AMENDMENT';
COMMENT ON COLUMN m06.declaration_versions.reply IS 'ORIGINAL | CORRECTION | AMENDMENT';
CREATE INDEX ON m06.declaration_versions (tenant_id, company_id);
CREATE INDEX ON m06.declaration_versions (entry_id);
ALTER TABLE m06.declaration_versions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.declaration_versions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.authority_messages (
  authority_message_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id uuid NOT NULL,
  type text NOT NULL CHECK (type IN ('QUERY','EXAMINATION','PAYMENT_NOTICE','RELEASE','REJECTION')),
  received_at timestamptz NOT NULL,
  due_at timestamptz NOT NULL,
  text text,
  response text,
  responded_at timestamptz,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.authority_messages IS 'Queries, examinations, notices, releases. FRD M06 entity: authority_messages.';
COMMENT ON COLUMN m06.authority_messages.entry_id IS 'QUERY | EXAMINATION | PAYMENT_NOTICE | RELEASE | REJECTION';
COMMENT ON COLUMN m06.authority_messages.type IS 'QUERY | EXAMINATION | PAYMENT_NOTICE | RELEASE | REJECTION';
COMMENT ON COLUMN m06.authority_messages.received_at IS 'QUERY | EXAMINATION | PAYMENT_NOTICE | RELEASE | REJECTION';
COMMENT ON COLUMN m06.authority_messages.due_at IS 'QUERY | EXAMINATION | PAYMENT_NOTICE | RELEASE | REJECTION';
COMMENT ON COLUMN m06.authority_messages.text IS '—';
COMMENT ON COLUMN m06.authority_messages.response IS '—';
COMMENT ON COLUMN m06.authority_messages.responded_at IS '—';
CREATE INDEX ON m06.authority_messages (tenant_id, company_id);
CREATE INDEX ON m06.authority_messages (entry_id);
ALTER TABLE m06.authority_messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.authority_messages USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.customs_bonds (
  bond_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  type text NOT NULL CHECK (type IN ('TRANSIT','TEMPORARY','WAREHOUSE')),
  bank varchar(80) NOT NULL,
  face_value numeric(16,2) NOT NULL,
  expiry date NOT NULL,
  used numeric(16,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.customs_bonds IS 'Bonds and movements. FRD M06 entity: customs_bonds.';
COMMENT ON COLUMN m06.customs_bonds.bond_id IS 'TRANSIT | TEMPORARY | WAREHOUSE';
COMMENT ON COLUMN m06.customs_bonds.type IS 'TRANSIT | TEMPORARY | WAREHOUSE';
COMMENT ON COLUMN m06.customs_bonds.bank IS 'TRANSIT | TEMPORARY | WAREHOUSE';
COMMENT ON COLUMN m06.customs_bonds.face_value IS 'TRANSIT | TEMPORARY | WAREHOUSE';
COMMENT ON COLUMN m06.customs_bonds.expiry IS 'TRANSIT | TEMPORARY | WAREHOUSE';
COMMENT ON COLUMN m06.customs_bonds.used IS 'Sum of open movements';
CREATE INDEX ON m06.customs_bonds (tenant_id, company_id);
ALTER TABLE m06.customs_bonds ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.customs_bonds USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.duty_payments (
  duty_payment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id uuid NOT NULL,
  notice_no varchar(40) NOT NULL,
  amount numeric(16,2) NOT NULL,
  funding text NOT NULL CHECK (funding IN ('CUSTOMER_DIRECT','CREDIT','PREPAID')),
  prepaid_amount numeric(16,2) NOT NULL,
  prepared_by uuid NOT NULL,
  authorised_by uuid NOT NULL,
  payment_ref varchar(40) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.duty_payments IS 'Notices and payments. FRD M06 entity: duty_payments.';
COMMENT ON COLUMN m06.duty_payments.entry_id IS '—';
COMMENT ON COLUMN m06.duty_payments.notice_no IS '—';
COMMENT ON COLUMN m06.duty_payments.amount IS '—';
COMMENT ON COLUMN m06.duty_payments.funding IS 'CUSTOMER_DIRECT | CREDIT | PREPAID';
COMMENT ON COLUMN m06.duty_payments.prepaid_amount IS 'CUSTOMER_DIRECT | CREDIT | PREPAID';
COMMENT ON COLUMN m06.duty_payments.prepared_by IS 'Different people';
COMMENT ON COLUMN m06.duty_payments.authorised_by IS 'Different people';
COMMENT ON COLUMN m06.duty_payments.payment_ref IS 'Different people';
CREATE INDEX ON m06.duty_payments (tenant_id, company_id);
CREATE INDEX ON m06.duty_payments (entry_id);
ALTER TABLE m06.duty_payments ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.duty_payments USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.regime_balances (
  regime_balance_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id uuid NOT NULL,
  line_id uuid NOT NULL,
  qty_open numeric(14,3) NOT NULL,
  due_date date NOT NULL,
  discharges jsonb,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.regime_balances IS 'Goods still under a regime. FRD M06 entity: regime_balances.';
COMMENT ON COLUMN m06.regime_balances.entry_id IS '—';
COMMENT ON COLUMN m06.regime_balances.line_id IS '—';
COMMENT ON COLUMN m06.regime_balances.qty_open IS '—';
COMMENT ON COLUMN m06.regime_balances.due_date IS '—';
COMMENT ON COLUMN m06.regime_balances.discharges IS 'Type, entry, quantity, date';
CREATE INDEX ON m06.regime_balances (tenant_id, company_id);
CREATE INDEX ON m06.regime_balances (entry_id);
CREATE INDEX ON m06.regime_balances (line_id);
ALTER TABLE m06.regime_balances ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.regime_balances USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.drawback_claims (
  import_entry_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  export_entry_id uuid NOT NULL,
  qty numeric(14,3) NOT NULL,
  rate numeric(5,2) NOT NULL,
  amount numeric(14,2) NOT NULL,
  status text NOT NULL CHECK (status IN ('SUBMITTED','UNDER_REVIEW','APPROVED','REFUNDED','REJECTED')),
  limit_date date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.drawback_claims IS 'Refund claims. FRD M06 entity: drawback_claims.';
COMMENT ON COLUMN m06.drawback_claims.import_entry_id IS '—';
COMMENT ON COLUMN m06.drawback_claims.export_entry_id IS '—';
COMMENT ON COLUMN m06.drawback_claims.qty IS '—';
COMMENT ON COLUMN m06.drawback_claims.rate IS '—';
COMMENT ON COLUMN m06.drawback_claims.amount IS '—';
COMMENT ON COLUMN m06.drawback_claims.status IS 'SUBMITTED | UNDER_REVIEW | APPROVED | REFUNDED | REJECTED';
COMMENT ON COLUMN m06.drawback_claims.limit_date IS 'SUBMITTED | UNDER_REVIEW | APPROVED | REFUNDED | REJECTED';
CREATE INDEX ON m06.drawback_claims (tenant_id, company_id);
CREATE INDEX ON m06.drawback_claims (status);
ALTER TABLE m06.drawback_claims ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.drawback_claims USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.penalties (
  penalty_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entry_id uuid NOT NULL,
  authority_ref varchar(40) NOT NULL,
  type text NOT NULL,
  basis varchar(60) NOT NULL,
  amount numeric(14,2) NOT NULL,
  deadline date NOT NULL,
  borne_by text NOT NULL CHECK (borne_by IN ('CUSTOMER','EARLY_ARRIVE')),
  reason varchar(255) NOT NULL,
  appeal_ref varchar(40),
  hearing_date date,
  outcome text CHECK (outcome IN ('RECORDED','APPEALED','DECIDED','PAID','CLOSED')),
  status text CHECK (status IN ('RECORDED','APPEALED','DECIDED','PAID','CLOSED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.penalties IS 'Penalties and appeals. FRD M06 entity: penalties.';
COMMENT ON COLUMN m06.penalties.entry_id IS 'Deadline from cc_legal_periods';
COMMENT ON COLUMN m06.penalties.authority_ref IS 'Deadline from cc_legal_periods';
COMMENT ON COLUMN m06.penalties.type IS 'Deadline from cc_legal_periods';
COMMENT ON COLUMN m06.penalties.basis IS 'Deadline from cc_legal_periods';
COMMENT ON COLUMN m06.penalties.amount IS 'Deadline from cc_legal_periods';
COMMENT ON COLUMN m06.penalties.deadline IS 'Deadline from cc_legal_periods';
COMMENT ON COLUMN m06.penalties.borne_by IS 'CUSTOMER | EARLY_ARRIVE';
COMMENT ON COLUMN m06.penalties.reason IS 'CUSTOMER | EARLY_ARRIVE';
COMMENT ON COLUMN m06.penalties.appeal_ref IS 'RECORDED | APPEALED | DECIDED | PAID | CLOSED';
COMMENT ON COLUMN m06.penalties.hearing_date IS 'RECORDED | APPEALED | DECIDED | PAID | CLOSED';
COMMENT ON COLUMN m06.penalties.outcome IS 'RECORDED | APPEALED | DECIDED | PAID | CLOSED';
COMMENT ON COLUMN m06.penalties.status IS 'RECORDED | APPEALED | DECIDED | PAID | CLOSED';
CREATE INDEX ON m06.penalties (tenant_id, company_id);
CREATE INDEX ON m06.penalties (entry_id);
CREATE INDEX ON m06.penalties (status);
ALTER TABLE m06.penalties ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.penalties USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m06.cc_legal_periods (
  cc_legal_period_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country varchar(2) NOT NULL,
  kind text NOT NULL,
  days integer NOT NULL,
  basis varchar(60) NOT NULL,
  source_ref varchar(80) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m06.cc_legal_periods IS 'Legal periods per country (tenant table). FRD M06 entity: cc_legal_periods.';
COMMENT ON COLUMN m06.cc_legal_periods.country IS 'PENALTY_PAY | APPEAL | DRAWBACK | TEMP_IMPORT …';
COMMENT ON COLUMN m06.cc_legal_periods.kind IS 'PENALTY_PAY | APPEAL | DRAWBACK | TEMP_IMPORT …';
COMMENT ON COLUMN m06.cc_legal_periods.days IS 'PENALTY_PAY | APPEAL | DRAWBACK | TEMP_IMPORT …';
COMMENT ON COLUMN m06.cc_legal_periods.basis IS 'PENALTY_PAY | APPEAL | DRAWBACK | TEMP_IMPORT …';
COMMENT ON COLUMN m06.cc_legal_periods.source_ref IS 'PENALTY_PAY | APPEAL | DRAWBACK | TEMP_IMPORT …';
CREATE INDEX ON m06.cc_legal_periods (tenant_id, company_id);
ALTER TABLE m06.cc_legal_periods ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m06.cc_legal_periods USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M06
ALTER TABLE m06.customs_entry_lines ADD FOREIGN KEY (entry_id) REFERENCES m06.customs_entries;
ALTER TABLE m06.entry_documents ADD FOREIGN KEY (entry_id) REFERENCES m06.customs_entries;
ALTER TABLE m06.tariff_codes ADD FOREIGN KEY (version_id) REFERENCES m06.tariff_versions;
ALTER TABLE m06.declaration_versions ADD FOREIGN KEY (entry_id) REFERENCES m06.customs_entries;
ALTER TABLE m06.authority_messages ADD FOREIGN KEY (entry_id) REFERENCES m06.customs_entries;
ALTER TABLE m06.duty_payments ADD FOREIGN KEY (entry_id) REFERENCES m06.customs_entries;
ALTER TABLE m06.regime_balances ADD FOREIGN KEY (entry_id) REFERENCES m06.customs_entries;
ALTER TABLE m06.regime_balances ADD FOREIGN KEY (line_id) REFERENCES m06.customs_entry_lines;
ALTER TABLE m06.penalties ADD FOREIGN KEY (entry_id) REFERENCES m06.customs_entries;

CREATE TABLE m06.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m06.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m06.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m06.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m06.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M07 Trade Compliance (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m07;
COMMENT ON SCHEMA m07 IS 'M07 Trade Compliance. Only this module writes here; others use its API and events.';

CREATE TABLE m07.saber_product_certs (
  pcoc_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version integer NOT NULL,
  tenant_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  name_en varchar(255) NOT NULL,
  name_ar varchar(255) NOT NULL,
  brand varchar(100) NOT NULL,
  model varchar(100) NOT NULL,
  hs_code varchar(12) NOT NULL,
  regulation_code varchar(20) NOT NULL,
  route text NOT NULL,
  risk_level varchar(20) NOT NULL,
  cert_type text NOT NULL CHECK (cert_type IN ('PCOC','SDOC','TYPE_APPROVAL')),
  cert_number varchar(50) NOT NULL,
  cab_name varchar(100) NOT NULL,
  issue_date date NOT NULL,
  expiry_date date NOT NULL,
  saber_checked_at timestamptz NOT NULL,
  saber_result text NOT NULL CHECK (saber_result IN ('MATCH','DIFFERENCE','NOT_FOUND')),
  status text NOT NULL CHECK (status IN ('PENDING','ACTIVE','EXPIRING','EXPIRED','SUPERSEDED','REVOKED')),
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.saber_product_certs IS 'Product certificates. FRD M07 entity: saber_product_certs.';
COMMENT ON COLUMN m07.saber_product_certs.pcoc_id IS 'Key';
COMMENT ON COLUMN m07.saber_product_certs.version IS 'Key';
COMMENT ON COLUMN m07.saber_product_certs.tenant_id IS 'Importer of record';
COMMENT ON COLUMN m07.saber_product_certs.customer_id IS 'Importer of record';
COMMENT ON COLUMN m07.saber_product_certs.name_en IS '—';
COMMENT ON COLUMN m07.saber_product_certs.name_ar IS '—';
COMMENT ON COLUMN m07.saber_product_certs.brand IS '—';
COMMENT ON COLUMN m07.saber_product_certs.model IS '—';
COMMENT ON COLUMN m07.saber_product_certs.hs_code IS 'National length';
COMMENT ON COLUMN m07.saber_product_certs.regulation_code IS 'SELF_DECLARATION | CONFORMITY_BODY; as SABER shows';
COMMENT ON COLUMN m07.saber_product_certs.route IS 'SELF_DECLARATION | CONFORMITY_BODY; as SABER shows';
COMMENT ON COLUMN m07.saber_product_certs.risk_level IS 'SELF_DECLARATION | CONFORMITY_BODY; as SABER shows';
COMMENT ON COLUMN m07.saber_product_certs.cert_type IS 'PCOC | SDOC | TYPE_APPROVAL';
COMMENT ON COLUMN m07.saber_product_certs.cert_number IS 'PCOC | SDOC | TYPE_APPROVAL';
COMMENT ON COLUMN m07.saber_product_certs.cab_name IS 'PCOC | SDOC | TYPE_APPROVAL';
COMMENT ON COLUMN m07.saber_product_certs.issue_date IS 'From the certificate';
COMMENT ON COLUMN m07.saber_product_certs.expiry_date IS 'From the certificate';
COMMENT ON COLUMN m07.saber_product_certs.saber_checked_at IS 'MATCH | DIFFERENCE | NOT_FOUND';
COMMENT ON COLUMN m07.saber_product_certs.saber_result IS 'MATCH | DIFFERENCE | NOT_FOUND';
COMMENT ON COLUMN m07.saber_product_certs.status IS 'PENDING | ACTIVE | EXPIRING | EXPIRED | SUPERSEDED | REVOKED';
COMMENT ON COLUMN m07.saber_product_certs.tenant_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. Importer of record';
CREATE INDEX ON m07.saber_product_certs (tenant_id, company_id);
CREATE INDEX ON m07.saber_product_certs (customer_id);
CREATE INDEX ON m07.saber_product_certs (tenant_id);
CREATE INDEX ON m07.saber_product_certs (status);
ALTER TABLE m07.saber_product_certs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.saber_product_certs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.saber_shipment_certs (
  scoc_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  entry_id uuid NOT NULL,
  lines jsonb NOT NULL,
  deadline timestamptz NOT NULL,
  submitted_at timestamptz NOT NULL,
  issued_at timestamptz NOT NULL,
  scoc_number varchar(50),
  reject_reason varchar(255),
  status text NOT NULL CHECK (status IN ('DRAFT','SUBMITTED','ISSUED','REJECTED','USED','CANCELLED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.saber_shipment_certs IS 'Shipment certificate requests. FRD M07 entity: saber_shipment_certs.';
COMMENT ON COLUMN m07.saber_shipment_certs.scoc_id IS '—';
COMMENT ON COLUMN m07.saber_shipment_certs.job_id IS '—';
COMMENT ON COLUMN m07.saber_shipment_certs.entry_id IS '—';
COMMENT ON COLUMN m07.saber_shipment_certs.lines IS 'Product, model, quantity, PCoC version';
COMMENT ON COLUMN m07.saber_shipment_certs.deadline IS 'Deadline from ETD';
COMMENT ON COLUMN m07.saber_shipment_certs.submitted_at IS 'Deadline from ETD';
COMMENT ON COLUMN m07.saber_shipment_certs.issued_at IS 'Deadline from ETD';
COMMENT ON COLUMN m07.saber_shipment_certs.scoc_number IS 'From SABER';
COMMENT ON COLUMN m07.saber_shipment_certs.reject_reason IS 'From SABER';
COMMENT ON COLUMN m07.saber_shipment_certs.status IS 'DRAFT | SUBMITTED | ISSUED | REJECTED | USED | CANCELLED';
CREATE INDEX ON m07.saber_shipment_certs (tenant_id, company_id);
CREATE INDEX ON m07.saber_shipment_certs (status);
ALTER TABLE m07.saber_shipment_certs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.saber_shipment_certs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.goods_rules (
  rule_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version integer NOT NULL,
  country varchar(2) NOT NULL,
  direction text NOT NULL CHECK (direction IN ('IMPORT','EXPORT','TRANSIT')),
  hs_from varchar(12) NOT NULL,
  hs_to varchar(12) NOT NULL,
  origin varchar(2) NOT NULL,
  category text NOT NULL CHECK (category IN ('PROHIBITED','RESTRICTED','CONDITIONAL','CONTROLLED')),
  agency varchar(30) NOT NULL,
  permit_type varchar(30) NOT NULL,
  source_ref varchar(120) NOT NULL,
  effective_from date NOT NULL,
  effective_to date NOT NULL,
  status text NOT NULL CHECK (status IN ('DRAFT','PENDING','ACTIVE','ENDED')),
  approved_by uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.goods_rules IS 'Restricted and prohibited goods. FRD M07 entity: goods_rules.';
COMMENT ON COLUMN m07.goods_rules.rule_id IS 'Key';
COMMENT ON COLUMN m07.goods_rules.version IS 'Key';
COMMENT ON COLUMN m07.goods_rules.country IS 'IMPORT | EXPORT | TRANSIT';
COMMENT ON COLUMN m07.goods_rules.direction IS 'IMPORT | EXPORT | TRANSIT';
COMMENT ON COLUMN m07.goods_rules.hs_from IS 'IMPORT | EXPORT | TRANSIT';
COMMENT ON COLUMN m07.goods_rules.hs_to IS 'IMPORT | EXPORT | TRANSIT';
COMMENT ON COLUMN m07.goods_rules.origin IS 'IMPORT | EXPORT | TRANSIT';
COMMENT ON COLUMN m07.goods_rules.category IS 'PROHIBITED | RESTRICTED | CONDITIONAL | CONTROLLED';
COMMENT ON COLUMN m07.goods_rules.agency IS 'PROHIBITED | RESTRICTED | CONDITIONAL | CONTROLLED';
COMMENT ON COLUMN m07.goods_rules.permit_type IS 'PROHIBITED | RESTRICTED | CONDITIONAL | CONTROLLED';
COMMENT ON COLUMN m07.goods_rules.source_ref IS 'Official source';
COMMENT ON COLUMN m07.goods_rules.effective_from IS 'Official source';
COMMENT ON COLUMN m07.goods_rules.effective_to IS 'Official source';
COMMENT ON COLUMN m07.goods_rules.status IS 'DRAFT | PENDING | ACTIVE | ENDED';
COMMENT ON COLUMN m07.goods_rules.approved_by IS 'DRAFT | PENDING | ACTIVE | ENDED';
CREATE INDEX ON m07.goods_rules (tenant_id, company_id);
CREATE INDEX ON m07.goods_rules (status);
ALTER TABLE m07.goods_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.goods_rules USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.goods_checks (
  check_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  record_type text NOT NULL CHECK (record_type IN ('QUOTE','JOB','ENTRY','MANUAL')),
  record_id uuid NOT NULL,
  hs_code varchar(12) NOT NULL,
  result text NOT NULL CHECK (result IN ('CLEAR','RESTRICTED','CONDITIONAL','CONTROLLED','PROHIBITED')),
  rule_id uuid NOT NULL,
  rule_version integer NOT NULL,
  exception_by uuid,
  exception_reason varchar(255),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.goods_checks IS 'Check results on records. FRD M07 entity: goods_checks.';
COMMENT ON COLUMN m07.goods_checks.check_id IS 'QUOTE | JOB | ENTRY | MANUAL';
COMMENT ON COLUMN m07.goods_checks.record_type IS 'QUOTE | JOB | ENTRY | MANUAL';
COMMENT ON COLUMN m07.goods_checks.record_id IS 'QUOTE | JOB | ENTRY | MANUAL';
COMMENT ON COLUMN m07.goods_checks.hs_code IS 'CLEAR | RESTRICTED | CONDITIONAL | CONTROLLED | PROHIBITED';
COMMENT ON COLUMN m07.goods_checks.result IS 'CLEAR | RESTRICTED | CONDITIONAL | CONTROLLED | PROHIBITED';
COMMENT ON COLUMN m07.goods_checks.rule_id IS 'CLEAR | RESTRICTED | CONDITIONAL | CONTROLLED | PROHIBITED';
COMMENT ON COLUMN m07.goods_checks.rule_version IS 'CLEAR | RESTRICTED | CONDITIONAL | CONTROLLED | PROHIBITED';
COMMENT ON COLUMN m07.goods_checks.exception_by IS 'Restricted only';
COMMENT ON COLUMN m07.goods_checks.exception_reason IS 'Restricted only';
CREATE INDEX ON m07.goods_checks (tenant_id, company_id);
CREATE INDEX ON m07.goods_checks (rule_id);
ALTER TABLE m07.goods_checks ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.goods_checks USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.screening_events (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  record_type text NOT NULL,
  record_id uuid NOT NULL,
  party_name varchar(255) NOT NULL,
  party_role text NOT NULL,
  party_hash varchar(64) NOT NULL,
  lists_screened jsonb NOT NULL,
  highest_score numeric(5,2) NOT NULL,
  hit_list varchar(100) NOT NULL,
  hit_entry_ref varchar(100) NOT NULL,
  match_reason text NOT NULL,
  decision text NOT NULL CHECK (decision IN ('PENDING_REVIEW','CLEAR','FALSE_POSITIVE','CONFIRMED_HIT')),
  decided_by uuid NOT NULL,
  decided_at timestamptz NOT NULL,
  reason text NOT NULL,
  screened_at timestamptz NOT NULL,
  retain_until date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.screening_events IS 'Every screening (immutable). FRD M07 entity: screening_events.';
COMMENT ON COLUMN m07.screening_events.event_id IS '—';
COMMENT ON COLUMN m07.screening_events.record_type IS '—';
COMMENT ON COLUMN m07.screening_events.record_id IS '—';
COMMENT ON COLUMN m07.screening_events.party_name IS 'Hash decides reuse';
COMMENT ON COLUMN m07.screening_events.party_role IS 'Hash decides reuse';
COMMENT ON COLUMN m07.screening_events.party_hash IS 'Hash decides reuse';
COMMENT ON COLUMN m07.screening_events.lists_screened IS 'List IDs and versions';
COMMENT ON COLUMN m07.screening_events.highest_score IS '—';
COMMENT ON COLUMN m07.screening_events.hit_list IS '—';
COMMENT ON COLUMN m07.screening_events.hit_entry_ref IS '—';
COMMENT ON COLUMN m07.screening_events.match_reason IS '—';
COMMENT ON COLUMN m07.screening_events.decision IS 'PENDING_REVIEW | CLEAR | FALSE_POSITIVE | CONFIRMED_HIT';
COMMENT ON COLUMN m07.screening_events.decided_by IS 'PENDING_REVIEW | CLEAR | FALSE_POSITIVE | CONFIRMED_HIT';
COMMENT ON COLUMN m07.screening_events.decided_at IS 'PENDING_REVIEW | CLEAR | FALSE_POSITIVE | CONFIRMED_HIT';
COMMENT ON COLUMN m07.screening_events.reason IS 'PENDING_REVIEW | CLEAR | FALSE_POSITIVE | CONFIRMED_HIT';
COMMENT ON COLUMN m07.screening_events.screened_at IS 'At least 10 years (proposed)';
COMMENT ON COLUMN m07.screening_events.retain_until IS 'At least 10 years (proposed)';
CREATE INDEX ON m07.screening_events (tenant_id, company_id);
ALTER TABLE m07.screening_events ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.screening_events USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.list_versions (
  list_version_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  list_id varchar(30) NOT NULL,
  version varchar(40) NOT NULL,
  received_at timestamptz NOT NULL,
  entries integer NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.list_versions IS 'Sanctions list versions. FRD M07 entity: list_versions.';
COMMENT ON COLUMN m07.list_versions.list_id IS 'From the provider';
COMMENT ON COLUMN m07.list_versions.version IS 'From the provider';
COMMENT ON COLUMN m07.list_versions.received_at IS 'From the provider';
COMMENT ON COLUMN m07.list_versions.entries IS 'From the provider';
CREATE INDEX ON m07.list_versions (tenant_id, company_id);
ALTER TABLE m07.list_versions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.list_versions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.screening_reports (
  screening_report_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL,
  channel varchar(60) NOT NULL,
  due_at timestamptz NOT NULL,
  sent_at timestamptz NOT NULL,
  reference varchar(60) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.screening_reports IS 'Reports of confirmed matches. FRD M07 entity: screening_reports.';
COMMENT ON COLUMN m07.screening_reports.event_id IS 'Visible to CMG and DIR only';
COMMENT ON COLUMN m07.screening_reports.channel IS 'Visible to CMG and DIR only';
COMMENT ON COLUMN m07.screening_reports.due_at IS 'Visible to CMG and DIR only';
COMMENT ON COLUMN m07.screening_reports.sent_at IS 'Visible to CMG and DIR only';
COMMENT ON COLUMN m07.screening_reports.reference IS 'Visible to CMG and DIR only';
CREATE INDEX ON m07.screening_reports (tenant_id, company_id);
CREATE INDEX ON m07.screening_reports (event_id);
ALTER TABLE m07.screening_reports ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.screening_reports USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.country_measures (
  country_measure_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country varchar(2) NOT NULL,
  regime varchar(30) NOT NULL,
  measure text NOT NULL CHECK (measure IN ('EMBARGO','SECTORAL','ARMS')),
  start_date date NOT NULL,
  end_date date NOT NULL,
  source_ref varchar(120) NOT NULL,
  exemptions jsonb,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.country_measures IS 'Country-level measures from the feeds. FRD M07 entity: country_measures.';
COMMENT ON COLUMN m07.country_measures.country IS 'EMBARGO | SECTORAL | ARMS';
COMMENT ON COLUMN m07.country_measures.regime IS 'EMBARGO | SECTORAL | ARMS';
COMMENT ON COLUMN m07.country_measures.measure IS 'EMBARGO | SECTORAL | ARMS';
COMMENT ON COLUMN m07.country_measures.start_date IS 'EMBARGO | SECTORAL | ARMS';
COMMENT ON COLUMN m07.country_measures.end_date IS 'EMBARGO | SECTORAL | ARMS';
COMMENT ON COLUMN m07.country_measures.source_ref IS 'EMBARGO | SECTORAL | ARMS';
COMMENT ON COLUMN m07.country_measures.exemptions IS 'Exemption, legal basis, approver';
CREATE INDEX ON m07.country_measures (tenant_id, company_id);
ALTER TABLE m07.country_measures ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.country_measures USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.export_controls (
  export_control_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_ref varchar(60) NOT NULL,
  hs_code varchar(12) NOT NULL,
  control_no varchar(20) NOT NULL,
  control_list varchar(30) NOT NULL,
  licence_rule jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.export_controls IS 'Control classification. FRD M07 entity: export_controls.';
COMMENT ON COLUMN m07.export_controls.product_ref IS '—';
COMMENT ON COLUMN m07.export_controls.hs_code IS '—';
COMMENT ON COLUMN m07.export_controls.control_no IS '—';
COMMENT ON COLUMN m07.export_controls.control_list IS '—';
COMMENT ON COLUMN m07.export_controls.licence_rule IS 'By destination and end use';
CREATE INDEX ON m07.export_controls (tenant_id, company_id);
ALTER TABLE m07.export_controls ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.export_controls USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.agreements (
  agreement_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name varchar(80) NOT NULL,
  members text[] NOT NULL,
  in_force_from date NOT NULL,
  proof_types text[] NOT NULL,
  schedule_ref varchar(120) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.agreements IS 'Agreements in force. FRD M07 entity: agreements.';
COMMENT ON COLUMN m07.agreements.agreement_id IS '—';
COMMENT ON COLUMN m07.agreements.name IS '—';
COMMENT ON COLUMN m07.agreements.members IS '—';
COMMENT ON COLUMN m07.agreements.in_force_from IS '—';
COMMENT ON COLUMN m07.agreements.proof_types IS 'Accepted certificates';
COMMENT ON COLUMN m07.agreements.schedule_ref IS 'Accepted certificates';
CREATE INDEX ON m07.agreements (tenant_id, company_id);
ALTER TABLE m07.agreements ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.agreements USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.origin_rules (
  origin_rule_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agreement_id uuid NOT NULL,
  hs_from varchar(12) NOT NULL,
  hs_to varchar(12) NOT NULL,
  criterion text NOT NULL CHECK (criterion IN ('WHOLLY_OBTAINED','CTH','VALUE_ADDED')),
  threshold_pct numeric(5,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.origin_rules IS 'Rules of origin by code. FRD M07 entity: origin_rules.';
COMMENT ON COLUMN m07.origin_rules.agreement_id IS 'WHOLLY_OBTAINED | CTH | VALUE_ADDED';
COMMENT ON COLUMN m07.origin_rules.hs_from IS 'WHOLLY_OBTAINED | CTH | VALUE_ADDED';
COMMENT ON COLUMN m07.origin_rules.hs_to IS 'WHOLLY_OBTAINED | CTH | VALUE_ADDED';
COMMENT ON COLUMN m07.origin_rules.criterion IS 'WHOLLY_OBTAINED | CTH | VALUE_ADDED';
COMMENT ON COLUMN m07.origin_rules.threshold_pct IS 'WHOLLY_OBTAINED | CTH | VALUE_ADDED';
CREATE INDEX ON m07.origin_rules (tenant_id, company_id);
CREATE INDEX ON m07.origin_rules (agreement_id);
ALTER TABLE m07.origin_rules ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.origin_rules USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.coo_register (
  coo_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  type text NOT NULL,
  issuer varchar(80) NOT NULL,
  number varchar(40) NOT NULL,
  issue_date date NOT NULL,
  exporter varchar(120) NOT NULL,
  coverage jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.coo_register IS 'Certificates of origin. FRD M07 entity: coo_register.';
COMMENT ON COLUMN m07.coo_register.coo_id IS '—';
COMMENT ON COLUMN m07.coo_register.type IS '—';
COMMENT ON COLUMN m07.coo_register.issuer IS '—';
COMMENT ON COLUMN m07.coo_register.number IS '—';
COMMENT ON COLUMN m07.coo_register.issue_date IS '—';
COMMENT ON COLUMN m07.coo_register.exporter IS '—';
COMMENT ON COLUMN m07.coo_register.coverage IS 'Code, quantity, unit, used';
CREATE INDEX ON m07.coo_register (tenant_id, company_id);
ALTER TABLE m07.coo_register ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.coo_register USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.vat_classes (
  vat_class_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country varchar(2) NOT NULL,
  hs_code varchar(12) NOT NULL,
  vat_class text NOT NULL CHECK (vat_class IN ('STANDARD','ZERO','EXEMPT')),
  source_ref varchar(120) NOT NULL,
  valid_from date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.vat_classes IS 'VAT classes for imports. FRD M07 entity: vat_classes.';
COMMENT ON COLUMN m07.vat_classes.country IS 'STANDARD | ZERO | EXEMPT';
COMMENT ON COLUMN m07.vat_classes.hs_code IS 'STANDARD | ZERO | EXEMPT';
COMMENT ON COLUMN m07.vat_classes.vat_class IS 'STANDARD | ZERO | EXEMPT';
COMMENT ON COLUMN m07.vat_classes.source_ref IS 'STANDARD | ZERO | EXEMPT';
COMMENT ON COLUMN m07.vat_classes.valid_from IS 'STANDARD | ZERO | EXEMPT';
CREATE INDEX ON m07.vat_classes (tenant_id, company_id);
ALTER TABLE m07.vat_classes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.vat_classes USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.regulatory_changes (
  change_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title varchar(255) NOT NULL,
  source_ref varchar(255) NOT NULL,
  published date NOT NULL,
  effective date NOT NULL,
  scope jsonb NOT NULL,
  affected jsonb NOT NULL,
  task_status text NOT NULL CHECK (task_status IN ('MANUAL','AI_CONFIRMED')),
  done_at timestamptz NOT NULL,
  origin text NOT NULL CHECK (origin IN ('MANUAL','AI_CONFIRMED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.regulatory_changes IS 'Regulatory calendar. FRD M07 entity: regulatory_changes.';
COMMENT ON COLUMN m07.regulatory_changes.change_id IS '—';
COMMENT ON COLUMN m07.regulatory_changes.title IS '—';
COMMENT ON COLUMN m07.regulatory_changes.source_ref IS '—';
COMMENT ON COLUMN m07.regulatory_changes.published IS '—';
COMMENT ON COLUMN m07.regulatory_changes.effective IS '—';
COMMENT ON COLUMN m07.regulatory_changes.scope IS 'Codes, products, countries; customers and jobs';
COMMENT ON COLUMN m07.regulatory_changes.affected IS 'Codes, products, countries; customers and jobs';
COMMENT ON COLUMN m07.regulatory_changes.task_status IS 'MANUAL | AI_CONFIRMED';
COMMENT ON COLUMN m07.regulatory_changes.done_at IS 'MANUAL | AI_CONFIRMED';
COMMENT ON COLUMN m07.regulatory_changes.origin IS 'MANUAL | AI_CONFIRMED';
CREATE INDEX ON m07.regulatory_changes (tenant_id, company_id);
ALTER TABLE m07.regulatory_changes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.regulatory_changes USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.customer_platform_accounts (
  account_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  platform varchar(30) NOT NULL,
  country varchar(2) NOT NULL,
  holder varchar(120) NOT NULL,
  username varchar(120) NOT NULL,
  secret_ref varchar(120) NOT NULL,
  assigned_users uuid[] NOT NULL,
  consent_doc_id uuid NOT NULL,
  consent_at timestamptz NOT NULL,
  password_changed_at date NOT NULL,
  status text NOT NULL CHECK (status IN ('ACTIVE','REVOKED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.customer_platform_accounts IS 'Customers'' platform accounts (password in the vault). FRD M07 entity: customer_platform_accounts.';
COMMENT ON COLUMN m07.customer_platform_accounts.account_id IS '—';
COMMENT ON COLUMN m07.customer_platform_accounts.customer_id IS '—';
COMMENT ON COLUMN m07.customer_platform_accounts.platform IS '—';
COMMENT ON COLUMN m07.customer_platform_accounts.country IS '—';
COMMENT ON COLUMN m07.customer_platform_accounts.holder IS '—';
COMMENT ON COLUMN m07.customer_platform_accounts.username IS '—';
COMMENT ON COLUMN m07.customer_platform_accounts.secret_ref IS 'Pointer to the encrypted vault; the password is never in this table';
COMMENT ON COLUMN m07.customer_platform_accounts.assigned_users IS 'Customer consent';
COMMENT ON COLUMN m07.customer_platform_accounts.consent_doc_id IS 'Customer consent';
COMMENT ON COLUMN m07.customer_platform_accounts.consent_at IS 'Customer consent';
COMMENT ON COLUMN m07.customer_platform_accounts.password_changed_at IS 'ACTIVE | REVOKED';
COMMENT ON COLUMN m07.customer_platform_accounts.status IS 'ACTIVE | REVOKED';
CREATE INDEX ON m07.customer_platform_accounts (tenant_id, company_id);
CREATE INDEX ON m07.customer_platform_accounts (customer_id);
CREATE INDEX ON m07.customer_platform_accounts (status);
ALTER TABLE m07.customer_platform_accounts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.customer_platform_accounts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.secret_access_log (
  secret_access_log_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL,
  user_id uuid NOT NULL,
  action text NOT NULL CHECK (action IN ('REVEAL','AUTOMATED_USE')),
  reason varchar(255) NOT NULL,
  mfa_ok boolean NOT NULL,
  at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.secret_access_log IS 'Every reveal or automated use (append-only). FRD M07 entity: secret_access_log.';
COMMENT ON COLUMN m07.secret_access_log.account_id IS 'REVEAL | AUTOMATED_USE';
COMMENT ON COLUMN m07.secret_access_log.user_id IS 'REVEAL | AUTOMATED_USE';
COMMENT ON COLUMN m07.secret_access_log.action IS 'REVEAL | AUTOMATED_USE';
COMMENT ON COLUMN m07.secret_access_log.reason IS 'REVEAL | AUTOMATED_USE';
COMMENT ON COLUMN m07.secret_access_log.mfa_ok IS 'REVEAL | AUTOMATED_USE';
COMMENT ON COLUMN m07.secret_access_log.at IS 'REVEAL | AUTOMATED_USE';
COMMENT ON COLUMN m07.secret_access_log.user_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. REVEAL | AUTOMATED_USE';
CREATE INDEX ON m07.secret_access_log (tenant_id, company_id);
CREATE INDEX ON m07.secret_access_log (account_id);
CREATE INDEX ON m07.secret_access_log (user_id);
ALTER TABLE m07.secret_access_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.secret_access_log USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.customer_documents (
  customer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  doc_type varchar(30) NOT NULL,
  number varchar(60) NOT NULL,
  issuer varchar(80) NOT NULL,
  issue_date date NOT NULL,
  expiry_date date NOT NULL,
  file_id uuid NOT NULL,
  status text NOT NULL CHECK (status IN ('VALID','EXPIRING','EXPIRED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.customer_documents IS 'Customer documents. FRD M07 entity: customer_documents.';
COMMENT ON COLUMN m07.customer_documents.customer_id IS '—';
COMMENT ON COLUMN m07.customer_documents.doc_type IS '—';
COMMENT ON COLUMN m07.customer_documents.number IS '—';
COMMENT ON COLUMN m07.customer_documents.issuer IS '—';
COMMENT ON COLUMN m07.customer_documents.issue_date IS 'VALID | EXPIRING | EXPIRED';
COMMENT ON COLUMN m07.customer_documents.expiry_date IS 'VALID | EXPIRING | EXPIRED';
COMMENT ON COLUMN m07.customer_documents.file_id IS 'VALID | EXPIRING | EXPIRED';
COMMENT ON COLUMN m07.customer_documents.status IS 'VALID | EXPIRING | EXPIRED';
CREATE INDEX ON m07.customer_documents (tenant_id, company_id);
CREATE INDEX ON m07.customer_documents (status);
ALTER TABLE m07.customer_documents ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.customer_documents USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.agent_authorisations (
  grantor_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  grantee_id uuid NOT NULL,
  platform varchar(30) NOT NULL,
  country varchar(2) NOT NULL,
  scope jsonb NOT NULL,
  reference varchar(60) NOT NULL,
  valid_from date NOT NULL,
  valid_to date NOT NULL,
  file_id uuid NOT NULL,
  verified_on_platform boolean NOT NULL,
  status text NOT NULL CHECK (status IN ('VALID','EXPIRING','EXPIRED','REVOKED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.agent_authorisations IS 'Authorisations given and received. FRD M07 entity: agent_authorisations.';
COMMENT ON COLUMN m07.agent_authorisations.grantor_id IS 'Customer to Early Arrive, or Early Arrive to an agent';
COMMENT ON COLUMN m07.agent_authorisations.grantee_id IS 'Customer to Early Arrive, or Early Arrive to an agent';
COMMENT ON COLUMN m07.agent_authorisations.platform IS 'Customer to Early Arrive, or Early Arrive to an agent';
COMMENT ON COLUMN m07.agent_authorisations.country IS 'Customer to Early Arrive, or Early Arrive to an agent';
COMMENT ON COLUMN m07.agent_authorisations.scope IS 'Directions, ports, services';
COMMENT ON COLUMN m07.agent_authorisations.reference IS 'Directions, ports, services';
COMMENT ON COLUMN m07.agent_authorisations.valid_from IS 'Directions, ports, services';
COMMENT ON COLUMN m07.agent_authorisations.valid_to IS 'Directions, ports, services';
COMMENT ON COLUMN m07.agent_authorisations.file_id IS 'Directions, ports, services';
COMMENT ON COLUMN m07.agent_authorisations.verified_on_platform IS 'VALID | EXPIRING | EXPIRED | REVOKED';
COMMENT ON COLUMN m07.agent_authorisations.status IS 'VALID | EXPIRING | EXPIRED | REVOKED';
CREATE INDEX ON m07.agent_authorisations (tenant_id, company_id);
CREATE INDEX ON m07.agent_authorisations (status);
ALTER TABLE m07.agent_authorisations ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.agent_authorisations USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.customer_items (
  item_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  item_code varchar(60) NOT NULL,
  model varchar(100) NOT NULL,
  desc_en varchar(255) NOT NULL,
  desc_ar varchar(255) NOT NULL,
  hs_code varchar(12) NOT NULL,
  origin varchar(2) NOT NULL,
  unit varchar(5) NOT NULL,
  source text NOT NULL CHECK (source IN ('MANUAL','AI_EXTRACTED')),
  confirmed_by uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.customer_items IS 'The customer''s items. FRD M07 entity: customer_items.';
COMMENT ON COLUMN m07.customer_items.item_id IS '—';
COMMENT ON COLUMN m07.customer_items.customer_id IS '—';
COMMENT ON COLUMN m07.customer_items.item_code IS '—';
COMMENT ON COLUMN m07.customer_items.model IS '—';
COMMENT ON COLUMN m07.customer_items.desc_en IS '—';
COMMENT ON COLUMN m07.customer_items.desc_ar IS '—';
COMMENT ON COLUMN m07.customer_items.hs_code IS '—';
COMMENT ON COLUMN m07.customer_items.origin IS '—';
COMMENT ON COLUMN m07.customer_items.unit IS '—';
COMMENT ON COLUMN m07.customer_items.source IS 'MANUAL | AI_EXTRACTED';
COMMENT ON COLUMN m07.customer_items.confirmed_by IS 'MANUAL | AI_EXTRACTED';
CREATE INDEX ON m07.customer_items (tenant_id, company_id);
CREATE INDEX ON m07.customer_items (customer_id);
ALTER TABLE m07.customer_items ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.customer_items USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.item_certificates (
  item_certificate_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  item_id uuid NOT NULL,
  cert_kind text NOT NULL CHECK (cert_kind IN ('PCOC','SCOC','CONFORMITY','PERMIT','COO')),
  cert_id uuid NOT NULL,
  valid_to date NOT NULL,
  status text NOT NULL CHECK (status IN ('VALID','EXPIRING','EXPIRED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.item_certificates IS 'Certificates linked to items. FRD M07 entity: item_certificates.';
COMMENT ON COLUMN m07.item_certificates.item_id IS 'PCOC | SCOC | CONFORMITY | PERMIT | COO';
COMMENT ON COLUMN m07.item_certificates.cert_kind IS 'PCOC | SCOC | CONFORMITY | PERMIT | COO';
COMMENT ON COLUMN m07.item_certificates.cert_id IS 'PCOC | SCOC | CONFORMITY | PERMIT | COO';
COMMENT ON COLUMN m07.item_certificates.valid_to IS 'VALID | EXPIRING | EXPIRED';
COMMENT ON COLUMN m07.item_certificates.status IS 'VALID | EXPIRING | EXPIRED';
CREATE INDEX ON m07.item_certificates (tenant_id, company_id);
CREATE INDEX ON m07.item_certificates (item_id);
CREATE INDEX ON m07.item_certificates (status);
ALTER TABLE m07.item_certificates ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.item_certificates USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m07.certificate_balances (
  certificate_balance_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cert_kind text NOT NULL,
  cert_id uuid NOT NULL,
  unit varchar(5) NOT NULL,
  issued_qty numeric(14,3) NOT NULL,
  uses jsonb NOT NULL,
  left_qty numeric(14,3) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m07.certificate_balances IS 'Quantities on certificates (permits and certificates of origin read from their registers). FRD M07 entity: certificate_balances.';
COMMENT ON COLUMN m07.certificate_balances.cert_kind IS '—';
COMMENT ON COLUMN m07.certificate_balances.cert_id IS '—';
COMMENT ON COLUMN m07.certificate_balances.unit IS '—';
COMMENT ON COLUMN m07.certificate_balances.issued_qty IS '—';
COMMENT ON COLUMN m07.certificate_balances.uses IS 'Declaration, quantity, date, cancelled';
COMMENT ON COLUMN m07.certificate_balances.left_qty IS 'issued − uses not cancelled';
CREATE INDEX ON m07.certificate_balances (tenant_id, company_id);
ALTER TABLE m07.certificate_balances ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m07.certificate_balances USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M07
ALTER TABLE m07.saber_product_certs ADD FOREIGN KEY (customer_id) REFERENCES m07.customer_documents;
ALTER TABLE m07.goods_checks ADD FOREIGN KEY (rule_id) REFERENCES m07.goods_rules;
ALTER TABLE m07.screening_reports ADD FOREIGN KEY (event_id) REFERENCES m07.screening_events;
ALTER TABLE m07.origin_rules ADD FOREIGN KEY (agreement_id) REFERENCES m07.agreements;
ALTER TABLE m07.customer_platform_accounts ADD FOREIGN KEY (customer_id) REFERENCES m07.customer_documents;
ALTER TABLE m07.secret_access_log ADD FOREIGN KEY (account_id) REFERENCES m07.customer_platform_accounts;
ALTER TABLE m07.customer_items ADD FOREIGN KEY (customer_id) REFERENCES m07.customer_documents;
ALTER TABLE m07.item_certificates ADD FOREIGN KEY (item_id) REFERENCES m07.customer_items;

CREATE TABLE m07.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m07.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m07.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m07.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m07.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M19 Finance and Accounting (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m19;
COMMENT ON SCHEMA m19 IS 'M19 Finance and Accounting. Only this module writes here; others use its API and events.';

CREATE TABLE m19.gl_journals (
  journal_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  journal_number varchar(20) NOT NULL,
  company_id uuid NOT NULL,
  period_id uuid NOT NULL,
  journal_date date NOT NULL,
  source_module text NOT NULL,
  source_doc_id uuid NOT NULL,
  reverses_id uuid NOT NULL,
  currency_code char(3) NOT NULL,
  exchange_rate numeric(14,6) NOT NULL,
  rate_source varchar(30) NOT NULL,
  status text NOT NULL CHECK (status IN ('DRAFT','POSTED','REVERSED')),
  created_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  tenant_id uuid NOT NULL,
  branch_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.gl_journals IS 'Journals. FRD M19 entity: gl_journals and gl_journal_lines.';
COMMENT ON COLUMN m19.gl_journals.journal_id IS 'JV-COMPANY-YYYY-NNNNNN';
COMMENT ON COLUMN m19.gl_journals.journal_number IS 'JV-COMPANY-YYYY-NNNNNN';
COMMENT ON COLUMN m19.gl_journals.company_id IS 'JV-COMPANY-YYYY-NNNNNN';
COMMENT ON COLUMN m19.gl_journals.period_id IS 'JV-COMPANY-YYYY-NNNNNN';
COMMENT ON COLUMN m19.gl_journals.journal_date IS 'JV-COMPANY-YYYY-NNNNNN';
COMMENT ON COLUMN m19.gl_journals.source_module IS 'Source document posts once';
COMMENT ON COLUMN m19.gl_journals.source_doc_id IS 'Source document posts once';
COMMENT ON COLUMN m19.gl_journals.reverses_id IS 'Source document posts once';
COMMENT ON COLUMN m19.gl_journals.currency_code IS '1.0 for SAR';
COMMENT ON COLUMN m19.gl_journals.exchange_rate IS '1.0 for SAR';
COMMENT ON COLUMN m19.gl_journals.rate_source IS '1.0 for SAR';
COMMENT ON COLUMN m19.gl_journals.status IS 'DRAFT | POSTED | REVERSED';
COMMENT ON COLUMN m19.gl_journals.created_by IS 'DRAFT | POSTED | REVERSED';
COMMENT ON COLUMN m19.gl_journals.approved_by IS 'DRAFT | POSTED | REVERSED';
CREATE INDEX ON m19.gl_journals (tenant_id, company_id);
CREATE INDEX ON m19.gl_journals (company_id);
CREATE INDEX ON m19.gl_journals (status);
ALTER TABLE m19.gl_journals ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.gl_journals USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.gl_journal_lines (
  gl_journal_line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  journal_id uuid NOT NULL,
  line_no integer NOT NULL,
  account_code varchar(13) NOT NULL,
  debit numeric(16,2) NOT NULL,
  credit numeric(16,2) NOT NULL,
  tax_code varchar(10) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.gl_journal_lines IS 'Journals. FRD M19 entity: gl_journals and gl_journal_lines.';
COMMENT ON COLUMN m19.gl_journal_lines.journal_id IS 'Sum of debits = sum of credits';
COMMENT ON COLUMN m19.gl_journal_lines.line_no IS 'Sum of debits = sum of credits';
COMMENT ON COLUMN m19.gl_journal_lines.account_code IS 'Sum of debits = sum of credits';
COMMENT ON COLUMN m19.gl_journal_lines.debit IS 'Sum of debits = sum of credits';
COMMENT ON COLUMN m19.gl_journal_lines.credit IS 'Sum of debits = sum of credits';
COMMENT ON COLUMN m19.gl_journal_lines.tax_code IS 'Sum of debits = sum of credits';
CREATE INDEX ON m19.gl_journal_lines (tenant_id, company_id);
CREATE INDEX ON m19.gl_journal_lines (journal_id);
ALTER TABLE m19.gl_journal_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.gl_journal_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.gl_periods (
  company_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period_code varchar(7) NOT NULL,
  start date NOT NULL,
  "end" date NOT NULL,
  status text NOT NULL CHECK (status IN ('OPEN','SOFT_CLOSED','HARD_CLOSED')),
  is_adjustment boolean NOT NULL,
  tenant_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.gl_periods IS 'Periods and rates. FRD M19 entity: gl_periods and gl_rates.';
COMMENT ON COLUMN m19.gl_periods.company_id IS 'OPEN | SOFT_CLOSED | HARD_CLOSED';
COMMENT ON COLUMN m19.gl_periods.period_code IS 'OPEN | SOFT_CLOSED | HARD_CLOSED';
COMMENT ON COLUMN m19.gl_periods.start IS 'OPEN | SOFT_CLOSED | HARD_CLOSED';
COMMENT ON COLUMN m19.gl_periods."end" IS 'OPEN | SOFT_CLOSED | HARD_CLOSED';
COMMENT ON COLUMN m19.gl_periods.status IS 'OPEN | SOFT_CLOSED | HARD_CLOSED';
COMMENT ON COLUMN m19.gl_periods.is_adjustment IS 'OPEN | SOFT_CLOSED | HARD_CLOSED';
CREATE INDEX ON m19.gl_periods (tenant_id, company_id);
CREATE INDEX ON m19.gl_periods (status);
ALTER TABLE m19.gl_periods ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.gl_periods USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.gl_rates (
  gl_rate_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  currency char(3) NOT NULL,
  rate_date date NOT NULL,
  rate numeric(14,6) NOT NULL,
  source varchar(30) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.gl_rates IS 'Periods and rates. FRD M19 entity: gl_periods and gl_rates.';
COMMENT ON COLUMN m19.gl_rates.currency IS 'Per company source';
COMMENT ON COLUMN m19.gl_rates.rate_date IS 'Per company source';
COMMENT ON COLUMN m19.gl_rates.rate IS 'Per company source';
COMMENT ON COLUMN m19.gl_rates.source IS 'Per company source';
CREATE INDEX ON m19.gl_rates (tenant_id, company_id);
ALTER TABLE m19.gl_rates ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.gl_rates USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.ar_items (
  customer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  due_date date NOT NULL,
  amount numeric(16,2) NOT NULL,
  open_amount numeric(16,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.ar_items IS 'Receivables. FRD M19 entity: ar_items, ar_receipts and cod_liabilities.';
COMMENT ON COLUMN m19.ar_items.customer_id IS 'From M20';
COMMENT ON COLUMN m19.ar_items.invoice_id IS 'From M20';
COMMENT ON COLUMN m19.ar_items.due_date IS 'From M20';
COMMENT ON COLUMN m19.ar_items.amount IS 'From M20';
COMMENT ON COLUMN m19.ar_items.open_amount IS 'From M20';
CREATE INDEX ON m19.ar_items (tenant_id, company_id);
CREATE INDEX ON m19.ar_items (invoice_id);
ALTER TABLE m19.ar_items ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.ar_items USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.ar_receipts (
  receipt_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bank_ref varchar(60) NOT NULL,
  amount numeric(16,2) NOT NULL,
  allocated numeric(16,2) NOT NULL,
  suspense boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.ar_receipts IS 'Receivables. FRD M19 entity: ar_items, ar_receipts and cod_liabilities.';
COMMENT ON COLUMN m19.ar_receipts.receipt_id IS '—';
COMMENT ON COLUMN m19.ar_receipts.bank_ref IS '—';
COMMENT ON COLUMN m19.ar_receipts.amount IS '—';
COMMENT ON COLUMN m19.ar_receipts.allocated IS '—';
COMMENT ON COLUMN m19.ar_receipts.suspense IS '—';
CREATE INDEX ON m19.ar_receipts (tenant_id, company_id);
ALTER TABLE m19.ar_receipts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.ar_receipts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.cod_liabilities (
  seller_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL,
  collected numeric(12,2) NOT NULL,
  fees_netted numeric(12,2) NOT NULL,
  net_owed numeric(12,2) NOT NULL,
  transfer_on date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.cod_liabilities IS 'Receivables. FRD M19 entity: ar_items, ar_receipts and cod_liabilities.';
COMMENT ON COLUMN m19.cod_liabilities.seller_id IS 'Liability, never revenue';
COMMENT ON COLUMN m19.cod_liabilities.trip_id IS 'Liability, never revenue';
COMMENT ON COLUMN m19.cod_liabilities.collected IS 'Liability, never revenue';
COMMENT ON COLUMN m19.cod_liabilities.fees_netted IS 'Liability, never revenue';
COMMENT ON COLUMN m19.cod_liabilities.net_owed IS 'Liability, never revenue';
COMMENT ON COLUMN m19.cod_liabilities.transfer_on IS 'Liability, never revenue';
CREATE INDEX ON m19.cod_liabilities (tenant_id, company_id);
ALTER TABLE m19.cod_liabilities ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.cod_liabilities USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.ap_invoices (
  supplier_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_no varchar(40) NOT NULL,
  order_ref uuid NOT NULL,
  receipt_ref uuid NOT NULL,
  amount numeric(16,2) NOT NULL,
  match_diff numeric(16,2) NOT NULL,
  status text NOT NULL CHECK (status IN ('MATCHED','DIFFERENCE','APPROVED','PAID')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.ap_invoices IS 'Payables. FRD M19 entity: ap_invoices and ap_batches.';
COMMENT ON COLUMN m19.ap_invoices.supplier_id IS 'MATCHED | DIFFERENCE | APPROVED | PAID';
COMMENT ON COLUMN m19.ap_invoices.invoice_no IS 'MATCHED | DIFFERENCE | APPROVED | PAID';
COMMENT ON COLUMN m19.ap_invoices.order_ref IS 'MATCHED | DIFFERENCE | APPROVED | PAID';
COMMENT ON COLUMN m19.ap_invoices.receipt_ref IS 'MATCHED | DIFFERENCE | APPROVED | PAID';
COMMENT ON COLUMN m19.ap_invoices.amount IS 'MATCHED | DIFFERENCE | APPROVED | PAID';
COMMENT ON COLUMN m19.ap_invoices.match_diff IS 'MATCHED | DIFFERENCE | APPROVED | PAID';
COMMENT ON COLUMN m19.ap_invoices.status IS 'MATCHED | DIFFERENCE | APPROVED | PAID';
CREATE INDEX ON m19.ap_invoices (tenant_id, company_id);
CREATE INDEX ON m19.ap_invoices (status);
ALTER TABLE m19.ap_invoices ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.ap_invoices USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.ap_batches (
  batch_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lines jsonb NOT NULL,
  gross numeric(16,2) NOT NULL,
  wht numeric(16,2) NOT NULL,
  net numeric(16,2) NOT NULL,
  built_by uuid NOT NULL,
  approved_by jsonb NOT NULL,
  bank_file uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.ap_batches IS 'Payables. FRD M19 entity: ap_invoices and ap_batches.';
COMMENT ON COLUMN m19.ap_batches.batch_id IS 'Approvers per band';
COMMENT ON COLUMN m19.ap_batches.lines IS 'Approvers per band';
COMMENT ON COLUMN m19.ap_batches.gross IS 'Approvers per band';
COMMENT ON COLUMN m19.ap_batches.wht IS 'Approvers per band';
COMMENT ON COLUMN m19.ap_batches.net IS 'Approvers per band';
COMMENT ON COLUMN m19.ap_batches.built_by IS 'Approvers per band';
COMMENT ON COLUMN m19.ap_batches.approved_by IS 'Approvers per band';
COMMENT ON COLUMN m19.ap_batches.bank_file IS 'Approvers per band';
CREATE INDEX ON m19.ap_batches (tenant_id, company_id);
ALTER TABLE m19.ap_batches ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.ap_batches USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.einvoices (
  invoice_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  type text NOT NULL CHECK (type IN ('STANDARD','SIMPLIFIED','CREDIT_NOTE')),
  seller_vat varchar(15) NOT NULL,
  buyer_vat varchar(15) NOT NULL,
  xml bytea NOT NULL,
  hash varchar(64) NOT NULL,
  qr text NOT NULL,
  issued_at timestamptz NOT NULL,
  submitted_at timestamptz NOT NULL,
  zatca_uuid uuid,
  cleared_at timestamptz,
  reported_at timestamptz,
  rejection jsonb,
  status text,
  tenant_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.einvoices IS 'E-invoices. FRD M19 entity: einvoices.';
COMMENT ON COLUMN m19.einvoices.invoice_id IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE';
COMMENT ON COLUMN m19.einvoices.company_id IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE';
COMMENT ON COLUMN m19.einvoices.type IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE';
COMMENT ON COLUMN m19.einvoices.seller_vat IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE';
COMMENT ON COLUMN m19.einvoices.buyer_vat IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE';
COMMENT ON COLUMN m19.einvoices.xml IS '—';
COMMENT ON COLUMN m19.einvoices.hash IS '—';
COMMENT ON COLUMN m19.einvoices.qr IS '—';
COMMENT ON COLUMN m19.einvoices.issued_at IS '—';
COMMENT ON COLUMN m19.einvoices.submitted_at IS '—';
COMMENT ON COLUMN m19.einvoices.zatca_uuid IS 'See states';
COMMENT ON COLUMN m19.einvoices.cleared_at IS 'See states';
COMMENT ON COLUMN m19.einvoices.reported_at IS 'See states';
COMMENT ON COLUMN m19.einvoices.rejection IS 'See states';
COMMENT ON COLUMN m19.einvoices.status IS 'See states';
CREATE INDEX ON m19.einvoices (tenant_id, company_id);
CREATE INDEX ON m19.einvoices (company_id);
CREATE INDEX ON m19.einvoices (status);
ALTER TABLE m19.einvoices ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.einvoices USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.vat_returns (
  vat_return_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  period varchar(7) NOT NULL,
  boxes jsonb NOT NULL,
  net numeric(16,2) NOT NULL,
  due_on date NOT NULL,
  approved_by uuid NOT NULL,
  filed_on date NOT NULL,
  tenant_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.vat_returns IS 'Tax. FRD M19 entity: vat_returns, wht_returns and zakat_workings.';
COMMENT ON COLUMN m19.vat_returns.company_id IS 'Monthly or quarterly';
COMMENT ON COLUMN m19.vat_returns.period IS 'Monthly or quarterly';
COMMENT ON COLUMN m19.vat_returns.boxes IS 'Monthly or quarterly';
COMMENT ON COLUMN m19.vat_returns.net IS 'Monthly or quarterly';
COMMENT ON COLUMN m19.vat_returns.due_on IS 'Monthly or quarterly';
COMMENT ON COLUMN m19.vat_returns.approved_by IS 'Monthly or quarterly';
COMMENT ON COLUMN m19.vat_returns.filed_on IS 'Monthly or quarterly';
CREATE INDEX ON m19.vat_returns (tenant_id, company_id);
CREATE INDEX ON m19.vat_returns (company_id);
ALTER TABLE m19.vat_returns ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.vat_returns USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.wht_returns (
  wht_return_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  month varchar(7) NOT NULL,
  lines jsonb NOT NULL,
  total_wht numeric(16,2) NOT NULL,
  due_on date NOT NULL,
  filed_on date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.wht_returns IS 'Tax. FRD M19 entity: vat_returns, wht_returns and zakat_workings.';
COMMENT ON COLUMN m19.wht_returns.month IS '10th of next month (to confirm)';
COMMENT ON COLUMN m19.wht_returns.lines IS '10th of next month (to confirm)';
COMMENT ON COLUMN m19.wht_returns.total_wht IS '10th of next month (to confirm)';
COMMENT ON COLUMN m19.wht_returns.due_on IS '10th of next month (to confirm)';
COMMENT ON COLUMN m19.wht_returns.filed_on IS '10th of next month (to confirm)';
CREATE INDEX ON m19.wht_returns (tenant_id, company_id);
ALTER TABLE m19.wht_returns ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.wht_returns USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.zakat_workings (
  zakat_working_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  year integer NOT NULL,
  zakat_base numeric(16,2) NOT NULL,
  saudi_share numeric(5,4) NOT NULL,
  rate numeric(7,4) NOT NULL,
  zakat numeric(16,2) NOT NULL,
  taxable_profit numeric(16,2) NOT NULL,
  foreign_share numeric(5,4) NOT NULL,
  income_tax numeric(16,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.zakat_workings IS 'Tax. FRD M19 entity: vat_returns, wht_returns and zakat_workings.';
COMMENT ON COLUMN m19.zakat_workings.year IS 'Working papers kept';
COMMENT ON COLUMN m19.zakat_workings.zakat_base IS 'Working papers kept';
COMMENT ON COLUMN m19.zakat_workings.saudi_share IS 'Working papers kept';
COMMENT ON COLUMN m19.zakat_workings.rate IS 'Working papers kept';
COMMENT ON COLUMN m19.zakat_workings.zakat IS 'Working papers kept';
COMMENT ON COLUMN m19.zakat_workings.taxable_profit IS 'Working papers kept';
COMMENT ON COLUMN m19.zakat_workings.foreign_share IS 'Working papers kept';
COMMENT ON COLUMN m19.zakat_workings.income_tax IS 'Working papers kept';
CREATE INDEX ON m19.zakat_workings (tenant_id, company_id);
ALTER TABLE m19.zakat_workings ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.zakat_workings USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.bank_recs (
  bank_account_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  statement_date date NOT NULL,
  line jsonb NOT NULL,
  matched_to uuid NOT NULL,
  matched_by uuid NOT NULL,
  reason text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.bank_recs IS 'Close. FRD M19 entity: bank_recs and gl_close_checklists.';
COMMENT ON COLUMN m19.bank_recs.bank_account_id IS '—';
COMMENT ON COLUMN m19.bank_recs.statement_date IS '—';
COMMENT ON COLUMN m19.bank_recs.line IS '—';
COMMENT ON COLUMN m19.bank_recs.matched_to IS '—';
COMMENT ON COLUMN m19.bank_recs.matched_by IS '—';
COMMENT ON COLUMN m19.bank_recs.reason IS '—';
CREATE INDEX ON m19.bank_recs (tenant_id, company_id);
ALTER TABLE m19.bank_recs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.bank_recs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m19.gl_close_checklists (
  gl_close_checklist_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL,
  period_id uuid NOT NULL,
  item text NOT NULL CHECK (item IN ('BANK','AR','AP','DEPRECIATION','ACCRUALS','REVALUATION','VAT')),
  done_by uuid NOT NULL,
  done_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m19.gl_close_checklists IS 'Close. FRD M19 entity: bank_recs and gl_close_checklists.';
COMMENT ON COLUMN m19.gl_close_checklists.company_id IS 'BANK | AR | AP | DEPRECIATION | ACCRUALS | REVALUATION | VAT';
COMMENT ON COLUMN m19.gl_close_checklists.period_id IS 'BANK | AR | AP | DEPRECIATION | ACCRUALS | REVALUATION | VAT';
COMMENT ON COLUMN m19.gl_close_checklists.item IS 'BANK | AR | AP | DEPRECIATION | ACCRUALS | REVALUATION | VAT';
COMMENT ON COLUMN m19.gl_close_checklists.done_by IS 'BANK | AR | AP | DEPRECIATION | ACCRUALS | REVALUATION | VAT';
COMMENT ON COLUMN m19.gl_close_checklists.done_at IS 'BANK | AR | AP | DEPRECIATION | ACCRUALS | REVALUATION | VAT';
CREATE INDEX ON m19.gl_close_checklists (tenant_id, company_id);
CREATE INDEX ON m19.gl_close_checklists (company_id);
ALTER TABLE m19.gl_close_checklists ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m19.gl_close_checklists USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M19
ALTER TABLE m19.gl_journals ADD FOREIGN KEY (company_id) REFERENCES m19.gl_periods;
ALTER TABLE m19.gl_journal_lines ADD FOREIGN KEY (journal_id) REFERENCES m19.gl_journals;
ALTER TABLE m19.ar_items ADD FOREIGN KEY (invoice_id) REFERENCES m19.einvoices;
ALTER TABLE m19.einvoices ADD FOREIGN KEY (company_id) REFERENCES m19.gl_periods;
ALTER TABLE m19.vat_returns ADD FOREIGN KEY (company_id) REFERENCES m19.gl_periods;
ALTER TABLE m19.gl_close_checklists ADD FOREIGN KEY (company_id) REFERENCES m19.gl_periods;

CREATE TABLE m19.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m19.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m19.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m19.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m19.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M20 Billing and Invoicing (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m20;
COMMENT ON SCHEMA m20 IS 'M20 Billing and Invoicing. Only this module writes here; others use its API and events.';

CREATE TABLE m20.charges (
  charge_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source_job_id uuid NOT NULL,
  source_event_id varchar(60) NOT NULL,
  charge_type text NOT NULL CHECK (charge_type IN ('OFR','AFR','RFR','CUS','WHF','STR','VAS','DIS','DD','INS','OTH')),
  quantity numeric(12,3) NOT NULL,
  unit text NOT NULL,
  rate numeric(12,4) NOT NULL,
  rate_version varchar(20) NOT NULL,
  amount numeric(16,2) NOT NULL,
  currency char(3) NOT NULL,
  customer_id uuid NOT NULL,
  created_at timestamptz NOT NULL,
  status text NOT NULL CHECK (status IN ('READY','ON_PROFORMA','INVOICED')),
  invoice_id uuid NOT NULL,
  disbursement boolean,
  receipt_doc uuid,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.charges IS 'Charges from source jobs. FRD M20 entity: charges.';
COMMENT ON COLUMN m20.charges.charge_id IS 'OFR | AFR | RFR | CUS | WHF | STR | VAS | DIS | DD | INS | OTH';
COMMENT ON COLUMN m20.charges.source_job_id IS 'OFR | AFR | RFR | CUS | WHF | STR | VAS | DIS | DD | INS | OTH';
COMMENT ON COLUMN m20.charges.source_event_id IS 'OFR | AFR | RFR | CUS | WHF | STR | VAS | DIS | DD | INS | OTH';
COMMENT ON COLUMN m20.charges.charge_type IS 'OFR | AFR | RFR | CUS | WHF | STR | VAS | DIS | DD | INS | OTH';
COMMENT ON COLUMN m20.charges.quantity IS 'From M24';
COMMENT ON COLUMN m20.charges.unit IS 'From M24';
COMMENT ON COLUMN m20.charges.rate IS 'From M24';
COMMENT ON COLUMN m20.charges.rate_version IS 'From M24';
COMMENT ON COLUMN m20.charges.amount IS 'From M24';
COMMENT ON COLUMN m20.charges.currency IS 'From M24';
COMMENT ON COLUMN m20.charges.customer_id IS 'READY | ON_PROFORMA | INVOICED';
COMMENT ON COLUMN m20.charges.created_at IS 'READY | ON_PROFORMA | INVOICED';
COMMENT ON COLUMN m20.charges.status IS 'READY | ON_PROFORMA | INVOICED';
COMMENT ON COLUMN m20.charges.invoice_id IS 'READY | ON_PROFORMA | INVOICED';
COMMENT ON COLUMN m20.charges.disbursement IS 'Receipt required when true';
COMMENT ON COLUMN m20.charges.receipt_doc IS 'Receipt required when true';
CREATE INDEX ON m20.charges (tenant_id, company_id);
CREATE INDEX ON m20.charges (customer_id);
CREATE INDEX ON m20.charges (invoice_id);
CREATE INDEX ON m20.charges (status);
ALTER TABLE m20.charges ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.charges USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.invoices (
  invoice_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_number varchar(20) NOT NULL,
  invoice_type text NOT NULL CHECK (invoice_type IN ('STANDARD','SIMPLIFIED','CREDIT_NOTE','DEBIT_NOTE')),
  company_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  invoice_date date NOT NULL,
  due_date date NOT NULL,
  currency_code char(3) NOT NULL,
  subtotal numeric(16,2) NOT NULL,
  vat_total numeric(16,2) NOT NULL,
  total_amount numeric(16,2) NOT NULL,
  status text NOT NULL,
  flags jsonb NOT NULL,
  prepared_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  original_invoice_id uuid,
  reason text,
  zatca_uuid varchar(36),
  tenant_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.invoices IS 'Invoices and notes. FRD M20 entity: invoices.';
COMMENT ON COLUMN m20.invoices.invoice_id IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE | DEBIT_NOTE';
COMMENT ON COLUMN m20.invoices.invoice_number IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE | DEBIT_NOTE';
COMMENT ON COLUMN m20.invoices.invoice_type IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE | DEBIT_NOTE';
COMMENT ON COLUMN m20.invoices.company_id IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE | DEBIT_NOTE';
COMMENT ON COLUMN m20.invoices.customer_id IS 'STANDARD | SIMPLIFIED | CREDIT_NOTE | DEBIT_NOTE';
COMMENT ON COLUMN m20.invoices.invoice_date IS 'total = subtotal + VAT';
COMMENT ON COLUMN m20.invoices.due_date IS 'total = subtotal + VAT';
COMMENT ON COLUMN m20.invoices.currency_code IS 'total = subtotal + VAT';
COMMENT ON COLUMN m20.invoices.subtotal IS 'total = subtotal + VAT';
COMMENT ON COLUMN m20.invoices.vat_total IS 'total = subtotal + VAT';
COMMENT ON COLUMN m20.invoices.total_amount IS 'total = subtotal + VAT';
COMMENT ON COLUMN m20.invoices.status IS 'DRAFT … PAID; flags DISPUTED, PART_PAID';
COMMENT ON COLUMN m20.invoices.flags IS 'DRAFT … PAID; flags DISPUTED, PART_PAID';
COMMENT ON COLUMN m20.invoices.prepared_by IS 'DRAFT … PAID; flags DISPUTED, PART_PAID';
COMMENT ON COLUMN m20.invoices.approved_by IS 'DRAFT … PAID; flags DISPUTED, PART_PAID';
COMMENT ON COLUMN m20.invoices.original_invoice_id IS 'Notes reference the original';
COMMENT ON COLUMN m20.invoices.reason IS 'Notes reference the original';
COMMENT ON COLUMN m20.invoices.zatca_uuid IS 'Notes reference the original';
COMMENT ON COLUMN m20.invoices.company_id IS 'References core; not enforced across schemas, checked through the owner''s API or events. STANDARD | SIMPLIFIED | CREDIT_NOTE | DEBIT_NOTE';
CREATE INDEX ON m20.invoices (tenant_id, company_id);
CREATE INDEX ON m20.invoices (customer_id);
CREATE INDEX ON m20.invoices (company_id);
CREATE INDEX ON m20.invoices (status);
ALTER TABLE m20.invoices ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.invoices USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.invoice_lines (
  invoice_line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  line_no integer NOT NULL,
  charge_id uuid NOT NULL,
  description_en varchar(200) NOT NULL,
  description_ar varchar(200) NOT NULL,
  quantity numeric(12,3) NOT NULL,
  rate numeric(12,4) NOT NULL,
  amount numeric(16,2) NOT NULL,
  tax_code varchar(10) NOT NULL,
  vat_rate numeric(5,2) NOT NULL,
  vat_amount numeric(16,2) NOT NULL,
  evidence_doc uuid NOT NULL,
  orig_currency char(3),
  orig_amount numeric(16,2),
  fx_rate numeric(14,6),
  fx_source varchar(30),
  credited_amount numeric(16,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.invoice_lines IS 'Lines. FRD M20 entity: invoice_lines.';
COMMENT ON COLUMN m20.invoice_lines.invoice_id IS 'Arabic required';
COMMENT ON COLUMN m20.invoice_lines.line_no IS 'Arabic required';
COMMENT ON COLUMN m20.invoice_lines.charge_id IS 'Arabic required';
COMMENT ON COLUMN m20.invoice_lines.description_en IS 'Arabic required';
COMMENT ON COLUMN m20.invoice_lines.description_ar IS 'Arabic required';
COMMENT ON COLUMN m20.invoice_lines.quantity IS '—';
COMMENT ON COLUMN m20.invoice_lines.rate IS '—';
COMMENT ON COLUMN m20.invoice_lines.amount IS '—';
COMMENT ON COLUMN m20.invoice_lines.tax_code IS '—';
COMMENT ON COLUMN m20.invoice_lines.vat_rate IS '—';
COMMENT ON COLUMN m20.invoice_lines.vat_amount IS '—';
COMMENT ON COLUMN m20.invoice_lines.evidence_doc IS '—';
COMMENT ON COLUMN m20.invoice_lines.orig_currency IS 'When converted';
COMMENT ON COLUMN m20.invoice_lines.orig_amount IS 'When converted';
COMMENT ON COLUMN m20.invoice_lines.fx_rate IS 'When converted';
COMMENT ON COLUMN m20.invoice_lines.fx_source IS 'When converted';
COMMENT ON COLUMN m20.invoice_lines.credited_amount IS 'Sum of notes on this line';
CREATE INDEX ON m20.invoice_lines (tenant_id, company_id);
CREATE INDEX ON m20.invoice_lines (invoice_id);
CREATE INDEX ON m20.invoice_lines (charge_id);
ALTER TABLE m20.invoice_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.invoice_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.charge_overrides (
  charge_override_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  charge_id uuid NOT NULL,
  original_rate numeric(12,4) NOT NULL,
  new_rate numeric(12,4) NOT NULL,
  variance_pct numeric(7,2) NOT NULL,
  amount_change numeric(16,2) NOT NULL,
  reason text NOT NULL,
  by uuid NOT NULL,
  approved_by uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.charge_overrides IS 'Overrides. FRD M20 entity: charge_overrides.';
COMMENT ON COLUMN m20.charge_overrides.charge_id IS 'Monthly accuracy report';
COMMENT ON COLUMN m20.charge_overrides.original_rate IS 'Monthly accuracy report';
COMMENT ON COLUMN m20.charge_overrides.new_rate IS 'Monthly accuracy report';
COMMENT ON COLUMN m20.charge_overrides.variance_pct IS 'Monthly accuracy report';
COMMENT ON COLUMN m20.charge_overrides.amount_change IS 'Monthly accuracy report';
COMMENT ON COLUMN m20.charge_overrides.reason IS 'Monthly accuracy report';
COMMENT ON COLUMN m20.charge_overrides.by IS 'Monthly accuracy report';
COMMENT ON COLUMN m20.charge_overrides.approved_by IS 'Monthly accuracy report';
CREATE INDEX ON m20.charge_overrides (tenant_id, company_id);
CREATE INDEX ON m20.charge_overrides (charge_id);
ALTER TABLE m20.charge_overrides ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.charge_overrides USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.proformas (
  proforma_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL,
  charges jsonb NOT NULL,
  estimated_vat numeric(16,2) NOT NULL,
  total numeric(16,2) NOT NULL,
  shared_at timestamptz NOT NULL,
  approved_at timestamptz NOT NULL,
  queries jsonb,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.proformas IS 'Proformas. FRD M20 entity: proformas.';
COMMENT ON COLUMN m20.proformas.proforma_id IS 'Not a tax invoice';
COMMENT ON COLUMN m20.proformas.customer_id IS 'Not a tax invoice';
COMMENT ON COLUMN m20.proformas.charges IS 'Not a tax invoice';
COMMENT ON COLUMN m20.proformas.estimated_vat IS 'Not a tax invoice';
COMMENT ON COLUMN m20.proformas.total IS 'Not a tax invoice';
COMMENT ON COLUMN m20.proformas.shared_at IS 'Not a tax invoice';
COMMENT ON COLUMN m20.proformas.approved_at IS 'Not a tax invoice';
COMMENT ON COLUMN m20.proformas.queries IS 'Line, text, status';
CREATE INDEX ON m20.proformas (tenant_id, company_id);
CREATE INDEX ON m20.proformas (customer_id);
ALTER TABLE m20.proformas ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.proformas USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.disputes (
  dispute_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  lines jsonb NOT NULL,
  amount numeric(16,2) NOT NULL,
  reason text NOT NULL,
  documents jsonb NOT NULL,
  raised_at timestamptz NOT NULL,
  status text NOT NULL,
  resolution text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.disputes IS 'Disputes and credits. FRD M20 entity: disputes and service_credits.';
COMMENT ON COLUMN m20.disputes.dispute_id IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.invoice_id IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.lines IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.amount IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.reason IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.documents IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.raised_at IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.status IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
COMMENT ON COLUMN m20.disputes.resolution IS 'OPEN | INVESTIGATING | RESOLVED; ACCEPT | PARTIAL | REJECT';
CREATE INDEX ON m20.disputes (tenant_id, company_id);
CREATE INDEX ON m20.disputes (invoice_id);
CREATE INDEX ON m20.disputes (status);
ALTER TABLE m20.disputes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.disputes USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.service_credits (
  credit_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  source varchar(40) NOT NULL,
  clause varchar(60) NOT NULL,
  amount numeric(16,2) NOT NULL,
  proposed_at timestamptz NOT NULL,
  note_id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.service_credits IS 'Disputes and credits. FRD M20 entity: disputes and service_credits.';
COMMENT ON COLUMN m20.service_credits.credit_id IS 'Issued only after approval';
COMMENT ON COLUMN m20.service_credits.source IS 'Issued only after approval';
COMMENT ON COLUMN m20.service_credits.clause IS 'Issued only after approval';
COMMENT ON COLUMN m20.service_credits.amount IS 'Issued only after approval';
COMMENT ON COLUMN m20.service_credits.proposed_at IS 'Issued only after approval';
COMMENT ON COLUMN m20.service_credits.note_id IS 'Issued only after approval';
CREATE INDEX ON m20.service_credits (tenant_id, company_id);
ALTER TABLE m20.service_credits ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.service_credits USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.billing_schedules (
  customer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  contract_id uuid NOT NULL,
  frequency text NOT NULL CHECK (frequency IN ('MONTHLY','WEEKLY','BIWEEKLY')),
  anchor_day integer NOT NULL,
  next_run date NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.billing_schedules IS 'Periods and accruals. FRD M20 entity: billing_schedules and revenue_accruals.';
COMMENT ON COLUMN m20.billing_schedules.customer_id IS 'MONTHLY | WEEKLY | BIWEEKLY';
COMMENT ON COLUMN m20.billing_schedules.contract_id IS 'MONTHLY | WEEKLY | BIWEEKLY';
COMMENT ON COLUMN m20.billing_schedules.frequency IS 'MONTHLY | WEEKLY | BIWEEKLY';
COMMENT ON COLUMN m20.billing_schedules.anchor_day IS 'MONTHLY | WEEKLY | BIWEEKLY';
COMMENT ON COLUMN m20.billing_schedules.next_run IS 'MONTHLY | WEEKLY | BIWEEKLY';
COMMENT ON COLUMN m20.billing_schedules.contract_id IS 'References M26; not enforced across schemas, checked through the owner''s API or events. MONTHLY | WEEKLY | BIWEEKLY';
CREATE INDEX ON m20.billing_schedules (tenant_id, company_id);
CREATE INDEX ON m20.billing_schedules (contract_id);
ALTER TABLE m20.billing_schedules ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.billing_schedules USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m20.revenue_accruals (
  revenue_accrual_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period varchar(7) NOT NULL,
  job_id uuid NOT NULL,
  amount numeric(16,2) NOT NULL,
  sent_to_m19_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m20.revenue_accruals IS 'Periods and accruals. FRD M20 entity: billing_schedules and revenue_accruals.';
COMMENT ON COLUMN m20.revenue_accruals.period IS 'Reversed next period by M19';
COMMENT ON COLUMN m20.revenue_accruals.job_id IS 'Reversed next period by M19';
COMMENT ON COLUMN m20.revenue_accruals.amount IS 'Reversed next period by M19';
COMMENT ON COLUMN m20.revenue_accruals.sent_to_m19_at IS 'Reversed next period by M19';
COMMENT ON COLUMN m20.revenue_accruals.job_id IS 'References M19; not enforced across schemas, checked through the owner''s API or events. Reversed next period by M19';
CREATE INDEX ON m20.revenue_accruals (tenant_id, company_id);
CREATE INDEX ON m20.revenue_accruals (job_id);
ALTER TABLE m20.revenue_accruals ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m20.revenue_accruals USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M20
ALTER TABLE m20.charges ADD FOREIGN KEY (customer_id) REFERENCES m20.billing_schedules;
ALTER TABLE m20.charges ADD FOREIGN KEY (invoice_id) REFERENCES m20.invoices;
ALTER TABLE m20.invoices ADD FOREIGN KEY (customer_id) REFERENCES m20.billing_schedules;
ALTER TABLE m20.invoice_lines ADD FOREIGN KEY (invoice_id) REFERENCES m20.invoices;
ALTER TABLE m20.invoice_lines ADD FOREIGN KEY (charge_id) REFERENCES m20.charges;
ALTER TABLE m20.charge_overrides ADD FOREIGN KEY (charge_id) REFERENCES m20.charges;
ALTER TABLE m20.proformas ADD FOREIGN KEY (customer_id) REFERENCES m20.billing_schedules;
ALTER TABLE m20.disputes ADD FOREIGN KEY (invoice_id) REFERENCES m20.invoices;

CREATE TABLE m20.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m20.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m20.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m20.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m20.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M21 Cost and Profitability (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m21;
COMMENT ON SCHEMA m21 IS 'M21 Cost and Profitability. Only this module writes here; others use its API and events.';

CREATE TABLE m21.job_profitability (
  profitability_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  customer_id uuid NOT NULL,
  contract_id uuid NOT NULL,
  service_type uuid NOT NULL,
  branch_id text NOT NULL CHECK (branch_id IN ('AIR','OCEAN','ROAD','CUSTOMS','WAREHOUSE','VAS','DISTRIBUTION','LEASING','MULTIMODAL')),
  origin varchar(5),
  destination varchar(5),
  revenue_estimated numeric(16,2) NOT NULL,
  revenue_actual numeric(16,2) NOT NULL,
  direct_cost_estimated numeric(16,2) NOT NULL,
  direct_cost_actual numeric(16,2) NOT NULL,
  gross_margin numeric(16,2),
  gross_margin_pct numeric(6,2),
  overhead_allocated numeric(16,2),
  net_contribution numeric(16,2),
  status text NOT NULL,
  flags jsonb NOT NULL,
  low_margin_ack_by uuid NOT NULL,
  ack_reason text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m21.job_profitability IS 'One per job. FRD M21 entity: job_profitability.';
COMMENT ON COLUMN m21.job_profitability.profitability_id IS 'AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
COMMENT ON COLUMN m21.job_profitability.job_id IS 'AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
COMMENT ON COLUMN m21.job_profitability.customer_id IS 'AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
COMMENT ON COLUMN m21.job_profitability.contract_id IS 'AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
COMMENT ON COLUMN m21.job_profitability.service_type IS 'AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
COMMENT ON COLUMN m21.job_profitability.branch_id IS 'AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
COMMENT ON COLUMN m21.job_profitability.origin IS 'IATA or UN/LOCODE';
COMMENT ON COLUMN m21.job_profitability.destination IS 'IATA or UN/LOCODE';
COMMENT ON COLUMN m21.job_profitability.revenue_estimated IS 'Company currency; disbursements excluded';
COMMENT ON COLUMN m21.job_profitability.revenue_actual IS 'Company currency; disbursements excluded';
COMMENT ON COLUMN m21.job_profitability.direct_cost_estimated IS 'Company currency; disbursements excluded';
COMMENT ON COLUMN m21.job_profitability.direct_cost_actual IS 'Company currency; disbursements excluded';
COMMENT ON COLUMN m21.job_profitability.gross_margin IS 'Computed; pct null when revenue is 0';
COMMENT ON COLUMN m21.job_profitability.gross_margin_pct IS 'Computed; pct null when revenue is 0';
COMMENT ON COLUMN m21.job_profitability.overhead_allocated IS 'Computed; pct null when revenue is 0';
COMMENT ON COLUMN m21.job_profitability.net_contribution IS 'Computed; pct null when revenue is 0';
COMMENT ON COLUMN m21.job_profitability.status IS 'ESTIMATED | IN_PROGRESS | CLOSED | ALLOCATED; flags LOW_MARGIN, UNBILLED_COST, LATE_COST';
COMMENT ON COLUMN m21.job_profitability.flags IS 'ESTIMATED | IN_PROGRESS | CLOSED | ALLOCATED; flags LOW_MARGIN, UNBILLED_COST, LATE_COST';
COMMENT ON COLUMN m21.job_profitability.low_margin_ack_by IS 'ESTIMATED | IN_PROGRESS | CLOSED | ALLOCATED; flags LOW_MARGIN, UNBILLED_COST, LATE_COST';
COMMENT ON COLUMN m21.job_profitability.ack_reason IS 'ESTIMATED | IN_PROGRESS | CLOSED | ALLOCATED; flags LOW_MARGIN, UNBILLED_COST, LATE_COST';
COMMENT ON COLUMN m21.job_profitability.customer_id IS 'References M23; not enforced across schemas, checked through the owner''s API or events. AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
COMMENT ON COLUMN m21.job_profitability.contract_id IS 'References M26; not enforced across schemas, checked through the owner''s API or events. AIR | OCEAN | ROAD | CUSTOMS | WAREHOUSE | VAS | DISTRIBUTION | LEASING | MULTIMODAL';
CREATE INDEX ON m21.job_profitability (tenant_id, company_id);
CREATE INDEX ON m21.job_profitability (customer_id);
CREATE INDEX ON m21.job_profitability (contract_id);
CREATE INDEX ON m21.job_profitability (status);
ALTER TABLE m21.job_profitability ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m21.job_profitability USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m21.job_cost_lines (
  line_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  profitability_id uuid NOT NULL,
  kind text NOT NULL,
  category text NOT NULL,
  source_module varchar(6) NOT NULL,
  source_ref varchar(40) NOT NULL,
  estimated numeric(16,2) NOT NULL,
  actual numeric(16,2) NOT NULL,
  currency char(3) NOT NULL,
  fx_rate numeric(14,6) NOT NULL,
  amount_sar numeric(16,2) NOT NULL,
  confirmed_at timestamptz NOT NULL,
  is_disbursement boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m21.job_cost_lines IS 'Revenue and cost lines. FRD M21 entity: job_cost_lines.';
COMMENT ON COLUMN m21.job_cost_lines.line_id IS 'REVENUE | COST; CARRIER | FUEL | LABOUR | CUSTOMS | DEDICATED | OTHER';
COMMENT ON COLUMN m21.job_cost_lines.profitability_id IS 'REVENUE | COST; CARRIER | FUEL | LABOUR | CUSTOMS | DEDICATED | OTHER';
COMMENT ON COLUMN m21.job_cost_lines.kind IS 'REVENUE | COST; CARRIER | FUEL | LABOUR | CUSTOMS | DEDICATED | OTHER';
COMMENT ON COLUMN m21.job_cost_lines.category IS 'REVENUE | COST; CARRIER | FUEL | LABOUR | CUSTOMS | DEDICATED | OTHER';
COMMENT ON COLUMN m21.job_cost_lines.source_module IS 'REVENUE | COST; CARRIER | FUEL | LABOUR | CUSTOMS | DEDICATED | OTHER';
COMMENT ON COLUMN m21.job_cost_lines.source_ref IS 'REVENUE | COST; CARRIER | FUEL | LABOUR | CUSTOMS | DEDICATED | OTHER';
COMMENT ON COLUMN m21.job_cost_lines.estimated IS 'Rate from M19';
COMMENT ON COLUMN m21.job_cost_lines.actual IS 'Rate from M19';
COMMENT ON COLUMN m21.job_cost_lines.currency IS 'Rate from M19';
COMMENT ON COLUMN m21.job_cost_lines.fx_rate IS 'Rate from M19';
COMMENT ON COLUMN m21.job_cost_lines.amount_sar IS 'Rate from M19';
COMMENT ON COLUMN m21.job_cost_lines.confirmed_at IS 'Rate from M19';
COMMENT ON COLUMN m21.job_cost_lines.is_disbursement IS 'Excluded from margin';
CREATE INDEX ON m21.job_cost_lines (tenant_id, company_id);
CREATE INDEX ON m21.job_cost_lines (profitability_id);
ALTER TABLE m21.job_cost_lines ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m21.job_cost_lines USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m21.allocation_runs (
  run_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period varchar(7) NOT NULL,
  version integer NOT NULL,
  status text NOT NULL CHECK (status IN ('DRAFT','PUBLISHED','SUPERSEDED')),
  run_by uuid NOT NULL,
  approved_by uuid NOT NULL,
  pool text NOT NULL,
  amount numeric(16,2) NOT NULL,
  driver text NOT NULL,
  driver_total numeric(16,3) NOT NULL,
  allocated numeric(16,2) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m21.allocation_runs IS 'Overhead runs. FRD M21 entity: allocation_runs.';
COMMENT ON COLUMN m21.allocation_runs.run_id IS 'DRAFT | PUBLISHED | SUPERSEDED';
COMMENT ON COLUMN m21.allocation_runs.period IS 'DRAFT | PUBLISHED | SUPERSEDED';
COMMENT ON COLUMN m21.allocation_runs.version IS 'DRAFT | PUBLISHED | SUPERSEDED';
COMMENT ON COLUMN m21.allocation_runs.status IS 'DRAFT | PUBLISHED | SUPERSEDED';
COMMENT ON COLUMN m21.allocation_runs.run_by IS 'DRAFT | PUBLISHED | SUPERSEDED';
COMMENT ON COLUMN m21.allocation_runs.approved_by IS 'DRAFT | PUBLISHED | SUPERSEDED';
COMMENT ON COLUMN m21.allocation_runs.pool IS 'allocated = amount';
COMMENT ON COLUMN m21.allocation_runs.amount IS 'allocated = amount';
COMMENT ON COLUMN m21.allocation_runs.driver IS 'allocated = amount';
COMMENT ON COLUMN m21.allocation_runs.driver_total IS 'allocated = amount';
COMMENT ON COLUMN m21.allocation_runs.allocated IS 'allocated = amount';
CREATE INDEX ON m21.allocation_runs (tenant_id, company_id);
CREATE INDEX ON m21.allocation_runs (status);
ALTER TABLE m21.allocation_runs ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m21.allocation_runs USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m21.allocation_drivers (
  allocation_driver_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pool text NOT NULL CHECK (pool IN ('KM','PALLET_DAY','HEADCOUNT','REVENUE')),
  driver text NOT NULL CHECK (driver IN ('KM','PALLET_DAY','HEADCOUNT','REVENUE')),
  scope varchar(40) NOT NULL,
  valid_from date NOT NULL,
  approved_by uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m21.allocation_drivers IS 'Approved drivers. FRD M21 entity: allocation_drivers.';
COMMENT ON COLUMN m21.allocation_drivers.pool IS 'KM | PALLET_DAY | HEADCOUNT | REVENUE';
COMMENT ON COLUMN m21.allocation_drivers.driver IS 'KM | PALLET_DAY | HEADCOUNT | REVENUE';
COMMENT ON COLUMN m21.allocation_drivers.scope IS 'KM | PALLET_DAY | HEADCOUNT | REVENUE';
COMMENT ON COLUMN m21.allocation_drivers.valid_from IS 'KM | PALLET_DAY | HEADCOUNT | REVENUE';
COMMENT ON COLUMN m21.allocation_drivers.approved_by IS 'KM | PALLET_DAY | HEADCOUNT | REVENUE';
CREATE INDEX ON m21.allocation_drivers (tenant_id, company_id);
ALTER TABLE m21.allocation_drivers ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m21.allocation_drivers USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m21.dimension_profitability (
  dimension_profitability_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period varchar(7) NOT NULL,
  key varchar(40) NOT NULL,
  revenue numeric(16,2) NOT NULL,
  direct_cost numeric(16,2) NOT NULL,
  gross_margin numeric(16,2) NOT NULL,
  gross_margin_pct numeric(6,2) NOT NULL,
  overhead numeric(16,2) NOT NULL,
  net_contribution numeric(16,2) NOT NULL,
  shipments integer,
  chargeable_kg numeric(14,2),
  teu numeric(8,2),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m21.dimension_profitability IS 'Period totals. FRD M21 entity: customer, contract and lane profitability.';
COMMENT ON COLUMN m21.dimension_profitability.period IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.key IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.revenue IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.direct_cost IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.gross_margin IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.gross_margin_pct IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.overhead IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.net_contribution IS 'Key is customer, contract or lane + service';
COMMENT ON COLUMN m21.dimension_profitability.shipments IS 'Lanes only';
COMMENT ON COLUMN m21.dimension_profitability.chargeable_kg IS 'Lanes only';
COMMENT ON COLUMN m21.dimension_profitability.teu IS 'Lanes only';
CREATE INDEX ON m21.dimension_profitability (tenant_id, company_id);
ALTER TABLE m21.dimension_profitability ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m21.dimension_profitability USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m21.cost_variances (
  cost_variance_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period varchar(7) NOT NULL,
  category text NOT NULL,
  budget numeric(16,2) NOT NULL,
  actual numeric(16,2) NOT NULL,
  variance numeric(16,2) NOT NULL,
  variance_pct numeric(7,2) NOT NULL,
  highlighted boolean NOT NULL,
  note text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m21.cost_variances IS 'Budget against actual. FRD M21 entity: cost_variances.';
COMMENT ON COLUMN m21.cost_variances.period IS 'Budget from M38';
COMMENT ON COLUMN m21.cost_variances.category IS 'Budget from M38';
COMMENT ON COLUMN m21.cost_variances.budget IS 'Budget from M38';
COMMENT ON COLUMN m21.cost_variances.actual IS 'Budget from M38';
COMMENT ON COLUMN m21.cost_variances.variance IS 'Budget from M38';
COMMENT ON COLUMN m21.cost_variances.variance_pct IS 'Budget from M38';
COMMENT ON COLUMN m21.cost_variances.highlighted IS 'Budget from M38';
COMMENT ON COLUMN m21.cost_variances.note IS 'Budget from M38';
CREATE INDEX ON m21.cost_variances (tenant_id, company_id);
ALTER TABLE m21.cost_variances ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m21.cost_variances USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M21
ALTER TABLE m21.job_cost_lines ADD FOREIGN KEY (profitability_id) REFERENCES m21.job_profitability;

CREATE TABLE m21.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m21.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m21.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m21.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m21.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M25 Procurement (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m25;
COMMENT ON SCHEMA m25 IS 'M25 Procurement. Only this module writes here; others use its API and events.';

CREATE TABLE m25.suppliers (
  supplier_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  legal_name_en varchar(150) NOT NULL,
  legal_name_ar varchar(150) NOT NULL,
  country_code varchar(2) NOT NULL,
  category text NOT NULL CHECK (category IN ('CARRIER','BROKER','WH_SUPP','SPARE','IT','FACILITY','CONSULT','OTHER')),
  cr_number varchar(10),
  cr_status text CHECK (cr_status IN ('ACTIVE','SUSPENDED','STRUCK_OFF')),
  cr_confirmation_due date,
  vat_number varchar(15),
  tax_residency text NOT NULL CHECK (tax_residency IN ('SAUDI_RESIDENT','NON_RESIDENT')),
  payment_terms_days integer NOT NULL,
  currency char(3) NOT NULL,
  is_preferred boolean NOT NULL,
  performance_score numeric(5,2) NOT NULL,
  status text NOT NULL,
  flags jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.suppliers IS 'One per legal supplier. FRD M25 entity: suppliers.';
COMMENT ON COLUMN m25.suppliers.supplier_id IS 'CARRIER | BROKER | WH_SUPP | SPARE | IT | FACILITY | CONSULT | OTHER';
COMMENT ON COLUMN m25.suppliers.legal_name_en IS 'CARRIER | BROKER | WH_SUPP | SPARE | IT | FACILITY | CONSULT | OTHER';
COMMENT ON COLUMN m25.suppliers.legal_name_ar IS 'CARRIER | BROKER | WH_SUPP | SPARE | IT | FACILITY | CONSULT | OTHER';
COMMENT ON COLUMN m25.suppliers.country_code IS 'CARRIER | BROKER | WH_SUPP | SPARE | IT | FACILITY | CONSULT | OTHER';
COMMENT ON COLUMN m25.suppliers.category IS 'CARRIER | BROKER | WH_SUPP | SPARE | IT | FACILITY | CONSULT | OTHER';
COMMENT ON COLUMN m25.suppliers.cr_number IS 'ACTIVE | SUSPENDED | STRUCK_OFF';
COMMENT ON COLUMN m25.suppliers.cr_status IS 'ACTIVE | SUSPENDED | STRUCK_OFF';
COMMENT ON COLUMN m25.suppliers.cr_confirmation_due IS 'ACTIVE | SUSPENDED | STRUCK_OFF';
COMMENT ON COLUMN m25.suppliers.vat_number IS 'ACTIVE | SUSPENDED | STRUCK_OFF';
COMMENT ON COLUMN m25.suppliers.tax_residency IS 'SAUDI_RESIDENT | NON_RESIDENT';
COMMENT ON COLUMN m25.suppliers.payment_terms_days IS 'SAUDI_RESIDENT | NON_RESIDENT';
COMMENT ON COLUMN m25.suppliers.currency IS 'SAUDI_RESIDENT | NON_RESIDENT';
COMMENT ON COLUMN m25.suppliers.is_preferred IS 'SAUDI_RESIDENT | NON_RESIDENT';
COMMENT ON COLUMN m25.suppliers.performance_score IS 'SAUDI_RESIDENT | NON_RESIDENT';
COMMENT ON COLUMN m25.suppliers.status IS 'ACTIVE | INACTIVE | ARCHIVED; flags SUSPENDED, BLOCKED with reason';
COMMENT ON COLUMN m25.suppliers.flags IS 'ACTIVE | INACTIVE | ARCHIVED; flags SUSPENDED, BLOCKED with reason';
CREATE INDEX ON m25.suppliers (tenant_id, company_id);
CREATE INDEX ON m25.suppliers (status);
ALTER TABLE m25.suppliers ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.suppliers USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.supplier_bank_accounts (
  account_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  supplier_id uuid NOT NULL,
  iban varchar(34) NOT NULL,
  bank varchar(80) NOT NULL,
  letter_doc uuid NOT NULL,
  requested_by uuid NOT NULL,
  verified_by uuid NOT NULL,
  verified_at timestamptz NOT NULL,
  callback_contact varchar(120) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.supplier_bank_accounts IS 'Bank details. FRD M25 entity: supplier_bank_accounts.';
COMMENT ON COLUMN m25.supplier_bank_accounts.account_id IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.supplier_id IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.iban IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.bank IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.letter_doc IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.requested_by IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.verified_by IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.verified_at IS 'Saudi IBAN 24 characters';
COMMENT ON COLUMN m25.supplier_bank_accounts.callback_contact IS 'Saudi IBAN 24 characters';
CREATE INDEX ON m25.supplier_bank_accounts (tenant_id, company_id);
CREATE INDEX ON m25.supplier_bank_accounts (supplier_id);
ALTER TABLE m25.supplier_bank_accounts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.supplier_bank_accounts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.requisitions (
  pr_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requested_by uuid NOT NULL,
  cost_centre uuid NOT NULL,
  account varchar(20) NOT NULL,
  lines jsonb NOT NULL,
  estimate_sar numeric(16,2) NOT NULL,
  budget_reservation uuid NOT NULL,
  emergency boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.requisitions IS 'Ordering. FRD M25 entity: requisitions and purchase_orders.';
COMMENT ON COLUMN m25.requisitions.pr_id IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.requested_by IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.cost_centre IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.account IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.lines IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.estimate_sar IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.budget_reservation IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.emergency IS 'Reservation in M38';
COMMENT ON COLUMN m25.requisitions.requested_by IS 'References M38; not enforced across schemas, checked through the owner''s API or events. Reservation in M38';
COMMENT ON COLUMN m25.requisitions.cost_centre IS 'References M38; not enforced across schemas, checked through the owner''s API or events. Reservation in M38';
COMMENT ON COLUMN m25.requisitions.budget_reservation IS 'References M38; not enforced across schemas, checked through the owner''s API or events. Reservation in M38';
CREATE INDEX ON m25.requisitions (tenant_id, company_id);
CREATE INDEX ON m25.requisitions (requested_by);
CREATE INDEX ON m25.requisitions (cost_centre);
CREATE INDEX ON m25.requisitions (budget_reservation);
ALTER TABLE m25.requisitions ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.requisitions USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.purchase_orders (
  po_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  po_number varchar(20) NOT NULL,
  supplier_id uuid NOT NULL,
  source text NOT NULL,
  contract_id uuid NOT NULL,
  lines jsonb NOT NULL,
  currency char(3) NOT NULL,
  total numeric(16,2) NOT NULL,
  status text NOT NULL,
  approved_by uuid,
  approved_at timestamptz,
  acknowledged_at timestamptz,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.purchase_orders IS 'Ordering. FRD M25 entity: requisitions and purchase_orders.';
COMMENT ON COLUMN m25.purchase_orders.po_id IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.po_number IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.supplier_id IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.source IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.contract_id IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.lines IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.currency IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.total IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.status IS 'MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
COMMENT ON COLUMN m25.purchase_orders.approved_by IS 'Approver differs from requester';
COMMENT ON COLUMN m25.purchase_orders.approved_at IS 'Approver differs from requester';
COMMENT ON COLUMN m25.purchase_orders.acknowledged_at IS 'Approver differs from requester';
COMMENT ON COLUMN m25.purchase_orders.contract_id IS 'References M26; not enforced across schemas, checked through the owner''s API or events. MANUAL | TRIP | WORK_ORDER; e.g. PO-SA-2026-001882';
CREATE INDEX ON m25.purchase_orders (tenant_id, company_id);
CREATE INDEX ON m25.purchase_orders (supplier_id);
CREATE INDEX ON m25.purchase_orders (contract_id);
CREATE INDEX ON m25.purchase_orders (status);
ALTER TABLE m25.purchase_orders ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.purchase_orders USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.receipts (
  receipt_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  po_id uuid NOT NULL,
  line_no integer NOT NULL,
  quantity numeric(12,3) NOT NULL,
  kind text NOT NULL,
  confirmed_by uuid NOT NULL,
  confirmed_at timestamptz NOT NULL,
  source_ref varchar(40) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.receipts IS 'Goods and service receipts. FRD M25 entity: receipts.';
COMMENT ON COLUMN m25.receipts.receipt_id IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.po_id IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.line_no IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.quantity IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.kind IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.confirmed_by IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.confirmed_at IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.source_ref IS 'GRN | SCC; POD from M08';
COMMENT ON COLUMN m25.receipts.confirmed_by IS 'References M08; not enforced across schemas, checked through the owner''s API or events. GRN | SCC; POD from M08';
CREATE INDEX ON m25.receipts (tenant_id, company_id);
CREATE INDEX ON m25.receipts (po_id);
CREATE INDEX ON m25.receipts (confirmed_by);
ALTER TABLE m25.receipts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.receipts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.supplier_invoices (
  invoice_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  supplier_id uuid NOT NULL,
  supplier_invoice_no varchar(40) NOT NULL,
  date date NOT NULL,
  vat_number varchar(15) NOT NULL,
  net numeric(16,2) NOT NULL,
  vat numeric(16,2) NOT NULL,
  total numeric(16,2) NOT NULL,
  tax_fields_ok boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1,
  UNIQUE (tenant_id, supplier_id),
  UNIQUE (tenant_id, supplier_invoice_no),
  UNIQUE (tenant_id, date),
  UNIQUE (tenant_id, vat_number),
  UNIQUE (tenant_id, net),
  UNIQUE (tenant_id, vat),
  UNIQUE (tenant_id, total),
  UNIQUE (tenant_id, tax_fields_ok)
);
COMMENT ON TABLE m25.supplier_invoices IS 'Invoices. FRD M25 entity: supplier_invoices and matches.';
COMMENT ON COLUMN m25.supplier_invoices.invoice_id IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.supplier_id IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.supplier_invoice_no IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.date IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.vat_number IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.net IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.vat IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.total IS 'Unique per supplier and number';
COMMENT ON COLUMN m25.supplier_invoices.tax_fields_ok IS 'Unique per supplier and number';
CREATE INDEX ON m25.supplier_invoices (tenant_id, company_id);
CREATE INDEX ON m25.supplier_invoices (supplier_id);
ALTER TABLE m25.supplier_invoices ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.supplier_invoices USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.invoice_matches (
  match_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  price_variance_pct numeric(6,2) NOT NULL,
  qty_variance numeric(12,3) NOT NULL,
  result text NOT NULL,
  flags jsonb NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.invoice_matches IS 'Invoices. FRD M25 entity: supplier_invoices and matches.';
COMMENT ON COLUMN m25.invoice_matches.match_id IS 'AUTO | REVIEW; flag HOLD';
COMMENT ON COLUMN m25.invoice_matches.invoice_id IS 'AUTO | REVIEW; flag HOLD';
COMMENT ON COLUMN m25.invoice_matches.price_variance_pct IS 'AUTO | REVIEW; flag HOLD';
COMMENT ON COLUMN m25.invoice_matches.qty_variance IS 'AUTO | REVIEW; flag HOLD';
COMMENT ON COLUMN m25.invoice_matches.result IS 'AUTO | REVIEW; flag HOLD';
COMMENT ON COLUMN m25.invoice_matches.flags IS 'AUTO | REVIEW; flag HOLD';
CREATE INDEX ON m25.invoice_matches (tenant_id, company_id);
CREATE INDEX ON m25.invoice_matches (invoice_id);
ALTER TABLE m25.invoice_matches ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.invoice_matches USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.supplier_credit_notes (
  credit_note_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  amount numeric(16,2) NOT NULL,
  reason text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.supplier_credit_notes IS 'Invoices. FRD M25 entity: supplier_invoices and matches.';
COMMENT ON COLUMN m25.supplier_credit_notes.credit_note_id IS '—';
COMMENT ON COLUMN m25.supplier_credit_notes.invoice_id IS '—';
COMMENT ON COLUMN m25.supplier_credit_notes.amount IS '—';
COMMENT ON COLUMN m25.supplier_credit_notes.reason IS '—';
CREATE INDEX ON m25.supplier_credit_notes (tenant_id, company_id);
CREATE INDEX ON m25.supplier_credit_notes (invoice_id);
ALTER TABLE m25.supplier_credit_notes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.supplier_credit_notes USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.maverick_spend (
  maverick_spend_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invoice_id uuid NOT NULL,
  cost_centre uuid NOT NULL,
  amount numeric(16,2) NOT NULL,
  justification text NOT NULL,
  quarter_count integer NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.maverick_spend IS 'Controls. FRD M25 entity: maverick_spend and supplier_quotes.';
COMMENT ON COLUMN m25.maverick_spend.invoice_id IS '—';
COMMENT ON COLUMN m25.maverick_spend.cost_centre IS '—';
COMMENT ON COLUMN m25.maverick_spend.amount IS '—';
COMMENT ON COLUMN m25.maverick_spend.justification IS '—';
COMMENT ON COLUMN m25.maverick_spend.quarter_count IS '—';
CREATE INDEX ON m25.maverick_spend (tenant_id, company_id);
CREATE INDEX ON m25.maverick_spend (invoice_id);
ALTER TABLE m25.maverick_spend ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.maverick_spend USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m25.supplier_quotes (
  supplier_quote_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  pr_id uuid NOT NULL,
  supplier_id uuid NOT NULL,
  amount numeric(16,2) NOT NULL,
  valid_until date NOT NULL,
  selected boolean NOT NULL,
  single_source_reason text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m25.supplier_quotes IS 'Controls. FRD M25 entity: maverick_spend and supplier_quotes.';
COMMENT ON COLUMN m25.supplier_quotes.pr_id IS '—';
COMMENT ON COLUMN m25.supplier_quotes.supplier_id IS '—';
COMMENT ON COLUMN m25.supplier_quotes.amount IS '—';
COMMENT ON COLUMN m25.supplier_quotes.valid_until IS '—';
COMMENT ON COLUMN m25.supplier_quotes.selected IS '—';
COMMENT ON COLUMN m25.supplier_quotes.single_source_reason IS '—';
CREATE INDEX ON m25.supplier_quotes (tenant_id, company_id);
CREATE INDEX ON m25.supplier_quotes (pr_id);
CREATE INDEX ON m25.supplier_quotes (supplier_id);
ALTER TABLE m25.supplier_quotes ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m25.supplier_quotes USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M25
ALTER TABLE m25.supplier_bank_accounts ADD FOREIGN KEY (supplier_id) REFERENCES m25.suppliers;
ALTER TABLE m25.purchase_orders ADD FOREIGN KEY (supplier_id) REFERENCES m25.suppliers;
ALTER TABLE m25.receipts ADD FOREIGN KEY (po_id) REFERENCES m25.purchase_orders;
ALTER TABLE m25.supplier_invoices ADD FOREIGN KEY (supplier_id) REFERENCES m25.suppliers;
ALTER TABLE m25.invoice_matches ADD FOREIGN KEY (invoice_id) REFERENCES m25.supplier_invoices;
ALTER TABLE m25.supplier_credit_notes ADD FOREIGN KEY (invoice_id) REFERENCES m25.supplier_invoices;
ALTER TABLE m25.maverick_spend ADD FOREIGN KEY (invoice_id) REFERENCES m25.supplier_invoices;
ALTER TABLE m25.supplier_quotes ADD FOREIGN KEY (pr_id) REFERENCES m25.requisitions;
ALTER TABLE m25.supplier_quotes ADD FOREIGN KEY (supplier_id) REFERENCES m25.suppliers;

CREATE TABLE m25.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m25.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m25.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m25.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m25.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';

-- ============================================================
-- M27 Customer Portal (phase 1)
-- ============================================================
CREATE SCHEMA IF NOT EXISTS m27;
COMMENT ON SCHEMA m27 IS 'M27 Customer Portal. Only this module writes here; others use its API and events.';

CREATE TABLE m27.cp_users (
  user_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_account_id uuid NOT NULL,
  full_name text NOT NULL,
  email text NOT NULL,
  mobile text NOT NULL,
  roles text[] NOT NULL,
  allowed_sites uuid[] NOT NULL,
  mfa_method text NOT NULL CHECK (mfa_method IN ('ADMIN','APPROVER','OPERATIONS','FINANCE','VIEWER')),
  language text NOT NULL CHECK (language IN ('ADMIN','APPROVER','OPERATIONS','FINANCE','VIEWER')),
  time_zone text NOT NULL,
  invited_at timestamptz NOT NULL,
  invite_expires_at timestamptz NOT NULL,
  last_access_review date NOT NULL,
  failed_signins integer NOT NULL,
  locked_until timestamptz NOT NULL,
  status text NOT NULL CHECK (status IN ('INVITED','ACTIVE','LOCKED','REMOVED')),
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_users IS 'Portal users. FRD M27 entity: cp_users.';
COMMENT ON COLUMN m27.cp_users.user_id IS 'Personal data; shown to staff only as needed';
COMMENT ON COLUMN m27.cp_users.customer_account_id IS 'Personal data; shown to staff only as needed';
COMMENT ON COLUMN m27.cp_users.full_name IS 'Personal data; shown to staff only as needed';
COMMENT ON COLUMN m27.cp_users.email IS 'Personal data; shown to staff only as needed';
COMMENT ON COLUMN m27.cp_users.mobile IS 'Personal data; shown to staff only as needed';
COMMENT ON COLUMN m27.cp_users.roles IS 'ADMIN | APPROVER | OPERATIONS | FINANCE | VIEWER';
COMMENT ON COLUMN m27.cp_users.allowed_sites IS 'ADMIN | APPROVER | OPERATIONS | FINANCE | VIEWER';
COMMENT ON COLUMN m27.cp_users.mfa_method IS 'ADMIN | APPROVER | OPERATIONS | FINANCE | VIEWER';
COMMENT ON COLUMN m27.cp_users.language IS 'ADMIN | APPROVER | OPERATIONS | FINANCE | VIEWER';
COMMENT ON COLUMN m27.cp_users.time_zone IS 'ADMIN | APPROVER | OPERATIONS | FINANCE | VIEWER';
COMMENT ON COLUMN m27.cp_users.invited_at IS 'INVITED | ACTIVE | LOCKED | REMOVED';
COMMENT ON COLUMN m27.cp_users.invite_expires_at IS 'INVITED | ACTIVE | LOCKED | REMOVED';
COMMENT ON COLUMN m27.cp_users.last_access_review IS 'INVITED | ACTIVE | LOCKED | REMOVED';
COMMENT ON COLUMN m27.cp_users.failed_signins IS 'INVITED | ACTIVE | LOCKED | REMOVED';
COMMENT ON COLUMN m27.cp_users.locked_until IS 'INVITED | ACTIVE | LOCKED | REMOVED';
COMMENT ON COLUMN m27.cp_users.status IS 'INVITED | ACTIVE | LOCKED | REMOVED';
CREATE INDEX ON m27.cp_users (tenant_id, company_id);
CREATE INDEX ON m27.cp_users (status);
ALTER TABLE m27.cp_users ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_users USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_queries (
  cp_query_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  query_no varchar(20) NOT NULL,
  topic text NOT NULL,
  linked_ref varchar(40) NOT NULL,
  assigned_to uuid NOT NULL,
  first_response_due timestamptz NOT NULL,
  resolve_due timestamptz NOT NULL,
  resolved_at timestamptz NOT NULL,
  reopen_until timestamptz NOT NULL,
  satisfaction integer NOT NULL,
  status text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_queries IS 'Customer queries. FRD M27 entity: cp_queries.';
COMMENT ON COLUMN m27.cp_queries.query_no IS 'e.g. Q-2027-004512';
COMMENT ON COLUMN m27.cp_queries.topic IS 'e.g. Q-2027-004512';
COMMENT ON COLUMN m27.cp_queries.linked_ref IS 'e.g. Q-2027-004512';
COMMENT ON COLUMN m27.cp_queries.assigned_to IS 'e.g. Q-2027-004512';
COMMENT ON COLUMN m27.cp_queries.first_response_due IS 'Working hours of the handling branch';
COMMENT ON COLUMN m27.cp_queries.resolve_due IS 'Working hours of the handling branch';
COMMENT ON COLUMN m27.cp_queries.resolved_at IS 'Working hours of the handling branch';
COMMENT ON COLUMN m27.cp_queries.reopen_until IS 'Working hours of the handling branch';
COMMENT ON COLUMN m27.cp_queries.satisfaction IS 'Working hours of the handling branch';
COMMENT ON COLUMN m27.cp_queries.status IS 'Working hours of the handling branch';
CREATE INDEX ON m27.cp_queries (tenant_id, company_id);
CREATE INDEX ON m27.cp_queries (status);
ALTER TABLE m27.cp_queries ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_queries USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_share_links (
  link_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  job_id uuid NOT NULL,
  created_by uuid NOT NULL,
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_share_links IS 'Sharing and files. FRD M27 entity: cp_share_links and cp_uploads.';
COMMENT ON COLUMN m27.cp_share_links.link_id IS 'Delivery + 7 days';
COMMENT ON COLUMN m27.cp_share_links.job_id IS 'Delivery + 7 days';
COMMENT ON COLUMN m27.cp_share_links.created_by IS 'Delivery + 7 days';
COMMENT ON COLUMN m27.cp_share_links.expires_at IS 'Delivery + 7 days';
COMMENT ON COLUMN m27.cp_share_links.revoked_at IS 'Delivery + 7 days';
CREATE INDEX ON m27.cp_share_links (tenant_id, company_id);
ALTER TABLE m27.cp_share_links ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_share_links USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_uploads (
  upload_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_ref varchar(40) NOT NULL,
  file uuid NOT NULL,
  scan_result text NOT NULL CHECK (scan_result IN ('CLEAN','INFECTED','PENDING')),
  file_type_ok boolean NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_uploads IS 'Sharing and files. FRD M27 entity: cp_share_links and cp_uploads.';
COMMENT ON COLUMN m27.cp_uploads.upload_id IS 'CLEAN | INFECTED | PENDING';
COMMENT ON COLUMN m27.cp_uploads.request_ref IS 'CLEAN | INFECTED | PENDING';
COMMENT ON COLUMN m27.cp_uploads.file IS 'CLEAN | INFECTED | PENDING';
COMMENT ON COLUMN m27.cp_uploads.scan_result IS 'CLEAN | INFECTED | PENDING';
COMMENT ON COLUMN m27.cp_uploads.file_type_ok IS 'CLEAN | INFECTED | PENDING';
CREATE INDEX ON m27.cp_uploads (tenant_id, company_id);
ALTER TABLE m27.cp_uploads ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_uploads USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_payments (
  payment_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  account_id uuid NOT NULL,
  invoices jsonb NOT NULL,
  amount numeric(16,2) NOT NULL,
  gateway_ref varchar(60) NOT NULL,
  status text NOT NULL,
  confirmed_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_payments IS 'Gateway payments. FRD M27 entity: cp_payments.';
COMMENT ON COLUMN m27.cp_payments.payment_id IS 'PENDING | CONFIRMED | FAILED; no card data';
COMMENT ON COLUMN m27.cp_payments.account_id IS 'PENDING | CONFIRMED | FAILED; no card data';
COMMENT ON COLUMN m27.cp_payments.invoices IS 'PENDING | CONFIRMED | FAILED; no card data';
COMMENT ON COLUMN m27.cp_payments.amount IS 'PENDING | CONFIRMED | FAILED; no card data';
COMMENT ON COLUMN m27.cp_payments.gateway_ref IS 'PENDING | CONFIRMED | FAILED; no card data';
COMMENT ON COLUMN m27.cp_payments.status IS 'PENDING | CONFIRMED | FAILED; no card data';
COMMENT ON COLUMN m27.cp_payments.confirmed_at IS 'PENDING | CONFIRMED | FAILED; no card data';
CREATE INDEX ON m27.cp_payments (tenant_id, company_id);
CREATE INDEX ON m27.cp_payments (status);
ALTER TABLE m27.cp_payments ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_payments USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_privacy_requests (
  cp_privacy_request_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_type text NOT NULL,
  received_at date NOT NULL,
  due_date date NOT NULL,
  extension_notice_at date NOT NULL,
  reason text NOT NULL,
  outcome text NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_privacy_requests IS 'Privacy. FRD M27 entity: cp_privacy_requests and cp_breach_cases.';
COMMENT ON COLUMN m27.cp_privacy_requests.request_type IS 'Due + 30; + 30 after a notice on or before due';
COMMENT ON COLUMN m27.cp_privacy_requests.received_at IS 'Due + 30; + 30 after a notice on or before due';
COMMENT ON COLUMN m27.cp_privacy_requests.due_date IS 'Due + 30; + 30 after a notice on or before due';
COMMENT ON COLUMN m27.cp_privacy_requests.extension_notice_at IS 'Due + 30; + 30 after a notice on or before due';
COMMENT ON COLUMN m27.cp_privacy_requests.reason IS 'Due + 30; + 30 after a notice on or before due';
COMMENT ON COLUMN m27.cp_privacy_requests.outcome IS 'Due + 30; + 30 after a notice on or before due';
CREATE INDEX ON m27.cp_privacy_requests (tenant_id, company_id);
ALTER TABLE m27.cp_privacy_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_privacy_requests USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_breach_cases (
  case_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  aware_at timestamptz NOT NULL,
  notify_by timestamptz NOT NULL,
  notified_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_breach_cases IS 'Privacy. FRD M27 entity: cp_privacy_requests and cp_breach_cases.';
COMMENT ON COLUMN m27.cp_breach_cases.case_id IS 'aware_at + 72 hours';
COMMENT ON COLUMN m27.cp_breach_cases.aware_at IS 'aware_at + 72 hours';
COMMENT ON COLUMN m27.cp_breach_cases.notify_by IS 'aware_at + 72 hours';
COMMENT ON COLUMN m27.cp_breach_cases.notified_at IS 'aware_at + 72 hours';
CREATE INDEX ON m27.cp_breach_cases (tenant_id, company_id);
ALTER TABLE m27.cp_breach_cases ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_breach_cases USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_audit_log (
  cp_audit_log_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event text NOT NULL CHECK (event IN ('CUSTOMER','AGENT','API')),
  user_id uuid NOT NULL,
  actor_type text NOT NULL CHECK (actor_type IN ('CUSTOMER','AGENT','API')),
  at timestamptz NOT NULL,
  ip varchar(45) NOT NULL,
  ref varchar(40) NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_audit_log IS 'Customer-visible log. FRD M27 entity: cp_audit_log.';
COMMENT ON COLUMN m27.cp_audit_log.event IS 'CUSTOMER | AGENT | API';
COMMENT ON COLUMN m27.cp_audit_log.user_id IS 'CUSTOMER | AGENT | API';
COMMENT ON COLUMN m27.cp_audit_log.actor_type IS 'CUSTOMER | AGENT | API';
COMMENT ON COLUMN m27.cp_audit_log.at IS 'CUSTOMER | AGENT | API';
COMMENT ON COLUMN m27.cp_audit_log.ip IS 'CUSTOMER | AGENT | API';
COMMENT ON COLUMN m27.cp_audit_log.ref IS 'CUSTOMER | AGENT | API';
CREATE INDEX ON m27.cp_audit_log (tenant_id, company_id);
CREATE INDEX ON m27.cp_audit_log (user_id);
ALTER TABLE m27.cp_audit_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_audit_log USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_driver_messages (
  message_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trip_id uuid NOT NULL,
  vehicle_id uuid NOT NULL,
  from_type text NOT NULL,
  from_id uuid NOT NULL,
  body text NOT NULL,
  media uuid NOT NULL,
  sent_at timestamptz NOT NULL,
  shown_at timestamptz NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_driver_messages IS 'Drivers and shops. FRD M27 entity: cp_driver_messages and cp_shop_receipts.';
COMMENT ON COLUMN m27.cp_driver_messages.message_id IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.trip_id IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.vehicle_id IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.from_type IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.from_id IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.body IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.media IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.sent_at IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
COMMENT ON COLUMN m27.cp_driver_messages.shown_at IS 'CUSTOMER | DRIVER | DISPATCHER; no phone numbers';
CREATE INDEX ON m27.cp_driver_messages (tenant_id, company_id);
ALTER TABLE m27.cp_driver_messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_driver_messages USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

CREATE TABLE m27.cp_shop_receipts (
  receipt_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL,
  shop_id uuid NOT NULL,
  lines jsonb NOT NULL,
  confirmed_by varchar(120) NOT NULL,
  confirmed_at timestamptz NOT NULL,
  discrepancy boolean NOT NULL,
  query_id uuid NOT NULL,
  tenant_id uuid NOT NULL,
  company_id uuid NOT NULL,
  branch_id uuid,
  created_by uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m27.cp_shop_receipts IS 'Drivers and shops. FRD M27 entity: cp_driver_messages and cp_shop_receipts.';
COMMENT ON COLUMN m27.cp_shop_receipts.receipt_id IS 'Lines: item, sent, received, damaged';
COMMENT ON COLUMN m27.cp_shop_receipts.order_id IS 'Lines: item, sent, received, damaged';
COMMENT ON COLUMN m27.cp_shop_receipts.shop_id IS 'Lines: item, sent, received, damaged';
COMMENT ON COLUMN m27.cp_shop_receipts.lines IS 'Lines: item, sent, received, damaged';
COMMENT ON COLUMN m27.cp_shop_receipts.confirmed_by IS 'Lines: item, sent, received, damaged';
COMMENT ON COLUMN m27.cp_shop_receipts.confirmed_at IS 'Lines: item, sent, received, damaged';
COMMENT ON COLUMN m27.cp_shop_receipts.discrepancy IS 'Lines: item, sent, received, damaged';
COMMENT ON COLUMN m27.cp_shop_receipts.query_id IS 'Lines: item, sent, received, damaged';
CREATE INDEX ON m27.cp_shop_receipts (tenant_id, company_id);
ALTER TABLE m27.cp_shop_receipts ENABLE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON m27.cp_shop_receipts USING (tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies()));

-- Keys inside M27
ALTER TABLE m27.cp_audit_log ADD FOREIGN KEY (user_id) REFERENCES m27.cp_users;

CREATE TABLE m27.outbox (
  event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_name varchar(80) NOT NULL,
  correlation_id uuid,
  envelope jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  published_at timestamptz
);
CREATE INDEX ON m27.outbox (created_at) WHERE published_at IS NULL;
COMMENT ON TABLE m27.outbox IS 'Events written in the same transaction as the change; a relay sends them to the broker.';
CREATE TABLE m27.inbox (
  idempotency_key varchar(120) PRIMARY KEY,
  event_name varchar(80) NOT NULL,
  processed_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE m27.inbox IS 'Keys of events already processed, so a repeat delivery changes nothing.';
