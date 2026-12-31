// Creates the first system administrator: a Supabase Auth account plus the ERP user with role ADM.
// After this, every other user is added from the web app (Users screen).
//
//   pnpm auth:admin --email you@company.com --password "a long password" --name "مدير النظام"
//   First run on an empty database (no company yet) — also create the company:
//   pnpm auth:admin --email … --password … --name … --company-en "Early Arrive Logistics" --company-ar "إيرلي أرايف" --country SA --currency SAR
//
// Needs in .env: DATABASE_URL_OWNER, SUPABASE_URL, SUPABASE_SERVICE_KEY.
import { readFileSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseArgs } from 'node:util';
import pg from 'pg';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
if (existsSync(join(root, '.env'))) {
  for (const line of readFileSync(join(root, '.env'), 'utf8').split('\n')) {
    const m = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/);
    if (m && !process.env[m[1]]) process.env[m[1]] = m[2];
  }
}
const { values: a } = parseArgs({
  args: process.argv.slice(2).filter((x) => x !== '--'),
  options: {
    email: { type: 'string' },
    password: { type: 'string' },
    name: { type: 'string', default: 'مدير النظام' },
    'company-en': { type: 'string' },
    'company-ar': { type: 'string' },
    country: { type: 'string', default: 'SA' },
    currency: { type: 'string', default: 'SAR' },
  },
});
const die = (m) => {
  console.error(`✖ ${m}`);
  process.exit(1);
};
if (!a.email || !a.password) die('--email and --password are required');
if (a.password.length < 10) die('use a password of at least 10 characters');
const SB = (process.env.SUPABASE_URL ?? '').replace(/\/$/, '');
const KEY = process.env.SUPABASE_SERVICE_KEY;
if (!SB || !KEY) die('set SUPABASE_URL and SUPABASE_SERVICE_KEY in .env');
const email = a.email.trim().toLowerCase();

async function sb(method, path, body) {
  const r = await fetch(`${SB}/auth/v1${path}`, {
    method,
    headers: { apikey: KEY, authorization: `Bearer ${KEY}`, 'content-type': 'application/json' },
    body: body && JSON.stringify(body),
  });
  return { ok: r.ok, status: r.status, json: await r.json().catch(() => ({})) };
}

// 1) the sign-in account
let authId;
const created = await sb('POST', '/admin/users', { email, password: a.password, email_confirm: true });
if (created.ok) {
  authId = created.json.id;
  console.log(`✔ Supabase account created for ${email}`);
} else if (created.status === 422) {
  const list = await sb('GET', '/admin/users?per_page=1000');
  authId = list.json.users?.find((u) => u.email?.toLowerCase() === email)?.id;
  if (!authId) die(`Supabase says the e-mail exists but it was not found: ${JSON.stringify(created.json)}`);
  console.log(`✔ Supabase account already exists for ${email}; linking it (password unchanged)`);
} else die(`Supabase Auth: ${created.status} ${JSON.stringify(created.json)}`);

// 2) the ERP user with ADM in every company of the tenant
const db = new pg.Client({ connectionString: process.env.DATABASE_URL_OWNER });
await db.connect();
try {
  await db.query('BEGIN');
  await db.query('SET LOCAL ROLE ea_auth'); // may read companies before the tenant is known
  let { rows: companies } = await db.query(
    'SELECT tenant_id, company_id, legal_name_en FROM core.companies ORDER BY created_at',
  );
  await db.query('RESET ROLE');
  if (!companies.length) {
    if (!a['company-en'] || !a['company-ar']) die('no company in the database yet: add --company-en and --company-ar');
    const t = (await db.query('INSERT INTO core.tenants (name) VALUES ($1) RETURNING tenant_id', [a['company-en']]))
      .rows[0];
    await db.query(`SELECT set_config('app.tenant_id', $1, true)`, [t.tenant_id]);
    const c = (
      await db.query(
        `INSERT INTO core.companies (tenant_id, legal_name_en, legal_name_ar, country, base_currency)
         VALUES ($1, $2, $3, $4, $5) RETURNING tenant_id, company_id, legal_name_en`,
        [t.tenant_id, a['company-en'], a['company-ar'], a.country, a.currency],
      )
    ).rows[0];
    await db.query(
      `INSERT INTO core.branches (tenant_id, company_id, code, name_en, name_ar) VALUES ($1, $2, 'HQ', 'Head office', 'المركز الرئيسي')`,
      [c.tenant_id, c.company_id],
    );
    companies = [c];
    console.log(`✔ company created: ${c.legal_name_en}`);
  }
  const tenant = companies[0].tenant_id;
  const ids = companies.filter((c) => c.tenant_id === tenant).map((c) => c.company_id);
  await db.query(`SELECT set_config('app.tenant_id', $1, true), set_config('app.company_ids', $2, true)`, [
    tenant,
    `{${ids.join(',')}}`,
  ]);
  const existing = await db.query('SELECT user_id FROM core.users WHERE lower(email) = $1 OR oidc_subject = $2', [
    email,
    authId,
  ]);
  let userId = existing.rows[0]?.user_id;
  if (userId) {
    await db.query(
      `UPDATE core.users SET oidc_subject = $2, email = $3, status = 'ACTIVE', updated_at = now(), row_version = row_version + 1 WHERE user_id = $1`,
      [userId, authId, email],
    );
  } else {
    userId = (
      await db.query(
        `INSERT INTO core.users (tenant_id, oidc_subject, kind, display_name, language, email, status)
         VALUES ($1, $2, 'STAFF', $3, 'AR', $4, 'ACTIVE') RETURNING user_id`,
        [tenant, authId, a.name, email],
      )
    ).rows[0].user_id;
  }
  for (const c of ids) {
    await db.query(
      `INSERT INTO core.user_roles (user_id, role_code, company_id, valid_from, granted_by)
       VALUES ($1, 'ADM', $2, current_date, $1)
       ON CONFLICT (user_id, role_code, company_id, valid_from) DO UPDATE SET valid_to = NULL`,
      [userId, c],
    );
  }
  // default approval route so the ERP works on day one (editable in Settings → approval matrix)
  for (const c of ids) {
    await db.query(
      `INSERT INTO m31.wf_matrix (version, approval_type, name_ar, band_from, band_to, levels, effective_from, approved_by,
                                  tenant_id, company_id, created_by)
       SELECT 1, 'AF_JOB_CANCEL', 'إلغاء شحنة جوية بعد الحجز', 0, 999999999999, '[{"role":"AFM"}]', current_date,
              ARRAY[$1::uuid], $2, $3, $1
       WHERE NOT EXISTS (SELECT 1 FROM m31.wf_matrix WHERE approval_type = 'AF_JOB_CANCEL' AND company_id = $3)`,
      [userId, tenant, c],
    );
  }
  await db.query('COMMIT');
  console.log(`✔ ${email} is system administrator (ADM) in ${ids.length} compan${ids.length === 1 ? 'y' : 'ies'}`);
  console.log('  Sign in at the web app with this e-mail and password.');
} catch (e) {
  await db.query('ROLLBACK').catch(() => {});
  die(e.message);
} finally {
  await db.end();
}
