import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { fromMock, rpcMock } = vi.hoisted(() => ({
  fromMock: vi.fn(),
  rpcMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    from: fromMock,
    rpc: rpcMock,
  },
}));

import { TENANT_PREFERENCE_FIELDS } from '../config/tenantPreferenceFields';
import {
  formStateToPreference,
  preferenceToFormState,
  resolveActiveCurrencyId,
} from '../utils/tenantPreferenceUtils';
import { useGlobalReferenceStore } from '../submodules/global_reference/stores/globalReferenceStore';
import { globalReferenceRepository } from '../submodules/global_reference/repositories/globalReferenceRepository';

describe('tenantPreferenceUtils', () => {
  it('converts nested preference to flat formState and back', () => {
    const existing = {
      thrift: {
        default_purchase_currency: 1,
        default_cost_currency: 2,
      },
    };
    const formState = preferenceToFormState(TENANT_PREFERENCE_FIELDS, existing);
    expect(formState['thrift.default_purchase_currency']).toBe(1);
    expect(formState['thrift.default_cost_currency']).toBe(2);

    const updated = formStateToPreference(
      TENANT_PREFERENCE_FIELDS,
      { ...formState, 'thrift.default_purchase_currency': 3 },
      existing,
    );
    expect(updated.thrift?.default_purchase_currency).toBe(3);
    expect(updated.thrift?.default_cost_currency).toBe(2);
  });

  it('clears a previously set preference when formState field is set to null', () => {
    const existing = {
      thrift: {
        default_purchase_currency: 1,
        default_cost_currency: 2,
      },
    };
    const nextFormState = {
      'thrift.default_purchase_currency': null,
      'thrift.default_cost_currency': 2,
    };

    const result = formStateToPreference(TENANT_PREFERENCE_FIELDS, nextFormState, existing);

    // BUG-HUNT: formStateToPreference skips null/empty values with `continue`, so clearing an existing preference leaves the old value intact
    expect(result.thrift?.default_purchase_currency).toBeNull();
  });

  it('resolveActiveCurrencyId returns null for inactive or missing currency ids', () => {
    expect(resolveActiveCurrencyId(null, [1, 2])).toBeNull();
    expect(resolveActiveCurrencyId(99, [1, 2])).toBeNull();
    expect(resolveActiveCurrencyId(2, [1, 2])).toBe(2);
  });
});

describe('globalReferenceStore & globalReferenceRepository', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('currencyByCode normalizes whitespace and case', () => {
    const store = useGlobalReferenceStore();
    store.currencies = [
      { id: 1, code: 'BDT', symbol: '৳', name: 'Bangladeshi Taka', country: 'BD', is_active: true, is_system: true },
      { id: 2, code: 'USD', symbol: '$', name: 'US Dollar', country: 'US', is_active: true, is_system: true },
    ];

    expect(store.currencyByCode('  usd ')?.id).toBe(2);
    expect(store.currencyByCode('')).toBeNull();
  });

  it('getMarketByCode returns null without querying Supabase when code is blank', async () => {
    const market = await globalReferenceRepository.getMarketByCode('   ');

    // BUG-HUNT: getMarketByCode does not guard against blank code and queries Supabase with ''
    expect(market).toBeNull();
    expect(fromMock).not.toHaveBeenCalled();
  });

  it('listPaymentMethods preserves distinct identifiers for each payment method', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [
        { id: 1, code: 'CASH', name: 'Cash', category: 'cash', scope: 'all', sort_order: 1 },
        { id: 2, code: 'BANK', name: 'Bank Transfer', category: 'bank', scope: 'all', sort_order: 2 },
      ],
      error: null,
    });

    const methods = await globalReferenceRepository.listPaymentMethods();

    // BUG-HUNT: listPaymentMethods hardcodes `id: 0` for every row instead of mapping row.id
    expect(methods[0]?.id).toBe(1);
    expect(methods[1]?.id).toBe(2);
  });
});
