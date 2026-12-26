import { Module } from '@nestjs/common';
import { APP_FILTER, APP_GUARD } from '@nestjs/core';
import { AuthGuard } from './platform/auth/auth.guard';
import { DbModule } from './platform/db/db.module';
import { AppErrorFilter } from './platform/errors/app-error';
import { HealthController } from './health/health.controller';
import { M23Module } from './modules/m23-sales/m23.module';

// Add each module here as it is built (see docs/roadmap.md for the order).
@Module({
  imports: [DbModule, M23Module],
  controllers: [HealthController],
  providers: [
    { provide: APP_GUARD, useClass: AuthGuard },
    { provide: APP_FILTER, useClass: AppErrorFilter },
  ],
})
export class AppModule {}
