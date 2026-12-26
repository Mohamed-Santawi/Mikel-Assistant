import 'server-only';
import { cookies } from 'next/headers';

/**
 * Server-side calls to the ERP API. Until Keycloak sign-in is wired (milestone 1), the web app runs in
 * demo mode: it sends the AUTH_DEV_BYPASS headers for the user chosen in the header bar.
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

export async function currentUser() {
  const id = (await cookies()).get('ea_user')?.value ?? DEMO_USERS[0]!.id;
  return DEMO_USERS.find((u) => u.id === id) ?? DEMO_USERS[0]!;
}

async function headers(extra: Record<string, string> = {}) {
  const u = await currentUser();
  return {
    'x-dev-tenant': TENANT,
    'x-dev-companies': COMPANY,
    'x-company-id': COMPANY,
    'x-dev-user': u.id,
    'content-type': 'application/json',
    ...extra,
  };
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
