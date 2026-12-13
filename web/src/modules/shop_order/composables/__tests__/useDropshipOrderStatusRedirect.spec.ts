import { describe, expect, it } from 'vitest';
import {
  resolveDropshipOrderDetailRouteName,
  resolveDropshipOrderDetailView,
} from '../useDropshipOrderStatusRedirect';
import { DROPSHIP_ORDER_DETAIL_ROUTE } from '../dropshipOrderDetailRoutes';

describe('resolveDropshipOrderDetailView', () => {
  it('maps active dropship workflow statuses to V2 views', () => {
    expect(resolveDropshipOrderDetailView('confirmed')).toBe('confirmed');
    expect(resolveDropshipOrderDetailView('processing')).toBe('processing');
    expect(resolveDropshipOrderDetailView('ready_for_pickup')).toBe('ready');
    expect(resolveDropshipOrderDetailView('shipped')).toBe('ready');
    expect(resolveDropshipOrderDetailView('delivered')).toBe('ready');
  });

  it('routes cancelled, packed, and submitted dropship orders to staff detail', () => {
    expect(resolveDropshipOrderDetailView('cancelled')).toBe('staff');
    expect(resolveDropshipOrderDetailView('packed')).toBe('staff');
    expect(resolveDropshipOrderDetailView('submitted')).toBe('staff');
    expect(resolveDropshipOrderDetailView('returned')).toBe('staff');
    expect(resolveDropshipOrderDetailView('resell_discount_requested')).toBe('staff');
  });

  it('returns null when status is not loaded yet', () => {
    expect(resolveDropshipOrderDetailView(null)).toBeNull();
    expect(resolveDropshipOrderDetailView(undefined)).toBeNull();
  });
});

describe('resolveDropshipOrderDetailRouteName', () => {
  it('returns a route for staff-view statuses (same host, different child)', () => {
    expect(resolveDropshipOrderDetailRouteName('cancelled')).toBe(DROPSHIP_ORDER_DETAIL_ROUTE);
    expect(resolveDropshipOrderDetailRouteName('confirmed')).toBe(DROPSHIP_ORDER_DETAIL_ROUTE);
  });
});