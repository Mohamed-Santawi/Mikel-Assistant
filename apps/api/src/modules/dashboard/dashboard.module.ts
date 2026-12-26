import { Controller, Get, Inject, Injectable, Module } from '@nestjs/common';
import { withTenant, type DB, type Kysely, type TenantContext } from '@ea/db';
import { DB_TOKEN } from '../../platform/db/db.module';
import { Tenant } from '../../platform/context/tenant.decorator';
import { M01Module } from '../m01-air/m01.module';
import { AirJobsService } from '../m01-air/air-jobs.service';
import { M24Module } from '../m24-pricing/m24.module';
import { RfqService } from '../m24-pricing/rfq.service';
import { M31Module } from '../m31-workflow/m31.module';
import { TasksService } from '../m31-workflow/tasks.service';
import { M35Module } from '../m35-automation/m35.module';
import { ConversationsService } from '../m35-automation/conversations.service';

/** Home screen figures, each asked from the module that owns it. */
@Injectable()
class DashboardService {
  constructor(
    @Inject(DB_TOKEN) private readonly db: Kysely<DB>,
    private readonly tasks: TasksService,
    private readonly rfq: RfqService,
    private readonly air: AirJobsService,
    private readonly conv: ConversationsService,
  ) {}
  summary(ctx: TenantContext) {
    return withTenant(this.db, ctx, async (tx) => ({
      open_tasks: await this.tasks.openCountTx(tx, ctx),
      open_rfqs: await this.rfq.openCountTx(tx, ctx),
      active_air_jobs: await this.air.activeCountTx(tx, ctx),
      conversations: await this.conv.statsTx(tx, ctx),
    }));
  }
}

@Controller('v1/dashboard')
class DashboardController {
  constructor(private readonly svc: DashboardService) {}
  @Get('summary') summary(@Tenant() ctx: TenantContext) {
    return this.svc.summary(ctx);
  }
}

@Module({
  imports: [M01Module, M24Module, M31Module, M35Module],
  controllers: [DashboardController],
  providers: [DashboardService],
})
export class DashboardModule {}
