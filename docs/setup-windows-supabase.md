# Setup: Windows + Supabase + n8n Cloud (no Docker)

Tested path for development. Docker is only needed later for Keycloak and MinIO (milestone 1) or for a self-hosted n8n.

## 1. Tools

```powershell
node -v                      # 22 or newer
npm install -g pnpm@10       # if EPERM: run PowerShell as Administrator
pnpm -v                      # if "running scripts is disabled": Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

## 2. Install and build

```powershell
cd I:\Freelance\early-arrive-erp
pnpm install
copy .env.example .env
pnpm build                   # must end with "Tasks: 4 successful"
```

## 3. Database on Supabase

1. supabase.com → New project. Keep the database password.
2. In `.env`:
   - set strong values for `EA_APP_PASSWORD` and `EA_RELAY_PASSWORD`;
   - comment out the three Option B lines and fill in the three Option A lines (Project → **Connect** → **Session pooler**),
     using `postgres.<ref>` with the database password, `ea_app.<ref>` with `EA_APP_PASSWORD`, `ea_relay.<ref>` with
     `EA_RELAY_PASSWORD`.
3. Build the database:

```powershell
pnpm db:migrate              # creates schemas core, m01 … m35 (~200 tables)
pnpm db:test                 # "passed" twice
pnpm db:seed                 # demo company, staff, customers, suppliers, shipments, invoices
```

The tables are visible in Supabase → Table Editor (choose the schema at the top: `core`, `m23`, `m35`, …).
Do not use Supabase's auto-generated REST API or Auth for these schemas; the ERP API is the only way in.

## 4. Run

Three PowerShell windows in the project folder:

```powershell
pnpm --filter @ea/api dev    # API  http://localhost:3000/health
pnpm relay                   # events → n8n
pnpm --filter @ea/web dev    # Web  http://localhost:3001
```

Try it: web app → **تجربة رسالة واتساب**, or `node tools/demo/simulate.mjs` (fourth window).

## 5. n8n Cloud

n8n Cloud must reach your API, and the relay must reach n8n Cloud.

1. **Expose the API** (development): `winget install --id Cloudflare.cloudflared` then
   `cloudflared tunnel --url http://localhost:3000` → copy the `https://….trycloudflare.com` URL
   (it changes each run; a fixed URL comes when the API is deployed).
2. **Import** the five files in `n8n\workflows\` (Workflows → Import from file).
3. **Credentials** (Header Auth):
   - `EA ERP API key` → name `X-Api-Key`, value `demo-n8n-key-change-me` (development key; make a real one for production, see `.env.example`);
   - `WhatsApp Cloud API token` → name `Authorization`, value `Bearer <token>` (when Meta is ready);
   - IMAP / SMTP for the company mailbox (when ready).
4. **Config node** in each workflow: `erpUrl` = the tunnel URL, `relaySecret` = `RELAY_SIGNING_SECRET` from `.env`,
   `appUrl`, and later the WhatsApp ids.
5. **Activate** workflows 03, 04, 05 and copy their production webhook URLs into `.env`:

```
EVENT_WEBHOOKS=[{"match":"api.message.outbound_requested","url":"https://<you>.app.n8n.cloud/webhook/ea-outbound"},{"match":"wf.task.created","url":"https://<you>.app.n8n.cloud/webhook/ea-staff-alert"},{"match":"prc.spot.requested","url":"https://<you>.app.n8n.cloud/webhook/ea-rfq-send"}]
```

   Restart `pnpm relay`. Workflow 01 (WhatsApp) and 02 (email) are activated when Meta and the mailbox are connected.

## Data residency

Supabase is fine for development and demos. For production confirm with Early Arrive where Saudi personal and tax data
may be hosted (PDPL / ZATCA); the same migrations run on any PostgreSQL 15+.
