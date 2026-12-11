import { describe, expect, it } from 'vitest';
import { gateCustomerFinanceProfile } from '../ppArProfileGuardrail';

describe('gateCustomerFinanceProfile', () => {
  it('blocks when customer is null or undefined', () => {
    expect(gateCustomerFinanceProfile(null)).toEqual({
      ok: false,
      reason: 'Select a customer group first.',
    });
    expect(gateCustomerFinanceProfile(undefined)).toEqual({
      ok: false,
      reason: 'Select a customer group first.',
    });
  });

  it('blocks with an actionable message when profile_id is null or undefined', () => {
    const result = gateCustomerFinanceProfile({ name: 'Acme Traders', profile_id: null });
    expect(result.ok).toBe(false);
    expect(result.reason).toContain('Acme Traders');
    expect(result.reason).toContain('no linked finance profile');
    expect(result.reason).toContain('People & Profiles');
  });

  it('passes when profile_id is present', () => {
    expect(gateCustomerFinanceProfile({ name: 'Acme Traders', profile_id: 42 })).toEqual({
      ok: true,
      reason: null,
    });
  });
});
