// @vitest-environment jsdom
import { createPinia, setActivePinia } from 'pinia';
import { flushPromises, mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const { routerReplaceMock, routeState, getByIdMock, listItemsMock } = vi.hoisted(() => ({
  routerReplaceMock: vi.fn(),
  routeState: { params: { id: '42' } as Record<string, string> },
  getByIdMock: vi.fn(),
  listItemsMock: vi.fn(),
}));

vi.mock('vue-router', () => ({
  useRoute: () => routeState,
  useRouter: () => ({ replace: routerReplaceMock }),
}));

vi.mock('src/boot/supabase', () => ({
  supabase: { rpc: vi.fn(), from: vi.fn() },
}));

vi.mock('../../services/costingFileService', () => ({
  costingFileService: {
    getCostingFileById: getByIdMock,
  },
}));

vi.mock('../../services/costingFileItemService', () => ({
  costingFileItemService: {
    listCostingFileItems: listItemsMock,
  },
}));

vi.mock('../../composables/useCostingFileDetailBreadcrumbs', () => ({
  useCostingFileDetailBreadcrumbs: vi.fn(),
}));

import ViewerCostingFileDetailsPage from '../ViewerCostingFileDetailsPage.vue';

const qPageStub = { template: '<div class="q-page"><slot /></div>' };

describe('ViewerCostingFileDetailsPage.vue', () => {
  beforeEach(() => {
    setActivePinia(createPinia());
    vi.clearAllMocks();
    routeState.params = { id: '42' };
  });

  it('redirects to viewer-costing-file-page when route id is invalid', async () => {
    routeState.params = { id: 'not-a-number' };

    mount(ViewerCostingFileDetailsPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(routerReplaceMock).toHaveBeenCalledWith({ name: 'viewer-costing-file-page' });
    expect(getByIdMock).not.toHaveBeenCalled();
  });

  it('shows visibility banner and skips loading items when file is draft/offered', async () => {
    const draftFile = { id: 42, name: 'UK Draft', market: 'UK', status: 'offered' };
    getByIdMock.mockResolvedValueOnce({ success: true, data: draftFile });

    const wrapper = mount(ViewerCostingFileDetailsPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(listItemsMock).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('UK Draft');
    expect(wrapper.text()).toContain(
      'Item details become visible after the costing file is accepted or PO placed.',
    );
  });

  it('loads and renders items table when file status is accepted', async () => {
    const acceptedFile = {
      id: 42,
      name: 'UK Accepted',
      market: 'UK',
      status: 'accepted',
      cargo_rate_1kg: 12,
      cargo_rate_2kg: 20,
      conversion_rate: 160,
      admin_profit_rate: 10,
    };
    const items = [
      {
        id: 101,
        costing_file_id: 42,
        name: 'Oud Royale 100ml',
        website_url: 'https://shop.test/oud',
        quantity: 2,
        product_weight: 250,
        package_weight: 50,
        price_in_web_gbp: 40,
        delivery_price_gbp: 2,
        auxiliary_price_gbp: 2,
        item_price_gbp: 44,
        cargo_rate: 20,
        costing_price_gbp: 50,
        costing_price_bdt: 8000,
        offer_price_bdt: 8800,
        status: 'accepted',
      },
    ];
    getByIdMock.mockResolvedValueOnce({ success: true, data: acceptedFile });
    listItemsMock.mockResolvedValueOnce({ success: true, data: items });

    const wrapper = mount(ViewerCostingFileDetailsPage, {
      global: {
        plugins: [Quasar],
        stubs: { QPage: qPageStub },
      },
    });
    await flushPromises();

    expect(listItemsMock).toHaveBeenCalledWith(42);
    expect(wrapper.text()).toContain('UK Accepted');
    expect(wrapper.text()).toContain('Oud Royale 100ml');
  });
});
