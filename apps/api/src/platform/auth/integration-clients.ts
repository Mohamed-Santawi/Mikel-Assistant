import { createHash, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';

/**
 * Integration clients (n8n and other machines) authenticate with X-Api-Key.
 * INTEGRATION_CLIENTS holds the SHA-256 of each key, never the key itself:
 *   [{"name":"n8n","key_sha256":"…","tenant_id":"…","company_ids":["…"],"user_id":"…","scopes":["automation"]}]
 * Generate: node -e "const k=require('crypto').randomBytes(32).toString('hex');console.log(k, require('crypto').createHash('sha256').update(k).digest('hex'))"
 * In production these rows move to m35.api_clients with the key in the vault (secret_ref).
 */
const Client = z.object({
  name: z.string(),
  key_sha256: z.string().length(64),
  tenant_id: z.string().uuid(),
  company_ids: z.array(z.string().uuid()).min(1),
  user_id: z.string().uuid(),
  scopes: z.array(z.string()).default(['automation']),
});
export type IntegrationClient = z.infer<typeof Client>;

let cache: IntegrationClient[] | null = null;
function clients(): IntegrationClient[] {
  if (!cache) cache = z.array(Client).parse(JSON.parse(process.env.INTEGRATION_CLIENTS || '[]'));
  return cache;
}

export function findIntegrationClient(key: string): IntegrationClient | undefined {
  const h = createHash('sha256').update(key).digest();
  return clients().find((c) => timingSafeEqual(Buffer.from(c.key_sha256, 'hex'), h));
}
