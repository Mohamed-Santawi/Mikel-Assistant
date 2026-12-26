import { Controller, Get, Module, Query } from '@nestjs/common';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { QueriesService } from './queries.service';

@Controller('v1/m27/cp-queries')
class QueriesController {
  constructor(private readonly svc: QueriesService) {}
  @Get() list(@Tenant() ctx: TenantContext, @Query('status') status?: string) {
    return this.svc.list(ctx, status);
  }
}

/** M27 Customer Portal (queries for now; portal users and payments come in milestone 6). */
@Module({ controllers: [QueriesController], providers: [QueriesService], exports: [QueriesService] })
export class M27Module {}
