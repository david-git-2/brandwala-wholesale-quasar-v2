import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { listVendors } = vi.hoisted(() => ({
  listVendors: vi.fn(),
}));

vi.mock('src/utils/appFeedback', () => ({
  handleApiFailure: vi.fn(),
  showSuccessNotification: vi.fn(),
}));

vi.mock('../services/vendorService', () => ({
  vendorService: {
    listVendors,
  },
}));

import type { Vendor } from '../types';
import { useVendorStore } from '../stores/vendorStore';

const vendor = (id: number, tenantId: number, code: string): Vendor => ({
  id,
  name: code,
  code,
  market_code: 'GB',
  tenant_id: tenantId,
  is_default: false,
  email: null,
  phone: null,
  address: null,
  website: null,
});

describe('vendorStore.fetchVendors', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    listVendors.mockReset();
  });

  it('loads the new company instead of keeping the previous vendor list', async () => {
    listVendors
      .mockResolvedValueOnce({ success: true, data: [vendor(1, 10, 'A')] })
      .mockResolvedValueOnce({ success: true, data: [vendor(2, 20, 'B')] });

    const store = useVendorStore();
    await store.fetchVendors(10);
    await store.fetchVendors(20);

    expect(store.items.map((row) => row.code)).toEqual(['B']);
    expect(listVendors).toHaveBeenCalledTimes(2);
    expect(listVendors).toHaveBeenLastCalledWith(20);
  });

  it('does not call the API again for the same company', async () => {
    listVendors.mockResolvedValue({ success: true, data: [vendor(1, 10, 'A')] });
    const store = useVendorStore();
    await store.fetchVendors(10);
    await store.fetchVendors(10);
    expect(listVendors).toHaveBeenCalledTimes(1);
  });
});
