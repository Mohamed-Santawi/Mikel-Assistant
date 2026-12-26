-- Early Arrive ERP: messaging and automation (gap G-05, ADR 0005)
-- WhatsApp / email conversations (M35), routing queues and tasks (M31), customer queries (M27),
-- RFQs to suppliers and agents with their replies (M24), supplier contacts (M25).
BEGIN;

-- ----------------------------------------------------------------------
-- Helper for every new table: owner, row-level security, grants. Use it in all later migrations.
-- ----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION core.secure_table(p_table regclass, p_tenant_wide boolean DEFAULT false) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE pred text;
BEGIN
  pred := CASE WHEN p_tenant_wide
    THEN 'tenant_id = core.current_tenant() AND (company_id IS NULL OR company_id = ANY (core.current_companies()))'
    ELSE 'tenant_id = core.current_tenant() AND company_id = ANY (core.current_companies())' END;
  EXECUTE format('ALTER TABLE %s OWNER TO ea_owner', p_table);
  EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', p_table);
  EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY', p_table);
  EXECUTE format('DROP POLICY IF EXISTS tenant_isolation ON %s', p_table);
  EXECUTE format('CREATE POLICY tenant_isolation ON %s USING (%s) WITH CHECK (%s)', p_table, pred, pred);
  EXECUTE format('GRANT SELECT, INSERT, UPDATE ON %s TO ea_app', p_table);
  EXECUTE format('GRANT SELECT ON %s TO ea_readonly', p_table);
END $$;
ALTER FUNCTION core.secure_table(regclass, boolean) OWNER TO ea_owner;
COMMENT ON FUNCTION core.secure_table IS 'Owner ea_owner, RLS enabled and forced with USING and WITH CHECK, grants to ea_app (no DELETE) and ea_readonly.';

-- ----------------------------------------------------------------------
-- M31 queues: who handles which kind of request, and whose phone gets the alert
-- ----------------------------------------------------------------------
CREATE TABLE m31.wf_queues (
  queue_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code varchar(30) NOT NULL,
  name_ar varchar(120) NOT NULL,
  name_en varchar(120) NOT NULL,
  intents text[] NOT NULL DEFAULT '{}',
  first_response_minutes integer NOT NULL DEFAULT 30,
  escalate_after_minutes integer NOT NULL DEFAULT 120,
  active boolean NOT NULL DEFAULT true,
  tenant_id uuid NOT NULL, company_id uuid NOT NULL, branch_id uuid,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1,
  UNIQUE (tenant_id, company_id, code)
);
COMMENT ON TABLE m31.wf_queues IS 'Work queues. intents = message intents routed here (SHIPMENT_STATUS, QUOTE_REQUEST, …).';

CREATE TABLE m31.wf_queue_members (
  member_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  queue_id uuid NOT NULL REFERENCES m31.wf_queues,
  user_id uuid NOT NULL,
  display_name varchar(120) NOT NULL,
  mobile varchar(20),
  email varchar(120),
  notify_whatsapp boolean NOT NULL DEFAULT true,
  notify_email boolean NOT NULL DEFAULT false,
  is_lead boolean NOT NULL DEFAULT false,
  active boolean NOT NULL DEFAULT true,
  open_tasks integer NOT NULL DEFAULT 0,
  tenant_id uuid NOT NULL, company_id uuid NOT NULL, branch_id uuid,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1,
  UNIQUE (queue_id, user_id),
  CHECK (mobile IS NULL OR mobile ~ '^\+[1-9][0-9]{7,14}$')
);
COMMENT ON TABLE m31.wf_queue_members IS 'Staff in a queue. mobile in E.164; is_lead receives escalations. open_tasks drives least-loaded assignment.';

ALTER TABLE m31.wf_tasks ADD COLUMN title varchar(200), ADD COLUMN details jsonb NOT NULL DEFAULT '{}';
ALTER TABLE m31.wf_tasks ALTER COLUMN sla_paused_minutes SET DEFAULT 0, ALTER COLUMN escalated SET DEFAULT false,
  ALTER COLUMN status SET DEFAULT 'OPEN', ALTER COLUMN priority SET DEFAULT 'NORMAL';
ALTER TABLE m31.wf_tasks ADD FOREIGN KEY (queue_id) REFERENCES m31.wf_queues;
CREATE INDEX ON m31.wf_tasks (queue_id, status);
CREATE INDEX ON m31.wf_tasks (owner_user_id, status);

-- ----------------------------------------------------------------------
-- M35 conversations and messages (every WhatsApp / email in or out)
-- ----------------------------------------------------------------------
CREATE TABLE m35.conversations (
  conversation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  channel text NOT NULL CHECK (channel IN ('WHATSAPP','EMAIL')),
  external_party varchar(200) NOT NULL,
  display_name varchar(200),
  party_type text NOT NULL DEFAULT 'UNKNOWN' CHECK (party_type IN ('CUSTOMER','SUPPLIER','UNKNOWN')),
  customer_id uuid,
  contact_id uuid,
  supplier_id uuid,
  language text NOT NULL DEFAULT 'AR' CHECK (language IN ('AR','EN')),
  subject varchar(300),
  status text NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','WAITING_STAFF','WAITING_CUSTOMER','CLOSED')),
  assigned_queue_id uuid,
  assigned_user_id uuid,
  last_intent text,
  last_message_at timestamptz NOT NULL DEFAULT now(),
  window_expires_at timestamptz,
  tenant_id uuid NOT NULL, company_id uuid NOT NULL, branch_id uuid,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
COMMENT ON TABLE m35.conversations IS 'One thread per channel and party. window_expires_at = WhatsApp 24-hour service window (after it, only templates).';
CREATE INDEX conversations_open ON m35.conversations (tenant_id, channel, external_party) WHERE status <> 'CLOSED';
CREATE INDEX ON m35.conversations (status, last_message_at DESC);

CREATE TABLE m35.conversation_messages (
  message_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES m35.conversations,
  direction text NOT NULL CHECK (direction IN ('IN','OUT')),
  external_message_id varchar(200),
  body text NOT NULL,
  subject varchar(300),
  attachments jsonb NOT NULL DEFAULT '[]',
  intent text,
  refs jsonb NOT NULL DEFAULT '{}',
  is_auto boolean NOT NULL DEFAULT false,
  sent_by uuid,
  delivery_status text NOT NULL DEFAULT 'RECEIVED' CHECK (delivery_status IN ('RECEIVED','QUEUED','SENT','DELIVERED','READ','FAILED')),
  delivery_error text,
  tenant_id uuid NOT NULL, company_id uuid NOT NULL, branch_id uuid,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX conversation_messages_ext_uq ON m35.conversation_messages (tenant_id, external_message_id) WHERE external_message_id IS NOT NULL;
CREATE INDEX ON m35.conversation_messages (conversation_id, created_at);
COMMENT ON TABLE m35.conversation_messages IS 'external_message_id (WhatsApp wamid or email Message-ID) dedupes repeated webhooks.';

-- ----------------------------------------------------------------------
-- M27 customer queries: link to customer, contact and conversation
-- ----------------------------------------------------------------------
ALTER TABLE m27.cp_queries
  ADD COLUMN customer_id uuid, ADD COLUMN contact_id uuid, ADD COLUMN conversation_id uuid,
  ADD COLUMN channel text CHECK (channel IN ('PORTAL','WHATSAPP','EMAIL','PHONE')), ADD COLUMN subject varchar(300),
  ADD COLUMN task_id uuid;
ALTER TABLE m27.cp_queries ALTER COLUMN linked_ref DROP NOT NULL, ALTER COLUMN assigned_to DROP NOT NULL,
  ALTER COLUMN reopen_until DROP NOT NULL, ALTER COLUMN satisfaction DROP NOT NULL, ALTER COLUMN resolve_due DROP NOT NULL;
ALTER TABLE m27.cp_queries ADD CHECK (satisfaction IS NULL OR satisfaction BETWEEN 1 AND 5);
ALTER TABLE m27.cp_queries ADD CHECK (topic IN ('SHIPMENT_STATUS','INVOICE','QUOTE_REQUEST','QUOTE_STATUS','BOOKING_REQUEST','COMPLAINT','DOCUMENTS','OTHER'));

-- ----------------------------------------------------------------------
-- M23 contacts: find a customer from a phone or email
-- ----------------------------------------------------------------------
ALTER TABLE m23.contacts ALTER COLUMN email DROP NOT NULL, ALTER COLUMN mobile DROP NOT NULL, ALTER COLUMN role DROP NOT NULL;
ALTER TABLE m23.contacts ADD CHECK (mobile IS NULL OR mobile ~ '^\+[1-9][0-9]{7,14}$');
ALTER TABLE m23.contacts ADD CHECK (email IS NOT NULL OR mobile IS NOT NULL);
CREATE INDEX contacts_mobile ON m23.contacts (tenant_id, mobile);
CREATE INDEX contacts_email ON m23.contacts (tenant_id, lower(email));

-- ----------------------------------------------------------------------
-- M25 supplier and agent contacts (who receives RFQs, on which channel)
-- ----------------------------------------------------------------------
CREATE TABLE m25.supplier_contacts (
  contact_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  supplier_id uuid NOT NULL REFERENCES m25.suppliers,
  name varchar(120) NOT NULL,
  role varchar(60),
  email varchar(120),
  mobile varchar(20),
  language text NOT NULL DEFAULT 'EN' CHECK (language IN ('AR','EN')),
  rfq_modes text[] NOT NULL DEFAULT '{}',
  preferred_channel text NOT NULL DEFAULT 'EMAIL' CHECK (preferred_channel IN ('WHATSAPP','EMAIL')),
  whatsapp_consent boolean NOT NULL DEFAULT false,
  active boolean NOT NULL DEFAULT true,
  tenant_id uuid NOT NULL, company_id uuid NOT NULL, branch_id uuid,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1,
  CHECK (mobile IS NULL OR mobile ~ '^\+[1-9][0-9]{7,14}$'),
  CHECK (email IS NOT NULL OR mobile IS NOT NULL),
  CHECK (rfq_modes <@ ARRAY['AIR','OCEAN','ROAD','CUSTOMS','WAREHOUSE']::text[])
);
CREATE INDEX supplier_contacts_mobile ON m25.supplier_contacts (tenant_id, mobile);
CREATE INDEX supplier_contacts_email ON m25.supplier_contacts (tenant_id, lower(email));
COMMENT ON TABLE m25.supplier_contacts IS 'rfq_modes = which RFQs this person receives.';

-- ----------------------------------------------------------------------
-- M24 RFQs (spot requests) sent to suppliers and agents, and their replies
-- ----------------------------------------------------------------------
ALTER TABLE m24.spot_requests
  ADD COLUMN rfq_no varchar(20), ADD COLUMN mode text CHECK (mode IN ('AIR','OCEAN','ROAD','CUSTOMS','WAREHOUSE')),
  ADD COLUMN origin varchar(60), ADD COLUMN destination varchar(60), ADD COLUMN notes text,
  ADD COLUMN customer_id uuid, ADD COLUMN selected_response_id uuid;
ALTER TABLE m24.spot_requests ALTER COLUMN quotation_id DROP NOT NULL, ALTER COLUMN requested_at SET DEFAULT now(),
  ALTER COLUMN status SET DEFAULT 'REQUESTED';
ALTER TABLE m24.spot_requests ADD CONSTRAINT spot_requests_rfq_no_uq UNIQUE (tenant_id, rfq_no);

CREATE TABLE m24.spot_recipients (
  recipient_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  spot_id uuid NOT NULL REFERENCES m24.spot_requests,
  supplier_id uuid NOT NULL,
  supplier_contact_id uuid NOT NULL,
  supplier_name varchar(150) NOT NULL,
  channel text NOT NULL CHECK (channel IN ('WHATSAPP','EMAIL')),
  address varchar(200) NOT NULL,
  language text NOT NULL DEFAULT 'EN' CHECK (language IN ('AR','EN')),
  status text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','SENT','FAILED','RESPONDED','DECLINED','NO_RESPONSE')),
  sent_at timestamptz,
  reminded_at timestamptz,
  tenant_id uuid NOT NULL, company_id uuid NOT NULL, branch_id uuid,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1,
  UNIQUE (spot_id, supplier_contact_id)
);
COMMENT ON COLUMN m24.spot_recipients.supplier_id IS 'M25 supplier; checked through M25, not a cross-schema foreign key.';

CREATE TABLE m24.spot_responses (
  response_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  spot_id uuid NOT NULL REFERENCES m24.spot_requests,
  recipient_id uuid REFERENCES m24.spot_recipients,
  supplier_id uuid NOT NULL,
  raw_text text NOT NULL,
  amount numeric(16,2),
  currency char(3),
  transit_days integer,
  valid_until date,
  parsed_by text NOT NULL DEFAULT 'RULES' CHECK (parsed_by IN ('RULES','AI','STAFF')),
  parse_confidence numeric(5,2),
  source_message_id uuid,
  received_at timestamptz NOT NULL DEFAULT now(),
  tenant_id uuid NOT NULL, company_id uuid NOT NULL, branch_id uuid,
  created_by uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  row_version integer NOT NULL DEFAULT 1,
  CHECK (amount IS NULL OR (amount > 0 AND currency IS NOT NULL))
);
CREATE INDEX ON m24.spot_responses (spot_id);
ALTER TABLE m24.spot_requests ADD FOREIGN KEY (selected_response_id) REFERENCES m24.spot_responses;

-- ----------------------------------------------------------------------
-- Security for the new tables
-- ----------------------------------------------------------------------
SELECT core.secure_table('m31.wf_queues');
SELECT core.secure_table('m31.wf_queue_members');
SELECT core.secure_table('m35.conversations');
SELECT core.secure_table('m35.conversation_messages');
SELECT core.secure_table('m25.supplier_contacts');
SELECT core.secure_table('m24.spot_recipients');
SELECT core.secure_table('m24.spot_responses');

COMMIT;
