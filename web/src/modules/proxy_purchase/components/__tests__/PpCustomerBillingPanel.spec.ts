// @vitest-environment jsdom
import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { getCustomerBillingSummaryMock } = vi.hoisted(() => {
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
    getCustomerBillingSummaryMock: vi.fn(),
  };
});

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

vi.mock('../../repositories/ppBillsRepository', () => ({
  ppBillsRepository: {
    getCustomerBillingSummary: getCustomerBillingSummaryMock,
  },
}));

import {
  useAuthStore,
  type AuthAccessSnapshot,
} from 'src/modules/workspace/submodules/auth/stores/authStore';
import PpCustomerBillingPanel from '../portal/PpCustomerBillingPanel.vue';

function buildSnapshot(): AuthAccessSnapshot {
  return {
    scope: 'proxy',
    matchedRole: 'proxy_customer_admin',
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
      role: 'proxy_customer_admin',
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

function mountPanel() {
  const queryClient = new QueryClient({
    defaultOptions: {
      queries: { retry: false },
      mutations: { retry: false },
    },
  });

  return mount(PpCustomerBillingPanel, {
    global: {
      plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
      stubs: {
        TfSkeletonRows: { template: '<div data-test="skeleton-rows" />' },
        TfEmptyState: {
          props: ['title', 'message', 'icon'],
          template: '<div data-test="empty-state"><span>{{ title }}</span><span>{{ message }}</span></div>',
        },
        TfDrawerSectionTabs: {
          props: ['modelValue', 'tabs'],
          emits: ['update:modelValue'],
          template:
            '<div data-test="view-tabs">' +
            '<button v-for="t in tabs" :key="t.name" :data-test="`tab-${t.name}`" @click="$emit(\'update:modelValue\', t.name)">{{ t.label }}</button>' +
            '</div>',
        },
        TfStatusBadge: {
          props: ['status', 'label'],
          template: '<span data-test="status-badge">{{ label }}</span>',
        },
      },
    },
  });
}

describe('PpCustomerBillingPanel.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    const authStore = useAuthStore();
    authStore.saveAccess(buildSnapshot());
  });

  it('shows loading skeleton while billing summary query is pending', () => {
    getCustomerBillingSummaryMock.mockReturnValue(new Promise(() => {}));

    const wrapper = mountPanel();

    expect(wrapper.find('[data-test="skeleton-rows"]').exists()).toBe(true);
  });

  it('shows error empty state when billing summary query fails', async () => {
    getCustomerBillingSummaryMock.mockRejectedValue(new Error('Network error'));

    const wrapper = mountPanel();
    await flushPromises();

    const empty = wrapper.find('[data-test="empty-state"]');
    expect(empty.exists()).toBe(true);
    expect(empty.text()).toContain('Could not load billing summary');
    expect(empty.text()).toContain('Network error');
  });

  it('renders 4 summary cards and toggles between bills and bundles views', async () => {
    getCustomerBillingSummaryMock.mockResolvedValue({
      refreshed_at: '2026-12-01T10:00:00Z',
      summary: {
        customer_name: 'VIP Group',
        items_billed_bdt: 12000,
        items_count: 3,
        store_charges_billed_bdt: 1500,
        cargo_billed_bdt: 2500,
        total_billed_bdt: 16000,
        paid_bdt: 10000,
        due_bdt: 6000,
      },
      bills: [
        {
          bill_id: 1,
          invoice_no: 'INV-1001',
          kind: 'proxy_purchase_ar_items',
          invoice_date: '2026-12-01',
          currency_code: 'BDT',
          total_amount: 13500,
          paid_amount: 10000,
          due_amount: 3500,
          status: 'partial',
          lines: [
            {
              line_id: 11,
              description: 'Sneakers',
              kind: 'item',
              qty: 2,
              unit_price: 6000,
              line_total: 12000,
            },
          ],
        },
      ],
      bundles: [
        {
          bundle_id: 10,
          bundle_no: 'BND-01',
          title: 'December Shipment',
          currency_code: 'BDT',
          total_amount: 16000,
          paid_amount: 10000,
          due_amount: 6000,
          status: 'partial',
          bill_ids: [1],
        },
      ],
    });

    const wrapper = mountPanel();
    await flushPromises();

    const text = wrapper.text();
    expect(text).toContain('VIP Group');
    expect(text).toContain('Items Billed');
    expect(text).toContain('12,000');
    expect(text).toContain('3 items');
    expect(text).toContain('Store Charges');
    expect(text).toContain('1,500');
    expect(text).toContain('Cargo Charges');
    expect(text).toContain('2,500');
    expect(text).toContain('Balance Due');
    expect(text).toContain('6,000');

    // Default view is 'bills'
    expect(wrapper.text()).toContain('INV-1001');
    expect(wrapper.text()).not.toContain('BND-01');

    // Toggle to 'bundles'
    await wrapper.find('[data-test="tab-bundles"]').trigger('click');
    await flushPromises();

    expect(wrapper.text()).toContain('BND-01');
    expect(wrapper.text()).toContain('December Shipment');
    expect(wrapper.text()).toContain('Included Bills (1)');
    expect(wrapper.text()).not.toContain('Sneakers');
  });

  it('shows empty states when bills and bundles lists are empty', async () => {
    getCustomerBillingSummaryMock.mockResolvedValue({
      refreshed_at: null,
      summary: {
        customer_name: 'VIP Group',
        items_billed_bdt: 0,
        items_count: 0,
        store_charges_billed_bdt: 0,
        cargo_billed_bdt: 0,
        total_billed_bdt: 0,
        paid_bdt: 0,
        due_bdt: 0,
      },
      bills: [],
      bundles: [],
    });

    const wrapper = mountPanel();
    await flushPromises();

    expect(wrapper.find('[data-test="empty-state"]').text()).toContain('No issued bills yet');

    await wrapper.find('[data-test="tab-bundles"]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-test="empty-state"]').text()).toContain('No bill bundles yet');
  });
});
