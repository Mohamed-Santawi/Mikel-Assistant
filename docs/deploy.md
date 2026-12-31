# Deploy: Render (API) + Vercel (web) + Supabase

For development and client demos. Supabase is in eu-west-1: production data needs hosting in Saudi Arabia (open point).

**Before deploying:** real sign-in must work locally (`docs/setup-windows-supabase.md` §4b). The public API always runs
with `AUTH_DEV_BYPASS=false`; never deploy demo mode or the demo n8n key.

## 1. API on Render
1. render.com → sign in with GitHub → **New → Blueprint** → pick the repo. Render reads `render.yaml`.
2. Fill the variables it asks for (same values as your `.env`):
   - `DATABASE_URL`, `DATABASE_URL_RELAY`: the Supabase session-pooler URLs for `ea_app` and `ea_relay`.
   - `SUPABASE_URL`, `SUPABASE_SERVICE_KEY` (secret key).
   - `APP_URL`: the Vercel address (step 2). Put any value now and fix it after step 2.
   - `INTEGRATION_CLIENTS`: your line with a **new** n8n key hash (not the demo one).
3. Deploy. Check `https://<service>.onrender.com/health` → `{"status":"ok"}`.

The relay runs inside the API (`RELAY_IN_API=true`), so one free service is enough. `EVENT_WEBHOOKS` stays `[]` until
n8n is connected. Free services sleep after 15 minutes idle; the first request then takes about a minute.

## 2. Web on Vercel
1. vercel.com → **Add New → Project** → the repo → **Root Directory: `apps/web`** (framework Next.js is detected).
2. Environment variables:
   | Name | Value |
   | --- | --- |
   | `EA_API_URL` | `https://<service>.onrender.com` |
   | `WEB_AUTH_MODE` | `supabase` |
   | `SUPABASE_URL` | `https://<project-ref>.supabase.co` |
   | `SUPABASE_PUBLISHABLE_KEY` | the publishable key (never the secret key) |
   | `APP_URL` | `https://<project>.vercel.app` |
3. Deploy, then set the same `APP_URL` on Render and redeploy both.

## 3. Supabase
Authentication → URL Configuration: **Site URL** = the Vercel address; add `<Vercel address>/auth/accept` to
**Redirect URLs**.

## Updates
`git push` to `main` → Render and Vercel rebuild by themselves. New migrations still run from your machine:
`pnpm db:migrate` (before pushing code that needs them).
