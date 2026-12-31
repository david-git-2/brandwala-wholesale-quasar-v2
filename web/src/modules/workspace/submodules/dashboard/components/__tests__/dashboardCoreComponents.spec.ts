import { beforeEach, describe, expect, it, vi } from 'vitest';
import { mount } from '@vue/test-utils';
import { Quasar } from 'quasar';

const {
  mockPush,
  mockRoute,
  mockTenantStore,
  mockHasModuleAccess,
} = vi.hoisted(() => ({
  mockPush: vi.fn(),
  mockRoute: {
    params: { tenantSlug: 'brand-a' } as Record<string, unknown>,
  },
  mockTenantStore: {
    selectedTenant: { id: 10, parent_id: null } as { id: number; parent_id: number | null } | null,
    hierarchyChildRefs: [] as Array<{ id: number; parent_id: number; name?: string }>,
  },
  mockHasModuleAccess: vi.fn(() => true),
}));

vi.mock('vue-router', () => ({
  useRouter: () => ({ push: mockPush }),
  useRoute: () => mockRoute,
}));

vi.mock('src/modules/tenant/stores/tenantStore', () => ({
  useTenantStore: () => mockTenantStore,
}));

vi.mock('src/modules/workspace/submodules/navigation/modulePermissions', () => ({
  useModulePermissions: () => ({
    hasModuleAccess: mockHasModuleAccess,
  }),
}));

import DashboardScorecard from '../DashboardScorecard.vue';
import DashboardPulseCard from '../DashboardPulseCard.vue';
import DashboardToolbar from '../DashboardToolbar.vue';
import DashboardMetric from '../DashboardMetric.vue';
import DashboardAttentionStrip from '../DashboardAttentionStrip.vue';
import DashboardFulfillmentFunnel from '../DashboardFulfillmentFunnel.vue';

const routerLinkStub = {
  template: '<a class="router-link-stub" :data-to="JSON.stringify(to)"><slot /></a>',
  props: ['to'],
};

describe('DashboardScorecard', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('renders formatted KPI values, aging badge, and navigates only when route is provided', async () => {
    const wrapper = mount(DashboardScorecard, {
      props: {
        revenue: 1_250_000,
        revenueDeltaPct: 12.4,
        revenueSubtext: 'May wholesale invoices',
        liquidCash: 45_500,
        accountCount: 6,
        receivables: 8_500,
        agingOver30dPct: 18,
        stockValuation: 12_500_000,
        totalUnits: 1450,
        routes: {
          reportsSalesSummary: { name: 'app-finance-reports-page' },
          walletHome: { name: 'app-wallet' },
        },
      },
      global: {
        plugins: [Quasar],
      },
    });

    const tiles = wrapper.findAll('.scorecard-tile');
    expect(tiles).toHaveLength(4);

    // Tile 1: Gross Invoiced Sales
    expect(tiles[0]?.text()).toContain('1.25M');
    expect(tiles[0]?.text()).toContain('12.4%');
    expect(tiles[0]?.text()).toContain('May wholesale invoices');
    expect(tiles[0]?.classes()).toContain('scorecard-tile--link');

    // Tile 2: Liquid Cash
    expect(tiles[1]?.text()).toContain('45.5K');
    expect(tiles[1]?.text()).toContain('6 accounts');

    // Tile 3: Receivables with aging > 0
    expect(tiles[2]?.text()).toContain('8,500');
    expect(tiles[2]?.text()).toContain('18% > 30d');
    expect(tiles[2]?.classes()).not.toContain('scorecard-tile--link');

    // Tile 4: Stock Valuation
    expect(tiles[3]?.text()).toContain('12.5M');
    expect(tiles[3]?.text()).toContain('1,450 units');

    await tiles[0]?.trigger('click');
    expect(mockPush).toHaveBeenCalledWith({ name: 'app-finance-reports-page' });

    await tiles[2]?.trigger('click');
    expect(mockPush).toHaveBeenCalledTimes(1);
  });

  it('shows Healthy badge when agingOver30dPct is 0 and down arrow for negative revenueDeltaPct', () => {
    const wrapper = mount(DashboardScorecard, {
      props: {
        revenue: 500,
        revenueDeltaPct: -4.2,
        agingOver30dPct: 0,
      },
      global: {
        plugins: [Quasar],
      },
    });

    expect(wrapper.text()).toContain('Healthy');
    expect(wrapper.text()).toContain('4.2%');
    expect(wrapper.html()).toContain('ph-arrow-down-right');
  });
});

describe('DashboardPulseCard', () => {
  it('renders title, stub badge, figure label, and all named slots', () => {
    const wrapper = mount(DashboardPulseCard, {
      props: {
        title: 'Cashflow Pulse',
        stub: true,
        hasChart: true,
        figureLabel: '30-Day Trend',
      },
      slots: {
        featured: '<div class="slot-featured">৳500K</div>',
        default: '<div class="slot-default">Metrics</div>',
        visuals: '<div class="slot-visuals">Caption</div>',
        chart: '<div class="slot-chart">Chart</div>',
        footer: '<div class="slot-footer">Footer</div>',
      },
      global: {
        plugins: [Quasar],
      },
    });

    expect(wrapper.find('.dashboard-story__title').text()).toBe('Cashflow Pulse');
    expect(wrapper.find('.dashboard-story__figure-label').text()).toBe('30-Day Trend');
    expect(wrapper.find('.slot-featured').exists()).toBe(true);
    expect(wrapper.find('.slot-default').exists()).toBe(true);
    expect(wrapper.find('.slot-visuals').exists()).toBe(true);
    expect(wrapper.find('.slot-chart').exists()).toBe(true);
    expect(wrapper.find('.slot-footer').exists()).toBe(true);
    expect(wrapper.find('.dashboard-story__body--no-chart').exists()).toBe(false);
  });

  it('omits chart figure container and applies no-chart class when hasChart is false', () => {
    const wrapper = mount(DashboardPulseCard, {
      props: {
        title: 'Summary Only',
        hasChart: false,
        accent: '',
      },
      global: {
        plugins: [Quasar],
      },
    });

    expect(wrapper.find('.dashboard-story__body--no-chart').exists()).toBe(true);
    expect(wrapper.find('.dashboard-story__figure').exists()).toBe(false);
    expect(wrapper.find('.dashboard-story__accent').exists()).toBe(false);
    expect(wrapper.find('.dashboard-story__footer').exists()).toBe(false);
  });
});

describe('DashboardToolbar', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockRoute.params = { tenantSlug: 'brand-a' };
    mockTenantStore.selectedTenant = { id: 10, parent_id: null };
    mockTenantStore.hierarchyChildRefs = [];
    mockHasModuleAccess.mockReturnValue(true);
  });

  it('renders date presets, emits update:dateRange and refresh, and respects procurement permission', async () => {
    const wrapper = mount(DashboardToolbar, {
      props: {
        selectedBrandId: null,
        dateRange: '7d',
        lastRefreshedAt: null,
      },
      global: {
        plugins: [Quasar],
        stubs: { RouterLink: routerLinkStub },
      },
    });

    const buttons = wrapper.findAll('.segmented-date-btn');
    expect(buttons).toHaveLength(4);
    expect(buttons[1]?.classes()).toContain('segmented-date-btn--active');
    expect(wrapper.text()).toContain('Not loaded — tap refresh');
    expect(wrapper.text()).toContain('Inbound');
    expect(wrapper.find('.brand-select-input').exists()).toBe(false);

    await buttons[2]?.trigger('click');
    expect(wrapper.emitted('update:dateRange')).toEqual([['30d']]);

    await wrapper.find('.refresh-btn').trigger('click');
    expect(wrapper.emitted('refresh')).toHaveLength(1);
  });

  it('shows formatted lastRefreshedAt, hides Inbound when disallowed, and shows brand select when child brands exist', () => {
    mockHasModuleAccess.mockReturnValue(false);
    mockTenantStore.hierarchyChildRefs = [
      { id: 11, parent_id: 10, name: 'Sub Brand 1' },
      { id: 12, parent_id: 99, name: 'Other Parent Brand' },
    ];

    const wrapper = mount(DashboardToolbar, {
      props: {
        selectedBrandId: null,
        dateRange: 'today',
        lastRefreshedAt: '2026-04-01T10:30:00Z',
      },
      global: {
        plugins: [Quasar],
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.find('.dashboard-toolbar__refreshed').text()).toContain('Updated ');
    expect(wrapper.text()).not.toContain('Inbound');
    expect(wrapper.find('.brand-select-input').exists()).toBe(true);
  });

  it('falls back to unloaded label when lastRefreshedAt is an invalid date string', () => {
    const wrapper = mount(DashboardToolbar, {
      props: {
        selectedBrandId: null,
        dateRange: 'month',
        lastRefreshedAt: 'invalid-date',
        customBrands: [{ id: null, name: 'Only One', subtitle: 'Single' }],
      },
      global: {
        plugins: [Quasar],
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.text()).toContain('Not loaded — tap refresh');
    expect(wrapper.find('.brand-select-input').exists()).toBe(false);
  });
});

describe('DashboardMetric', () => {
  it('downgrades warn tone to ink when formatted value is zero', () => {
    const zeroWarn = mount(DashboardMetric, {
      props: { label: 'Overdue', value: '৳0', tone: 'warn' },
    });
    expect(zeroWarn.classes()).toContain('dashboard-metric--ink');
    expect(zeroWarn.classes()).not.toContain('dashboard-metric--warn');

    const nonZeroWarn = mount(DashboardMetric, {
      props: { label: 'Overdue', value: '৳5,000', tone: 'warn' },
    });
    expect(nonZeroWarn.classes()).toContain('dashboard-metric--warn');
  });

  it('renders featured router-link when to and featured props are provided', () => {
    const wrapper = mount(DashboardMetric, {
      props: {
        label: 'Net Revenue',
        value: '৳1.2M',
        unit: 'BDT',
        featured: true,
        to: { name: 'app-finance-reports-page' },
      },
      global: {
        stubs: { RouterLink: routerLinkStub },
      },
    });

    expect(wrapper.classes()).toContain('dashboard-metric--featured');
    expect(wrapper.classes()).toContain('dashboard-metric--link');
    expect(wrapper.find('.dashboard-metric__value--featured').text()).toBe('৳1.2M');
    expect(wrapper.find('.dashboard-metric__unit').text()).toBe('BDT');
  });
});

describe('DashboardAttentionStrip', () => {
  it('does not render when items array is empty', () => {
    const wrapper = mount(DashboardAttentionStrip, {
      props: { items: [] },
      global: { plugins: [Quasar], stubs: { RouterLink: routerLinkStub } },
    });
    expect(wrapper.find('.attention-banner').exists()).toBe(false);
  });

  it('renders attention pills with tone classes and optional sublabels', () => {
    const wrapper = mount(DashboardAttentionStrip, {
      props: {
        items: [
          {
            id: '1',
            label: '3 Pending Orders',
            sublabel: 'Needs pricing',
            to: { name: 'app-shop-orders-page' },
            tone: 'error',
          },
          {
            id: '2',
            label: 'Low Stock',
            to: { name: 'app-procurement-stock-list' },
          },
        ],
      },
      global: { plugins: [Quasar], stubs: { RouterLink: routerLinkStub } },
    });

    const pills = wrapper.findAll('.attention-pill');
    expect(pills).toHaveLength(2);
    expect(pills[0]?.classes()).toContain('attention-pill--error');
    expect(pills[0]?.text()).toContain('Needs pricing');
    expect(pills[1]?.classes()).toContain('attention-pill--warn');
  });
});

describe('DashboardFulfillmentFunnel', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockRoute.params = { tenantSlug: 'brand-a' };
  });

  it('renders all 4 pipeline stages and navigates with status query on stage click', async () => {
    const wrapper = mount(DashboardFulfillmentFunnel, {
      props: {
        pendingCount: 5,
        pendingAmount: 120_000,
        processingCount: 8,
        processingUnits: 90,
        inTransitCount: 12,
        deliveredCount: 40,
      },
      global: {
        plugins: [Quasar],
        stubs: { RouterLink: routerLinkStub },
      },
    });

    const steps = wrapper.findAll('.step-item');
    expect(steps).toHaveLength(4);
    expect(steps[0]?.text()).toContain('৳120K');
    expect(steps[1]?.text()).toContain('90 pcs queued');

    await steps[0]?.trigger('click');
    expect(mockPush).toHaveBeenCalledWith({
      name: 'app-shop-orders-page',
      params: { tenantSlug: 'brand-a' },
      query: { status: 'pending' },
    });

    await steps[3]?.trigger('click');
    expect(mockPush).toHaveBeenCalledWith({
      name: 'app-shop-orders-page',
      params: { tenantSlug: 'brand-a' },
      query: { status: 'delivered' },
    });
  });
});
