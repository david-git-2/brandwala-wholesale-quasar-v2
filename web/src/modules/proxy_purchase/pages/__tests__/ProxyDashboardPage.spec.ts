import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { PpPurchaseRequestListItem } from '../../types/ppPurchaseRequest';

const {
  listForCustomerPageMock,
  listLinesForCustomerPageMock,
  listArBillsForCustomerPageMock,
  createDraftMock,
  deleteDraftMock,
  routerPushMock,
  mockRoute,
} = vi.hoisted(() => {
  const createMemStorage = (): Storage => {
    const store = new Map<string, string>();
    return {
      get length() { return store.size; },
      clear() { store.clear(); },
      getItem(key: string) { return store.has(key) ? store.get(key)! : null; },
      key(index: number) { return Array.from(store.keys())[index] ?? null; },
      removeItem(key: string) { store.delete(key); },
      setItem(key: string, value: string) { store.set(key, String(value)); },
    };
  };
  const ls = createMemStorage();
  const ss = createMemStorage();
  vi.stubGlobal('localStorage', ls);
  vi.stubGlobal('sessionStorage', ss);
  if (typeof window !== 'undefined') {
    Object.defineProperty(window, 'localStorage', { configurable: true, value: ls });
    Object.defineProperty(window, 'sessionStorage', { configurable: true, value: ss });
  }
  return {
    listForCustomerPageMock: vi.fn(),
    listLinesForCustomerPageMock: vi.fn(),
    listArBillsForCustomerPageMock: vi.fn(),
    createDraftMock: vi.fn(),
    deleteDraftMock: vi.fn(),
    routerPushMock: vi.fn().mockResolvedValue(undefined),
    mockRoute: {
      path: '/acme/proxy',
      fullPath: '/acme/proxy',
      params: { tenantSlug: 'acme' } as Record<string, unknown>,
      query: {} as Record<string, unknown>,
      meta: {} as Record<string, unknown>,
    },
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('vue-router', async (importOriginal) => {
  const actual = await importOriginal<typeof import('vue-router')>();
  return {
    ...actual,
    useRoute: () => mockRoute,
    useRouter: () => ({
      push: routerPushMock,
      replace: vi.fn().mockResolvedValue(undefined),
    }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: vi.fn(),
  showErrorNotification: vi.fn(),
}));

vi.mock('../../repositories/ppPurchaseRequestRepository', () => ({
  ppPurchaseRequestRepository: {
    listForCustomerPage: listForCustomerPageMock,
    listLinesForCustomerPage: listLinesForCustomerPageMock,
    createDraft: createDraftMock,
    deleteDraft: deleteDraftMock,
  },
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    listArBillsForCustomerPage: listArBillsForCustomerPageMock,
  },
}));

import {
  useAuthStore,
  type AuthAccessSnapshot,
} from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyDashboardPage from '../portal/ProxyDashboardPage.vue';

function buildSnapshot(
  role: AuthAccessSnapshot['matchedRole'] = 'proxy_customer_admin',
): AuthAccessSnapshot {
  return {
    scope: 'proxy',
    matchedRole: role,
    savedAt: new Date().toISOString(),
    user: {
      id: 'u-1',
      email: 'cust@acme.test',
      fullName: 'Cust User',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 101,
      email: 'cust@acme.test',
      role,
      actorType: 'pp_people_group_member',
      name: 'Cust User',
      tenantId: 10,
      customerGroupId: 5,
      isActive: true,
      createdAt: null,
      updatedAt: null,
    },
    tenant: { id: 10, name: 'Acme', slug: 'acme', isActive: true },
    customerGroup: { id: 5, name: 'VIP', isActive: true, accentColor: null },
    activeModuleKeys: [],
    effectiveGrants: [],
    tenantRoleId: null,
    isAdmin: false,
    permissionVersion: 1,
  };
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: {
      queries: { retry: false },
      mutations: { retry: false },
    },
  });

  return mount(ProxyDashboardPage, {
    global: {
      plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
      stubs: {
        QPage: { template: '<div data-test="q-page"><slot /></div>' },
        QInfiniteScroll: {
          props: ['offset', 'disable'],
          emits: ['load'],
          template: '<div data-testid="infinite-scroll"><slot /><button data-testid="trigger-load-more" @click="$emit(\'load\', 1, () => {})">Load</button><slot name="loading" /></div>',
        },
        TfDrawerSectionTabs: {
          props: ['modelValue', 'tabs'],
          emits: ['update:modelValue'],
          template: '<div data-testid="portal-tabs"><button v-for="t in tabs" :key="t.name" :data-testid="`tab-${t.name}`" @click="$emit(\'update:modelValue\', t.name)">{{ t.label }}</button></div>',
        },
        TfSegmented: {
          props: ['modelValue', 'options'],
          emits: ['update:modelValue'],
          template: '<div data-testid="status-filter"><button v-for="o in options" :key="o.value" :data-testid="`status-opt-${o.value}`" @click="$emit(\'update:modelValue\', o.value)">{{ o.label }}</button></div>',
        },
        TfPageHeader: { template: '<div><slot name="actions" /></div>' },
        TfSkeletonRows: { template: '<div data-testid="skeleton" />' },
        TfEmptyState: { props: ['title', 'message'], template: '<div data-testid="empty">{{ title }}<slot /></div>' },
        TfEntityListShell: { template: '<div data-testid="list-shell"><slot /></div>' },
        TfEntityListRow: {
          template: '<div data-testid="request-row" @click="$emit(\'click\')"><slot name="title" /><slot name="meta" /><slot name="aside" /></div>',
          emits: ['click'],
        },
        TfStatusBadge: {
          props: ['status', 'label'],
          template: '<span data-testid="status-badge" :data-status="status">{{ label }}</span>',
        },
        TfBtn: {
          props: ['label', 'ariaLabel', 'icon'],
          emits: ['click'],
          template: '<button :aria-label="ariaLabel" @click="$emit(\'click\', $event)">{{ label }}</button>',
        },
        TfConfirmDialog: { template: '<div />' },
        PpCustomerOrderLineList: {
          props: ['lines'],
          template: '<div data-testid="customer-lines-list"><div v-for="l in lines" :key="l.id" data-testid="order-line-row">{{ l.url }}</div></div>',
        },
        PpSupplierOrderLineList: { template: '<div />' },
        PpSupplierParcelsTab: { template: '<div />' },
        PpSupplierLineFilterDrawer: { template: '<div />' },
      },
    },
  });
}

describe('ProxyDashboardPage request file progress status', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    const pinia = createPinia();
    setActivePinia(pinia);
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot('proxy_customer_admin'));
    listForCustomerPageMock.mockResolvedValue({ data: [], meta: { has_more: false, next_cursor: null } });
    listLinesForCustomerPageMock.mockResolvedValue({ data: [], meta: { has_more: false, next_cursor: null } });
    listArBillsForCustomerPageMock.mockResolvedValue({ data: [], meta: { has_more: false, next_cursor: null } });
  });

  it('renders Draft badge with delete button for draft request and Requested for unstarted request', async () => {
    const items: PpPurchaseRequestListItem[] = [
      {
        id: 10,
        request_number: null,
        status: 'draft',
        progress_status: 'draft',
        created_at: '2026-12-01T10:00:00Z',
        updated_at: '2026-12-01T10:00:00Z',
        line_count: 0,
      },
      {
        id: 11,
        request_number: 'PPR-261201-0001',
        status: 'requested',
        progress_status: 'requested',
        created_at: '2026-12-01T11:00:00Z',
        updated_at: '2026-12-01T11:00:00Z',
        line_count: 2,
      },
    ];
    listForCustomerPageMock.mockResolvedValue({
      data: items,
      meta: { has_more: false, next_cursor: null },
    });

    const wrapper = mountPage();
    await flushPromises();

    const rows = wrapper.findAll('[data-testid="request-row"]');
    expect(rows).toHaveLength(2);

    // Draft row: Request #10 fallback, Draft badge, delete button visible
    expect(rows[0].text()).toContain('Request #10');
    expect(rows[0].find('[data-testid="status-badge"]').attributes('data-status')).toBe('draft');
    expect(rows[0].find('[data-testid="status-badge"]').text()).toBe('Draft');
    expect(rows[0].find('button[aria-label="Delete draft request"]').exists()).toBe(true);

    // Requested row: Requested badge, no delete button
    expect(rows[1].text()).toContain('PPR-261201-0001');
    expect(rows[1].find('[data-testid="status-badge"]').attributes('data-status')).toBe('requested');
    expect(rows[1].find('[data-testid="status-badge"]').text()).toBe('Requested');
    expect(rows[1].find('button[aria-label="Delete draft request"]').exists()).toBe(false);
  });

  // BUG-HUNT: Customer request file currently always shows "Requested" even when items are processing/done/cancelled.
  it('BUG-HUNT: displays derived progress_status (Processing, Done, Cancelled) and line progress summary instead of static Requested', async () => {
    const items: PpPurchaseRequestListItem[] = [
      {
        id: 1,
        request_number: 'PPR-261202-0001',
        status: 'requested',
        progress_status: 'processing',
        created_at: '2026-12-02T10:00:00Z',
        updated_at: '2026-12-02T10:00:00Z',
        line_count: 26,
        line_summary: { requested: 1, processing: 22, done: 3, cancelled: 0 },
        qty_summary: { needed: 51, placed: 50, local_warehouse: 49, delivered: 3, cancelled: 0 },
      },
      {
        id: 2,
        request_number: 'PPR-261202-0002',
        status: 'requested',
        progress_status: 'done',
        created_at: '2026-12-02T11:00:00Z',
        updated_at: '2026-12-02T11:00:00Z',
        line_count: 4,
        line_summary: { requested: 0, processing: 0, done: 3, cancelled: 1 },
        qty_summary: { needed: 4, placed: 3, local_warehouse: 3, delivered: 3, cancelled: 1 },
      },
      {
        id: 3,
        request_number: 'PPR-261202-0003',
        status: 'requested',
        progress_status: 'cancelled',
        created_at: '2026-12-02T12:00:00Z',
        updated_at: '2026-12-02T12:00:00Z',
        line_count: 2,
        line_summary: { requested: 0, processing: 0, done: 0, cancelled: 2 },
        qty_summary: { needed: 2, placed: 0, local_warehouse: 0, delivered: 0, cancelled: 2 },
      },
    ];
    listForCustomerPageMock.mockResolvedValue({
      data: items,
      meta: { has_more: false, next_cursor: null },
    });

    const wrapper = mountPage();
    await flushPromises();

    const rows = wrapper.findAll('[data-testid="request-row"]');
    expect(rows).toHaveLength(3);

    // Row 1: mixed processing
    const badge1 = rows[0].find('[data-testid="status-badge"]');
    expect(badge1.attributes('data-status')).toBe('processing');
    expect(badge1.text()).toBe('Processing');
    expect(rows[0].text()).toContain('3/26 done');

    // Row 2: done
    const badge2 = rows[1].find('[data-testid="status-badge"]');
    expect(badge2.attributes('data-status')).toBe('done');
    expect(badge2.text()).toBe('Done');

    // Row 3: cancelled
    const badge3 = rows[2].find('[data-testid="status-badge"]');
    expect(badge3.attributes('data-status')).toBe('cancelled');
    expect(badge3.text()).toBe('Cancelled');
  });

  it('falls back gracefully to row.status when progress_status or line_summary is absent', async () => {
    const legacyPayload = [
      {
        id: 99,
        request_number: 'PPR-LEGACY-0001',
        status: 'requested',
        created_at: '2026-12-01T10:00:00Z',
        updated_at: '2026-12-01T10:00:00Z',
        line_count: 3,
      },
    ] as PpPurchaseRequestListItem[];
    listForCustomerPageMock.mockResolvedValue({
      data: legacyPayload,
      meta: { has_more: false, next_cursor: null },
    });

    const wrapper = mountPage();
    await flushPromises();

    const badge = wrapper.find('[data-testid="status-badge"]');
    expect(badge.attributes('data-status')).toBe('requested');
    expect(badge.text()).toBe('Requested');
  });

  it('supports status filtering, search, and cursor-paginated scroll load on Requests tab without duplicates', async () => {
    const page1Cursor = { created_at: '2026-12-01T10:00:00Z', id: 2 };
    listForCustomerPageMock
      .mockResolvedValueOnce({
        data: [
          {
            id: 3,
            request_number: 'PPR-0003',
            status: 'requested',
            progress_status: 'processing',
            created_at: '2026-12-01T11:00:00Z',
            updated_at: '2026-12-01T11:00:00Z',
            line_count: 1,
          },
          {
            id: 2,
            request_number: 'PPR-0002',
            status: 'requested',
            progress_status: 'requested',
            created_at: '2026-12-01T10:00:00Z',
            updated_at: '2026-12-01T10:00:00Z',
            line_count: 1,
          },
        ],
        meta: { has_more: true, next_cursor: page1Cursor },
      })
      .mockResolvedValueOnce({
        data: [
          // Include duplicate id=2 to verify client-side deduplication
          {
            id: 2,
            request_number: 'PPR-0002',
            status: 'requested',
            progress_status: 'requested',
            created_at: '2026-12-01T10:00:00Z',
            updated_at: '2026-12-01T10:00:00Z',
            line_count: 1,
          },
          {
            id: 1,
            request_number: 'PPR-0001',
            status: 'draft',
            progress_status: 'draft',
            created_at: '2026-12-01T09:00:00Z',
            updated_at: '2026-12-01T09:00:00Z',
            line_count: 0,
          },
        ],
        meta: { has_more: false, next_cursor: null },
      })
      .mockResolvedValueOnce({
        data: [
          {
            id: 3,
            request_number: 'PPR-0003',
            status: 'requested',
            progress_status: 'processing',
            created_at: '2026-12-01T11:00:00Z',
            updated_at: '2026-12-01T11:00:00Z',
            line_count: 1,
          },
        ],
        meta: { has_more: false, next_cursor: null },
      });

    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.findAll('[data-testid="request-row"]')).toHaveLength(2);

    // Trigger scroll load more
    await wrapper.find('[data-testid="trigger-load-more"]').trigger('click');
    await flushPromises();

    expect(listForCustomerPageMock).toHaveBeenNthCalledWith(2, 10, {
      search: null,
      status: null,
      limit: 25,
      cursor: page1Cursor,
    });
    // 3 unique items (id 3, 2, 1) — duplicate id 2 is deduplicated
    expect(wrapper.findAll('[data-testid="request-row"]')).toHaveLength(3);

    // Filter by status=processing
    await wrapper.find('[data-testid="status-opt-processing"]').trigger('click');
    await flushPromises();
    expect(listForCustomerPageMock).toHaveBeenLastCalledWith(10, {
      search: null,
      status: 'processing',
      limit: 25,
      cursor: null,
    });
    expect(wrapper.findAll('[data-testid="request-row"]')).toHaveLength(1);
  });

  it('filters and paginates Order Lines and Bills tabs', async () => {
    listForCustomerPageMock.mockResolvedValue({ data: [], meta: { has_more: false, next_cursor: null } });
    listLinesForCustomerPageMock.mockResolvedValue({
      data: [
        {
          id: 50,
          purchase_request_id: 1,
          pp_customer_group_id: 5,
          url: 'https://zara.com/coat',
          needed_qty: 1,
          status: 'processing',
          placement_status: 'order_placed',
          created_at: '2026-12-01T10:00:00Z',
          updated_at: '2026-12-01T10:00:00Z',
        },
      ],
      meta: { has_more: false, next_cursor: null },
    });
    listArBillsForCustomerPageMock.mockResolvedValue({
      data: [
        {
          bill_id: 77,
          kind: 'proxy_purchase_ar',
          status: 'issued',
          invoice_no: 'AR-77',
          invoice_date: '2026-12-01',
          currency_code: 'GBP',
          total_amount: 120,
          paid_amount: 0,
          due_amount: 120,
          note: null,
          meta: {},
          counterparty_profile_id: null,
          pp_customer_group_id: 5,
          customer_group_name: 'VIP',
          pp_store_host: 'zara.com',
          pp_origin_order_number: 'ORD-77',
          pp_ar_bill_group_key: null,
          pp_is_group_charges_bill: false,
          bundles: [],
          created_at: '2026-12-01T10:00:00Z',
          updated_at: '2026-12-01T10:00:00Z',
        },
      ],
      meta: { has_more: false, next_cursor: null },
    });

    const wrapper = mountPage();
    await flushPromises();

    // Switch to Order lines tab
    await wrapper.find('[data-testid="tab-lines"]').trigger('click');
    await flushPromises();
    expect(wrapper.findAll('[data-testid="order-line-row"]')).toHaveLength(1);
    expect(wrapper.text()).toContain('https://zara.com/coat');

    // Filter Order lines by status=done
    await wrapper.find('[data-testid="status-opt-done"]').trigger('click');
    await flushPromises();
    expect(listLinesForCustomerPageMock).toHaveBeenLastCalledWith(10, {
      search: null,
      status: 'done',
      limit: 25,
      cursor: null,
    });

    // Switch to Bills tab
    await wrapper.find('[data-testid="tab-bills"]').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain('AR-77');

    // Clicking Print button opens customer portal AR bill print preview
    await wrapper.find('[data-testid="customer-bill-print-btn"]').trigger('click');
    expect(routerPushMock).toHaveBeenCalledWith({
      name: 'proxy-portal-ar-bill-print-page',
      params: { tenantSlug: 'acme', billId: '77' },
    });

    // Filter Bills by status=paid
    await wrapper.find('[data-testid="status-opt-paid"]').trigger('click');
    await flushPromises();
    expect(listArBillsForCustomerPageMock).toHaveBeenLastCalledWith(10, {
      search: null,
      statusBucket: 'paid',
      kind: 'all',
      limit: 25,
      cursorId: null,
    });
  });
});
