import { Module } from '@nestjs/common';
import { APP_FILTER, APP_GUARD } from '@nestjs/core';
import { AuthGuard, AuthModule } from './platform/auth/auth.guard';
import { DbModule } from './platform/db/db.module';
import { AppErrorFilter } from './platform/errors/app-error';
import { HealthController } from './health/health.controller';
import { CoreModule } from './modules/core/core.module';
import { M01Module } from './modules/m01-air/m01.module';
import { M23Module } from './modules/m23-sales/m23.module';
import { M24Module } from './modules/m24-pricing/m24.module';
import { M25Module } from './modules/m25-procurement/m25.module';
import { M27Module } from './modules/m27-portal/m27.module';
import { M31Module } from './modules/m31-workflow/m31.module';
import { M30Module } from './modules/m30-documents/m30.module';
import { M35Module } from './modules/m35-automation/m35.module';
import { DashboardModule } from './modules/dashboard/dashboard.module';

// Add each module here as it is built (see docs/roadmap.md for the order).
@Module({
  imports: [
    DbModule,
    AuthModule,
    CoreModule,
    M31Module,
    M30Module,
    M23Module,
    M25Module,
    M24Module,
    M27Module,
    M01Module,
    M35Module,
    DashboardModule,
  ],
  controllers: [HealthController],
  providers: [
    { provide: APP_GUARD, useClass: AuthGuard },
    { provide: APP_FILTER, useClass: AppErrorFilter },
  ],
})
export class AppModule {}
