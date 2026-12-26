/** Types generated from spec/fixed/openapi.json (`pnpm contracts:types`). Do not edit openapi.ts by hand. */
export type { paths, components } from './openapi';
export type Schema<K extends keyof import('./openapi').components['schemas']> =
  import('./openapi').components['schemas'][K];
