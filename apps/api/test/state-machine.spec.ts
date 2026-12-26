import { describe, expect, it } from 'vitest';
import { M01_AIR_FREIGHT_JOBS } from '../src/generated/state-machines';
import { allowedTargets, assertTransition } from '../src/platform/state/state-machine';

describe('M01 state machine (from the FRD)', () => {
  it('allows DRAFT → BOOKED', () =>
    expect(assertTransition(M01_AIR_FREIGHT_JOBS, 'DRAFT', 'BOOKED').rules).toContain('FR-AF-012'));
  it('refuses DRAFT → DELIVERED', () =>
    expect(() => assertTransition(M01_AIR_FREIGHT_JOBS, 'DRAFT', 'DELIVERED')).toThrow());
  it('can cancel before departure only', () => {
    expect(allowedTargets(M01_AIR_FREIGHT_JOBS, 'RECEIVED')).toContain('CANCELLED');
    expect(allowedTargets(M01_AIR_FREIGHT_JOBS, 'DEPARTED')).not.toContain('CANCELLED');
  });
});
