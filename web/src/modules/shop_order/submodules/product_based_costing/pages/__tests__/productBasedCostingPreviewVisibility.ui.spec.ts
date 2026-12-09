// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const {
  routerReplaceMock,
  routerPushMock,
  routeState,
  getFileByIdMock,
  getItemsMock,
} = vi.hoisted(() => ({
  routerReplaceMock: vi.fn(),
  routerPushMock: vi.fn(),
  routeState: {
    query: {} as Record<string, unknown>,
    params: { id: '55' },
  },
  getFileByIdMock: vi.fn(),
  getItemsMock: vi.fn(),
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
  useRoute: () => routeState,
  useRouter: () => ({
    replace: routerReplaceMock,
    push: routerPushMock,
  }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key: string) => key,
  }),
}));

vi.mock('src/modules/shop_order/submodules/product_based_costing/services/productBasedCostingService', () => ({
  productBasedCostingService: {
    getProductBasedCostingFileById: getFileByIdMock,
    listProductBasedCostingItems: getItemsMock,
  },
}));

vi.mock('src/modules/workspace/submodules/auth/guards/accessGuard', () => ({
  createAccessGuard: (config: Record<string, unknown>) => ({ __guardConfig: config }),
}));

import ProductBasedCostingSharedPreviewPage from '../ProductBasedCostingSharedPreviewPage.vue';
import productBasedCostingRoutes from '../../routes/index';

const qLayoutStub = { template: '<div class="q-layout"><slot /></div>' };
const qDrawerStub = { template: '<aside class="q-drawer"><slot /></aside>' };
const qPageContainerStub = { template: '<main><slot /></main>' };
const qPageStub = { template: '<div class="q-page"><slot /></div>' };
const qScrollAreaStub = { template: '<div class="q-scrollarea"><slot /></div>' };
const smartImageStub = { template: '<div class="smart-image" />' };

describe('ProductBasedCostingSharedPreviewPage.vue visibility & column gating', () => {
  let pinia: ReturnType<typeof createPinia>;

  beforeEach(() => {
    pinia = createPinia();
    setActivePinia(pinia);
    vi.clearAllMocks();
    routeState.query = {};

    getFileByIdMock.mockResolvedValue({
      success: true,
      data: {
        id: 55,
        name: 'Winter Drop',
        cargo_rate: 10,
        conversion_rate: 150,
        profit_rate: 15,
        vat_rate: 20,
        offer_pricing_mode: 'landed_cost_plus',
        buy_currency_code: 'GBP',
        sell_currency_code: 'BDT',
      },
    });
    getItemsMock.mockResolvedValue({
      success: true,
      data: [
        {
          id: 1,
          file_id: 55,
          name: 'Wool Coat',
          quantity: 3,
          price_gbp: 50,
          product_weight: 800,
          package_weight: 200,
          offer_price: null,
          is_offer_price_manual: false,
        },
      ],
    });
  });

  const mountPreview = async () => {
    const wrapper = mount(ProductBasedCostingSharedPreviewPage, {
      props: { id: '55' },
      global: {
        plugins: [pinia, Quasar],
        mocks: { $t: (key: string) => key },
        stubs: {
          QLayout: qLayoutStub,
          QDrawer: qDrawerStub,
          QPageContainer: qPageContainerStub,
          QPage: qPageStub,
          QScrollArea: qScrollAreaStub,
          SmartImage: smartImageStub,
        },
      },
    });
    await flushPromises();
    return wrapper;
  };

  it('defaults to customer-safe columns (sl, image, name, offerPriceBdt) and hides internal cost/profit in screenshot mode', async () => {
    const wrapper = await mountPreview();

    // Default 4 columns selected
    expect(wrapper.text()).toContain('product_based_costing.show_columns');
    expect(wrapper.text()).toContain('(4)');

    // Internal profit/cost columns are NOT in the screenshot column picker
    const pickerLabels = wrapper
      .findAll('.preview-page__column-picker-label')
      .map((el) => el.text());

    expect(pickerLabels).toContain('SL');
    expect(pickerLabels).toContain('product_based_costing.preview_offer_price_bdt');
    expect(pickerLabels).not.toContain('product_based_costing.preview_cost_bdt');
    expect(pickerLabels).not.toContain('product_based_costing.preview_profit_bdt');
    expect(pickerLabels).not.toContain('product_based_costing.table_col_profitRate');
  });

  it('exposes internal cost/profit columns in PDF mode while disabling VAT column when not in gbp_vat_then_profit mode', async () => {
    routeState.query = { view: 'pdf' };
    const wrapper = await mountPreview();

    const pickerLabels = wrapper
      .findAll('.preview-page__column-picker-label')
      .map((el) => el.text());

    expect(pickerLabels).toContain('product_based_costing.preview_cost_bdt');
    expect(pickerLabels).toContain('product_based_costing.preview_profit_bdt');
    expect(pickerLabels).toContain('product_based_costing.table_col_profitRate');

    // priceGbpWithVat checkbox should be disabled in landed_cost_plus mode
    const vatRow = wrapper
      .findAll('.preview-page__column-picker-row')
      .find((row) => row.text().includes('product_based_costing.preview_price_gbp_with_vat'));
    expect(vatRow).toBeTruthy();
    expect(vatRow!.find('[aria-disabled="true"]').exists()).toBe(true);
  });

  it('filters invalid column keys from ?cols= query parameter', async () => {
    routeState.query = { view: 'pdf', cols: 'sl,nonExistentSecretCol,offerPriceBdt' };
    const wrapper = await mountPreview();

    expect(wrapper.text()).toContain('(2)');
  });

  it('restricts product_based_costing routes to admin and staff roles', () => {
    const mainRoute = productBasedCostingRoutes.find(
      (r) => r.path === '/app/product-based-costing',
    ) as any;
    const previewRoute = productBasedCostingRoutes.find(
      (r) => r.path === '/app/product-based-costing/:id/preview',
    ) as any;

    expect(mainRoute.beforeEnter.__guardConfig.allowedRoles).toEqual(['admin', 'staff']);
    expect(previewRoute.beforeEnter.__guardConfig.allowedRoles).toEqual(['admin', 'staff']);
  });
});
