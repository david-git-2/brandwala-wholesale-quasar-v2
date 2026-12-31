import { beforeEach, describe, expect, it, vi } from 'vitest';

const { rpcMock, fromMock, postMoneyOutMock } = vi.hoisted(() => ({
  rpcMock: vi.fn(),
  fromMock: vi.fn(),
  postMoneyOutMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: rpcMock,
    from: fromMock,
  },
}));

vi.mock('src/modules/finance/submodules/bills_pays/repositories/paysRepository', () => ({
  paysRepository: {
    postMoneyOut: postMoneyOutMock,
  },
}));

import { courierRemittanceRepository } from '../courierRemittanceRepository';
import { dropshipFinanceRepository } from '../dropshipFinanceRepository';
import { shopStorefrontAdminRepository } from '../shopStorefrontAdminRepository';

function makeQueryChain(result: { data: unknown; error: unknown }) {
  const chain: Record<string, ReturnType<typeof vi.fn>> & {
    then?: (onFulfilled: (val: unknown) => unknown) => Promise<unknown>;
  } = {
    select: vi.fn(),
    eq: vi.fn(),
    in: vi.fn(),
    order: vi.fn(),
    single: vi.fn(),
  };
  for (const key of ['select', 'eq', 'in', 'order']) {
    chain[key]!.mockReturnValue(chain);
  }
  chain.single!.mockResolvedValue(result);
  chain.then = (onFulfilled) => Promise.resolve(result).then(onFulfilled);
  return chain;
}

describe('courierRemittanceRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listBatches applies optional courierServiceId and status filters', async () => {
    const chain = makeQueryChain({
      data: [{ id: 1, batch_no: 'B-1', status: 'draft' }],
      error: null,
    });
    fromMock.mockReturnValue(chain);

    const rows = await courierRemittanceRepository.listBatches(10, {
      courierServiceId: 'c-1',
      status: 'draft',
    });

    expect(fromMock).toHaveBeenCalledWith('courier_remittance_batches');
    expect(chain.eq).toHaveBeenCalledWith('tenant_id', 10);
    expect(chain.eq).toHaveBeenCalledWith('courier_service_id', 'c-1');
    expect(chain.eq).toHaveBeenCalledWith('status', 'draft');
    expect(rows).toHaveLength(1);
  });

  it('getBatchById fetches batch header and items', async () => {
    const batchChain = makeQueryChain({ data: { id: 5, batch_no: 'B-5' }, error: null });
    const itemsChain = makeQueryChain({ data: [{ id: 51, net_remitted_amount: 900 }], error: null });
    fromMock.mockReturnValueOnce(batchChain).mockReturnValueOnce(itemsChain);

    const res = await courierRemittanceRepository.getBatchById(10, 5);
    expect(res.batch.id).toBe(5);
    expect(res.items).toHaveLength(1);
  });

  it('saveBatchDraft forwards payload with safe defaults to RPC', async () => {
    rpcMock.mockResolvedValue({ data: { success: true, batch_id: 9 }, error: null });

    const res = await courierRemittanceRepository.saveBatchDraft({
      tenant_id: 10,
      courier_service_id: 'c-1',
      batch_no: 'B-9',
    });

    expect(rpcMock).toHaveBeenCalledWith('create_or_update_courier_remittance_batch', {
      p_batch_id: null,
      p_tenant_id: 10,
      p_courier_service_id: 'c-1',
      p_batch_no: 'B-9',
      p_bank_trx_id: null,
      p_payment_date: null,
      p_gross_cod_amount: 0,
      p_courier_charges_amount: 0,
      p_net_deposited_amount: 0,
      p_note: null,
      p_items: [],
    });
    expect(res.batch_id).toBe(9);
  });

  it('postBatch and fetchUnremittedSummary invoke respective RPCs', async () => {
    rpcMock
      .mockResolvedValueOnce({ data: { success: true, status: 'posted' }, error: null })
      .mockResolvedValueOnce({
        data: [{ courier_service_id: 'c-1', gross_cod_total: 1500, order_count: 2 }],
        error: null,
      });

    const posted = await courierRemittanceRepository.postBatch(9);
    const summary = await courierRemittanceRepository.fetchUnremittedSummary(10);

    expect(rpcMock).toHaveBeenNthCalledWith(1, 'process_courier_bulk_remittance_batch', {
      p_batch_id: 9,
    });
    expect(rpcMock).toHaveBeenNthCalledWith(2, 'get_courier_unremitted_financial_summary', {
      p_tenant_id: 10,
    });
    expect(posted.status).toBe('posted');
    expect(summary).toHaveLength(1);
  });

  it('reconcileSingleOrder rejects non-positive netAmount before RPC', async () => {
    await expect(
      courierRemittanceRepository.reconcileSingleOrder({ orderId: 12, netAmount: 0 }),
    ).rejects.toThrow('Net remittance amount must be positive');
    expect(rpcMock).not.toHaveBeenCalled();
  });

  it('dispensePayout requires cashbookPointId and delegates to paysRepository.postMoneyOut', async () => {
    await expect(
      courierRemittanceRepository.dispensePayout({
        tenantId: 10,
        profileId: 2,
        amount: 500,
        method: 'cash',
      }),
    ).rejects.toThrow('Choose a cash point for this pay out');

    postMoneyOutMock.mockResolvedValue({ id: 88 });
    const res = await courierRemittanceRepository.dispensePayout({
      tenantId: 10,
      profileId: 2,
      amount: 500,
      method: 'bank_transfer',
      trxId: 'TRX-1',
      cashbookPointId: 3,
      cashbookPointPotId: 4,
    });

    expect(postMoneyOutMock).toHaveBeenCalledWith(
      expect.objectContaining({
        tenant_id: 10,
        profile_id: 2,
        amount: 500,
        note: 'Trx: TRX-1',
        source_type: 'commission',
      }),
    );
    expect(res.payment_id).toBe(88);
  });
});

describe('dropshipFinanceRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('getHubData and previewCourierPayInSettlement call RPCs cleanly', async () => {
    rpcMock
      .mockResolvedValueOnce({
        data: { kpis: { courierOwedTotal: 100, tenantCashTotal: 200, middlemanPayableTotal: 50 }, orders: [], merchants: [] },
        error: null,
      })
      .mockResolvedValueOnce({ data: { expected_payout: 250 }, error: null });

    const hub = await dropshipFinanceRepository.getHubData(10);
    const preview = await dropshipFinanceRepository.previewCourierPayInSettlement({
      orderId: 7,
      netAmount: 1000,
      deliveryCharge: 80,
      codCharge: 20,
    });

    expect(hub.kpis.courierOwedTotal).toBe(100);
    expect(preview).toEqual({ expected_payout: 250 });
  });

  it('confirmCourierRemittance validates positive netAmount and surfaces data.success === false', async () => {
    await expect(
      dropshipFinanceRepository.confirmCourierRemittance({ orderId: 7, netAmount: -10 }),
    ).rejects.toThrow('Net remittance amount must be positive');

    rpcMock.mockResolvedValueOnce({
      data: { success: false, error: 'Cashbook location is required' },
      error: null,
    });

    await expect(
      dropshipFinanceRepository.confirmCourierRemittance({ orderId: 7, netAmount: 900 }),
    ).rejects.toThrow('Cashbook location is required');
  });
});

describe('shopStorefrontAdminRepository', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('listStorefrontAdminListings trims search and parses valid next_cursor', async () => {
    rpcMock.mockResolvedValue({
      data: {
        data: [{ listing_id: 1, name: 'Perfume A' }],
        meta: {
          has_more: true,
          page_size: 20,
          next_cursor: { name: 'Perfume A', grade: 'A', listing_id: '42' },
          shop: null,
        },
      },
      error: null,
    });

    const res = await shopStorefrontAdminRepository.listStorefrontAdminListings(5, {
      search: '  perfume  ',
      limit: 20,
    });

    expect(rpcMock).toHaveBeenCalledWith(
      'list_shop_storefront_listings_for_admin',
      expect.objectContaining({ p_shop_id: 5, p_search: 'perfume', p_limit: 20 }),
    );
    expect(res.meta.next_cursor).toEqual({ name: 'Perfume A', grade: 'A', listing_id: 42 });
  });

  it('listStorefrontAdminListings nullifies malformed next_cursor with non-finite listing_id', async () => {
    rpcMock.mockResolvedValue({
      data: {
        data: [],
        meta: {
          has_more: false,
          page_size: 20,
          next_cursor: { name: 'X', grade: 'A', listing_id: 'not-a-number' },
          shop: null,
        },
      },
      error: null,
    });

    const res = await shopStorefrontAdminRepository.listStorefrontAdminListings(5);
    expect(res.meta.next_cursor).toBeNull();
  });

  it('getStorefrontListingPriceCalculation forwards shopId and listingId', async () => {
    rpcMock.mockResolvedValue({ data: { unit_sell_price: 1200 }, error: null });
    const calc = await shopStorefrontAdminRepository.getStorefrontListingPriceCalculation(5, 99);
    expect(rpcMock).toHaveBeenCalledWith('get_shop_storefront_listing_price_calculation', {
      p_shop_id: 5,
      p_listing_id: 99,
    });
    expect(calc).toEqual({ unit_sell_price: 1200 });
  });
});
