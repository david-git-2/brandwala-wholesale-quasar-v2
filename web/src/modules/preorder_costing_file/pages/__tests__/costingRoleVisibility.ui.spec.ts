// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  listCostingFilesForTenantPageMock,
  listCostingFilesForCustomerGroupPageMock,
  listCustomerGroupsByTenantMock,
  authState,
  tenantState,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  listCostingFilesForTenantPageMock: vi.fn(),
  listCostingFilesForCustomerGroupPageMock: vi.fn(),
  listCustomerGroupsByTenantMock: vi.fn(),
  authState: {
    matchedRole: 'admin' as 'admin' | 'staff' | 'viewer' | 'customer' | null,
    tenantId: 10 as number | null,
    customerGroupId: 5 as number | null,
    selectedTenant: { id: 10, name: 'Acme Wholesale', slug: 'acme' } as {
      id: number;
      name: string;
      slug: string;
    } | null,
    customerGroup: { id: 5, name: 'VIP Buyers', accentColor: '#2563eb' } as {
      id: number;
      name: string;
      accentColor: string;
    } | null,
  },
  tenantState: {
    selectedTenant: { id: 10, name: 'Acme Wholesale', slug: 'acme' } as {
      id: number;
      name: string;
      slug: string;
    } | null,
  },
}));

vi.hoisted(() => {
  const storage = new Map<string, string>();
  const mockLocalStorage = {
    getItem: (key: string) => storage.get(key) ?? null,
    setItem: (key: string, value: string) => {
      storage.set(key, String(value));
    },
    removeItem: (key: string) => {
      storage.delete(key);
    },
    clear: () => {
      storage.clear();
    },
  };
  Object.defineProperty(globalThis, 'localStorage', {
    value: mockLocalStorage,
    configurable: true,
  });
  if (typeof window !== 'undefined') {
    Object.defineProperty(window, 'localStorage', {
      value: mockLocalStorage,
      configurable: true,
    });
  }
});

vi.mock('src/boot/supabase', () => ({
  supabase: {
    rpc: vi.fn(),
    from: vi.fn(),
  },
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: routerPushMock }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => tenantState,
}));

vi.mock('src/modules/tenant/services/customerGroupService', () => ({
  customerGroupService: {
    listCustomerGroupsByTenant: listCustomerGroupsByTenantMock,
  },
}));

vi.mock('src/modules/preorder_costing_file/services/costingFileService', () => ({
  costingFileService: {
    listCostingFilesForTenantPage: listCostingFilesForTenantPageMock,
    listCostingFilesForCustomerGroupPage: listCostingFilesForCustomerGroupPageMock,
    listCostingFilesForTenant: vi.fn(),
    listCostingFilesForCustomerGroup: vi.fn(),
    createCostingFile: vi.fn(),
    updateCostingFile: vi.fn(),
    deleteCostingFile: vi.fn(),
  },
}));

vi.mock('src/modules/workspace/submodules/auth/guards/accessGuard', () => ({
  createAccessGuard: (config: Record<string, unknown>) => ({ __guardConfig: config }),
}));

vi.mock('src/modules/workspace/submodules/auth/guards/createShopAccessGuard', () => ({
  createShopAccessGuard: (config: Record<string, unknown>) => ({ __shopGuardConfig: config }),
}));

import AdminCostingFilePage from '../AdminCostingFilePage.vue';
import StaffCostingFilePage from '../StaffCostingFilePage.vue';
import CustomerCostingFilePage from '../CustomerCostingFilePage.vue';
import ViewerCostingFilePage from '../ViewerCostingFilePage.vue';
import costingFileRoutes from '../../routes/index';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };
const pageInitialLoaderStub = { template: '<div class="page-initial-loader" />' };

const makeFile = (id: number, status: string, name = `File ${id}`) => ({
  id,
  tenant_id: 10,
  customer_group_id: 5,
  name,
  market: 'UK',
  status,
  created_by_email: 'user@example.com',
  created_by_label: 'User',
});

describe('preorder_costing_file role-scoped visibility', () => {
  let pinia: ReturnType<typeof createPinia>;

  beforeEach(() => {
    pinia = createPinia();
    setActivePinia(pinia);
    vi.clearAllMocks();

    authState.matchedRole = 'admin';
    authState.tenantId = 10;
    authState.customerGroupId = 5;
    authState.selectedTenant = { id: 10, name: 'Acme Wholesale', slug: 'acme' };
    authState.customerGroup = { id: 5, name: 'VIP Buyers', accentColor: '#2563eb' };
    tenantState.selectedTenant = { id: 10, name: 'Acme Wholesale', slug: 'acme' };

    listCustomerGroupsByTenantMock.mockResolvedValue({
      success: true,
      data: [{ id: 5, name: 'VIP Buyers', accent_color: '#2563eb' }],
    });
  });

  describe('AdminCostingFilePage.vue', () => {
    it('shows create button and admin row actions (Edit/Delete) and opens any status', async () => {
      listCostingFilesForTenantPageMock.mockResolvedValueOnce({
        success: true,
        data: {
          items: [
            makeFile(101, 'draft', 'Draft File'),
            makeFile(102, 'po_placed', 'PO Placed File'),
          ],
          total: 2,
        },
      });

      const wrapper = mount(AdminCostingFilePage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, PageInitialLoader: pageInitialLoaderStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Costing files');
      expect(wrapper.text()).toContain('Create costing file');
      expect(wrapper.findAll('[aria-label="Costing file actions"]').length).toBe(2);

      // Admin can click and open any file regardless of status
      const rows = wrapper.findAll('tbody tr');
      expect(rows.length).toBe(2);
      await rows[0]!.trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'admin-costing-file-details-page',
        params: { id: '101' },
      });
    });
  });

  describe('StaffCostingFilePage.vue', () => {
    it('allows opening only customer_submitted files and hides edit/delete actions', async () => {
      authState.matchedRole = 'staff';
      listCostingFilesForTenantPageMock.mockResolvedValueOnce({
        success: true,
        data: {
          items: [
            makeFile(201, 'draft', 'Draft File'),
            makeFile(202, 'customer_submitted', 'Submitted File'),
            makeFile(203, 'offered', 'Offered File'),
          ],
          total: 3,
        },
      });

      const wrapper = mount(StaffCostingFilePage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, PageInitialLoader: pageInitialLoaderStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('Staff costing files');
      expect(wrapper.text()).toContain('Create costing file');
      expect(wrapper.find('[aria-label="Costing file actions"]').exists()).toBe(false);
      expect(wrapper.find('[aria-label="Delete costing file"]').exists()).toBe(false);

      const cards = wrapper.findAll('.costing-page__card');
      expect(cards.length).toBe(3);

      // Non-customer_submitted cards must NOT be clickable / navigate
      expect(cards[0]!.classes()).not.toContain('cursor-pointer');
      await cards[0]!.trigger('click');
      expect(routerPushMock).not.toHaveBeenCalled();

      expect(cards[2]!.classes()).not.toContain('cursor-pointer');
      await cards[2]!.trigger('click');
      expect(routerPushMock).not.toHaveBeenCalled();

      // customer_submitted card IS clickable and navigates to staff details
      expect(cards[1]!.classes()).toContain('cursor-pointer');
      await cards[1]!.trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'staff-costing-file-details-page',
        params: { id: '202' },
      });
    });
  });

  describe('CustomerCostingFilePage.vue', () => {
    it('scopes list to customerGroupId and renders delete action only for draft files', async () => {
      listCostingFilesForCustomerGroupPageMock.mockResolvedValueOnce({
        success: true,
        data: {
          items: [
            makeFile(301, 'draft', 'Customer Draft'),
            makeFile(302, 'offered', 'Customer Offered'),
          ],
          total: 2,
        },
      });

      const wrapper = mount(CustomerCostingFilePage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, PageInitialLoader: pageInitialLoaderStub },
        },
      });
      await flushPromises();

      expect(listCostingFilesForCustomerGroupPageMock).toHaveBeenCalledWith(5, 10, 1, 20);
      expect(wrapper.text()).toContain('Customer costing files');

      const deleteButtons = wrapper.findAll('[aria-label="Delete costing file"]');
      expect(deleteButtons.length).toBe(1);

      const rows = wrapper.findAll('tbody tr');
      expect(rows[0]!.find('[aria-label="Delete costing file"]').exists()).toBe(true);
      expect(rows[1]!.find('[aria-label="Delete costing file"]').exists()).toBe(false);

      await rows[1]!.trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'customer-costing-file-details-page',
        params: { id: '302' },
      });
    });
  });

  describe('ViewerCostingFilePage.vue', () => {
    it('renders read-only PO placed files without create/edit/delete controls', async () => {
      authState.matchedRole = 'viewer';
      listCostingFilesForTenantPageMock.mockResolvedValueOnce({
        success: true,
        data: {
          items: [makeFile(401, 'po_placed', 'PO Placed 401')],
          total: 1,
        },
      });

      const wrapper = mount(ViewerCostingFilePage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, PageInitialLoader: pageInitialLoaderStub },
        },
      });
      await flushPromises();

      expect(wrapper.text()).toContain('PO placed costing files');
      expect(wrapper.text()).not.toContain('Create costing file');
      expect(wrapper.find('[aria-label="Costing file actions"]').exists()).toBe(false);
      expect(wrapper.find('[aria-label="Delete costing file"]').exists()).toBe(false);

      await wrapper.find('.costing-page__card').trigger('click');
      expect(routerPushMock).toHaveBeenCalledWith({
        name: 'viewer-costing-file-details-page',
        params: { id: '401' },
      });
    });

    it('shows empty state and skips fetch when tenantId is missing', async () => {
      authState.tenantId = null;
      const wrapper = mount(ViewerCostingFilePage, {
        global: {
          plugins: [pinia, Quasar],
          stubs: { QPage: qPageStub, PageInitialLoader: pageInitialLoaderStub },
        },
      });
      await flushPromises();

      expect(listCostingFilesForTenantPageMock).not.toHaveBeenCalled();
      expect(wrapper.text()).toContain(
        'No PO placed costing files are available for your viewer access yet.',
      );
    });
  });

  describe('preorder_costing_file route role guards & landing', () => {
    it('enforces role-scoped allowedRoles on admin, staff, and viewer routes', () => {
      const appRoot = costingFileRoutes.find((r) => r.path === '/app/costing')!;
      const children = appRoot.children ?? [];

      const adminRoute = children.find((r) => r.name === 'admin-costing-file-page') as any;
      const staffRoute = children.find((r) => r.name === 'staff-costing-file-page') as any;
      const viewerRoute = children.find((r) => r.name === 'viewer-costing-file-page') as any;
      const entryRoute = children.find((r) => r.name === 'costing-file-entry') as any;

      expect(adminRoute.beforeEnter.__guardConfig.allowedRoles).toEqual(['admin']);
      expect(staffRoute.beforeEnter.__guardConfig.allowedRoles).toEqual(['staff']);
      expect(viewerRoute.beforeEnter.__guardConfig.allowedRoles).toEqual(['viewer']);

      authState.matchedRole = 'viewer';
      expect(entryRoute.redirect()).toEqual({ name: 'viewer-costing-file-page' });
      authState.matchedRole = 'staff';
      expect(entryRoute.redirect()).toEqual({ name: 'staff-costing-file-page' });
      authState.matchedRole = 'admin';
      expect(entryRoute.redirect()).toEqual({ name: 'admin-costing-file-page' });
    });
  });
});
