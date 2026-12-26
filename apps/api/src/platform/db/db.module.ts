import { Global, Module, OnApplicationShutdown, Inject } from '@nestjs/common';
import { createDb, type DB, type Kysely } from '@ea/db';
import { env } from '../config/env';

export const DB_TOKEN = Symbol('DB');

@Global()
@Module({
  providers: [{ provide: DB_TOKEN, useFactory: () => createDb(env.DATABASE_URL) }],
  exports: [DB_TOKEN],
})
export class DbModule implements OnApplicationShutdown {
  constructor(@Inject(DB_TOKEN) private readonly db: Kysely<DB>) {}
  async onApplicationShutdown() {
    await this.db.destroy();
  }
}
