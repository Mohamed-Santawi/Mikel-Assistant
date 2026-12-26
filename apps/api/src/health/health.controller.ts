import { Controller, Get, Inject } from '@nestjs/common';
import { sql, type DB, type Kysely } from '@ea/db';
import { Public } from '../platform/auth/auth.guard';
import { DB_TOKEN } from '../platform/db/db.module';

@Controller('health')
export class HealthController {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}

  @Public()
  @Get()
  async health() {
    await sql`SELECT 1`.execute(this.db);
    return { status: 'ok', time: new Date().toISOString() };
  }
}
