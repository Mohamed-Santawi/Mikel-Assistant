import { Body, Controller, Get, Global, HttpCode, Module, Param, ParseUUIDPipe, Post, Put } from '@nestjs/common';
import { z } from 'zod';
import type { TenantContext } from '@ea/db';
import { Tenant } from '../../platform/context/tenant.decorator';
import { Roles } from '../../platform/auth/auth.guard';
import { parse } from '../../platform/http/zod';
import { CoreService } from './core.service';
import { UsersService } from './users.service';

const RoleCodes = z.array(z.string().regex(/^[A-Z]{2,10}$/)).max(20);
const Invite = z.object({
  email: z.string().email().max(254),
  display_name: z.string().min(2).max(200),
  language: z.enum(['AR', 'EN']).default('AR'),
  mobile: z
    .string()
    .regex(/^\+[1-9]\d{7,14}$/)
    .optional(),
  roles: RoleCodes.default([]),
  branch_id: z.string().uuid().optional(),
  password: z.string().min(10).max(72).optional(),
});
const SetRoles = z.object({ roles: RoleCodes, branch_id: z.string().uuid().optional() });
const Profile = z.object({
  display_name: z.string().trim().min(2).max(200),
  mobile: z
    .string()
    .regex(/^\+[1-9]\d{7,14}$/)
    .nullable()
    .optional()
    .or(z.literal('')),
  language: z.enum(['AR', 'EN']).optional(),
});
const SetStatus = z.object({ status: z.enum(['ACTIVE', 'LOCKED', 'REMOVED']) });

@Controller('v1/core')
class CoreController {
  constructor(
    private readonly svc: CoreService,
    private readonly users: UsersService,
  ) {}
  @Get('me') me(@Tenant() ctx: TenantContext) {
    return this.svc.me(ctx);
  }
  @Get('branches') branches(@Tenant() ctx: TenantContext) {
    return this.svc.branches(ctx);
  }
  @Get('roles') roles() {
    return this.users.roles();
  }
  /** Active staff names, for pickers (delegation, assignment). Any signed-in user. */
  @Get('people') people(@Tenant() ctx: TenantContext) {
    return this.users.people(ctx);
  }
  @Get('users') @Roles('ADM') listUsers(@Tenant() ctx: TenantContext) {
    return this.users.list(ctx);
  }
  @Post('users') @HttpCode(201) @Roles('ADM') invite(@Tenant() ctx: TenantContext, @Body() b: unknown) {
    return this.users.invite(ctx, parse(Invite, b));
  }
  @Put('users/:user_id/roles') @Roles('ADM') setRoles(
    @Tenant() ctx: TenantContext,
    @Param('user_id', ParseUUIDPipe) id: string,
    @Body() b: unknown,
  ) {
    const p = parse(SetRoles, b);
    return this.users.setRoles(ctx, id, p.roles, p.branch_id);
  }
  /** Own profile for anyone; other users' for ADM (checked in the service). */
  @Put('users/:user_id/profile') setProfile(
    @Tenant() ctx: TenantContext,
    @Param('user_id', ParseUUIDPipe) id: string,
    @Body() b: unknown,
  ) {
    return this.users.setProfile(ctx, id, parse(Profile, b));
  }
  @Post('users/:user_id/status') @Roles('ADM') setStatus(
    @Tenant() ctx: TenantContext,
    @Param('user_id', ParseUUIDPipe) id: string,
    @Body() b: unknown,
  ) {
    return this.users.setStatus(ctx, id, parse(SetStatus, b).status);
  }
}

@Global()
@Module({ controllers: [CoreController], providers: [CoreService, UsersService], exports: [CoreService] })
export class CoreModule {}
