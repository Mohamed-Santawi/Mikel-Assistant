import { Controller, Get, HttpCode, Module, Param, ParseUUIDPipe, Post, Query, Req } from '@nestjs/common';
import type { FastifyRequest } from 'fastify';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { parse } from '../../platform/http/zod';
import { AppError } from '../../platform/errors/app-error';
import { MAX_BYTES } from '../../platform/storage/storage';
import { DOC_CLASSES, DocumentsService, RECORD_TYPES } from './documents.service';

const Fields = z.object({
  record_type: z.enum(RECORD_TYPES),
  record_id: z.string().uuid(),
  doc_class: z.enum(DOC_CLASSES).optional(),
  title: z.string().max(300).optional(),
});
const ListQuery = z.object({ record_type: z.enum(RECORD_TYPES), record_id: z.string().uuid() });

@Controller('v1/m30/doc-documents')
class DocumentsController {
  constructor(private readonly svc: DocumentsService) {}

  /** multipart/form-data: fields record_type, record_id, doc_class?, title? and one `file`. */
  @Post()
  @HttpCode(201)
  async upload(@Tenant() ctx: TenantContext, @Req() req: FastifyRequest) {
    if (!req.isMultipart())
      throw new AppError(415, 'DOC-E004', 'Send multipart/form-data.', 'لازم الملف يتبعت كـ multipart/form-data.');
    const fields: Record<string, string> = {};
    let file: { name: string; data: Buffer } | undefined;
    for await (const part of req.parts({ limits: { fileSize: MAX_BYTES, files: 1, fields: 10 } })) {
      if (part.type === 'file') {
        const tooBig = () =>
          new AppError(413, 'DOC-E002', 'File too large.', `أقصى حجم للملف ${MAX_BYTES / 1048576} ميجا.`, 'file');
        const data = await part.toBuffer().catch((e: { code?: string }) => {
          throw e.code === 'FST_REQ_FILE_TOO_LARGE' ? tooBig() : e;
        });
        if (part.file.truncated) throw tooBig();
        file = { name: part.filename, data };
      } else fields[part.fieldname] = String(part.value ?? '');
    }
    if (!file) throw new AppError(422, 'DOC-E005', 'Attach a file.', 'اختار ملف.', 'file');
    const f = parse(Fields, { ...fields, doc_class: fields.doc_class || undefined, title: fields.title || undefined });
    return this.svc.upload(ctx, { ...f, file_name: file.name, data: file.data });
  }

  @Get() list(@Tenant() ctx: TenantContext, @Query() q: unknown) {
    const p = parse(ListQuery, q);
    return this.svc.list(ctx, p.record_type, p.record_id);
  }

  @Get(':id/download') download(@Tenant() ctx: TenantContext, @Param('id', ParseUUIDPipe) id: string) {
    return this.svc.download(ctx, id);
  }
}

/** M30 Documents: files linked to records (shipments, customers, invoices …), retention, access log. */
@Module({ controllers: [DocumentsController], providers: [DocumentsService], exports: [DocumentsService] })
export class M30Module {}
