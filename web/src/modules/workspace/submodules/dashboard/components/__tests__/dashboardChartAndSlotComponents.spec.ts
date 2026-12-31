import { beforeEach, describe, expect, it, vi } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';
import { defineComponent, markRaw } from 'vue';
import type { DashboardSlot } from '../../types/dashboardSlot';

const { mockPush, mockRoute } = vi.hoisted(() => ({
  mockPush: vi.fn(),
  mockRoute: {
    params: { tenantSlug: 'brand-a' } as Record<string, unknown>,
  },
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: mockPush }),
  useRoute: () => mockRoute,
}));

vi.mock('vue3-apexcharts', () => ({
  default: defineComponent({
    name: 'VueApexCharts',
    props: ['type', 'height', 'width', 'options', 'series'],
    template:
      '<div class="apex-chart-stub" :data-type="type" :data-series="JSON.stringify(series)" />',
  }),
}));

import DashboardSlotHost from '../DashboardSlotHost.vue';
import DashboardGroup from '../DashboardGroup.vue';
import DashboardShareBars from '../DashboardShareBars.vue';
import DashboardSparkline from '../DashboardSparkline.vue';
import DashboardStockAllocationCard from '../DashboardStockAllocationCard.vue';

const routerLinkStub = {
  template: '<a class="router-link-stub" :data-to="JSON.stringify(to)"><slot /></a>',
  props: ['to'],
};

const makeSlot = (overrides: Partial<DashboardSlot>): DashboardSlot => ({
  id: 'slot.test',
  scopes: ['app'],
  moduleKey: 'global_stock',
  parentGroupKey: 'global_stock',
  kind: 'shortcut',
  title: 'Stock List',
  icon: 'ph ph-package',
  order: 1,
  ...overrides,
});

describe('DashboardSlotHost', () => {
  it('renders custom component slot and forwards tenantSlug prop', () => {
    const CustomWidget = markRaw(
      defineComponent({
        props: { tenantSlug: { type: String, default: '' } },
        template: '<div class="custom-widget">Widget: {{ tenantSlug }}</div>',
      }),
    );

    const wrapper = mount(DashboardSlotHost, {
      props: {
        item: makeSlot({ kind: 'section', component: CustomWidget }),
        tenantSlug: 'brand-x',
      },
      global: {
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.find('.dashboard-slot-host').exists()).toBe(true);
    expect(wrapper.find('.custom-widget').text()).toBe('Widget: brand-x');
  });

  it('renders router-link tile with merged routeParams + tenantSlug and primary styling', () => {
    const wrapper = mount(DashboardSlotHost, {
      props: {
        item: makeSlot({
          kind: 'action',
          title: 'Create Shipment',
          caption: 'Start a new inbound consignment',
          routeName: 'app-procurement-shipment-details',
          routeParams: { id: 7 },
        }),
        tenantSlug: 'brand-a',
      },
      global: {
        stubs: { RouterLink: routerLinkStub },
      },
    });

    const link = wrapper.find('.dashboard-slot');
    expect(link.exists()).toBe(true);
    expect(link.classes()).toContain('dashboard-slot--primary');
    expect(link.attributes('data-to')).toBe(
      JSON.stringify({
        name: 'app-procurement-shipment-details',
        params: { id: 7, tenantSlug: 'brand-a' },
      }),
    );
    expect(wrapper.find('.dashboard-slot__title').text()).toBe('Create Shipment');
    expect(wrapper.find('.dashboard-slot__caption').text()).toBe(
      'Start a new inbound consignment',
    );
  });

  it('renders nothing when neither component nor routeName is provided', () => {
    const wrapper = mount(DashboardSlotHost, {
      props: {
        item: makeSlot({ component: undefined, routeName: undefined }),
      },
      global: {
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.html()).toBe('<!--v-if-->');
  });
});

describe('DashboardGroup', () => {
  it('renders group title and filters slots to block kinds only', () => {
    const BlockComp = markRaw(
      defineComponent({
        template: '<div class="block-comp">Block</div>',
      }),
    );

    const wrapper = mount(DashboardGroup, {
      props: {
        title: 'Procurement',
        icon: 'ph ph-package',
        tenantSlug: 'brand-a',
        slots: [
          makeSlot({ id: 'tile.1', kind: 'shortcut', routeName: 'app-procurement-stock-list' }),
          makeSlot({ id: 'block.1', kind: 'section', component: BlockComp }),
          makeSlot({ id: 'block.2', kind: 'stat', component: BlockComp }),
        ],
      },
      global: {
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.find('.text-overline').text()).toBe('Procurement');
    expect(wrapper.findAll('.block-comp')).toHaveLength(2);
    expect(wrapper.find('.router-link-stub').exists()).toBe(false);
  });
});

describe('DashboardShareBars', () => {
  it('renders rows with computed widths, tones, minimum positive bar width, and displayValue', () => {
    const wrapper = mount(DashboardShareBars, {
      props: {
        rows: [
          { label: 'Catalog', value: 100, displayValue: '৳100K', tone: 'success' },
          { label: 'Stock', value: 1, tone: 'warn' },
          { label: 'Dropship', value: 0 },
          { label: 'Explicit Max', value: 25, max: 50 },
        ],
      },
    });

    const rows = wrapper.findAll('.dashboard-share-bars__row');
    expect(rows).toHaveLength(4);

    // 100 / 100 = 100%
    expect(rows[0]?.find('.dashboard-share-bars__value').text()).toBe('৳100K');
    expect(rows[0]?.find('.dashboard-share-bars__fill').classes()).toContain(
      'dashboard-share-bars__fill--success',
    );
    expect(rows[0]?.find('.dashboard-share-bars__fill').attributes('style')).toContain(
      'width: 100%',
    );

    // 1 / 100 = 1% -> clamped to min 4% for positive values
    expect(rows[1]?.find('.dashboard-share-bars__fill').attributes('style')).toContain('width: 4%');
    expect(rows[1]?.find('.dashboard-share-bars__fill').classes()).toContain(
      'dashboard-share-bars__fill--warn',
    );

    // 0 -> 0%
    expect(rows[2]?.find('.dashboard-share-bars__fill').attributes('style')).toContain('width: 0%');
    expect(rows[2]?.find('.dashboard-share-bars__fill').classes()).toContain(
      'dashboard-share-bars__fill--primary',
    );

    // Explicit max 25 / 50 = 50%
    expect(rows[3]?.find('.dashboard-share-bars__fill').attributes('style')).toContain(
      'width: 50%',
    );
  });

  it('renders custom or default emptyLabel when rows is empty', () => {
    const defaultEmpty = mount(DashboardShareBars, { props: { rows: [] } });
    expect(defaultEmpty.find('.dashboard-share-bars__empty').text()).toBe('Nothing to show');

    const customEmpty = mount(DashboardShareBars, {
      props: { rows: [], emptyLabel: 'No channel data' },
    });
    expect(customEmpty.find('.dashboard-share-bars__empty').text()).toBe('No channel data');
  });
});

describe('DashboardSparkline', () => {
  it('renders placeholder when fewer than 2 values are provided', () => {
    const empty = mount(DashboardSparkline, { props: { values: [] } });
    expect(empty.find('.dashboard-sparkline__placeholder').exists()).toBe(true);
    expect(empty.find('.apex-chart-stub').exists()).toBe(false);

    const single = mount(DashboardSparkline, { props: { values: [42] } });
    expect(single.find('.dashboard-sparkline__placeholder').exists()).toBe(true);
    expect(single.find('.apex-chart-stub').exists()).toBe(false);
  });

  it('renders VueApexCharts with series data when at least 2 values are provided', () => {
    const wrapper = mount(DashboardSparkline, {
      props: {
        values: [10, 25, 18, 40],
        color: '#16A34A',
      },
    });

    expect(wrapper.find('.dashboard-sparkline__placeholder').exists()).toBe(false);
    const chart = wrapper.find('.apex-chart-stub');
    expect(chart.exists()).toBe(true);
    expect(chart.attributes('data-type')).toBe('area');
    expect(chart.attributes('data-series')).toBe(
      JSON.stringify([{ name: 'Value', data: [10, 25, 18, 40] }]),
    );
  });
});

describe('DashboardStockAllocationCard', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockRoute.params = { tenantSlug: 'brand-a' };
  });

  it('computes stock percentages and navigates to shipment details on click', async () => {
    const wrapper = mount(DashboardStockAllocationCard, {
      props: {
        availableUnits: 500,
        allocatedUnits: 300,
        inTransitUnits: 200,
        shipments: [
          {
            id: 42,
            batchNo: 'Batch #CN-01',
            transportType: 'sea',
            origin: 'Shenzhen',
            totalUnits: 120,
            statusLabel: 'In Transit',
            statusKey: 'info',
          },
          {
            id: 43,
            batchNo: 'Batch #UK-02',
            transportType: 'air',
            origin: 'London',
            totalUnits: 80,
            statusLabel: 'Customs Hold',
            statusKey: 'warn',
          },
        ],
      },
      global: {
        plugins: [Quasar],
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.text()).toContain('1,000 pcs');
    expect(wrapper.text()).toContain('50% sellable');
    expect(wrapper.find('.bar-seg--avail').attributes('style')).toContain('width: 50%');
    expect(wrapper.find('.bar-seg--alloc').attributes('style')).toContain('width: 30%');
    expect(wrapper.find('.bar-seg--transit').attributes('style')).toContain('width: 20%');

    const items = wrapper.findAll('.shipment-item');
    expect(items).toHaveLength(2);
    expect(items[0]?.html()).toContain('ph-boat');
    expect(items[1]?.html()).toContain('ph-airplane-tilt');

    await items[0]?.trigger('click');
    expect(mockPush).toHaveBeenCalledWith({
      name: 'app-procurement-shipment-details',
      params: { tenantSlug: 'brand-a', id: 42 },
    });
  });

  it('handles zero stock safely without NaN and renders empty shipments message', () => {
    const wrapper = mount(DashboardStockAllocationCard, {
      props: {
        availableUnits: 0,
        allocatedUnits: 0,
        inTransitUnits: 0,
        shipments: [],
      },
      global: {
        plugins: [Quasar],
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.text()).toContain('0% sellable');
    expect(wrapper.text()).toContain('No inbound shipments in transit.');
    expect(wrapper.find('.bar-seg--avail').attributes('style')).toContain('width: 0%');
    expect(wrapper.find('.bar-seg--alloc').attributes('style')).toContain('width: 0%');
    expect(wrapper.find('.bar-seg--transit').attributes('style')).toContain('width: 0%');
  });
});
