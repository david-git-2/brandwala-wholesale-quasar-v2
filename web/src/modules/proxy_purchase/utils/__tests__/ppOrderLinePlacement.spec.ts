import { describe, expect, it } from 'vitest';
import {
  PP_ORDER_LINE_STAFF_PLACEMENT_STATUSES,
  PP_SUPPLIER_FILTER_PLACEMENT_STATUSES,
  canSupplierChangePlacement,
  canSupplierEditPlacedQty,
  derivePpLineStatusFromPlacement,
  normalizePpOrderLinePlacementStatus,
  ppPlacementImpliesAddedToCart,
  ppStaffPlacementIsDerived,
  ppSupplierPlacementSelectOptions,
} from '../ppOrderLinePlacement';

describe('ppOrderLinePlacement', () => {
  it('normalizes valid placement statuses and falls back to none for unknown values', () => {
    expect(normalizePpOrderLinePlacementStatus('order_placed')).toBe('order_placed');
    expect(normalizePpOrderLinePlacementStatus('unknown_status')).toBe('none');
    expect(normalizePpOrderLinePlacementStatus(null)).toBe('none');
    expect(normalizePpOrderLinePlacementStatus(123)).toBe('none');
  });

  it('derives line status from placement status consistently with SQL', () => {
    expect(derivePpLineStatusFromPlacement('draft')).toBe('draft');
    expect(derivePpLineStatusFromPlacement('none')).toBe('requested');
    expect(derivePpLineStatusFromPlacement('requested')).toBe('requested');
    expect(derivePpLineStatusFromPlacement('added_to_cart')).toBe('processing');
    expect(derivePpLineStatusFromPlacement('order_placed')).toBe('processing');
    expect(derivePpLineStatusFromPlacement('cargo_warehouse')).toBe('processing');
    expect(derivePpLineStatusFromPlacement('in_flight')).toBe('processing');
    expect(derivePpLineStatusFromPlacement('local_warehouse')).toBe('processing');
    expect(derivePpLineStatusFromPlacement('lost')).toBe('processing');
    expect(derivePpLineStatusFromPlacement('delivered')).toBe('done');
    expect(derivePpLineStatusFromPlacement('cancelled')).toBe('cancelled');
  });

  it('identifies staff-derived transit statuses and cart implication', () => {
    expect(ppStaffPlacementIsDerived('in_flight')).toBe(true);
    expect(ppStaffPlacementIsDerived('local_warehouse')).toBe(true);
    expect(ppStaffPlacementIsDerived('added_to_cart')).toBe(false);
    expect(ppStaffPlacementIsDerived('order_placed')).toBe(false);

    expect(ppPlacementImpliesAddedToCart('requested')).toBe(false);
    expect(ppPlacementImpliesAddedToCart('cancelled')).toBe(false);
    expect(ppPlacementImpliesAddedToCart('added_to_cart')).toBe(true);
    expect(ppPlacementImpliesAddedToCart('order_placed')).toBe(true);
  });

  it('restricts supplier placement edits and excludes hidden statuses from supplier filter', () => {
    expect(canSupplierChangePlacement('added_to_cart')).toBe(true);
    expect(canSupplierChangePlacement('order_placed')).toBe(false);

    expect(canSupplierEditPlacedQty('added_to_cart')).toBe(true);
    expect(canSupplierEditPlacedQty('order_placed')).toBe(true);
    expect(canSupplierEditPlacedQty('in_flight')).toBe(false);

    expect(ppSupplierPlacementSelectOptions('added_to_cart').map((o) => o.value)).toEqual([
      'added_to_cart',
      'order_placed',
    ]);
    expect(ppSupplierPlacementSelectOptions('order_placed').map((o) => o.value)).toEqual([
      'order_placed',
    ]);

    expect(PP_SUPPLIER_FILTER_PLACEMENT_STATUSES).not.toContain('draft');
    expect(PP_SUPPLIER_FILTER_PLACEMENT_STATUSES).not.toContain('processing');
    expect(PP_SUPPLIER_FILTER_PLACEMENT_STATUSES).not.toContain('cancelled');

    expect(PP_ORDER_LINE_STAFF_PLACEMENT_STATUSES[0]).not.toBe('none');
    expect(PP_ORDER_LINE_STAFF_PLACEMENT_STATUSES.at(-1)).toBe('cancelled');
  });
});
