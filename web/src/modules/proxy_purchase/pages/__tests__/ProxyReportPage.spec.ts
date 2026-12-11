import { mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { createMemStorage } = vi.hoisted(() => {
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
  return { createMemStorage };
});

void createMemStorage;

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), auth: { signOut: vi.fn(), getSession: vi.fn() } },
}));

import {
  useAuthStore,
  type AuthAccessSnapshot,
} from 'src/modules/workspace/submodules/auth/stores/authStore';
import ProxyReportPage from '../portal/ProxyReportPage.vue';

function buildSnapshot(
  role: AuthAccessSnapshot['matchedRole'],
): AuthAccessSnapshot {
  return {
    scope: 'proxy',
    matchedRole: role,
    savedAt: new Date().toISOString(),
    user: {
      id: 'u-1',
      email: 'user@acme.test',
      fullName: 'Portal User',
      avatarUrl: null,
      provider: 'google',
    },
    member: {
      id: 101,
      email: 'user@acme.test',
      role,
      actorType: 'pp_people_group_member',
      name: 'Portal User',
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
  return mount(ProxyReportPage, {
    global: {
      plugins: [Quasar],
      stubs: {
        QPage: { template: '<div data-test="q-page"><slot /></div>' },
        TfBtn: {
          props: ['label', 'to'],
          template: '<button data-test="back-btn" :data-to="JSON.stringify(to)">{{ label }}</button>',
        },
        TfEmptyState: {
          props: ['title', 'message', 'icon'],
          template: '<div data-test="empty-state"><span>{{ title }}</span><span>{{ message }}</span></div>',
        },
        PpCustomerBillingPanel: {
          template: '<div data-test="customer-billing-panel" />',
        },
        PpSupplierBillingPanel: {
          template: '<div data-test="supplier-billing-panel" />',
        },
      },
    },
  });
}

describe('ProxyReportPage.vue', () => {
  beforeEach(() => {
    localStorage.clear();
    sessionStorage.clear();
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it.each(['proxy_customer_admin', 'proxy_customer_staff'] as const)(
    'renders PpCustomerBillingPanel for %s',
    (role) => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildSnapshot(role));

      const wrapper = mountPage();

      expect(wrapper.find('[data-test="customer-billing-panel"]').exists()).toBe(true);
      expect(wrapper.find('[data-test="supplier-billing-panel"]').exists()).toBe(false);
      expect(wrapper.find('[data-test="empty-state"]').exists()).toBe(false);
      expect(wrapper.find('[data-test="back-btn"]').text()).toContain('Back to Dashboard');
    },
  );

  it.each(['proxy_supplier_admin', 'proxy_supplier_staff'] as const)(
    'renders PpSupplierBillingPanel for %s',
    (role) => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildSnapshot(role));

      const wrapper = mountPage();

      expect(wrapper.find('[data-test="supplier-billing-panel"]').exists()).toBe(true);
      expect(wrapper.find('[data-test="customer-billing-panel"]').exists()).toBe(false);
      expect(wrapper.find('[data-test="empty-state"]').exists()).toBe(false);
    },
  );

  it('renders unauthorized empty state when user has no portal role', () => {
    const wrapper = mountPage();

    expect(wrapper.find('[data-test="customer-billing-panel"]').exists()).toBe(false);
    expect(wrapper.find('[data-test="supplier-billing-panel"]').exists()).toBe(false);
    const empty = wrapper.find('[data-test="empty-state"]');
    expect(empty.exists()).toBe(true);
    expect(empty.text()).toContain('Billing Report');
    expect(empty.text()).toContain('Your account does not have access to this report.');
  });
});
