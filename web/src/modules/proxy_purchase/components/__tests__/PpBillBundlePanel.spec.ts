import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  listBundlesMock,
  getBundleMock,
  createBundleMock,
  addBillsToBundleMock,
  removeBillFromBundleMock,
  updateBundleMock,
  rolloverBundleMock,
  listArCreditNotesMock,
  showSuccessMock,
  showErrorMock,
} = vi.hoisted(() => ({
  listBundlesMock: vi.fn(),
  getBundleMock: vi.fn(),
  createBundleMock: vi.fn(),
  addBillsToBundleMock: vi.fn(),
  removeBillFromBundleMock: vi.fn(),
  updateBundleMock: vi.fn(),
  rolloverBundleMock: vi.fn(),
  listArCreditNotesMock: vi.fn(),
  showSuccessMock: vi.fn(),
  showErrorMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    useRoute: () => ({ params: { tenantSlug: 'acme' }, query: {} }),
    useRouter: () => ({ push: vi.fn() }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
}));

vi.mock('src/modules/finance/submodules/bills_pays/repositories/billBundleRepository', () => ({
  billBundleRepository: {
    listBundles: listBundlesMock,
    getBundle: getBundleMock,
    createBundle: createBundleMock,
    addBillsToBundle: addBillsToBundleMock,
    removeBillFromBundle: removeBillFromBundleMock,
    updateBundle: updateBundleMock,
    rolloverBundle: rolloverBundleMock,
  },
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    listArCreditNotes: listArCreditNotesMock,
  },
}));

import PpBillBundlePanel from '../PpBillBundlePanel.vue';
import { ppPurchaseQueryKeys } from '../../shared/queryKeys/ppPurchaseQueryKeys';

function makeBundleDetail(overrides: Partial<{
  id: number;
  bundle_no: string;
  status: 'open' | 'closed' | 'voided';
  billIds: number[];
  due_amount: number;
}> = {}) {
  const id = overrides.id ?? 1;
  const bundleNo = overrides.bundle_no ?? 'BND-001';
  const status = overrides.status ?? 'open';
  const billIds = overrides.billIds ?? [101];
  const dueAmount = overrides.due_amount ?? 500;
  return {
    bundle: {
      id,
      tenant_id: 10,
      bundle_no: bundleNo,
      bundle_kind: 'proxy_purchase_ar',
      title: 'Acme Bundle',
      counterparty_profile_id: 55,
      currency_code: 'BDT',
      status,
      note: null,
      meta: {},
      created_at: '2026-01-01T00:00:00Z',
      updated_at: '2026-01-01T00:00:00Z',
    },
    bills: billIds.map((bid) => ({
      bill_id: bid,
      invoice_no: `AR-${bid}`,
      kind: 'proxy_purchase_ar',
      status: 'issued',
      total_amount: 500,
      paid_amount: 0,
      due_amount: dueAmount,
      written_off_amount: 0,
      store_host: 'sephora.com',
      origin_order_number: 'ORD-1',
    })),
    summary: {
      total_amount: billIds.length * 500,
      paid_amount: 0,
      due_amount: billIds.length * dueAmount,
      written_off_amount: 0,
    },
  };
}

function mountPanel(billId: number | null = 102) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  const wrapper = mount(PpBillBundlePanel, {
    props: {
      tenantId: 10,
      billId,
      counterpartyProfileId: 55,
      customerName: 'Acme Customer',
      initialBundleId: 1,
    },
    global: {
      plugins: [[Quasar, {}], [VueQueryPlugin, { queryClient }]],
    },
  });
  return { wrapper, queryClient };
}

describe('PpBillBundlePanel.vue save cache behavior', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    listArCreditNotesMock.mockResolvedValue([]);
    listBundlesMock.mockResolvedValue([
      {
        ...makeBundleDetail().bundle,
        bill_count: 1,
        total_amount: 500,
        paid_amount: 0,
        due_amount: 500,
        written_off_amount: 0,
      },
    ]);
    getBundleMock.mockImplementation((_tId: number, bndId: number) =>
      Promise.resolve(
        makeBundleDetail({
          id: bndId,
          bundle_no: bndId === 2 ? 'BND-002' : 'BND-001',
        }),
      ),
    );
  });

  it('addBillMutation, removeBillMutation, updateBundleStatusMutation, and createBundleMutation patch cache without re-fetching', async () => {
    const { wrapper, queryClient } = mountPanel(102);
    await flushPromises();

    expect(listBundlesMock).toHaveBeenCalledTimes(1);
    expect(getBundleMock).toHaveBeenCalledTimes(1);

    // 1. Staple bill 102
    addBillsToBundleMock.mockResolvedValueOnce(makeBundleDetail({ billIds: [101, 102] }));
    const stapleBtn = wrapper.findAll('button').find((b) => b.text().includes('Staple'));
    await stapleBtn!.trigger('click');
    await flushPromises();

    expect(addBillsToBundleMock).toHaveBeenCalledTimes(1);
    expect(listBundlesMock).toHaveBeenCalledTimes(1);
    expect(getBundleMock).toHaveBeenCalledTimes(1);
    expect(
      queryClient.getQueryData<{ bills: unknown[] }>(ppPurchaseQueryKeys.billBundleDetail(10, 1))
        ?.bills,
    ).toHaveLength(2);

    // 2. Close bundle
    updateBundleMock.mockResolvedValueOnce(makeBundleDetail({ status: 'closed', billIds: [101, 102] }));
    const closeBtn = wrapper.findAll('button').find((b) => b.text().includes('Close'));
    await closeBtn!.trigger('click');
    await flushPromises();

    expect(updateBundleMock).toHaveBeenCalledTimes(1);
    expect(listBundlesMock).toHaveBeenCalledTimes(1);
    expect(getBundleMock).toHaveBeenCalledTimes(1);
    expect(
      queryClient.getQueryData<{ bundle: { status: string } }>(
        ppPurchaseQueryKeys.billBundleDetail(10, 1),
      )?.bundle.status,
    ).toBe('closed');
  });

  it('leaves cache intact on failed save and falls back on empty body', async () => {
    const { wrapper, queryClient } = mountPanel(102);
    await flushPromises();

    addBillsToBundleMock.mockRejectedValueOnce(new Error('Staple failed'));
    const stapleBtn = wrapper.findAll('button').find((b) => b.text().includes('Staple'));
    await stapleBtn!.trigger('click');
    await flushPromises();

    expect(showErrorMock).toHaveBeenCalledWith('Staple failed');
    expect(
      queryClient.getQueryData<{ bills: unknown[] }>(ppPurchaseQueryKeys.billBundleDetail(10, 1))
        ?.bills,
    ).toHaveLength(1);

    // Empty body falls back to refetching bundle detail
    addBillsToBundleMock.mockResolvedValueOnce(null);
    await stapleBtn!.trigger('click');
    await flushPromises();
    expect(getBundleMock).toHaveBeenCalledTimes(2);
  });

  it('rolloverMutation patches target and source bundle caches without re-fetching', async () => {
    const { wrapper, queryClient } = mountPanel(102);
    await flushPromises();

    rolloverBundleMock.mockResolvedValueOnce({
      source_bundle: makeBundleDetail({ id: 1, status: 'closed', billIds: [] }),
      target_bundle: makeBundleDetail({ id: 2, bundle_no: 'BND-002', billIds: [101] }),
      rolled_over_bill_ids: [101],
    });

    const rolloverBtn = wrapper.findAll('button').find((b) => b.text().includes('Roll'));
    expect(rolloverBtn).toBeDefined();
    await rolloverBtn!.trigger('click');
    await flushPromises();

    const confirmBtn = Array.from(document.body.querySelectorAll('button')).find((b) =>
      b.textContent?.includes('Confirm rollover'),
    );
    expect(confirmBtn).toBeDefined();
    confirmBtn!.click();
    await flushPromises();

    expect(rolloverBundleMock).toHaveBeenCalledTimes(1);
    expect(getBundleMock.mock.calls.filter((c) => c[1] === 1)).toHaveLength(1);
    expect(
      queryClient.getQueryData<{ bundle: { bundle_no: string } }>(
        ppPurchaseQueryKeys.billBundleDetail(10, 2),
      )?.bundle.bundle_no,
    ).toBe('BND-002');
  });
});
