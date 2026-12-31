import { createPinia, setActivePinia } from 'pinia';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, fromMock, handleApiFailureMock, showSuccessMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
  handleApiFailureMock: vi.fn(),
  showSuccessMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  handleApiFailure: handleApiFailureMock,
  showSuccessNotification: showSuccessMock,
  parseSupabaseError: (e: unknown, fallback: string) => (e instanceof Error ? e.message : fallback),
}));

import { costingFileRepository } from '../repositories/costingFileRepository';
import { costingFileItemRepository } from '../repositories/costingFileItemRepository';
import { useCostingFileStore } from '../stores/costingFileStore';

describe('costingFileRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listCostingFilesForTenantPage clamps non-positive page and pageSize to >= 1', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        data: [{ id: 1, name: 'UK Drop 1', status: 'draft' }],
        meta: { total_count: 1 },
      },
      error: null,
    });

    const page = await costingFileRepository.listCostingFilesForTenantPage(10, null, -2, 0);
    expect(rpcMock).toHaveBeenCalledWith('list_costing_files_for_actor', {
      p_tenant_id: 10,
      p_customer_group_id: null,
      p_page: 1,
      p_page_size: 20,
    });
    expect(page.items).toHaveLength(1);
    expect(page.total).toBe(1);
  });

  it('listCostingFilesForCustomerGroup strips created_by_email for customer privacy', async () => {
    rpcMock.mockResolvedValueOnce({
      data: {
        data: [
          {
            id: 2,
            name: 'VIP Offer',
            market: 'UK',
            status: 'offered',
            customer_group_id: 5,
            tenant_id: 10,
            created_by_email: 'admin@secret.test',
          },
        ],
      },
      error: null,
    });

    const rows = await costingFileRepository.listCostingFilesForCustomerGroup(5, 10);
    expect(rows).toHaveLength(1);
    expect(rows[0]!.created_by_email).toBe('');
  });

  it('getCostingFileById unwraps single-element array responses', async () => {
    rpcMock.mockResolvedValueOnce({
      data: [{ id: 9, name: 'File 9', status: 'offered' }],
      error: null,
    });
    const file = await costingFileRepository.getCostingFileById(9);
    expect(file?.id).toBe(9);
  });
});

describe('costingFileItemRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listCostingFileItemsForCustomer nulls out internal cost/weight/price fields', async () => {
    const orderMock = vi.fn().mockResolvedValue({
      data: [
        {
          id: 100,
          costing_file_id: 9,
          name: 'Perfume',
          item_type: 'perfume',
          size: '100ml',
          color: null,
          extra_information_1: null,
          extra_information_2: null,
          image_url: null,
          website_url: 'https://shop.test/1',
          quantity: 2,
          offer_price_bdt: 6500,
          customer_profit_rate: 15,
          status: 'pending',
          assigned_shipment_id: null,
          created_at: '2026-01-01',
          updated_at: '2026-01-01',
        },
      ],
      error: null,
    });
    const eqMock = vi.fn().mockReturnValue({ order: orderMock });
    const selectMock = vi.fn().mockReturnValue({ eq: eqMock });
    fromMock.mockReturnValueOnce({ select: selectMock });

    const items = await costingFileItemRepository.listCostingFileItemsForCustomer(9);
    expect(items).toHaveLength(1);
    expect(items[0]!.offer_price_bdt).toBe(6500);
    expect(items[0]!.price_in_web_gbp).toBeNull();
    expect(items[0]!.costing_price_bdt).toBeNull();
    expect(items[0]!.product_weight).toBeNull();
    expect(items[0]!.created_by_email).toBe('');
  });

  it('createCostingFileItemsBulk short-circuits on empty array without calling supabase', async () => {
    const result = await costingFileItemRepository.createCostingFileItemsBulk([]);
    expect(result).toEqual([]);
    expect(fromMock).not.toHaveBeenCalled();
  });
});

describe('useCostingFileStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('fetchCostingFilesByTenant populates items/totalItems and handles RPC failures cleanly', async () => {
    const store = useCostingFileStore();
    rpcMock.mockResolvedValueOnce({
      data: {
        data: [{ id: 1, name: 'Batch A', status: 'draft' }],
        meta: { total_count: 1 },
      },
      error: null,
    });

    const ok = await store.fetchCostingFilesByTenant(10, { page: 1, pageSize: 20 });
    expect(ok.success).toBe(true);
    expect(store.items).toHaveLength(1);
    expect(store.totalItems).toBe(1);
    expect(store.listLoading).toBe(false);

    rpcMock.mockResolvedValueOnce({
      data: null,
      error: new Error('Permission denied'),
    });

    const fail = await store.fetchCostingFilesByTenant(10, { page: 1, pageSize: 20 });
    expect(fail.success).toBe(false);
    expect(store.error).toContain('Permission denied');
    expect(handleApiFailureMock).toHaveBeenCalled();
  });

  it('clearSelectedItem resets selectedItem, costingFileItems, and costingFileViewers', () => {
    const store = useCostingFileStore();
    store.selectedItem = { id: 9, name: 'File 9' } as any;
    store.costingFileItems = [{ id: 1 } as any];
    store.costingFileViewers = [{ id: 2 } as any];

    store.clearSelectedItem();
    expect(store.selectedItem).toBeNull();
    expect(store.costingFileItems).toEqual([]);
    expect(store.costingFileViewers).toEqual([]);
  });
});
