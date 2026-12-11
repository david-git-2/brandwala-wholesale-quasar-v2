// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { mount, flushPromises } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerPushMock,
  routeState,
  authState,
  getProductByIdMock,
  updateProductMock,
  deleteProductMock,
  listCurrenciesMock,
  showSuccessNotificationMock,
} = vi.hoisted(() => ({
  routerPushMock: vi.fn(),
  routeState: {
    params: { tenantSlug: 'acme', id: '42' } as Record<string, string>,
    query: {} as Record<string, string>,
  },
  authState: {
    tenantId: 10 as number | null,
    tenantSlug: 'acme' as string | null,
    selectedTenant: { name: 'Acme Wholesale' },
  },
  getProductByIdMock: vi.fn(),
  updateProductMock: vi.fn(),
  deleteProductMock: vi.fn(),
  listCurrenciesMock: vi.fn(),
  showSuccessNotificationMock: vi.fn(),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ push: routerPushMock }),
}));

vi.mock('src/modules/workspace/submodules/auth/stores/authStore', () => ({
  useAuthStore: () => authState,
}));

vi.mock('src/composables/useBreadcrumbs', () => ({
  usePageBreadcrumbs: vi.fn(),
}));

vi.mock('src/utils/appFeedback', () => ({
  showSuccessNotification: showSuccessNotificationMock,
  showErrorNotification: vi.fn(),
  handleApiFailure: vi.fn(),
}));

vi.mock('../../services/productService', () => ({
  productService: {
    getProductById: getProductByIdMock,
    updateProduct: updateProductMock,
    deleteProduct: deleteProductMock,
  },
}));

vi.mock('../../stores/productStore', () => ({
  useProductStore: () => ({
    brandOptions: [],
    categoryOptions: [],
    fetchBrandOptions: vi.fn().mockResolvedValue({ success: true }),
    fetchCategoryOptions: vi.fn().mockResolvedValue({ success: true }),
  }),
}));

vi.mock('src/modules/people/submodules/vendor/stores/vendorStore', () => ({
  useVendorStore: () => ({
    items: [],
    fetchVendors: vi.fn().mockResolvedValue({ success: true }),
  }),
}));

vi.mock('src/modules/tenant/submodules/global_reference/repositories/globalReferenceRepository', () => ({
  globalReferenceRepository: {
    listCurrencies: listCurrenciesMock,
  },
}));

import ProductDetailsPage from '../ProductDetailsPage.vue';

const sampleProduct = {
  id: 42,
  tenant_id: 10,
  name: 'Jasmine Soap',
  product_code: 'SOAP-01',
  barcode: '880123456',
  brand: 'ACME',
  category: 'Bath',
  list_price_amount: 120,
  list_price_currency_id: 1,
  reference_cost_amount: 80,
  reference_cost_currency_id: 1,
  available_units: 50,
  minimum_order_quantity: 5,
  country_of_origin: 'KR',
  languages: 'EN',
  batch_code_manufacture_date: null,
  expire_date: null,
  product_weight: 100,
  package_weight: 120,
  vendor_code: 'V1',
  market_code: 'KR',
  is_available: true,
  image_url: null,
  updated_at: '2026-12-01',
};

const mountPage = () =>
  mount(ProductDetailsPage, {
    global: {
      plugins: [Quasar],
      stubs: {
        QPage: { template: '<div><slot /></div>' },
        PageInitialLoader: true,
        SmartImage: true,
      },
    },
  });

describe('ProductDetailsPage', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    routeState.params = { tenantSlug: 'acme', id: '42' };
    listCurrenciesMock.mockResolvedValue([
      { id: 1, code: 'BDT', symbol: '৳', is_active: true },
    ]);
    getProductByIdMock.mockResolvedValue({ success: true, data: { ...sampleProduct } });
    updateProductMock.mockResolvedValue({
      success: true,
      data: { ...sampleProduct, name: 'Updated Soap' },
    });
    deleteProductMock.mockResolvedValue({ success: true });
  });

  it('sets error when route id is invalid without calling productService', async () => {
    routeState.params = { tenantSlug: 'acme', id: '0' };
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Invalid product id.');
    expect(getProductByIdMock).not.toHaveBeenCalled();
  });

  it('loads and displays product details and formatted prices', async () => {
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Jasmine Soap');
    expect(wrapper.text()).toContain('SOAP-01');
    expect(wrapper.text()).toContain('৳120.00');
  });

  it('rejects whitespace-only product name during edit save', async () => {
    const wrapper = mountPage();
    await flushPromises();

    await wrapper.findAll('button').find((b) => b.text().includes('Edit Product'))!.trigger('click');
    await flushPromises();

    const nameInput = wrapper.find('input[aria-label="Product Name *"]');
    await nameInput.setValue('   ');
    await wrapper.findAll('button').find((b) => b.text().includes('Save'))!.trigger('click');
    await flushPromises();

    // BUG-HUNT: ProductDetailsPage name rule `[(val) => !!val || 'Name is required']` passes for whitespace-only '   '
    expect(updateProductMock).not.toHaveBeenCalled();
  });

  it('deletes product and redirects to product list', async () => {
    const wrapper = mountPage();
    await flushPromises();

    await (wrapper.vm as unknown as { onDelete: () => Promise<void> }).onDelete();
    await flushPromises();

    expect(deleteProductMock).toHaveBeenCalledWith({ id: 42 });
    expect(showSuccessNotificationMock).toHaveBeenCalledWith('Product deleted successfully.');
    expect(routerPushMock).toHaveBeenCalledWith('/acme/app/products/list');
  });
});
