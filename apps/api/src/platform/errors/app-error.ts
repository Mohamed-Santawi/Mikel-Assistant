import { ArgumentsHost, Catch, ExceptionFilter, HttpException, HttpStatus } from '@nestjs/common';
import type { FastifyReply, FastifyRequest } from 'fastify';

/** Error body from the OpenAPI contract: a code and a message in both languages. */
export class AppError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly messageEn: string,
    readonly messageAr: string,
    readonly field?: string,
  ) {
    super(messageEn);
  }
}

@Catch()
export class AppErrorFilter implements ExceptionFilter {
  catch(err: unknown, host: ArgumentsHost) {
    const ctx = host.switchToHttp();
    const reply = ctx.getResponse<FastifyReply>();
    const req = ctx.getRequest<FastifyRequest>();
    const traceId = String(req.id);
    if (err instanceof AppError) {
      return reply.status(err.status).send({
        code: err.code,
        severity: 'Error',
        message_en: err.messageEn,
        message_ar: err.messageAr,
        field: err.field,
        trace_id: traceId,
      });
    }
    const pg = err as { code?: string; constraint?: string };
    if (pg?.code === '23505') {
      return reply.status(409).send({
        code: 'GEN-E409',
        severity: 'Error',
        message_en: 'A record with the same key already exists.',
        message_ar: 'يوجد سجل بنفس المفتاح بالفعل.',
        field: pg.constraint,
        trace_id: traceId,
      });
    }
    if (pg?.code === '42501') {
      return reply.status(403).send({
        code: 'GEN-E403',
        severity: 'Error',
        message_en: 'Not allowed for this company.',
        message_ar: 'غير مسموح لهذه الشركة.',
        trace_id: traceId,
      });
    }
    if (err instanceof HttpException) {
      return reply.status(err.getStatus()).send({
        code: `GEN-E${err.getStatus()}`,
        severity: 'Error',
        message_en: err.message,
        message_ar: err.message,
        trace_id: traceId,
      });
    }
    req.log.error(err);
    return reply.status(HttpStatus.INTERNAL_SERVER_ERROR).send({
      code: 'GEN-E500',
      severity: 'Error',
      message_en: 'Unexpected error.',
      message_ar: 'حدث خطأ غير متوقع.',
      trace_id: traceId,
    });
  }
}
