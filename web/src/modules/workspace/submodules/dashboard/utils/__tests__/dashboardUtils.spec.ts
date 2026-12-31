import { describe, expect, it, vi } from 'vitest';
import {
  asDashboardNumber,
  dashboardSharePct,
  formatDashboardCount,
  formatDashboardMoney,
  formatDashboardMoneyFull,
  isDashboardMetricZero,
} from '../formatDashboardMetric';
import {
  countOrderGlance,
  isWaitingStatus,
  orderGlanceBucket,
  parseOrderGlanceBucket,
  waitingActionI18nKey,
} from '../customerDashboardStatus';
import { buildShopPortalStats } from '../shopPortalStats';
import { createRadialBarOptions, createSparklineOptions } from '../apexChartTheme';
import { dashboardChartColors, dashboardChartPalette } from '../dashboardChartColors';
import { dashboardTooltip, readThemeRgb, rgba } from '../dashboardChartSetup';
import type { CustomerAccessibleShop } from 'src/modules/shop_order/repositories/shopOrderRepository';
import type { ActiveCartItem } from 'src/modules/shop_order/repositories/shopCartRepository';

describe('formatDashboardMetric', () => {
  it('coerces valid numbers and falls back to 0 for NaN/Infinity/invalid values', () => {
    expect(asDashboardNumber(42)).toBe(42);
    expect(asDashboardNumber('12.5')).toBe(12.5);
    expect(asDashboardNumber(null)).toBe(0);
    expect(asDashboardNumber(undefined)).toBe(0);
    expect(asDashboardNumber(Number.NaN)).toBe(0);
    expect(asDashboardNumber(Number.POSITIVE_INFINITY)).toBe(0);
    expect(asDashboardNumber('not-a-number')).toBe(0);
  });

  it('formats counts with rounding and locale separators', () => {
    expect(formatDashboardCount(1234.6)).toBe((1235).toLocaleString());
    expect(formatDashboardCount(0)).toBe('0');
    expect(formatDashboardCount('invalid')).toBe('0');
  });

  it('formats money compactly across raw, K, and M thresholds including negative values', () => {
    expect(formatDashboardMoney(0)).toBe('৳0');
    expect(formatDashboardMoney(9_999)).toBe(`৳${(9_999).toLocaleString()}`);
    expect(formatDashboardMoney(10_000)).toBe('৳10K');
    expect(formatDashboardMoney(12_500)).toBe('৳12.5K');
    expect(formatDashboardMoney(150_000)).toBe('৳150K');
    expect(formatDashboardMoney(1_000_000)).toBe('৳1M');
    expect(formatDashboardMoney(1_250_000)).toBe('৳1.25M');
    expect(formatDashboardMoney(12_500_000)).toBe('৳12.5M');
    expect(formatDashboardMoney(-45_000)).toBe('-৳45K');
    expect(formatDashboardMoney(-500)).toBe('-৳500');
  });

  it('formats full money without K/M abbreviation', () => {
    expect(formatDashboardMoneyFull(1_234_567)).toBe(`৳${(1_234_567).toLocaleString()}`);
    expect(formatDashboardMoneyFull(0)).toBe('৳0');
  });

  it('detects zero formatted metric strings accurately', () => {
    expect(isDashboardMetricZero('0')).toBe(true);
    expect(isDashboardMetricZero('৳0')).toBe(true);
    expect(isDashboardMetricZero('0 batches')).toBe(true);
    expect(isDashboardMetricZero('0.00')).toBe(true);
    expect(isDashboardMetricZero('৳120')).toBe(false);
    expect(isDashboardMetricZero('1.5M')).toBe(false);
    expect(isDashboardMetricZero('')).toBe(false);
    expect(isDashboardMetricZero('—')).toBe(false);
  });

  it('computes rounded share percentages and guards against non-positive totals', () => {
    expect(dashboardSharePct(25, 100)).toBe(25);
    expect(dashboardSharePct(1, 3)).toBe(33);
    expect(dashboardSharePct(10, 0)).toBe(0);
    expect(dashboardSharePct(10, -5)).toBe(0);
  });
});

describe('customerDashboardStatus', () => {
  it('parses order glance buckets from strings and query arrays', () => {
    expect(parseOrderGlanceBucket('needs_you')).toBe('needs_you');
    expect(parseOrderGlanceBucket('in_progress')).toBe('in_progress');
    expect(parseOrderGlanceBucket('done')).toBe('done');
    expect(parseOrderGlanceBucket(['needs_you', 'done'])).toBe('needs_you');
    expect(parseOrderGlanceBucket(['invalid'])).toBeNull();
    expect(parseOrderGlanceBucket('other')).toBeNull();
    expect(parseOrderGlanceBucket(null)).toBeNull();
  });

  it('identifies waiting statuses and maps statuses to glance buckets', () => {
    for (const s of [
      'priced',
      'negotiating',
      'countered',
      'final_offered',
      'resell_discount_requested',
    ]) {
      expect(isWaitingStatus(s)).toBe(true);
      expect(orderGlanceBucket(s)).toBe('needs_you');
    }

    for (const s of [
      'fulfilled',
      'delivered',
      'payment_received',
      'reseller_paid',
      'cancelled',
      'returned',
    ]) {
      expect(isWaitingStatus(s)).toBe(false);
      expect(orderGlanceBucket(s)).toBe('done');
    }

    expect(orderGlanceBucket('draft')).toBeNull();
    expect(orderGlanceBucket('submitted')).toBe('in_progress');
    expect(orderGlanceBucket('processing')).toBe('in_progress');
  });

  it('counts order glance buckets while excluding drafts', () => {
    const counts = countOrderGlance([
      { status: 'draft' },
      { status: 'priced' },
      { status: 'countered' },
      { status: 'submitted' },
      { status: 'delivered' },
      { status: 'cancelled' },
    ]);

    expect(counts).toEqual({
      needs_you: 2,
      in_progress: 1,
      done: 2,
      total: 5,
    });
  });

  it('returns waiting action i18n keys for actionable waiting statuses', () => {
    expect(waitingActionI18nKey('priced')).toBe('customer_dashboard.action_confirm_price');
    expect(waitingActionI18nKey('final_offered')).toBe('customer_dashboard.action_confirm_price');
    expect(waitingActionI18nKey('negotiating')).toBe('customer_dashboard.action_reply');
    expect(waitingActionI18nKey('countered')).toBe('customer_dashboard.action_reply');
    expect(waitingActionI18nKey('resell_discount_requested')).toBeNull();
    expect(waitingActionI18nKey('delivered')).toBeNull();
  });
});

describe('buildShopPortalStats', () => {
  it('initializes shops, aggregates cart items, and counts only non-done non-draft orders', () => {
    const shops = [
      { id: 1, name: 'Catalog A' },
      { id: 2, name: 'Catalog B' },
    ] as CustomerAccessibleShop[];

    const activeCarts = [
      { cart_id: 1, shop_id: 1, item_count: 3, cart_total: 100 },
      { cart_id: 2, shop_id: 1, item_count: 2, cart_total: 50 },
      { cart_id: 3, shop_id: 99, item_count: 4, cart_total: 200 },
    ] as ActiveCartItem[];

    const orders = [
      { shop_id: 1, status: 'priced' },
      { shop_id: 1, status: 'processing' },
      { shop_id: 1, status: 'delivered' },
      { shop_id: 1, status: 'draft' },
      { shop_id: 2, status: 'cancelled' },
      { shop_id: 50, status: 'negotiating' },
    ];

    const stats = buildShopPortalStats(shops, activeCarts, orders);

    expect(stats).toEqual({
      1: { pendingOrders: 2, cartItems: 5 },
      2: { pendingOrders: 0, cartItems: 0 },
      99: { pendingOrders: 0, cartItems: 4 },
      50: { pendingOrders: 1, cartItems: 0 },
    });
  });
});

describe('apexChartTheme', () => {
  it('creates sparkline options with color, gradient fallback, and BDT tooltip formatter', () => {
    const opts = createSparklineOptions('#0d6b5c');
    expect(opts.colors).toEqual(['#0d6b5c']);
    expect(opts.fill?.gradient?.colorStops?.[0]?.color).toBe('#0d6b5c');

    const customGradient = createSparklineOptions('#0d6b5c', '#4db8a4');
    expect(customGradient.fill?.gradient?.colorStops?.[0]?.color).toBe('#4db8a4');

    const yTooltip = opts.tooltip?.y as {
      formatter: (v: number) => string;
      title: { formatter: () => string };
    };
    expect(yTooltip.formatter(1250.6)).toBe(`৳${(1251).toLocaleString()}`);
    expect(yTooltip.title.formatter()).toBe('');
  });

  it('creates radial bar options with labels, colors, total label, and percentage formatter', () => {
    const opts = createRadialBarOptions(['Available', 'Reserved'], ['#10B981', '#F59E0B'], 'Units');
    expect(opts.labels).toEqual(['Available', 'Reserved']);
    expect(opts.colors).toEqual(['#10B981', '#F59E0B']);

    const dataLabels = opts.plotOptions?.radialBar?.dataLabels;
    expect(dataLabels?.total?.label).toBe('Units');
    expect(dataLabels?.value?.formatter?.(64.6)).toBe('65%');
    expect(dataLabels?.total?.formatter?.({} as never)).toBe('');
  });
});

describe('dashboardChartColors and dashboardChartSetup', () => {
  it('returns fallback colors and palette when document is unavailable (node env)', () => {
    expect(readThemeRgb()).toBe('2 132 199');
    expect(rgba('2 132 199', 0.5)).toBe('rgb(2 132 199 / 0.5)');

    const colors = dashboardChartColors();
    expect(colors).toEqual({
      primary: 'rgb(2 132 199 / 0.9)',
      primarySoft: 'rgb(2 132 199 / 0.15)',
      success: '#1a7f4b',
      warning: '#b45309',
      error: '#b83a3a',
      muted: '#64748b',
      surface: '#e2e8f0',
    });

    expect(dashboardChartPalette()).toEqual([
      colors.success,
      colors.warning,
      colors.error,
      colors.primary,
      colors.muted,
    ]);

    const tooltip = dashboardTooltip();
    expect(tooltip.displayColors).toBe(false);
    expect(tooltip.cornerRadius).toBe(6);
  });

  it('registers ChartJS components idempotently', async () => {
    const { Chart } = await import('chart.js');
    const registerSpy = vi.spyOn(Chart, 'register');
    const { ensureDashboardChartsRegistered } = await import('../dashboardChartSetup');

    ensureDashboardChartsRegistered();
    const callsAfterFirst = registerSpy.mock.calls.length;
    ensureDashboardChartsRegistered();

    expect(registerSpy.mock.calls.length).toBe(callsAfterFirst);
    registerSpy.mockRestore();
  });
});
