// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ref } from 'vue';

const {
  routeState,
  notifyMock,
  fetchTenantDetailsMock,
  savePreferenceMock,
  tenantStoreItems,
  preferenceLoadingRef,
} = vi.hoisted(() => ({
  routeState: {
    params: { id: '10' } as Record<string, string>,
  },
  notifyMock: vi.fn(),
  fetchTenantDetailsMock: vi.fn(),
  savePreferenceMock: vi.fn(),
  tenantStoreItems: { value: [] as any[] },
  preferenceLoadingRef: { value: false },
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
}));

vi.mock('quasar', async (importOriginal) => {
  const actual = await importOriginal<typeof import('quasar')>();
  return {
    ...actual,
    useQuasar: () => ({ notify: notifyMock }),
  };
});

vi.mock('../../stores/tenantStore', () => ({
  useTenantStore: () => ({
    items: ref(tenantStoreItems.value),
    fetchTenantDetailsByMembership: fetchTenantDetailsMock,
  }),
}));

vi.mock('../../stores/tenantPreferenceStore', () => ({
  useTenantPreferenceStore: () => ({
    loading: preferenceLoadingRef.value,
    savePreference: savePreferenceMock,
  }),
}));

import AdminTenantPreferencesPage from '../AdminTenantPreferencesPage.vue';

const mountPage = () =>
  mount(AdminTenantPreferencesPage, {
    global: {
      plugins: [Quasar],
      stubs: {
        QPage: { template: '<div><slot /></div>' },
        PageInitialLoader: true,
        TenantPreferenceForm: {
          props: ['modelValue', 'saving'],
          emits: ['save'],
          template: '<div data-test="pref-form" />',
        },
      },
    },
  });

describe('AdminTenantPreferencesPage', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    routeState.params = { id: '10' };
    tenantStoreItems.value = [
      {
        id: 10,
        name: 'Acme Wholesale',
        slug: 'acme',
        preference: { thrift: { default_purchase_currency: 1 } },
      },
    ];
    fetchTenantDetailsMock.mockResolvedValue(undefined);
    savePreferenceMock.mockResolvedValue({
      success: true,
      data: {
        id: 10,
        name: 'Acme Wholesale',
        slug: 'acme',
        preference: { thrift: { default_purchase_currency: 2 } },
      },
    });
  });

  it('loads tenant preferences and saves updated form state', async () => {
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Acme Wholesale');
    await wrapper.find('[data-test="pref-form"]').trigger('save');
    // Emit save directly via component instance
    await (wrapper.vm as unknown as { onSave: (v: Record<string, unknown>) => Promise<void> }).onSave({
      'thrift.default_purchase_currency': 2,
    });
    await flushPromises();

    expect(savePreferenceMock).toHaveBeenCalledWith(10, {
      thrift: { default_purchase_currency: 2 },
    });
    expect(notifyMock).toHaveBeenCalledWith({
      type: 'positive',
      message: 'Tenant preferences saved.',
    });
  });

  it('shows Tenant not found error when tenant is missing', async () => {
    tenantStoreItems.value = [];
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Tenant not found.');
  });

  it('shows negative notification when savePreference fails', async () => {
    savePreferenceMock.mockResolvedValueOnce({
      success: false,
      error: 'Validation error',
    });
    const wrapper = mountPage();
    await flushPromises();

    await (wrapper.vm as unknown as { onSave: (v: Record<string, unknown>) => Promise<void> }).onSave({
      'thrift.default_purchase_currency': 2,
    });
    await flushPromises();

    expect(notifyMock).toHaveBeenCalledWith({
      type: 'negative',
      message: 'Validation error',
    });
  });

  it('does not call fetchTenantDetailsByMembership when route id is invalid', async () => {
    routeState.params = { id: 'invalid' };
    tenantStoreItems.value = [];
    mountPage();
    await flushPromises();

    // BUG-HUNT: AdminTenantPreferencesPage does not validate tenantId before calling fetchTenantDetailsByMembership
    expect(fetchTenantDetailsMock).not.toHaveBeenCalled();
  });
});
