import { VueQueryPlugin, QueryClient } from '@tanstack/vue-query';
import { flushPromises, mount } from '@vue/test-utils';
import { createPinia, setActivePinia } from 'pinia';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  getRequestMock,
  listOrderLinesMock,
  addLineMock,
  updateLineMock,
  deleteLineMock,
  updateInstructionsMock,
  postRequestMock,
  deleteDraftMock,
  showSuccessMock,
  showErrorMock,
  routerPushMock,
  routerReplaceMock,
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
    getRequestMock: vi.fn(),
    listOrderLinesMock: vi.fn(),
    addLineMock: vi.fn(),
    updateLineMock: vi.fn(),
    deleteLineMock: vi.fn(),
    updateInstructionsMock: vi.fn(),
    postRequestMock: vi.fn(),
    deleteDraftMock: vi.fn(),
    showSuccessMock: vi.fn(),
    showErrorMock: vi.fn(),
    routerPushMock: vi.fn().mockResolvedValue(undefined),
    routerReplaceMock: vi.fn().mockResolvedValue(undefined),
    mockRoute: {
      path: '/acme/proxy/requests/42',
      fullPath: '/acme/proxy/requests/42',
      params: { tenantSlug: 'acme', requestId: '42' } as Record<string, unknown>,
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
      replace: routerReplaceMock,
    }),
  };
});

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessMock,
  showErrorNotification: showErrorMock,
}));

vi.mock('../../repositories/ppPurchaseRequestRepository', () => ({
  ppPurchaseRequestRepository: {
    getRequest: getRequestMock,
    listLines: listOrderLinesMock,
    addLine: addLineMock,
    updateLine: updateLineMock,
    deleteLine: deleteLineMock,
    updateInstructions: updateInstructionsMock,
    postRequest: postRequestMock,
    deleteDraft: deleteDraftMock,
  },
}));

import {
  useAuthStore,
  type AuthAccessSnapshot,
} from 'src/modules/workspace/submodules/auth/stores/authStore';
import PpAddOrderLineDialog from '../../components/portal/PpAddOrderLineDialog.vue';
import ProxyPurchaseRequestCreatePage from '../portal/ProxyPurchaseRequestCreatePage.vue';
import {
  openPpOrderLineUrl,
  ppOrderLineHostLabel,
  ppOrderLineUrlLabel,
} from '../../utils/ppOrderLineUrl';
import type { PpOrderLine, PpPurchaseRequest } from '../../types/ppPurchaseRequest';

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

function makeRequest(overrides: Partial<PpPurchaseRequest> = {}): PpPurchaseRequest {
  return {
    id: 42,
    pp_customer_group_id: 5,
    request_number: 'REQ-0042',
    status: 'draft',
    bucket_instructions: [],
    created_at: '2026-01-01T00:00:00Z',
    updated_at: '2026-01-01T00:00:00Z',
    ...overrides,
  } as unknown as PpPurchaseRequest;
}

function makeLine(overrides: Partial<PpOrderLine> = {}): PpOrderLine {
  return {
    id: 1,
    tenant_id: 10,
    pp_purchase_request_id: 42,
    pp_customer_group_id: 5,
    pp_supplier_group_id: null,
    url: 'https://www.cultbeauty.co.uk/p/serum',
    needed_qty: 2,
    placed_qty: null,
    received_qty: null,
    uk_damaged_qty: null,
    uk_lost_qty: null,
    uk_refund_qty: null,
    unit_price: null,
    currency_code: null,
    product_name: null,
    image_url: null,
    description: '30ml bottle',
    origin_order_number: null,
    tracking_number: null,
    tracking_url: null,
    shipment_id: null,
    bill_id: null,
    ar_bill_id: null,
    status: 'draft',
    created_at: '2026-01-01T00:00:00Z',
    updated_at: '2026-01-01T00:00:00Z',
    ...overrides,
  } as unknown as PpOrderLine;
}

function mountPage() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  });
  return mount(ProxyPurchaseRequestCreatePage, {
    global: {
      plugins: [Quasar, [VueQueryPlugin, { queryClient }]],
      stubs: {
        QPage: { template: '<div data-test="q-page"><slot /></div>' },
        PpRequestOrderLinesSection: {
          template: '<div data-test="lines-section" :data-count="lines.length" />',
          props: ['viewKey', 'lines', 'instructions', 'loading', 'deletingLineId', 'deletingInstructionStore'],
          emits: ['add-item', 'edit-line', 'delete-line', 'edit-instruction', 'delete-instruction'],
        },
        PpAddOrderLineDialog: {
          template: '<div data-test="add-line-dialog" :data-open="modelValue" />',
          props: ['modelValue', 'editLine', 'loading'],
          emits: ['update:modelValue', 'submit'],
        },
        PpRequestInstructionsDialog: {
          template: '<div data-test="instructions-dialog" :data-open="modelValue" />',
          props: ['modelValue', 'initialInstructions', 'storeHosts', 'initialSelectedStore', 'loading'],
          emits: ['update:modelValue', 'submit'],
        },
        TfConfirmDialog: {
          template: '<div data-test="confirm-dialog" :data-title="title" :data-open="modelValue" />',
          props: ['modelValue', 'title', 'message', 'confirmLabel', 'confirmLoading', 'destructive'],
          emits: ['update:modelValue', 'confirm', 'cancel'],
        },
      },
    },
  });
}

describe('ProxyPurchaseRequestCreatePage.vue & URL/item parsing', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    mockRoute.params = { tenantSlug: 'acme', requestId: '42' };
    mockRoute.query = {};
    getRequestMock.mockResolvedValue(makeRequest());
    listOrderLinesMock.mockResolvedValue([]);
  });

  describe('ppOrderLineUrl parsing utilities', () => {
    it('extracts host without www prefix and adds https when scheme is omitted', () => {
      expect(ppOrderLineHostLabel('https://www.cultbeauty.co.uk/p/123')).toBe('cultbeauty.co.uk');
      expect(ppOrderLineHostLabel('sephora.com/product/abc')).toBe('sephora.com');
      expect(ppOrderLineHostLabel('   ')).toBe('');
      expect(ppOrderLineUrlLabel('https://example.com/' + 'a'.repeat(60))).toHaveLength(54);
    });

    it('opens URLs with https fallback and noopener,noreferrer', () => {
      const openSpy = vi.spyOn(window, 'open').mockImplementation(() => null);
      openPpOrderLineUrl('cultbeauty.co.uk/p/1');
      expect(openSpy).toHaveBeenCalledWith(
        'https://cultbeauty.co.uk/p/1',
        '_blank',
        'noopener,noreferrer',
      );
      openSpy.mockRestore();
    });
  });

  describe('PpAddOrderLineDialog validation & submission', () => {
    function mountDialog(props: { modelValue: boolean; editLine?: PpOrderLine | null } = { modelValue: true }) {
      return mount(PpAddOrderLineDialog, {
        props,
        global: {
          plugins: [Quasar],
          stubs: {
            FilterSidebar: {
              template: '<div data-test="sidebar"><slot /><slot name="footer" /></div>',
              props: ['modelValue', 'title', 'width', 'resizable'],
            },
          },
        },
      });
    }

    it('trims URL and description and emits submit payload for valid input', async () => {
      const wrapper = mountDialog({ modelValue: true });
      const inputs = wrapper.findAll('input, textarea');
      await inputs[0]!.setValue('  https://www.zara.com/uk/item  ');
      await inputs[1]!.setValue('3');
      await inputs[2]!.setValue('  Size M  ');

      const submitBtn = wrapper.findAll('button').find((b) => b.text().includes('Add'));
      expect(submitBtn?.attributes('disabled')).toBeUndefined();
      await submitBtn!.trigger('click');

      expect(wrapper.emitted('submit')).toEqual([
        [{ url: 'https://www.zara.com/uk/item', needed_qty: 3, description: 'Size M', lineId: undefined }],
      ]);
    });

    it('disables submit when URL is whitespace or quantity is 0 or negative', async () => {
      const wrapper = mountDialog({ modelValue: true });
      const inputs = wrapper.findAll('input, textarea');
      await inputs[0]!.setValue('   ');
      await inputs[1]!.setValue('2');
      let submitBtn = wrapper.findAll('button').find((b) => b.text().includes('Add'));
      expect(submitBtn?.attributes('disabled')).toBeDefined();

      await inputs[0]!.setValue('https://zara.com/item');
      await inputs[1]!.setValue('0');
      submitBtn = wrapper.findAll('button').find((b) => b.text().includes('Add'));
      expect(submitBtn?.attributes('disabled')).toBeDefined();
    });

    // BUG-HUNT: PpAddOrderLineDialog allows fractional quantities like 0.5 or 1.5 despite step="1" and min="1"
    it('BUG-HUNT: rejects fractional or sub-1 quantities such as 0.5', async () => {
      const wrapper = mountDialog({ modelValue: true });
      const inputs = wrapper.findAll('input, textarea');
      await inputs[0]!.setValue('https://zara.com/item');
      await inputs[1]!.setValue('0.5');

      const submitBtn = wrapper.findAll('button').find((b) => b.text().includes('Add'));
      expect(submitBtn?.attributes('disabled')).toBeDefined();
    });
  });

  describe('ProxyPurchaseRequestCreatePage submission & role guards', () => {
    it('blocks supplier roles and redirects to proxy dashboard on mount', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildSnapshot('proxy_supplier_admin'));

      const wrapper = mountPage();
      await flushPromises();

      expect(wrapper.text()).toContain('Not available');
      expect(routerReplaceMock).toHaveBeenCalledWith({
        name: 'proxy-dashboard-page',
        params: { tenantSlug: 'acme' },
      });
    });

    it('disables Request button when draft has 0 lines and enables when lines exist', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildSnapshot('proxy_customer_admin'));
      listOrderLinesMock.mockResolvedValueOnce([]);

      const wrapper = mountPage();
      await flushPromises();

      const reqBtn = () => wrapper.findAll('button').find((b) => b.text().includes('Request'));
      expect(reqBtn()?.attributes('disabled')).toBeDefined();

      listOrderLinesMock.mockResolvedValueOnce([makeLine()]);
      const wrapperWithLines = mountPage();
      await flushPromises();
      const enabledBtn = wrapperWithLines.findAll('button').find((b) => b.text().includes('Request'));
      expect(enabledBtn?.attributes('disabled')).toBeUndefined();
    });

    it('submits new line via addLine mutation and closes dialog on success', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildSnapshot('proxy_customer_admin'));
      addLineMock.mockResolvedValueOnce(makeLine({ id: 99 }));

      const wrapper = mountPage();
      await flushPromises();

      const addBtn = wrapper.findAll('button').find((b) => b.text().includes('Add item'));
      await addBtn!.trigger('click');
      expect(wrapper.find('[data-test="add-line-dialog"]').attributes('data-open')).toBe('true');

      const dialog = wrapper.findComponent('[data-test="add-line-dialog"]');
      (dialog as any).vm.$emit('submit', { url: 'https://zara.com/p/1', needed_qty: 2 });
      await flushPromises();

      expect(addLineMock).toHaveBeenCalledWith(10, 42, {
        url: 'https://zara.com/p/1',
        needed_qty: 2,
      });
      expect(showSuccessMock).toHaveBeenCalledWith('Item added.');
      expect(wrapper.find('[data-test="add-line-dialog"]').attributes('data-open')).toBe('false');
    });

    it('posts draft request and updates status to requested', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildSnapshot('proxy_customer_admin'));
      listOrderLinesMock.mockResolvedValueOnce([makeLine()]);
      postRequestMock.mockResolvedValueOnce(makeRequest({ status: 'requested' }));

      const wrapper = mountPage();
      await flushPromises();

      const reqBtn = wrapper.findAll('button').find((b) => b.text().includes('Request'));
      await reqBtn!.trigger('click');

      const confirmDialogs = wrapper.findAll('[data-test="confirm-dialog"]');
      const postDialog = confirmDialogs.find((d) => d.attributes('data-title') === 'Submit request?');
      expect(postDialog?.attributes('data-open')).toBe('true');

      const postDialogVm = wrapper
        .findAllComponents('[data-test="confirm-dialog"]')
        .find((c) => c.attributes('data-title') === 'Submit request?');
      (postDialogVm as any).vm.$emit('confirm');
      await flushPromises();

      expect(postRequestMock).toHaveBeenCalledWith(10, 42);
      expect(showSuccessMock).toHaveBeenCalledWith('Request posted to admin.');
    });

    // BUG-HUNT: onConfirmPost closes showLineDialog and resets editingLine BEFORE postRequest resolves, losing user's in-progress edit if post fails
    it('BUG-HUNT: preserves open line dialog state if postRequest fails', async () => {
      const authStore = useAuthStore();
      authStore.saveAccess(buildSnapshot('proxy_customer_admin'));
      listOrderLinesMock.mockResolvedValueOnce([makeLine()]);
      postRequestMock.mockRejectedValueOnce(new Error('Network error'));

      const wrapper = mountPage();
      await flushPromises();

      const addBtn = wrapper.findAll('button').find((b) => b.text().includes('Add item'));
      await addBtn!.trigger('click');
      expect(wrapper.find('[data-test="add-line-dialog"]').attributes('data-open')).toBe('true');

      const postDialogVm = wrapper
        .findAllComponents('[data-test="confirm-dialog"]')
        .find((c) => c.attributes('data-title') === 'Submit request?');
      (postDialogVm as any).vm.$emit('confirm');
      await flushPromises();

      expect(showErrorMock).toHaveBeenCalledWith('Network error');
      expect(wrapper.find('[data-test="add-line-dialog"]').attributes('data-open')).toBe('true');
    });
  });
});
