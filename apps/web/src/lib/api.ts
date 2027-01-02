import 'server-only';
import { cache } from 'react';
import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { AUTH_MODE, COOKIE } from './auth-config';

/**
 * Server-side calls to the ERP API.
 * - WEB_AUTH_MODE=supabase: sends the signed-in user's Supabase token; the API reads their companies and roles.
 * - WEB_AUTH_MODE=demo: no sign-in; sends the AUTH_DEV_BYPASS headers for the user picked in the header bar.
 */
const API = process.env.EA_API_URL ?? 'http://localhost:3000';
const TENANT = process.env.EA_DEV_TENANT ?? '11111111-1111-1111-1111-111111111111';
const COMPANY = process.env.EA_DEV_COMPANY ?? '22222222-2222-2222-2222-222222222222';

export const DEMO_USERS = [
  { id: '44444444-0000-0000-0000-000000000001', name: 'مدير النظام' },
  { id: '44444444-0000-0000-0000-000000000002', name: 'فهد — المبيعات' },
  { id: '44444444-0000-0000-0000-000000000003', name: 'نورة — العمليات' },
  { id: '44444444-0000-0000-0000-000000000004', name: 'خالد — المالية' },
  { id: '44444444-0000-0000-0000-000000000005', name: 'سارة — خدمة العملاء' },
  { id: '44444444-0000-0000-0000-000000000006', name: 'عمر — التسعير' },
];

export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly body: { code?: string; message_ar?: string; message_en?: string; field?: string },
  ) {
    super(body.message_ar ?? body.message_en ?? `HTTP ${status}`);
  }
}

export interface Me {
  user_id: string;
  company_id: string;
  roles: string[];
  user: { user_id: string; display_name: string; email: string | null; mobile?: string | null; language: string } | null;
  companies: { company_id: string; legal_name_ar: string; legal_name_en: string }[];
}

/** Demo mode only: the user picked in the header bar. */
export async function demoUser() {
  const id = (await cookies()).get('ea_user')?.value ?? DEMO_USERS[0]!.id;
  return DEMO_USERS.find((u) => u.id === id) ?? DEMO_USERS[0]!;
}

/** Who is signed in, their companies and their roles in the current company (once per request). */
export const me = cache(async (): Promise<Me> => api<Me>('/v1/core/me'));

export const hasRole = (m: Me, ...roles: string[]) => m.roles.some((r) => r === 'ADM' || roles.includes(r));

async function headers(extra: Record<string, string> = {}): Promise<Record<string, string>> {
  const jar = await cookies();
  const base = { 'content-type': 'application/json', ...extra };
  if (AUTH_MODE === 'supabase') {
    const token = jar.get(COOKIE.access)?.value;
    const company = jar.get(COOKIE.company)?.value;
    return {
      ...base,
      ...(token ? { authorization: `Bearer ${token}` } : {}),
      ...(company ? { 'x-company-id': company } : {}),
    };
  }
  const u = await demoUser();
  return {
    ...base,
    'x-dev-tenant': TENANT,
    'x-dev-companies': COMPANY,
    'x-company-id': COMPANY,
    'x-dev-user': u.id,
  };
}

/** multipart upload (documents); the browser's File goes through the server action to the API. */
export async function apiForm<T = any>(path: string, form: FormData): Promise<T> {
  const h = await headers();
  delete h['content-type']; // fetch sets the multipart boundary
  const res = await fetch(API + path, { method: 'POST', headers: h, body: form, cache: 'no-store' });
  const json = await res.json().catch(() => ({}));
  if (AUTH_MODE === 'supabase' && res.status === 401) redirect('/login?expired=1');
  if (!res.ok) throw new ApiError(res.status, json);
  return json as T;
}

export async function api<T = any>(
  path: string,
  init: { method?: string; body?: unknown; idempotent?: boolean } = {},
): Promise<T> {
  const res = await fetch(API + path, {
    method: init.method ?? 'GET',
    headers: await headers(init.idempotent ? { 'idempotency-key': crypto.randomUUID() } : {}),
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
    cache: 'no-store',
  });
  const json = await res.json().catch(() => ({}));
  // signed out, token rejected or the company cookie is stale: start again at the sign-in page
  if (AUTH_MODE === 'supabase' && (res.status === 401 || json?.code === 'AUTH-E004')) redirect('/login?expired=1');
  if (!res.ok) throw new ApiError(res.status, json);
  return json as T;
}

/** The simulator posts like n8n does, with the integration API key. */
export async function simulateInbound(body: unknown) {
  const res = await fetch(`${API}/v1/automation/inbound`, {
    method: 'POST',
    cache: 'no-store',
    headers: {
      'content-type': 'application/json',
      'x-api-key': process.env.EA_SIMULATOR_API_KEY ?? 'demo-n8n-key-change-me',
    },
    body: JSON.stringify(body),
  });
  return res.json();
}
