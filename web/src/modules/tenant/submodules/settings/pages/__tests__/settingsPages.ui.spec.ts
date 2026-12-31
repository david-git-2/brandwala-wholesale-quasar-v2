// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ref } from 'vue';

if (typeof globalThis.ResizeObserver === 'undefined') {
  globalThis.ResizeObserver = class ResizeObserver {
    observe() {}
    unobserve() {}
    disconnect() {}
  };
}

const {
  routerPushMock,
  routeState,
  authState,
  getModuleAccessMock,
  filterSettingsHubItemsMock,
  fetchTenantDetailsMock,
  createTenantModuleWithSubmodulesMock,
  deleteTenantModuleWithSubmodulesMock,
  refetchTenantModulesMock,
  tenantStoreItems,
  tenantModulesData,
  catalogModulesData,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routeState: { params: { tenantSlug: 'acme' } as Record<string, string> },
  authState: {
    tenantId: 10 as number | null,
    matchedRole: 'superadmin' as string | null,
    scope: 'platform' as string | null,
    activeModuleKeys: [] as string[],
    access: { isAdmin: true, effectiveGrants: {} },
  },
  getModuleAccessMock: vi.fn(() => ({ allowed: true })),
  filterSettingsHubItemsMock: vi.fn(),
  fetchTenantDetailsMock: vi.fn(),
  createTenantModuleWithSubmodulesMock: vi.fn(),
  deleteTenantModuleWithSubmodulesMock: vi.fn(),
  refetchTenantModulesMock: vi.fn(),
  tenantStoreItems: { value: [] as any[] },
  tenantModulesData: { value: [] as any[] },
  catalogModulesData: { value: [] as any[] },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ push: routerPushMock }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/modules/workspace/submodules/navigation/modulePermissions', () => ({
  useModulePermissions: () => ({
    getModuleAccess: getModuleAccessMock,
  }),
}));

vi.mock('src/modules/workspace/submodules/navigation/hubNavConfig', () => ({
  filterSettingsHubItems: filterSettingsHubItemsMock,
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => ({
    get items() {
      return tenantStoreItems.value;
    },
    fetchTenantDetailsByMembership: fetchTenantDetailsMock,
  }),
}));

vi.mock('src/modules/tenant/stores/tenantModuleStore', () => ({
  useTenantModuleStore: () => ({
    createTenantModuleWithSubmodules: createTenantModuleWithSubmodulesMock,
    deleteTenantModuleWithSubmodules: deleteTenantModuleWithSubmodulesMock,
  }),
}));

vi.mock('src/modules/tenant/submodules/feature_catalog/stores/moduleStore', () => ({
  useModuleStore: () => ({
    submodulesOf: (key: string) => (key === 'people' ? [{ key: 'customer' }] : []),
  }),
}));

vi.mock('src/modules/tenant/submodules/access_control/composables/useAccessControlQueries', () => ({
  useTenantModulesQuery: () => ({
    data: tenantModulesData,
    isLoading: ref(false),
    refetch: refetchTenantModulesMock,
  }),
  useCatalogModulesQuery: () => ({
    data: catalogModulesData,
    isLoading: ref(false),
  }),
}));

import AppSettingsOverviewPage from '../AppSettingsOverviewPage.vue';
import TenantModuleFeaturesPage from '../TenantModuleFeaturesPage.vue';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };
const appPageHeaderStub = {
  template: '<div class="app-page-header"><h1>{{ title }}</h1><p>{{ subtitle }}</p></div>',
  props: ['title', 'subtitle', 'eyebrow'],
};
const hubLinkListStub = {
  template:
    '<div class="hub-link-list"><button v-for="it in items" :key="it.key" :data-test="it.dataTest" @click="$emit(\'select\', it)">{{ it.title }}</button></div>',
  props: ['items'],
  emits: ['select'],
};
const moduleFeaturesTabStub = {
  template:
    '<div class="module-features-tab"><button data-test="add-people" @click="$emit(\'add-feature\', \'people\')">Add</button><button data-test="remove-1" @click="$emit(\'remove-feature\', 1)">Remove</button></div>',
  props: ['tenantId', 'canManageModules', 'isLoading', 'availableModules', 'modules'],
  emits: ['add-feature', 'remove-feature'],
};

describe('Settings pages UI', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    routeState.params = { tenantSlug: 'acme' };
    authState.tenantId = 10;
    authState.matchedRole = 'superadmin';
    authState.scope = 'platform';
    tenantStoreItems.value = [{ id: 10, name: 'Acme', is_active: true }];
    tenantModulesData.value = [{ id: 1, tenant_id: 10, module_key: 'people', is_active: true }];
    catalogModulesData.value = [
      { id: 1, key: 'people', name: 'People', parent_module_key: null },
      { id: 2, key: 'cashbook', name: 'Cashbook', parent_module_key: null },
    ];
  });

  it('AppSettingsOverviewPage renders hub items and navigates on click', async () => {
    filterSettingsHubItemsMock.mockReturnValue([
      { key: 'access', title: 'Access Control', caption: 'Roles & grants', icon: 'lock', routeSegment: 'access-control' },
    ]);

    const wrapper = mount(AppSettingsOverviewPage, {
      global: {
        plugins: [Quasar],
        stubs: {
          QPage: qPageStub,
          AppPageHeader: appPageHeaderStub,
          HubLinkList: hubLinkListStub,
        },
      },
    });

    expect(wrapper.text()).toContain('Settings');
    await wrapper.find('[data-test="settings-hub-node-access"]').trigger('click');
    expect(routerPushMock).toHaveBeenCalledWith('/acme/app/access-control');
  });

  it('AppSettingsOverviewPage shows empty state when user has no visible settings', () => {
    filterSettingsHubItemsMock.mockReturnValue([]);

    const wrapper = mount(AppSettingsOverviewPage, {
      global: {
        plugins: [Quasar],
        stubs: {
          QPage: qPageStub,
          AppPageHeader: appPageHeaderStub,
          HubLinkList: hubLinkListStub,
        },
      },
    });

    expect(wrapper.text()).toContain('No settings available');
  });

  it('TenantModuleFeaturesPage loads tenant, renders status chip, and handles add/remove feature', async () => {
    fetchTenantDetailsMock.mockResolvedValue({ success: true });
    createTenantModuleWithSubmodulesMock.mockResolvedValue({ success: true });
    deleteTenantModuleWithSubmodulesMock.mockResolvedValue({
      success: false,
      error: 'cannot remove active module',
    });

    const wrapper = mount(TenantModuleFeaturesPage, {
      global: {
        plugins: [Quasar],
        stubs: {
          QPage: qPageStub,
          AppPageHeader: appPageHeaderStub,
          PageInitialLoader: { template: '<div class="loader" />' },
          ModuleFeaturesTab: moduleFeaturesTabStub,
        },
      },
    });

    await flushPromises();
    expect(fetchTenantDetailsMock).toHaveBeenCalledWith({ tenantId: 10 });
    expect(wrapper.text()).toContain('Active');

    await wrapper.find('[data-test="add-people"]').trigger('click');
    await flushPromises();
    expect(createTenantModuleWithSubmodulesMock).toHaveBeenCalledWith(10, 'people', ['customer']);
    expect(refetchTenantModulesMock).toHaveBeenCalled();

    await wrapper.find('[data-test="remove-1"]').trigger('click');
    await flushPromises();
    expect(deleteTenantModuleWithSubmodulesMock).toHaveBeenCalledWith(10, ['people', 'customer']);
    expect(wrapper.text()).toContain('cannot remove active module');
  });
});
