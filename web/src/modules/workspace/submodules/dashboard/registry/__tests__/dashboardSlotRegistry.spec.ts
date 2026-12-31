import { describe, expect, it, vi } from 'vitest';
import type { DashboardSlot } from '../../types/dashboardSlot';

const mockSlots = vi.hoisted(() => {
  const makeSlot = (overrides: Partial<DashboardSlot>): DashboardSlot => ({
    id: 'slot.default',
    scopes: ['app'],
    moduleKey: 'global_stock',
    parentGroupKey: 'global_stock',
    kind: 'section',
    title: 'Default Slot',
    icon: 'ph ph-cube',
    order: 10,
    ...overrides,
  });

  return {
    procurement: [
      makeSlot({
        id: 'procurement.overview',
        moduleKey: 'global_stock',
        parentGroupKey: 'global_stock',
        order: 2,
        primary: true,
        primaryOrder: 2,
      }),
      makeSlot({
        id: 'procurement.actions',
        moduleKey: 'global_stock',
        action: 'create',
        parentGroupKey: 'global_stock',
        kind: 'action',
        order: 1,
        primary: true,
        primaryOrder: 1,
        workspaceKinds: ['parent'],
      }),
    ],
    shopOrder: [
      makeSlot({
        id: 'shop_order.desk',
        moduleKey: 'shop_order',
        parentGroupKey: 'shop_order',
        order: 1,
        workspaceKinds: ['child'],
      }),
    ],
    investor: [
      makeSlot({
        id: 'investor.capital',
        moduleKey: 'investor_capital',
        parentGroupKey: 'investor_capital',
        order: 1,
        primary: true,
      }),
    ],
    thrift: [
      makeSlot({
        id: 'thrift.summary',
        moduleKey: 'thrift',
        parentGroupKey: 'thrift',
        order: 1,
      }),
    ],
  };
});

vi.mock('src/modules/procurement_stock/dashboard/procurementDashboardSlots', () => ({
  PROCUREMENT_DASHBOARD_SLOTS: mockSlots.procurement,
}));

vi.mock('src/modules/shop_order/dashboard/shopOrderDashboardSlots', () => ({
  SHOP_ORDER_DASHBOARD_SLOTS: mockSlots.shopOrder,
}));

vi.mock('src/modules/people/submodules/investor_capital/dashboard/investorCapitalDashboardSlots', () => ({
  INVESTOR_CAPITAL_DASHBOARD_SLOTS: mockSlots.investor,
}));

vi.mock('src/modules/thrift/dashboard/thriftDashboardSlots', () => ({
  THRIFT_DASHBOARD_SLOTS: mockSlots.thrift,
}));

vi.mock('src/modules/workspace/submodules/navigation/moduleRegistry', () => ({
  getModuleDefinition: (key: string) => {
    const defs: Record<string, { name: string; navIcon: string }> = {
      global_stock: { name: 'Global Stock', navIcon: 'ph ph-package' },
      shop_order: { name: 'Shop Orders', navIcon: 'ph ph-shopping-bag' },
      investor_capital: { name: 'Investor Capital', navIcon: 'ph ph-bank' },
    };
    return defs[key];
  },
}));

import { DASHBOARD_SLOT_REGISTRY, resolveDashboardSlots } from '../dashboardSlotRegistry';

describe('dashboardSlotRegistry', () => {
  it('combines all module slots into DASHBOARD_SLOT_REGISTRY', () => {
    expect(DASHBOARD_SLOT_REGISTRY).toHaveLength(5);
  });

  it('returns empty primaries and groups for non-app scopes', () => {
    const hasAccess = vi.fn(() => true);

    expect(resolveDashboardSlots({ scope: null, hasAccess })).toEqual({
      primaries: [],
      groups: [],
    });
    expect(resolveDashboardSlots({ scope: 'platform', hasAccess })).toEqual({
      primaries: [],
      groups: [],
    });
    expect(resolveDashboardSlots({ scope: 'shop', hasAccess })).toEqual({
      primaries: [],
      groups: [],
    });
    expect(hasAccess).not.toHaveBeenCalled();
  });

  it('filters by workspaceKind and excludes workspace-scoped slots when workspaceKind is null', () => {
    const allowAll = () => true;

    const parentResult = resolveDashboardSlots({
      scope: 'app',
      workspaceKind: 'parent',
      hasAccess: allowAll,
    });
    const parentIds = parentResult.groups.flatMap((g) => g.slots.map((s) => s.id));
    expect(parentIds).toContain('procurement.actions');
    expect(parentIds).not.toContain('shop_order.desk');

    const childResult = resolveDashboardSlots({
      scope: 'app',
      workspaceKind: 'child',
      hasAccess: allowAll,
    });
    const childIds = childResult.groups.flatMap((g) => g.slots.map((s) => s.id));
    expect(childIds).toContain('shop_order.desk');
    expect(childIds).not.toContain('procurement.actions');

    const nullKindResult = resolveDashboardSlots({
      scope: 'app',
      workspaceKind: null,
      hasAccess: allowAll,
    });
    const nullKindIds = nullKindResult.groups.flatMap((g) => g.slots.map((s) => s.id));
    expect(nullKindIds).toEqual(['procurement.overview', 'investor.capital', 'thrift.summary']);
  });

  it('checks permissions using slot.action defaulting to view', () => {
    const hasAccess = vi.fn((moduleKey: string, action: string) => {
      if (moduleKey === 'global_stock' && action === 'create') return false;
      return true;
    });

    const result = resolveDashboardSlots({
      scope: 'app',
      workspaceKind: 'parent',
      hasAccess,
    });

    expect(hasAccess).toHaveBeenCalledWith('global_stock', 'view');
    expect(hasAccess).toHaveBeenCalledWith('global_stock', 'create');
    expect(result.primaries.map((s) => s.id)).toEqual([
      'procurement.overview',
      'investor.capital',
    ]);
  });

  it('sorts primaries by primaryOrder (defaulting to 99) and groups by weight then title', () => {
    const result = resolveDashboardSlots({
      scope: 'app',
      workspaceKind: 'parent',
      hasAccess: () => true,
    });

    expect(result.primaries.map((s) => s.id)).toEqual([
      'procurement.actions',
      'procurement.overview',
      'investor.capital',
    ]);

    expect(result.groups.map((g) => g.parentGroupKey)).toEqual([
      'global_stock',
      'investor_capital',
      'thrift',
    ]);

    // Slots inside global_stock sorted by order ascending
    expect(result.groups[0]?.slots.map((s) => s.id)).toEqual([
      'procurement.actions',
      'procurement.overview',
    ]);

    // Unknown module definition falls back to key and default icon
    const thriftGroup = result.groups.find((g) => g.parentGroupKey === 'thrift');
    expect(thriftGroup?.title).toBe('thrift');
    expect(thriftGroup?.icon).toBe('ph ph-squares-four');
    expect(thriftGroup?.weight).toBe(50);
  });

  it('breaks weight ties alphabetically by group title', () => {
    const result = resolveDashboardSlots({
      scope: 'app',
      workspaceKind: 'child',
      hasAccess: () => true,
    });

    // Both global_stock and shop_order have weight 1; "Global Stock" < "Shop Orders"
    expect(result.groups.slice(0, 2).map((g) => g.parentGroupKey)).toEqual([
      'global_stock',
      'shop_order',
    ]);
  });
});
