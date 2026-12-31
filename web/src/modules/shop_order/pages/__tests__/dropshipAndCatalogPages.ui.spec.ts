// @vitest-environment jsdom
import { ref } from 'vue';
import { createPinia, setActivePinia } from 'pinia';
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar, Notify } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  fetchLocationsMock,
  createLocationMock,
  updateLocationMock,
  requestConfirmationMock,
  bulkDeleteMutateAsyncMock,
  ordersRef,
  authState,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  fetchLocationsMock: vi.fn(),
  createLocationMock: vi.fn(),
  updateLocationMock: vi.fn(),
  requestConfirmationMock: vi.fn(),
  bulkDeleteMutateAsyncMock: vi.fn(),
  ordersRef: { value: [] as Array<Record<string, unknown>> },
  authState: {
    tenantId: 10,
    selectedTenant: { id: 10, name: 'Acme', slug: 'acme', parent_id: 10 },
  },
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: routerPushMock }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: (_k: string, fallback?: string | Record<string, unknown>) => (typeof fallback === 'string' ? fallback : _k) }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('../../services/pickupLocationService', () => ({
  pickupLocationService: {
    fetchLocations: fetchLocationsMock,
    createLocation: createLocationMock,
    updateLocation: updateLocationMock,
  },
}));

vi.mock('src/modules/people/submodules/customer/composables/useCustomerProfiles', () => ({
  useCustomerProfiles: () => ({
    profiles: ref([]),
    isLoading: ref(false),
  }),
}));

vi.mock('../../composables/useShopOrdersStaffPageQuery', () => ({
  useShopOrdersStaffPageQuery: () => ({
    orders: ref(ordersRef.value),
    shops: ref([]),
    isLoadingOrders: ref(false),
    isLoadingShops: ref(false),
    isRefreshing: ref(false),
    hasNextPage: ref(false),
    isFetchingNextPage: ref(false),
    fetchNextPage: vi.fn(),
    refresh: vi.fn(),
  }),
}));

vi.mock('../../composables/useShopOrderMutations', () => ({
  useDeleteShopOrdersForStaffMutation: () => ({
    mutateAsync: bulkDeleteMutateAsyncMock,
    isPending: ref(false),
  }),
}));

vi.mock('src/utils/appFeedback', () => ({
  requestConfirmation: requestConfirmationMock,
  showSuccessNotification: vi.fn(),
  showErrorNotification: vi.fn(),
}));

import DropshipPickupLocationsPage from '../dropship/DropshipPickupLocationsPage.vue';
import CancelledShopOrdersPage from '../orders/CancelledShopOrdersPage.vue';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

describe('DropshipPickupLocationsPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
  });

  it('renders empty state when no pickup locations exist', async () => {
    fetchLocationsMock.mockResolvedValueOnce({ success: true, data: [] });

    const wrapper = mount(DropshipPickupLocationsPage, {
      global: {
        plugins: [[Quasar, { plugins: { Notify } }]],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Pickup locations');
    expect(wrapper.text()).toContain('No pickup locations yet.');
  });

  it('renders fetched pickup locations with Active/Inactive chips', async () => {
    fetchLocationsMock.mockResolvedValueOnce({
      success: true,
      data: [
        {
          id: 'loc-1',
          location_name: 'Dhaka Central Hub',
          store_name: 'Main Warehouse',
          phone_primary: '01700000001',
          pickup_address: 'Banani Road 11',
          district: 'Dhaka',
          thana: 'Banani',
          is_active: true,
        },
        {
          id: 'loc-2',
          location_name: 'Old Depot',
          store_name: null,
          phone_primary: '01700000002',
          pickup_address: 'Mirpur 10',
          district: 'Dhaka',
          thana: 'Mirpur',
          is_active: false,
        },
      ],
    });

    const wrapper = mount(DropshipPickupLocationsPage, {
      global: {
        plugins: [[Quasar, { plugins: { Notify } }]],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Dhaka Central Hub');
    expect(wrapper.text()).toContain('Active');
    expect(wrapper.text()).toContain('Old Depot');
    expect(wrapper.text()).toContain('Inactive');
  });
});

describe('CancelledShopOrdersPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    ordersRef.value = [
      { id: 301, order_no: 'ORD-301', status: 'cancelled' },
    ];
  });

  it('navigates back to shop orders when clicking the back button', async () => {
    const wrapper = mount(CancelledShopOrdersPage, {
      global: {
        plugins: [[Quasar, { plugins: { Notify } }]],
        mocks: { $t: (_k: string, fallback?: string) => fallback ?? _k },
        stubs: {
          QPage: qPageStub,
          ShopOrdersFilters: { template: '<div class="filters-stub" />' },
          ShopOrdersList: { template: '<div class="list-stub" />' },
          ShopOrdersSkeleton: { template: '<div class="skeleton-stub" />' },
        },
      },
    });
    await flushPromises();

    expect(wrapper.text()).toContain('Delete cancelled orders');
    await wrapper.find('[data-test="cancelled-orders-back"]').trigger('click');
    expect(routerPushMock).toHaveBeenCalled();
  });
});
