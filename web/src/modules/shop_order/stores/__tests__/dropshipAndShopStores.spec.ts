import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { getDropshipOrderDetailV2Mock } = vi.hoisted(() => ({
  getDropshipOrderDetailV2Mock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('../../repositories/shopOrderRepository', () => ({
  shopOrderRepository: {
    getDropshipOrderDetailV2: getDropshipOrderDetailV2Mock,
  },
}));

import {
  dropshipOrderDetailV2StoreKey,
  useDropshipOrderDetailV2Store,
} from '../dropshipOrderDetailV2Store';
import { useShopsListUiStore } from '../shopsListUiStore';

describe('useDropshipOrderDetailV2Store', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('stores, patches, and clears detail keyed by tenantId:orderId', () => {
    const store = useDropshipOrderDetailV2Store();
    const detail = {
      order: { id: 101, status: 'processing', cod_collect_amount: 1200 },
      items: [],
    } as any;

    store.setDetail(10, 101, detail);
    expect(dropshipOrderDetailV2StoreKey(10, 101)).toBe('10:101');
    expect(store.getDetail(10, 101)?.order.status).toBe('processing');

    store.patchDetail(10, 101, (cur) => ({
      ...cur,
      order: { ...cur.order, status: 'ready_for_pickup' },
    }));
    expect(store.getDetail(10, 101)?.order.status).toBe('ready_for_pickup');

    store.clearDetail(10, 101);
    expect(store.getDetail(10, 101)).toBeNull();
  });

  it('ensureDetail returns cached detail unless forceRefresh is true', async () => {
    const store = useDropshipOrderDetailV2Store();
    const first = { order: { id: 55, status: 'processing' }, items: [] } as any;
    const second = { order: { id: 55, status: 'shipped' }, items: [] } as any;

    getDropshipOrderDetailV2Mock.mockResolvedValueOnce(first).mockResolvedValueOnce(second);

    const res1 = await store.ensureDetail(10, 55);
    const res2 = await store.ensureDetail(10, 55);
    expect(res1.order.status).toBe('processing');
    expect(res2.order.status).toBe('processing');
    expect(getDropshipOrderDetailV2Mock).toHaveBeenCalledTimes(1);

    const res3 = await store.ensureDetail(10, 55, true);
    expect(res3.order.status).toBe('shipped');
    expect(getDropshipOrderDetailV2Mock).toHaveBeenCalledTimes(2);
  });

  it('ensureDetail records errorKeys and clears loadingKeys on failure', async () => {
    const store = useDropshipOrderDetailV2Store();
    getDropshipOrderDetailV2Mock.mockRejectedValueOnce(new Error('Network down'));

    await expect(store.ensureDetail(10, 77)).rejects.toThrow('Network down');
    expect(store.loadingKeys['10:77']).toBe(false);
    expect(store.errorKeys['10:77']).toBe('Network down');
  });
});

describe('useShopsListUiStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
  });

  it('remembers selectedBusinessTenantId across transitions', () => {
    const store = useShopsListUiStore();
    expect(store.selectedBusinessTenantId).toBeNull();

    store.setSelectedBusinessTenantId(42);
    expect(store.selectedBusinessTenantId).toBe(42);

    store.setSelectedBusinessTenantId(null);
    expect(store.selectedBusinessTenantId).toBeNull();
  });
});
