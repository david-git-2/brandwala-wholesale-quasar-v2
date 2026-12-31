import { describe, expect, it } from 'vitest';

import {
  BILLS_PAYS_HUB_MODULE_KEYS,
  buildBillsPaysHubNavLinks,
  buildSettingsNavLink,
  buildShopProcurementHubNavLinks,
  filterSettingsHubItems,
  getBillsPaysFamilyModuleKeys,
  getProcurementFamilyModuleKeys,
  getProcurementMoreModuleKeys,
  getReferenceFamilyModuleKeys,
  getShopOrderFamilyModuleKeys,
  getShopOrderMoreModuleKeys,
  mergeNavLinksByWeight,
  REFERENCE_HUB_MODULE_KEYS,
  SETTINGS_NAV_LINK,
  type WeightedWorkspaceLink,
} from '../hubNavConfig';
import type { ModuleKey } from '../moduleRegistry';

const allow = (...keys: ModuleKey[]) => {
  const set = new Set<ModuleKey>(keys);
  return (key: ModuleKey) => set.has(key);
};

describe('hubNavConfig', () => {
  describe('buildShopProcurementHubNavLinks', () => {
    it('returns empty array when no shop or procurement modules are viewable', () => {
      expect(buildShopProcurementHubNavLinks(allow(), null)).toEqual([]);
    });

    it('builds Shop & Order group with primary links, activeMatchTo, and More link', () => {
      const groups = buildShopProcurementHubNavLinks(
        allow('shop_order_mgmt', 'shop_config', 'product_based_costing', 'shop_shipping'),
        null,
      );

      expect(groups).toHaveLength(1);
      const shopGroup = groups[0]!;
      expect(shopGroup.title).toBe('Shop & Order');
      expect(shopGroup.navGroup).toBe(true);
      expect(shopGroup.navWeight).toBe(20);

      const children = shopGroup.children ?? [];
      expect(children.map((c) => c.title)).toEqual([
        'Orders',
        'Dropship Management',
        'Shops',
        'Product Based Costing',
        'More',
      ]);

      const shopsLink = children.find((c) => c.title === 'Shops');
      expect(shopsLink?.to).toBe('/app/shop/shops/list');
      expect(shopsLink?.activeMatchTo).toBe('/app/shop/shops');

      const moreLink = children.find((c) => c.title === 'More');
      expect(moreLink?.to).toBe('/app/shop');
    });

    it('omits Shop More link when only primary modules are viewable', () => {
      const groups = buildShopProcurementHubNavLinks(allow('shop_config'), null);
      const children = groups[0]?.children ?? [];
      expect(children.map((c) => c.title)).toEqual(['Shops']);
    });

    it('renders Shop group with only More link when only secondary shop modules are viewable', () => {
      for (const secondaryKey of getShopOrderMoreModuleKeys()) {
        const groups = buildShopProcurementHubNavLinks(allow(secondaryKey), null);
        expect(groups).toHaveLength(1);
        expect(groups[0]?.children?.map((c) => c.title)).toEqual(['More']);
      }
    });

    it('builds Procurement & Stock group with Shipments activeMatchTo and More link', () => {
      const groups = buildShopProcurementHubNavLinks(
        allow('procurement_demand', 'global_shipment', 'global_stock'),
        null,
      );

      expect(groups).toHaveLength(1);
      const procGroup = groups[0]!;
      expect(procGroup.title).toBe('Procurement & Stock');
      expect(procGroup.navWeight).toBe(30);

      const children = procGroup.children ?? [];
      expect(children.map((c) => c.title)).toEqual(['Demand', 'Shipments', 'Warehouse', 'More']);

      const shipmentsLink = children.find((c) => c.title === 'Shipments');
      expect(shipmentsLink?.to).toBe('/app/procurement/shipment/list');
      expect(shipmentsLink?.activeMatchTo).toBe('/app/procurement/shipment');
    });

    it('omits Procurement More link when only demand and global_stock are viewable', () => {
      const groups = buildShopProcurementHubNavLinks(
        allow('procurement_demand', 'global_stock'),
        null,
      );
      expect(groups[0]?.children?.map((c) => c.title)).toEqual(['Demand', 'Warehouse']);
    });

    it('shows Procurement More link for every secondary procurement key', () => {
      for (const secondaryKey of getProcurementMoreModuleKeys()) {
        const groups = buildShopProcurementHubNavLinks(allow(secondaryKey), null);
        expect(groups).toHaveLength(1);
        expect(groups[0]?.children?.some((c) => c.title === 'More')).toBe(true);
      }
    });
  });

  describe('buildBillsPaysHubNavLinks', () => {
    it('returns empty when neither global_invoice nor payments is viewable', () => {
      expect(buildBillsPaysHubNavLinks(allow('cashbook'), null)).toEqual([]);
    });

    it('builds Bills & pays group for viewable primary keys', () => {
      const groups = buildBillsPaysHubNavLinks(allow('global_invoice', 'payments'), null);
      expect(groups).toHaveLength(1);
      expect(groups[0]?.title).toBe('Bills & pays');
      expect(groups[0]?.navWeight).toBe(45);
      expect(groups[0]?.children?.map((c) => c.to)).toEqual(['/app/bills', '/app/collections']);
    });
  });

  describe('filterSettingsHubItems & buildSettingsNavLink', () => {
    it('returns admin-only items for admin role or isAdmin flag', () => {
      const adminItems = filterSettingsHubItems({
        role: 'admin',
        isAdmin: false,
        canView: allow(),
      });
      expect(adminItems.map((i) => i.key)).toEqual(['module-features', 'access-control']);

      const flagItems = filterSettingsHubItems({
        role: 'staff',
        isAdmin: true,
        canView: allow(),
      });
      expect(flagItems.map((i) => i.key)).toEqual(['module-features', 'access-control']);
    });

    it('returns reference item for non-admin with any reference module grant', () => {
      for (const refKey of REFERENCE_HUB_MODULE_KEYS) {
        const items = filterSettingsHubItems({
          role: 'staff',
          isAdmin: false,
          canView: allow(refKey),
        });
        expect(items.map((i) => i.key)).toEqual(['reference']);
      }
    });

    it('returns null from buildSettingsNavLink when no settings items are accessible', () => {
      const link = buildSettingsNavLink(
        { role: 'staff', isAdmin: false, canView: allow() },
        null,
      );
      expect(link).toBeNull();
    });

    it('returns Settings nav link when at least one settings item is accessible', () => {
      const link = buildSettingsNavLink(
        { role: 'admin', isAdmin: true, canView: allow('global_reference_currency') },
        null,
      );
      expect(link).toEqual({
        navWeight: SETTINGS_NAV_LINK.navWeight,
        title: 'Settings',
        caption: SETTINGS_NAV_LINK.caption,
        icon: SETTINGS_NAV_LINK.icon,
        to: '/app/settings',
      });
    });
  });

  describe('family module key helpers', () => {
    it('includes parent and children for shop_order, procurement_stock, global_reference, and bills/pays', () => {
      const shopFamily = getShopOrderFamilyModuleKeys();
      expect(shopFamily).toContain('shop_order');
      expect(shopFamily).toContain('shop_config');
      expect(shopFamily).toContain('product_based_costing');

      const procFamily = getProcurementFamilyModuleKeys();
      expect(procFamily).toContain('procurement_stock');
      expect(procFamily).toContain('global_shipment');
      expect(procFamily).toContain('inventory');

      const refFamily = getReferenceFamilyModuleKeys();
      expect(refFamily).toContain('global_reference');

      expect(getBillsPaysFamilyModuleKeys()).toEqual([...BILLS_PAYS_HUB_MODULE_KEYS]);
    });
  });

  describe('mergeNavLinksByWeight', () => {
    it('sorts by navWeight ascending, tie-breaks alphabetically, and strips navWeight', () => {
      const groupA: WeightedWorkspaceLink[] = [
        { navWeight: 30, title: 'Zeta', caption: '', icon: '', to: '/z' },
        { navWeight: 10, title: 'beta', caption: '', icon: '', to: '/b' },
      ];
      const groupB: WeightedWorkspaceLink[] = [
        { navWeight: 10, title: 'Alpha', caption: '', icon: '', to: '/a' },
      ];

      const merged = mergeNavLinksByWeight(groupA, groupB);
      expect(merged.map((l) => l.title)).toEqual(['Alpha', 'beta', 'Zeta']);
      for (const link of merged) {
        expect('navWeight' in link).toBe(false);
      }
    });
  });
});
