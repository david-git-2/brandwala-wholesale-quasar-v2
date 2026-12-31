import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  rpcMock,
  fromMock,
  createBillMock,
  updateDraftBillMock,
  loadCatalogDraftBillLineRowsMock,
  showSuccessMock,
  handleApiFailureMock,
} = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
  createBillMock: vi.fn(),
  updateDraftBillMock: vi.fn(),
  loadCatalogDraftBillLineRowsMock: vi.fn(),
  showSuccessMock: vi.fn(),
  handleApiFailureMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  handleApiFailure: handleApiFailureMock,
  parseSupabaseError: (e: unknown, fallback: string) => (e instanceof Error ? e.message : fallback),
  showWarningDialog: vi.fn(),
}));

vi.mock('src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository', () => ({
  moneyKernelRepository: {
    createBill: createBillMock,
    updateDraftBill: updateDraftBillMock,
  },
}));

vi.mock('src/modules/shop_order/repositories/shopOrderRepository', () => ({
  shopOrderRepository: {
    loadCatalogDraftBillLineRows: loadCatalogDraftBillLineRowsMock,
  },
}));

import { usePbcBacklog } from '../composables/usePbcBacklog';
import { pbcBillRepository } from '../repositories/pbcBillRepository';
import { reorderPbcItemsInCache } from '../composables/useProductBasedCostingItemMutations';

describe('usePbcBacklog', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('fetchBacklogItems clears items when tenantId or profileId is falsy', async () => {
    const backlog = usePbcBacklog();
    backlog.items.value = [{ id: 1 } as any];

    await backlog.fetchBacklogItems(0, 5);
    expect(backlog.items.value).toEqual([]);
    expect(rpcMock).not.toHaveBeenCalled();
  });

  it('fetchBacklogItems loads rows from list_pbc_backlog_items and captures errors', async () => {
    const backlog = usePbcBacklog();
    rpcMock.mockResolvedValueOnce({
      data: [{ id: 10, name: 'Perfume X', open_quantity: 4 }],
      error: null,
    });

    await backlog.fetchBacklogItems(10, 22);
    expect(rpcMock).toHaveBeenCalledWith('list_pbc_backlog_items', {
      p_tenant_id: 10,
      p_profile_id: 22,
    });
    expect(backlog.items.value).toHaveLength(1);
    expect(backlog.loading.value).toBe(false);

    rpcMock.mockResolvedValueOnce({ data: null, error: new Error('RPC missing') });
    await backlog.fetchBacklogItems(10, 22);
    expect(backlog.error.value).toBe('RPC missing');
    expect(backlog.loading.value).toBe(false);
  });

  it('upsertBacklogFromItem returns null on falsy id or error', async () => {
    const backlog = usePbcBacklog();
    expect(await backlog.upsertBacklogFromItem(0)).toBeNull();

    rpcMock.mockResolvedValueOnce({ data: { id: 9, open_quantity: 3 }, error: null });
    const row = await backlog.upsertBacklogFromItem(55);
    expect(rpcMock).toHaveBeenCalledWith('upsert_pbc_backlog_from_item', {
      p_costing_item_id: 55,
    });
    expect(row?.open_quantity).toBe(3);
  });

  it('consumeBacklogItems calls add_pbc_backlog_to_costing_file and notifies on success', async () => {
    const backlog = usePbcBacklog();
    expect(await backlog.consumeBacklogItems(1, [])).toEqual([]);

    rpcMock.mockResolvedValueOnce({ data: [101, 102], error: null });
    const ids = await backlog.consumeBacklogItems(5, [10, 11]);
    expect(rpcMock).toHaveBeenCalledWith('add_pbc_backlog_to_costing_file', {
      p_file_id: 5,
      p_backlog_ids: [10, 11],
    });
    expect(ids).toEqual([101, 102]);
    expect(showSuccessMock).toHaveBeenCalledWith('Added 2 item(s) from backlog.');
  });
});

describe('pbcBillRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('createPbcKernelDraftBill rejects missing profile_id', async () => {
    const res = await pbcBillRepository.createPbcKernelDraftBill(10, {
      id: 7,
      profile_id: null,
      sell_currency_code: 'BDT',
    });
    expect(res).toEqual({ success: false, error: 'billing profile is required' });
    expect(rpcMock).not.toHaveBeenCalled();
  });

  it('createPbcKernelDraftBill resolves books tenant & mirror, creates draft bill, and stamps invoice_id', async () => {
    rpcMock
      .mockResolvedValueOnce({ data: 10, error: null })
      .mockResolvedValueOnce({ data: 99, error: null });
    createBillMock.mockResolvedValueOnce({
      bill_id: 500,
      invoice_no: 'INV-500',
      status: 'draft',
    });

    const isMock = vi.fn().mockResolvedValue({ error: null });
    const eqMock = vi.fn().mockReturnValue({ is: isMock });
    const updateMock = vi.fn().mockReturnValue({ eq: eqMock });
    fromMock.mockReturnValueOnce({ update: updateMock });

    const res = await pbcBillRepository.createPbcKernelDraftBill(10, {
      id: 7,
      profile_id: 33,
      sell_currency_code: 'BDT',
    });

    expect(createBillMock).toHaveBeenCalled();
    expect(fromMock).toHaveBeenCalledWith('product_based_costing_files');
    expect(res).toEqual({
      success: true,
      bill_id: 500,
      invoice_no: 'INV-500',
      status: 'draft',
    });
  });

  it('listStockForPbcItemPick trims search and returns data/meta defaults', async () => {
    rpcMock.mockResolvedValueOnce({
      data: { data: [{ global_stock_id: 88, available_quantity: 5 }], meta: { total: 1 } },
      error: null,
    });

    const res = await pbcBillRepository.listStockForPbcItemPick(12, {
      productId: 4,
      search: '  oud  ',
    });
    expect(rpcMock).toHaveBeenCalledWith('list_stock_for_pbc_item_pick', {
      p_pbc_item_id: 12,
      p_search: 'oud',
      p_limit: 50,
      p_offset: 0,
      p_product_id: 4,
    });
    expect(res.data).toHaveLength(1);
  });
});

describe('reorderPbcItemsInCache', () => {
  it('reorders items list in QueryClient cache according to orderedIds', () => {
    let stored = [
      { id: 1, name: 'A' },
      { id: 2, name: 'B' },
      { id: 3, name: 'C' },
    ];
    const queryClient = {
      setQueryData: vi.fn((_key, updater) => {
        stored = updater(stored);
      }),
      setQueriesData: vi.fn(),
    } as any;

    reorderPbcItemsInCache(queryClient, 9, [3, 1, 2]);
    expect(stored.map((i) => i.id)).toEqual([3, 1, 2]);
  });
});
