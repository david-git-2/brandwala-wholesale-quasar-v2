// @vitest-environment jsdom
import { defineComponent, ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { QueryClient, VueQueryPlugin } from '@tanstack/vue-query';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { usePpStoreApOrderGroupsInfiniteQuery } from '../usePpStoreApBillsQuery';
import {
  usePpArStoreOrderGroupsInfiniteQuery,
  usePpCustomerBundlesInfiniteQuery,
} from '../usePpArBillsPageQuery';

const {
  listStoreApOrderGroupsPageMock,
  listArBundlesPageMock,
  listArStoreOrderGroupsPageMock,
} = vi.hoisted(() => ({
  listStoreApOrderGroupsPageMock: vi.fn(),
  listArBundlesPageMock: vi.fn(),
  listArStoreOrderGroupsPageMock: vi.fn(),
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    listStoreApOrderGroupsPage: listStoreApOrderGroupsPageMock,
    listArBundlesPage: listArBundlesPageMock,
    listArStoreOrderGroupsPage: listArStoreOrderGroupsPageMock,
  },
}));

function mountComposable<T>(setupFn: () => T) {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  let result!: T;
  const Wrapper = defineComponent({
    setup() {
      result = setupFn();
      return () => null;
    },
  });
  mount(Wrapper, {
    global: {
      plugins: [[VueQueryPlugin, { queryClient }]],
    },
  });
  return result;
}

describe('proxy_purchase billing infinite query composables', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('usePpStoreApOrderGroupsInfiniteQuery paginates and deduplicates order groups', async () => {
    listStoreApOrderGroupsPageMock
      .mockResolvedValueOnce({
        data: [
          { sort_key: 'ORD-2', order_key: 'ORD-2', order_no: 'ORD-2', lines: [], bill: null },
          { sort_key: 'ORD-1', order_key: 'ORD-1', order_no: 'ORD-1', lines: [], bill: null },
        ],
        meta: { has_more: true, next_cursor: 'ORD-1' },
      })
      .mockResolvedValueOnce({
        data: [
          { sort_key: 'ORD-1', order_key: 'ORD-1', order_no: 'ORD-1', lines: [], bill: null },
          { sort_key: '', order_key: '__UNASSIGNED__', order_no: null, lines: [], bill: null },
        ],
        meta: { has_more: false, next_cursor: null },
      });

    const tenantId = ref<number | null>(1);
    const store = ref<string | null>('zara.com');
    const query = mountComposable(() => usePpStoreApOrderGroupsInfiniteQuery(tenantId, store));
    await flushPromises();

    expect(query.items.value.map((g) => g.order_key)).toEqual(['ORD-2', 'ORD-1']);
    expect(query.hasNextPage.value).toBe(true);

    await query.fetchNextPage();
    await flushPromises();

    expect(listStoreApOrderGroupsPageMock).toHaveBeenLastCalledWith(1, {
      storeHost: 'zara.com',
      limit: 25,
      cursorSortKey: 'ORD-1',
    });
    expect(query.items.value.map((g) => g.order_key)).toEqual(['ORD-2', 'ORD-1', '__UNASSIGNED__']);
    expect(query.hasNextPage.value).toBe(false);
  });

  it('usePpStoreApOrderGroupsInfiniteQuery resets cursor on store switch and stays disabled when store is null', async () => {
    listStoreApOrderGroupsPageMock
      .mockResolvedValueOnce({
        data: [{ sort_key: 'ORD-Z1', order_key: 'ORD-Z1', order_no: 'ORD-Z1', lines: [], bill: null }],
        meta: { has_more: true, next_cursor: 'ORD-Z1' },
      })
      .mockResolvedValueOnce({
        data: [{ sort_key: 'ORD-H1', order_key: 'ORD-H1', order_no: 'ORD-H1', lines: [], bill: null }],
        meta: { has_more: false, next_cursor: null },
      });

    const tenantId = ref<number | null>(1);
    const store = ref<string | null>(null);
    const query = mountComposable(() => usePpStoreApOrderGroupsInfiniteQuery(tenantId, store));
    await flushPromises();
    expect(listStoreApOrderGroupsPageMock).not.toHaveBeenCalled();

    store.value = 'zara.com';
    await flushPromises();
    expect(query.items.value.map((g) => g.order_key)).toEqual(['ORD-Z1']);

    store.value = 'hm.com';
    await flushPromises();
    expect(listStoreApOrderGroupsPageMock).toHaveBeenLastCalledWith(1, {
      storeHost: 'hm.com',
      limit: 25,
      cursorSortKey: null,
    });
    expect(query.items.value.map((g) => g.order_key)).toEqual(['ORD-H1']);
    expect(query.hasNextPage.value).toBe(false);
  });

  it('usePpCustomerBundlesInfiniteQuery paginates and deduplicates bundles', async () => {
    listArBundlesPageMock
      .mockResolvedValueOnce({
        data: [
          {
            id: 12,
            bundle_no: 'BND-12',
            bundle_kind: 'proxy_purchase_ar',
            title: 'B12',
            status: 'open',
            counterparty_profile_id: 9,
            currency_code: 'BDT',
            meta: {},
            note: null,
            created_at: '',
            updated_at: '',
            bill_count: 1,
            total_amount: 100,
            paid_amount: 0,
            due_amount: 100,
            written_off_amount: 0,
          },
        ],
        meta: { has_more: true, next_cursor: 12 },
      })
      .mockResolvedValueOnce({
        data: [
          {
            id: 11,
            bundle_no: 'BND-11',
            bundle_kind: 'proxy_purchase_ar',
            title: 'B11',
            status: 'closed',
            counterparty_profile_id: 9,
            currency_code: 'BDT',
            meta: {},
            note: null,
            created_at: '',
            updated_at: '',
            bill_count: 0,
            total_amount: 0,
            paid_amount: 0,
            due_amount: 0,
            written_off_amount: 0,
          },
        ],
        meta: { has_more: false, next_cursor: null },
      });

    const tenantId = ref<number | null>(1);
    const profileId = ref<number | null>(9);
    const query = mountComposable(() => usePpCustomerBundlesInfiniteQuery(tenantId, profileId));
    await flushPromises();

    expect(query.items.value.map((b) => b.id)).toEqual([12]);
    await query.fetchNextPage();
    await flushPromises();

    expect(listArBundlesPageMock).toHaveBeenLastCalledWith(1, {
      bundleKind: 'proxy_purchase_ar',
      counterpartyProfileId: 9,
      limit: 25,
      cursorId: 12,
    });
    expect(query.items.value.map((b) => b.id)).toEqual([12, 11]);
    expect(query.hasNextPage.value).toBe(false);
  });

  it('usePpArStoreOrderGroupsInfiniteQuery paginates, deduplicates, and keeps page 1 if page 2 fails', async () => {
    listArStoreOrderGroupsPageMock
      .mockResolvedValueOnce({
        data: [
          {
            key: 'hm.com::ORD-1',
            store_host: 'hm.com',
            order_no: 'ORD-1',
            order_lines: [],
            billable_lines: [],
            bills: [],
            has_charges_bill: false,
          },
        ],
        meta: { has_more: true, next_cursor: { store_host: 'hm.com', order_no: 'ORD-1' } },
      })
      .mockRejectedValueOnce(new Error('Network timeout'));

    const tenantId = ref<number | null>(1);
    const customerId = ref<number | null>(42);
    const query = mountComposable(() => usePpArStoreOrderGroupsInfiniteQuery(tenantId, customerId));
    await flushPromises();

    expect(query.items.value.map((g) => g.key)).toEqual(['hm.com::ORD-1']);

    await query.fetchNextPage();
    await flushPromises();

    expect(listArStoreOrderGroupsPageMock).toHaveBeenLastCalledWith(1, {
      customerGroupId: 42,
      limit: 25,
      cursor: { store_host: 'hm.com', order_no: 'ORD-1' },
    });
    expect(query.isFetchNextPageError.value).toBe(true);
    expect(query.items.value.map((g) => g.key)).toEqual(['hm.com::ORD-1']);
  });

  it('usePpArStoreOrderGroupsInfiniteQuery forwards non-default filter to repository', async () => {
    listArStoreOrderGroupsPageMock.mockResolvedValue({
      data: [],
      meta: { has_more: false, next_cursor: null },
    });

    const tenantId = ref<number | null>(1);
    const customerId = ref<number | null>(42);
    const filter = ref<'store' | 'ready' | 'billed' | 'not_billed_not_ready'>('ready');
    mountComposable(() => usePpArStoreOrderGroupsInfiniteQuery(tenantId, customerId, filter));
    await flushPromises();

    expect(listArStoreOrderGroupsPageMock).toHaveBeenLastCalledWith(1, {
      customerGroupId: 42,
      limit: 25,
      cursor: null,
      filter: 'ready',
    });
  });
});
