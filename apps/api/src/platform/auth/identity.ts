import { sql, type DB, type Kysely } from '@ea/db';

export interface Identity {
  userId: string;
  tenantId: string;
  kind: string;
  status: string;
  displayName: string;
  language: string;
  email: string | null;
  companyIds: string[];
  roles: { company_id: string; role: string; branch_id: string | null }[];
}

const TTL_MS = 30_000;

/**
 * Maps the identity provider's `sub` to the ERP user (core.resolve_identity, which runs as ea_auth because
 * the tenant is not known yet). Cached for 30 s, so a role change or a lock takes effect within half a minute;
 * the Users screen also clears the cache on this API instance at once.
 */
export class IdentityResolver {
  private cache = new Map<string, { at: number; value: Identity | null }>();

  constructor(private readonly db: Kysely<DB>) {}

  /** fresh = read from the database now (not from the cache); used to record the last sign-in. */
  async resolve(subject: string): Promise<(Identity & { fresh?: boolean }) | null> {
    const hit = this.cache.get(subject);
    if (hit && Date.now() - hit.at < TTL_MS) return hit.value;
    const { rows } = await sql<{
      user_id: string;
      tenant_id: string;
      kind: string;
      status: string;
      display_name: string;
      language: string;
      email: string | null;
      company_ids: string[];
      roles: Identity['roles'];
    }>`SELECT * FROM core.resolve_identity(${subject})`.execute(this.db);
    const r = rows[0];
    const value: Identity | null = r
      ? {
          userId: r.user_id,
          tenantId: r.tenant_id,
          kind: r.kind,
          status: r.status,
          displayName: r.display_name,
          language: r.language,
          email: r.email,
          companyIds: r.company_ids,
          roles: r.roles,
        }
      : null;
    this.cache.set(subject, { at: Date.now(), value });
    return value && { ...value, fresh: true };
  }

  forget(subject?: string) {
    if (subject) this.cache.delete(subject);
    else this.cache.clear();
  }
}
