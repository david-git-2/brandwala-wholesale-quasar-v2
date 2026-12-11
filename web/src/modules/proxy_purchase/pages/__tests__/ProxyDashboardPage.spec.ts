import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { PpPurchaseRequestListItem } from '../../types/ppPurchaseRequest';

const {
  listForCustomerMock,
  listLinesForCustomerMock,
  listArBillsForCustomerMock,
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
    listForCustomerMock: vi.fn(),
    listLinesForCustomerMock: vi.fn(),
    listArBillsForCustomerMock: vi.fn(),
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
    listForCustomer: listForCustomerMock,
    listLinesForCustomer: listLinesForCustomerMock,
    createDraft: createDraftMock,
    deleteDraft: deleteDraftMock,
  },
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    listForCustomer: listArBillsForCustomerMock,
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
        TfDrawerSectionTabs: { template: '<div />' },
        TfPageHeader: { template: '<div><slot name="actions" /></div>' },
        TfSkeletonRows: { template: '<div data-testid="skeleton" />' },
        TfEmptyState: { props: ['title', 'message'], template: '<div data-testid="empty">{{ title }}</div>' },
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
        PpCustomerOrderLineList: { template: '<div />' },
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
    listLinesForCustomerMock.mockResolvedValue([]);
    listArBillsForCustomerMock.mockResolvedValue([]);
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
    listForCustomerMock.mockResolvedValue(items);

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
    listForCustomerMock.mockResolvedValue(items);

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
    listForCustomerMock.mockResolvedValue(legacyPayload);

    const wrapper = mountPage();
    await flushPromises();

    const badge = wrapper.find('[data-testid="status-badge"]');
    expect(badge.attributes('data-status')).toBe('requested');
    expect(badge.text()).toBe('Requested');
  });
});
