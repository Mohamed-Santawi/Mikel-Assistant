import { NextResponse } from 'next/server';
import { api, ApiError } from '@/lib/api';

/** Opens a document: asks the API for a short-lived signed link (the download is logged) and redirects to it. */
export async function GET(_req: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  try {
    const r = await api<{ url: string }>(`/v1/m30/doc-documents/${id}/download`);
    return NextResponse.redirect(r.url);
  } catch (e) {
    const msg = e instanceof ApiError ? e.message : 'تعذر فتح المستند';
    return new NextResponse(msg, {
      status: e instanceof ApiError ? e.status : 500,
      headers: { 'content-type': 'text/plain; charset=utf-8' },
    });
  }
}
