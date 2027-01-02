'use server';
import { cookies } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { api, apiForm, ApiError, simulateInbound } from '@/lib/api';

const s = (f: FormData, k: string) => {
  const v = f.get(k);
  return typeof v === 'string' && v.trim() !== '' ? v.trim() : undefined;
};
const n = (f: FormData, k: string) => {
  const v = s(f, k);
  return v === undefined ? undefined : Number(v);
};
const fail = (path: string, e: unknown): never => {
  if (e instanceof ApiError) redirect(`${path}${path.includes('?') ? '&' : '?'}error=${encodeURIComponent(e.message)}`);
  throw e;
};

export async function switchUser(f: FormData) {
  (await cookies()).set('ea_user', s(f, 'user') ?? '', { path: '/', sameSite: 'lax' });
  revalidatePath('/', 'layout');
}

export async function replyToConversation(id: string, f: FormData) {
  try {
    await api(`/v1/m35/conversations/${id}/reply`, { method: 'POST', body: { text: s(f, 'text') } });
  } catch (e) {
    fail(`/inbox/${id}`, e);
  }
  revalidatePath(`/inbox/${id}`);
}
export async function closeConversation(id: string) {
  await api(`/v1/m35/conversations/${id}/close`, { method: 'POST', body: {} });
  redirect('/inbox');
}

export async function moveTask(f: FormData) {
  try {
    await api(`/v1/m31/tasks/${s(f, 'task_id')}/transitions`, {
      method: 'POST',
      body: {
        to: s(f, 'to'),
        row_version: n(f, 'row_version'),
        reason: s(f, 'to') === 'CANCELLED' ? 'لا حاجة' : undefined,
      },
    });
  } catch (e) {
    fail('/tasks', e);
  }
  revalidatePath('/tasks');
}

export async function createRfq(f: FormData) {
  let id = '';
  try {
    const r = await api('/v1/m24/spot-requests', {
      method: 'POST',
      body: {
        mode: s(f, 'mode'),
        origin: s(f, 'origin'),
        destination: s(f, 'destination'),
        due_hours: n(f, 'due_hours') ?? 24,
        notes: s(f, 'notes'),
        shipment: {
          commodity: s(f, 'commodity'),
          pieces: n(f, 'pieces'),
          weight_kg: n(f, 'weight_kg'),
          volume_m3: n(f, 'volume_m3'),
          containers: s(f, 'containers'),
          ready_date: s(f, 'ready_date'),
          incoterm: s(f, 'incoterm'),
        },
      },
    });
    id = r.spot_id;
  } catch (e) {
    fail('/rfqs', e);
  }
  redirect(`/rfqs/${id}`);
}
export async function selectOffer(spotId: string, f: FormData) {
  try {
    await api(`/v1/m24/spot-requests/${spotId}/responses/${s(f, 'response_id')}/select`, {
      method: 'POST',
      body: { amount: n(f, 'amount'), currency: s(f, 'currency') },
    });
  } catch (e) {
    fail(`/rfqs/${spotId}`, e);
  }
  revalidatePath(`/rfqs/${spotId}`);
}

export async function createAirJob(f: FormData) {
  let id = '';
  try {
    const r = await api('/v1/m01/air-freight-jobs', {
      method: 'POST',
      idempotent: true,
      body: {
        customer_id: s(f, 'customer_id'),
        direction: s(f, 'direction'),
        origin_airport: s(f, 'origin'),
        dest_airport: s(f, 'destination'),
        service_scope: s(f, 'service_scope'),
        ready_date: s(f, 'ready_date'),
        commodity_en: s(f, 'commodity'),
        pieces: n(f, 'pieces'),
        gross_wt_kg: n(f, 'gross_wt_kg'),
        volume_cm3: Math.round((n(f, 'volume_m3') ?? 0) * 1_000_000),
        payment_condition: s(f, 'payment_condition'),
        is_dg: f.get('is_dg') === 'on',
        eta: s(f, 'eta') ? new Date(s(f, 'eta')!).toISOString() : undefined,
      },
    });
    id = r.job_id;
  } catch (e) {
    fail('/shipments', e);
  }
  redirect(`/shipments/${id}`);
}
export async function moveAirJob(id: string, f: FormData) {
  try {
    await api(`/v1/m01/air-freight-jobs/${id}/transitions`, {
      method: 'POST',
      body: { to: s(f, 'to'), row_version: n(f, 'row_version'), reason: s(f, 'reason') },
    });
  } catch (e) {
    fail(`/shipments/${id}`, e);
  }
  revalidatePath(`/shipments/${id}`);
}

export async function createCustomer(f: FormData) {
  let id = '';
  try {
    const me = await api('/v1/core/me');
    const r = await api('/v1/m23/customers', {
      method: 'POST',
      idempotent: true,
      body: {
        legal_name_ar: s(f, 'legal_name_ar'),
        legal_name_en: s(f, 'legal_name_en'),
        country_code: s(f, 'country_code'),
        vat_number: s(f, 'vat_number'),
        payment_type: s(f, 'payment_type'),
        preferred_language: s(f, 'preferred_language'),
        account_owner_id: me.user_id,
      },
    });
    id = r.customer_id;
  } catch (e) {
    fail('/customers', e);
  }
  redirect(`/customers/${id}`);
}
export async function addCustomerContact(customerId: string, f: FormData) {
  try {
    await api(`/v1/m23/customers/${customerId}/contacts`, {
      method: 'POST',
      body: {
        name: s(f, 'name'),
        role: s(f, 'role'),
        email: s(f, 'email'),
        mobile: s(f, 'mobile'),
        language: s(f, 'language'),
        whatsapp_consent: f.get('whatsapp_consent') === 'on',
      },
    });
  } catch (e) {
    fail(`/customers/${customerId}`, e);
  }
  revalidatePath(`/customers/${customerId}`);
}

export async function createSupplier(f: FormData) {
  try {
    await api('/v1/m25/suppliers', {
      method: 'POST',
      body: {
        legal_name_en: s(f, 'legal_name_en'),
        legal_name_ar: s(f, 'legal_name_ar'),
        country_code: s(f, 'country_code'),
        category: s(f, 'category'),
        currency: s(f, 'currency'),
        payment_terms_days: n(f, 'payment_terms_days'),
      },
    });
  } catch (e) {
    fail('/suppliers', e);
  }
  revalidatePath('/suppliers');
}
export async function addSupplierContact(f: FormData) {
  try {
    await api(`/v1/m25/suppliers/${s(f, 'supplier_id')}/contacts`, {
      method: 'POST',
      body: {
        name: s(f, 'name'),
        email: s(f, 'email'),
        mobile: s(f, 'mobile'),
        language: s(f, 'language'),
        rfq_modes: f.getAll('rfq_modes'),
        preferred_channel: s(f, 'preferred_channel'),
        whatsapp_consent: f.get('whatsapp_consent') === 'on',
      },
    });
  } catch (e) {
    fail('/suppliers', e);
  }
  revalidatePath('/suppliers');
}

export async function addQueueMember(f: FormData) {
  try {
    await api(`/v1/m31/queues/${s(f, 'queue_id')}/members`, {
      method: 'POST',
      body: {
        user_id: s(f, 'user_id'),
        display_name: s(f, 'display_name'),
        mobile: s(f, 'mobile'),
        email: s(f, 'email'),
        is_lead: f.get('is_lead') === 'on',
      },
    });
  } catch (e) {
    fail('/settings', e);
  }
  revalidatePath('/settings');
}

export async function simulate(f: FormData) {
  const channel = s(f, 'channel') ?? 'WHATSAPP';
  const r = await simulateInbound({
    channel,
    from: s(f, 'from'),
    text: s(f, 'text'),
    subject: s(f, 'subject'),
    external_message_id: `sim-${crypto.randomUUID()}`,
  });
  redirect(
    `/simulator?from=${encodeURIComponent(s(f, 'from') ?? '')}&channel=${channel}&result=${encodeURIComponent(JSON.stringify(r))}`,
  );
}

export async function inviteUser(f: FormData) {
  let ok = '';
  try {
    const r = await api('/v1/core/users', {
      method: 'POST',
      body: {
        email: s(f, 'email'),
        display_name: s(f, 'display_name'),
        mobile: s(f, 'mobile'),
        language: s(f, 'language'),
        roles: f.getAll('roles').map(String),
        password: s(f, 'password'),
      },
    });
    ok = r.invitation_sent ? `تم إرسال دعوة إلى ${r.email}` : `تم إنشاء حساب ${r.email}`;
  } catch (e) {
    fail('/users', e);
  }
  redirect(`/users?ok=${encodeURIComponent(ok)}`);
}
export async function setUserRoles(f: FormData) {
  try {
    await api(`/v1/core/users/${s(f, 'user_id')}/roles`, {
      method: 'PUT',
      body: { roles: f.getAll('roles').map(String) },
    });
  } catch (e) {
    fail('/users', e);
  }
  revalidatePath('/users');
}
export async function setUserStatus(f: FormData) {
  try {
    await api(`/v1/core/users/${s(f, 'user_id')}/status`, { method: 'POST', body: { status: s(f, 'status') } });
  } catch (e) {
    fail('/users', e);
  }
  revalidatePath('/users');
}

export async function saveProfile(f: FormData) {
  try {
    await api(`/v1/core/users/${s(f, 'user_id')}/profile`, {
      method: 'PUT',
      body: { display_name: s(f, 'display_name'), mobile: s(f, 'mobile') ?? null, language: s(f, 'language') },
    });
  } catch (e) {
    fail('/account', e);
  }
  revalidatePath('/', 'layout');
  redirect('/account?saved=1');
}

// ---------------------------------------------------------------- approvals (M31)
export async function decideApproval(id: string, f: FormData) {
  try {
    await api(`/v1/m31/wf-approvals/${id}/decisions`, {
      method: 'POST',
      body: { decision: s(f, 'decision'), comment: s(f, 'comment'), row_version: n(f, 'row_version') },
    });
  } catch (e) {
    fail(`/approvals/${id}`, e);
  }
  revalidatePath(`/approvals/${id}`);
}
export async function cancelApproval(id: string, f: FormData) {
  try {
    await api(`/v1/m31/wf-approvals/${id}/cancel`, {
      method: 'POST',
      body: { reason: s(f, 'reason'), row_version: n(f, 'row_version') },
    });
  } catch (e) {
    fail(`/approvals/${id}`, e);
  }
  revalidatePath(`/approvals/${id}`);
}
export async function resubmitApproval(id: string, f: FormData) {
  try {
    await api(`/v1/m31/wf-approvals/${id}/resubmit`, { method: 'POST', body: { row_version: n(f, 'row_version') } });
  } catch (e) {
    fail(`/approvals/${id}`, e);
  }
  revalidatePath(`/approvals/${id}`);
}
export async function requestAirJobCancel(id: string, f: FormData) {
  let approvalId = '';
  try {
    const a = await api(`/v1/m01/air-freight-jobs/${id}/cancel-requests`, {
      method: 'POST',
      body: { reason: s(f, 'reason'), row_version: n(f, 'row_version') },
    });
    approvalId = a.approval_id;
  } catch (e) {
    fail(`/shipments/${id}`, e);
  }
  redirect(`/approvals/${approvalId}`);
}
export async function addMatrix(f: FormData) {
  try {
    await api('/v1/m31/wf-matrix', {
      method: 'POST',
      body: {
        approval_type: s(f, 'approval_type'),
        name_ar: s(f, 'name_ar'),
        band_from: n(f, 'band_from') ?? 0,
        band_to: n(f, 'band_to') ?? 999999999999,
        roles: [s(f, 'role1'), s(f, 'role2'), s(f, 'role3')].filter(Boolean),
      },
    });
  } catch (e) {
    fail('/settings', e);
  }
  revalidatePath('/settings');
}
export async function deactivateMatrix(id: string) {
  try {
    await api(`/v1/m31/wf-matrix/${id}/deactivate`, { method: 'POST', body: {} });
  } catch (e) {
    fail('/settings', e);
  }
  revalidatePath('/settings');
}
export async function createDelegation(f: FormData) {
  try {
    await api('/v1/m31/wf-delegations', {
      method: 'POST',
      body: {
        delegate: s(f, 'delegate'),
        valid_from: new Date(`${s(f, 'valid_from')}T00:00:00+03:00`).toISOString(),
        valid_to: new Date(`${s(f, 'valid_to')}T23:59:59+03:00`).toISOString(),
        reason: s(f, 'reason'),
      },
    });
  } catch (e) {
    fail('/approvals?box=delegations', e);
  }
  revalidatePath('/approvals');
}
export async function revokeDelegation(id: string) {
  try {
    await api(`/v1/m31/wf-delegations/${id}/revoke`, { method: 'POST', body: {} });
  } catch (e) {
    fail('/approvals?box=delegations', e);
  }
  revalidatePath('/approvals');
}

// ---------------------------------------------------------------- documents (M30)
export async function uploadDocument(back: string, f: FormData) {
  const file = f.get('file');
  if (!(file instanceof File) || !file.size) fail(back, new ApiError(422, { message_ar: 'اختار ملف' }));
  const form = new FormData();
  for (const k of ['record_type', 'record_id', 'doc_class', 'title']) {
    const v = s(f, k);
    if (v) form.set(k, v);
  }
  form.set('file', file as File, (file as File).name);
  try {
    await apiForm('/v1/m30/doc-documents', form);
  } catch (e) {
    fail(back, e);
  }
  revalidatePath(back);
}
