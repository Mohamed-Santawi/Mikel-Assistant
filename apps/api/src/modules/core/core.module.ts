import { Controller, Get, Global, Module } from '@nestjs/common';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { CoreService } from './core.service';

@Controller('v1/core')
class CoreController {
  constructor(private readonly svc: CoreService) {}
  @Get('me') me(@Tenant() ctx: TenantContext) {
    return this.svc.me(ctx);
  }
  @Get('branches') branches(@Tenant() ctx: TenantContext) {
    return this.svc.branches(ctx);
  }
}

@Global()
@Module({ controllers: [CoreController], providers: [CoreService], exports: [CoreService] })
export class CoreModule {}
