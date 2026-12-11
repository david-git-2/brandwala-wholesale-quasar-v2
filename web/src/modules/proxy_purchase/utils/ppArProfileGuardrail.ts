import type { PpPeopleGroup } from '../types/ppPeople';

export interface PpArProfileGuardrailResult {
  ok: boolean;
  reason: string | null;
}

/**
 * Validates that a customer group has a linked finance profile (`profile_id`)
 * before creating bundles or Customer AR Bills.
 */
export function gateCustomerFinanceProfile(
  customer: Pick<PpPeopleGroup, 'name' | 'profile_id'> | null | undefined,
): PpArProfileGuardrailResult {
  if (!customer) {
    return { ok: false, reason: 'Select a customer group first.' };
  }
  if (customer.profile_id == null) {
    return {
      ok: false,
      reason: `${customer.name} has no linked finance profile. Link or create a finance profile in People & Profiles before creating bundles or AR bills.`,
    };
  }
  return { ok: true, reason: null };
}
