import { Inject, Injectable } from '@nestjs/common';
import { createHash, randomUUID } from 'node:crypto';
import { sql, withTenant, type DB, type Kysely, type TenantContext, type Tx } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { AppError } from '../../platform/errors/app-error';
import { audit } from '../../platform/audit/audit';
import { writeEvent } from '../../platform/outbox/outbox';
import { assertTransition } from '../../platform/state/state-machine';
import { M30_DOC_DOCUMENTS } from '../../generated/state-machines';
import { MAX_BYTES, Storage } from '../../platform/storage/storage';

export const DOC_CLASSES = [
  'SHIPMENT',
  'ACCOUNTING_TAX',
  'CONTRACT',
  'CORRESPONDENCE',
  'LICENCE',
  'PERSONNEL',
  'WORKING',
] as const;
export const RECORD_TYPES = [
  'AIR_JOB',
  'OCEAN_JOB',
  'ROAD_JOB',
  'CUSTOMER',
  'SUPPLIER',
  'INVOICE',
  'QUOTATION',
  'RFQ',
  'CONVERSATION',
] as const;

/**
 * Years to keep each class when the company has no rule in m30.doc_retention_rules.
 * Defaults to confirm with the client (Saudi commercial books and tax records: 10 years).
 */
const DEFAULT_YEARS: Record<string, number> = {
  SHIPMENT: 10,
  ACCOUNTING_TAX: 10,
  CONTRACT: 10,
  LICENCE: 10,
  PERSONNEL: 10,
  CORRESPONDENCE: 5,
  WORKING: 1,
};

/** File types we accept, checked by content (magic bytes), not by the name the browser sent. */
const TYPES: { mime: string; ext: string[]; sniff: (b: Buffer) => boolean }[] = [
  { mime: 'application/pdf', ext: ['pdf'], sniff: (b) => b.subarray(0, 5).toString('latin1') === '%PDF-' },
  {
    mime: 'image/png',
    ext: ['png'],
    sniff: (b) => b.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])),
  },
  { mime: 'image/jpeg', ext: ['jpg', 'jpeg'], sniff: (b) => b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff },
  {
    mime: 'image/webp',
    ext: ['webp'],
    sniff: (b) => b.subarray(0, 4).toString('latin1') === 'RIFF' && b.subarray(8, 12).toString('latin1') === 'WEBP',
  },
  {
    mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    ext: ['docx'],
    sniff: (b) => b.subarray(0, 4).equals(Buffer.from([0x50, 0x4b, 0x03, 0x04])),
  },
  {
    mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    ext: ['xlsx'],
    sniff: (b) => b.subarray(0, 4).equals(Buffer.from([0x50, 0x4b, 0x03, 0x04])),
  },
];

export interface Upload {
  record_type: (typeof RECORD_TYPES)[number];
  record_id: string;
  doc_class?: (typeof DOC_CLASSES)[number];
  title?: string;
  file_name: string;
  data: Buffer;
  source?: 'UPLOAD' | 'WHATSAPP' | 'EMAIL' | 'SYSTEM';
}

/** M30 documents: capture → classify → active (FR-DOC-001/004/040). Files live in private storage. */
@Injectable()
export class DocumentsService {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  async upload(ctx: TenantContext, u: Upload) {
    if (!u.data.length) throw new AppError(422, 'DOC-E001', 'The file is empty.', 'الملف فاضي.', 'file');
    if (u.data.length > MAX_BYTES)
      throw new AppError(
        413,
        'DOC-E002',
        `Files up to ${MAX_BYTES / 1048576} MB.`,
        `أقصى حجم للملف ${MAX_BYTES / 1048576} ميجا.`,
        'file',
      );
    const ext = (u.file_name.split('.').pop() ?? '').toLowerCase();
    const type = TYPES.find((t) => t.ext.includes(ext));
    if (!type || !type.sniff(u.data)) {
      throw new AppError(
        422,
        'DOC-E003',
        'Only PDF, JPG, PNG, WEBP, DOCX and XLSX files, and the content must match the extension.',
        'الملفات المسموحة: PDF وصور JPG/PNG/WEBP وملفات Word وExcel، ولازم الملف يكون فعلاً من النوع ده.',
        'file',
      );
    }
    const docClass = u.doc_class ?? (u.record_type === 'INVOICE' ? 'ACCOUNTING_TAX' : 'SHIPMENT');
    const id = randomUUID();
    const safe = u.file_name.replace(/[^\p{L}\p{N}._-]+/gu, '_').slice(-120);
    const path = `${ctx.tenantId}/${ctx.companyId}/${u.record_type.toLowerCase()}/${u.record_id}/${id}-${safe}`;
    const hash = createHash('sha256').update(u.data).digest('hex');

    // store the file first; if the database step fails the orphan file is harmless (no row points to it)
    await Storage.put(path, u.data, type.mime);

    return withTenant(this.db, ctx, async (tx) => {
      const years = await this.retentionYearsTx(tx, ctx, docClass);
      const version = await tx
        .selectFrom('m30.doc_documents')
        .select((eb) => eb.fn.max('version_no').as('v'))
        .where('record_id', '=', u.record_id)
        .where('file_name', '=', u.file_name)
        .executeTakeFirst();
      const doc = await tx
        .insertInto('m30.doc_documents')
        .values({
          document_id: id,
          version_no: Number(version?.v ?? 0) + 1,
          doc_class: docClass,
          record_type: u.record_type,
          record_id: u.record_id,
          title: u.title?.trim() || u.file_name,
          file_name: u.file_name,
          mime_type: type.mime,
          size_bytes: u.data.length,
          storage_path: path,
          storage_region: Storage.region,
          file_hash: hash,
          retain_until: sql<Date>`current_date + make_interval(years => ${years})`,
          source: u.source ?? 'UPLOAD',
          status: 'CAPTURED',
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .returningAll()
        .executeTakeFirstOrThrow();
      // FRD path: CAPTURED (stored, type checked) → CLASSIFIED (class + record link) → ACTIVE (retention date set)
      assertTransition(M30_DOC_DOCUMENTS, 'CAPTURED', 'CLASSIFIED');
      assertTransition(M30_DOC_DOCUMENTS, 'CLASSIFIED', 'ACTIVE');
      const active = await tx
        .updateTable('m30.doc_documents')
        .set({ status: 'ACTIVE', updated_at: new Date(), row_version: doc.row_version + 1 })
        .where('document_id', '=', id)
        .returningAll()
        .executeTakeFirstOrThrow();
      // a new version of the same file name supersedes the older active one (FR-DOC-003)
      await tx
        .updateTable('m30.doc_documents')
        .set({ status: 'SUPERSEDED', updated_at: new Date(), row_version: sql`row_version + 1` })
        .where('record_id', '=', u.record_id)
        .where('file_name', '=', u.file_name)
        .where('status', '=', 'ACTIVE')
        .where('document_id', '<>', id)
        .execute();
      await audit(tx, ctx, {
        module: 'M30',
        table: 'doc_documents',
        recordId: id,
        action: 'CREATE',
        new: {
          status: 'CAPTURED→CLASSIFIED→ACTIVE',
          record_type: u.record_type,
          record_id: u.record_id,
          file_hash: hash,
          retain_years: years,
        },
      });
      await writeEvent(
        tx,
        'm30',
        ctx,
        'doc.document.stored',
        {
          document_id: id,
          record_type: u.record_type,
          record_id: u.record_id,
          doc_class: docClass,
          file_name: u.file_name,
          source: u.source ?? 'UPLOAD',
        },
        { correlationId: u.record_id },
      );
      return active;
    });
  }

  list(ctx: TenantContext, recordType: string, recordId: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const items = await tx
        .selectFrom('m30.doc_documents')
        .select([
          'document_id',
          'title',
          'file_name',
          'mime_type',
          'size_bytes',
          'doc_class',
          'version_no',
          'status',
          'source',
          'retain_until',
          'created_at',
          'created_by',
        ])
        .where('record_type', '=', recordType)
        .where('record_id', '=', recordId)
        .where('status', 'in', ['ACTIVE', 'SUPERSEDED', 'UNDER_REVIEW'])
        .orderBy('created_at', 'desc')
        .execute();
      const ids = [...new Set(items.map((i) => i.created_by))];
      const names = ids.length
        ? new Map(
            (
              await tx
                .selectFrom('core.users')
                .select(['user_id', 'display_name'])
                .where('user_id', 'in', ids)
                .execute()
            ).map((u) => [u.user_id, u.display_name]),
          )
        : new Map<string, string>();
      return { items: items.map((i) => ({ ...i, created_by_name: names.get(i.created_by) ?? null })) };
    });
  }

  /** Short-lived signed link; every download is logged (FR-DOC access log). */
  download(ctx: TenantContext, id: string) {
    return withTenant(this.db, ctx, async (tx) => {
      const doc = await tx.selectFrom('m30.doc_documents').selectAll().where('document_id', '=', id).executeTakeFirst();
      if (!doc || !doc.storage_path) throw new AppError(404, 'DOC-E404', 'Document not found.', 'المستند غير موجود.');
      if (doc.status === 'DISPOSED')
        throw new AppError(410, 'DOC-E010', 'This document was disposed.', 'المستند ده اتعدم حسب سياسة الحفظ.');
      await tx
        .insertInto('m30.doc_access_log')
        .values({
          document_id: id,
          user_id: ctx.userId,
          action: 'DOWNLOAD',
          channel: ctx.actorKind === 'SYSTEM' ? 'API' : 'WEB',
          tenant_id: ctx.tenantId,
          company_id: ctx.companyId,
          created_by: ctx.userId,
        })
        .execute();
      const seconds = 300;
      return {
        url: await Storage.signedUrl(doc.storage_path, doc.file_name ?? 'file', seconds),
        expires_in: seconds,
        file_name: doc.file_name,
      };
    });
  }

  private async retentionYearsTx(tx: Tx, ctx: TenantContext, docClass: string) {
    const { rows } = await sql<{ period_years: number }>`
      SELECT r.period_years FROM m30.doc_retention_rules r
      WHERE r.doc_class = ${docClass} AND (r.company_id IS NULL OR r.company_id = ${ctx.companyId})
        AND r.effective_from <= current_date
      ORDER BY r.company_id NULLS LAST, r.effective_from DESC LIMIT 1`.execute(tx);
    return rows[0]?.period_years ?? DEFAULT_YEARS[docClass] ?? 10;
  }
}
