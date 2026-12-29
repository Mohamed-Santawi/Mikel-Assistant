-- 0005 Identity: sign-in through Supabase Auth (or any OIDC provider), staff roles, per-company access.
--
-- The identity provider only proves who someone is (the token's `sub`). Which tenant, companies and roles
-- that person has lives here, in core.users and core.user_roles, so an admin manages access in the ERP and
-- the provider can be swapped (Supabase Auth today, Keycloak or the client's own SSO later) without data changes.
BEGIN;

-- ----------------------------------------------------------------------
-- Role catalog (role keys used in the FRD transition tables). Names marked (confirm) are our reading of the FRD.
-- ----------------------------------------------------------------------
INSERT INTO core.roles (role_code, module, name_en, name_ar) VALUES
  ('ADM', 'CORE', 'System administrator', 'مدير النظام'),
  ('OPS', 'M01', 'Operations coordinator', 'منسق عمليات'),
  ('OPM', 'M25', 'Operations manager', 'مدير العمليات'),
  ('AFM', 'M01', 'Air freight manager', 'مدير الشحن الجوي'),
  ('OFM', 'M02', 'Ocean freight manager', 'مدير الشحن البحري'),
  ('RFM', 'M03', 'Road freight manager', 'مدير النقل البري'),
  ('DRV', 'M03', 'Driver', 'سائق'),
  ('CUS', 'M06', 'Customs broker', 'مخلّص جمركي'),
  ('CMG', 'M06', 'Commercial manager (confirm)', 'المدير التجاري (للتأكيد)'),
  ('CCO', 'M07', 'Compliance officer', 'مسؤول الالتزام'),
  ('FMG', 'M19', 'Finance manager', 'المدير المالي'),
  ('CFO', 'M25', 'Chief financial officer', 'الرئيس التنفيذي للمالية'),
  ('BCL', 'M20', 'Billing clerk', 'موظف فوترة'),
  ('BMG', 'M20', 'Billing manager', 'مدير الفوترة'),
  ('SMG', 'M23', 'Sales manager', 'مدير المبيعات'),
  ('SEX', 'M23', 'Sales executive', 'مندوب مبيعات'),
  ('PRA', 'M24', 'Pricing analyst', 'محلل تسعير'),
  ('PRM', 'M24', 'Pricing manager', 'مدير التسعير'),
  ('PMG', 'M25', 'Procurement manager', 'مدير المشتريات'),
  ('CST', 'M27', 'Customer service agent (confirm)', 'موظف خدمة العملاء (للتأكيد)'),
  ('CXM', 'M27', 'Customer experience manager', 'مدير تجربة العملاء'),
  ('DCT', 'M30', 'Document controller', 'مسؤول الوثائق'),
  ('EMP', 'M30', 'Employee', 'موظف'),
  ('DPO', 'M35', 'Data protection officer', 'مسؤول حماية البيانات'),
  ('ENG', 'M35', 'Integration engineer', 'مهندس التكامل'),
  ('SEC', 'M35', 'Security officer', 'مسؤول أمن المعلومات'),
  ('TEC', 'M35', 'Technical support', 'الدعم الفني')
ON CONFLICT (role_code) DO NOTHING;

-- ----------------------------------------------------------------------
-- Users: e-mail and mobile for sign-in and invitations, INVITED status, optimistic locking
-- ----------------------------------------------------------------------
ALTER TABLE core.users
  ADD COLUMN email varchar(254),
  ADD COLUMN mobile varchar(20),
  ADD COLUMN last_sign_in_at timestamptz,
  ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now(),
  ADD COLUMN row_version integer NOT NULL DEFAULT 1;
ALTER TABLE core.users DROP CONSTRAINT IF EXISTS users_status_check;
ALTER TABLE core.users ADD CONSTRAINT users_status_check CHECK (status IN ('INVITED','ACTIVE','LOCKED','REMOVED'));
CREATE UNIQUE INDEX users_email_uq ON core.users (tenant_id, lower(email)) WHERE email IS NOT NULL;
COMMENT ON COLUMN core.users.oidc_subject IS 'The identity provider''s user id (Supabase auth.users.id, or the OIDC sub).';

-- user_roles had no row security; reach it only through a visible user (core.users is tenant-isolated)
ALTER TABLE core.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.user_roles FORCE ROW LEVEL SECURITY;
CREATE POLICY through_user ON core.user_roles
  USING (EXISTS (SELECT 1 FROM core.users u WHERE u.user_id = user_roles.user_id))
  WITH CHECK (EXISTS (SELECT 1 FROM core.users u WHERE u.user_id = user_roles.user_id)
              AND company_id = ANY (core.current_companies()));

-- ----------------------------------------------------------------------
-- Identity lookup at sign-in. Before the tenant is known, the API cannot read core.users through RLS;
-- core.resolve_identity runs as ea_auth, which may read only what the lookup needs.
-- ----------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ea_auth') THEN
    CREATE ROLE ea_auth NOLOGIN NOBYPASSRLS;
  END IF;
  IF NOT (SELECT rolsuper FROM pg_roles WHERE rolname = current_user) THEN
    EXECUTE format('GRANT ea_auth TO %I', current_user);
  END IF;
END $$;
GRANT USAGE ON SCHEMA core TO ea_auth;
GRANT SELECT ON core.users, core.user_roles, core.companies TO ea_auth;
CREATE POLICY identity_lookup ON core.users FOR SELECT TO ea_auth USING (true);
CREATE POLICY identity_lookup ON core.user_roles FOR SELECT TO ea_auth USING (true);
CREATE POLICY identity_lookup ON core.companies FOR SELECT TO ea_auth USING (true);

CREATE OR REPLACE FUNCTION core.resolve_identity(p_subject text)
RETURNS TABLE (user_id uuid, tenant_id uuid, kind text, status text, display_name text, language text,
               email text, company_ids uuid[], roles jsonb)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, core AS $$
  SELECT u.user_id, u.tenant_id, u.kind, u.status, u.display_name::text, u.language, u.email::text,
         coalesce(array_agg(DISTINCT r.company_id) FILTER (WHERE r.company_id IS NOT NULL), '{}'),
         coalesce(jsonb_agg(DISTINCT jsonb_build_object('company_id', r.company_id, 'role', r.role_code,
                                                        'branch_id', r.branch_id))
                  FILTER (WHERE r.role_code IS NOT NULL), '[]'::jsonb)
  FROM core.users u
  LEFT JOIN core.user_roles r
         ON r.user_id = u.user_id
        AND r.valid_from <= current_date AND (r.valid_to IS NULL OR r.valid_to >= current_date)
        AND EXISTS (SELECT 1 FROM core.companies c WHERE c.company_id = r.company_id AND c.tenant_id = u.tenant_id)
  WHERE u.oidc_subject = p_subject
  GROUP BY u.user_id
$$;
GRANT CREATE ON SCHEMA core TO ea_auth;   -- needed only to take ownership; revoked on the next line but one
ALTER FUNCTION core.resolve_identity(text) OWNER TO ea_auth;
REVOKE CREATE ON SCHEMA core FROM ea_auth;
REVOKE ALL ON FUNCTION core.resolve_identity(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION core.resolve_identity(text) TO ea_app;
COMMENT ON FUNCTION core.resolve_identity IS 'Sign-in lookup: provider subject -> user, tenant, companies and active roles. Runs as ea_auth.';

COMMIT;
