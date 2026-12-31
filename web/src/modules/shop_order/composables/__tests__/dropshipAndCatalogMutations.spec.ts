import { ref } from 'vue';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  rpcMock,
  invalidateQueriesMock,
  setQueryDataMock,
  showSuccessMock,
  showErrorMock,
  handleApiFailureMock,
  finalizeDiscountMock,
  updateCatalogRatesMock,
  staffPriceShopOrderMock,
  staffFinalizeCatalogPricesMock,
  ensureDetailMock,
  authState,
} = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  invalidateQueriesMock: vi.fn(),
  setQueryDataMock: vi.fn(),
  showSuccessMock: vi.fn(),
  showErrorMock: vi.fn(),
  handleApiFailureMock: vi.fn(),
  finalizeDiscountMock: vi.fn(),
  updateCatalogRatesMock: vi.fn(),
  staffPriceShopOrderMock: vi.fn(),
  staffFinalizeCatalogPricesMock: vi.fn(),
  ensureDetailMock: vi.fn(),
  authState: { tenantId: 10 as number | null },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: rpcMock },
}));

vi.mock('@tanstack/vue-query', () => ({
  useQueryClient: () => ({
    invalidateQueries: invalidateQueriesMock,
    setQueryData: setQueryDataMock,
  }),
  useMutation: (opts: {
    mutationFn: (arg: unknown) => Promise<unknown>;
    onSuccess?: (data: unknown, vars: unknown) => Promise<void> | void;
    onError?: (err: unknown) => void;
  }) => ({
    mutateAsync: async (vars: unknown) => {
      try {
        const res = await opts.mutationFn(vars);
        await opts.onSuccess?.(res, vars);
        return res;
      } catch (err) {
        opts.onError?.(err);
        throw err;
      }
    },
  }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
  handleApiFailure: handleApiFailureMock,
  parseSupabaseError: (err: unknown, fallback: string) =>
    err instanceof Error ? err.message : fallback,
}));

vi.mock('../../repositories/shopOrderRepository', () => ({
  shopOrderRepository: {
    finalizeDropshipResellDiscountReview: finalizeDiscountMock,
    updateCatalogOrderRates: updateCatalogRatesMock,
    staffPriceShopOrder: staffPriceShopOrderMock,
    staffFinalizeCatalogPrices: staffFinalizeCatalogPricesMock,
  },
}));

vi.mock('../../stores/dropshipOrderDetailV2Store', () => ({
  useDropshipOrderDetailV2Store: () => ({ ensureDetail: ensureDetailMock }),
}));

vi.mock('../../utils/staffOrderDetailCacheUtils', () => ({
  applyStaffOrderDetailToCache: vi.fn(),
}));

import { useFinalizeDropshipResellDiscountReviewMutation } from '../useFinalizeDropshipResellDiscountReviewMutation';
import { useDropshipReturnMutations } from '../useDropshipReturnMutations';
import {
  useSaveCatalogRatesMutation,
  useStaffFinalizeCatalogPricesMutation,
  useStaffPriceCatalogOrderMutation,
} from '../useCatalogOrderMutations';

describe('dropship & catalog order mutations', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    authState.tenantId = 10;
  });

  it('useFinalizeDropshipResellDiscountReviewMutation refreshes detail and shows price floor message on error', async () => {
    finalizeDiscountMock.mockResolvedValueOnce({ order: { id: 44, status: 'confirmed' } });
    ensureDetailMock.mockResolvedValueOnce({});

    const mutation = useFinalizeDropshipResellDiscountReviewMutation();
    await mutation.mutateAsync({
      orderId: 44,
      lines: [{ order_item_id: 1, resolution: 'use_requested' }],
    });

    expect(finalizeDiscountMock).toHaveBeenCalledWith(10, 44, [
      { order_item_id: 1, resolution: 'use_requested' },
    ]);
    expect(ensureDetailMock).toHaveBeenCalledWith(10, 44, true);
    expect(showSuccessMock).toHaveBeenCalledWith('Order confirmed after discount review.');

    finalizeDiscountMock.mockRejectedValueOnce(new Error('price floor violation on item 1'));
    await expect(
      mutation.mutateAsync({
        orderId: 44,
        lines: [{ order_item_id: 1, resolution: 'use_listed' }],
      }),
    ).rejects.toThrow('price floor violation');
    expect(handleApiFailureMock).toHaveBeenCalledWith(
      expect.any(Error),
      expect.stringContaining('Approved resell cannot be below the minimum'),
    );
  });

  it('useDropshipReturnMutations posts RPC, invalidates queries, and throws when data.success === false', async () => {
    rpcMock.mockResolvedValueOnce({ data: { success: true }, error: null });

    const { finalizeReturnMutation } = useDropshipReturnMutations(ref('acme'));
    await finalizeReturnMutation.mutateAsync({
      orderId: 77,
      items: [{ order_item_id: 5, returned_qty: 1, condition: 'perfect' }],
      actualReturnCharge: 60,
      deductFromMiddleman: true,
      returnRef: 'RET-77',
    });

    expect(rpcMock).toHaveBeenCalledWith('finalize_dropship_return', {
      p_order_id: 77,
      p_items: [{ order_item_id: 5, returned_qty: 1, condition: 'perfect' }],
      p_actual_return_charge: 60,
      p_deduct_from_middle_man: true,
      p_override_reason: null,
      p_return_ref: 'RET-77',
    });
    expect(showSuccessMock).toHaveBeenCalled();
    expect(invalidateQueriesMock).toHaveBeenCalledTimes(3);

    rpcMock.mockResolvedValueOnce({
      data: { success: false, error: 'Order already returned' },
      error: null,
    });
    await expect(
      finalizeReturnMutation.mutateAsync({
        orderId: 77,
        items: [{ order_item_id: 5, returned_qty: 1, condition: 'damaged' }],
      }),
    ).rejects.toThrow('Order already returned');
    expect(showErrorMock).toHaveBeenCalledWith('Order already returned');
  });

  it('useSaveCatalogRatesMutation requires tenant context and forwards payload', async () => {
    authState.tenantId = null;
    const ratesMut = useSaveCatalogRatesMutation();
    await expect(
      ratesMut.mutateAsync({ orderId: 21, payload: { conversion_rate: 160 } }),
    ).rejects.toThrow('Tenant context required.');

    authState.tenantId = 10;
    updateCatalogRatesMock.mockResolvedValueOnce({ order: { id: 21 } });
    await ratesMut.mutateAsync({ orderId: 21, payload: { conversion_rate: 160 } });
    expect(updateCatalogRatesMock).toHaveBeenCalledWith(10, 21, { conversion_rate: 160 });
    expect(showSuccessMock).toHaveBeenCalledWith('Order calculation rates updated');
  });

  it('useStaffPriceCatalogOrderMutation and useStaffFinalizeCatalogPricesMutation notify on success', async () => {
    staffPriceShopOrderMock.mockResolvedValueOnce({ order: { id: 31 } });
    staffFinalizeCatalogPricesMock.mockResolvedValueOnce({ order: { id: 31 } });

    const priceMut = useStaffPriceCatalogOrderMutation();
    await priceMut.mutateAsync({
      orderId: 31,
      items: [{ id: 1, staff_offer_amount: 1100, staff_offer_currency_id: 1 }],
    });
    expect(staffPriceShopOrderMock).toHaveBeenCalled();

    const finalMut = useStaffFinalizeCatalogPricesMutation();
    await finalMut.mutateAsync({
      orderId: 31,
      items: [{ id: 1, final_offer_amount: 1050, final_offer_currency_id: 1 }],
    });
    expect(staffFinalizeCatalogPricesMock).toHaveBeenCalledWith(31, [
      { id: 1, final_offer_amount: 1050, final_offer_currency_id: 1 },
    ]);
  });
});
