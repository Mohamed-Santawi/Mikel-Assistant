import { env } from '../config/env';
import { AppError } from '../errors/app-error';

/**
 * Private object storage for documents (Supabase Storage REST, with the server-side secret key).
 * Files are never public: downloads use short-lived signed links, and every one is logged in m30.doc_access_log.
 */
export class Storage {
  static readonly bucket = process.env.STORAGE_BUCKET || 'ea-documents';
  /** Where the files physically are (m30.doc_documents.storage_region). Supabase dev project: EU. */
  static readonly region = process.env.STORAGE_REGION || 'EU';
  private static bucketReady = false;

  static configured() {
    return !!env.SUPABASE_URL && !!env.SUPABASE_SERVICE_KEY;
  }

  private static async call(method: string, path: string, body?: BodyInit, contentType = 'application/json') {
    if (!Storage.configured()) {
      throw new AppError(
        503,
        'DOC-E020',
        'File storage is not configured (SUPABASE_URL / SUPABASE_SERVICE_KEY).',
        'تخزين الملفات مش متظبط على السيرفر.',
      );
    }
    const key = env.SUPABASE_SERVICE_KEY!;
    return fetch(`${env.SUPABASE_URL!.replace(/\/$/, '')}/storage/v1${path}`, {
      method,
      headers: { apikey: key, authorization: `Bearer ${key}`, 'content-type': contentType },
      body,
    });
  }

  /** Creates the private bucket on first use (idempotent). */
  static async ensureBucket() {
    if (Storage.bucketReady) return;
    const res = await Storage.call(
      'POST',
      '/bucket',
      JSON.stringify({ id: Storage.bucket, name: Storage.bucket, public: false, file_size_limit: MAX_BYTES }),
    );
    const j = (await res.json().catch(() => ({}))) as { message?: string; error?: string; statusCode?: string };
    if (!res.ok && !/exist|duplicate/i.test(`${j.message} ${j.error}`) && j.statusCode !== '409') {
      throw new AppError(
        502,
        'DOC-E021',
        `Storage: ${j.message ?? res.status}`,
        `خطأ في تخزين الملفات: ${j.message ?? res.status}`,
      );
    }
    Storage.bucketReady = true;
  }

  static async put(path: string, data: Buffer, mime: string) {
    await Storage.ensureBucket();
    const res = await Storage.call('POST', `/object/${Storage.bucket}/${encodePath(path)}`, new Uint8Array(data), mime);
    if (!res.ok) {
      const j = (await res.json().catch(() => ({}))) as { message?: string };
      throw new AppError(
        502,
        'DOC-E022',
        `Storage upload failed: ${j.message ?? res.status}`,
        'رفع الملف فشل، حاول تاني.',
      );
    }
  }

  /** Signed download link valid for `seconds` (default 5 minutes). */
  static async signedUrl(path: string, fileName: string, seconds = 300): Promise<string> {
    const res = await Storage.call(
      'POST',
      `/object/sign/${Storage.bucket}/${encodePath(path)}`,
      JSON.stringify({ expiresIn: seconds }),
    );
    const j = (await res.json().catch(() => ({}))) as { signedURL?: string; signedUrl?: string; message?: string };
    const u = j.signedURL ?? j.signedUrl;
    if (!res.ok || !u)
      throw new AppError(502, 'DOC-E023', `Storage: ${j.message ?? res.status}`, 'تعذر تجهيز رابط التحميل.');
    const base = `${env.SUPABASE_URL!.replace(/\/$/, '')}/storage/v1`;
    return `${base}${u.startsWith('/') ? '' : '/'}${u}&download=${encodeURIComponent(fileName)}`;
  }
}

export const MAX_BYTES = Number(process.env.MAX_UPLOAD_MB || 20) * 1024 * 1024;
const encodePath = (p: string) => p.split('/').map(encodeURIComponent).join('/');
