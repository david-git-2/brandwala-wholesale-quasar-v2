import { describe, expect, it } from 'vitest';

import {
  buildModuleRoutePath,
  getModuleDefinition,
  getModuleNavFamily,
  getModuleRoutesForScope,
  GLOBAL_MODULE_KEYS,
  isGlobalModuleKey,
  MODULE_REGISTRY,
  MODULE_REGISTRY_BY_KEY,
  MODULE_REGISTRY_KEYS,
  TENANT_STOCK_MODULE_KEY,
} from '../moduleRegistry';

describe('moduleRegistry', () => {
  it('registers unique module keys and maps every entry in MODULE_REGISTRY_BY_KEY', () => {
    const uniqueKeys = new Set(MODULE_REGISTRY_KEYS);
    expect(uniqueKeys.size).toBe(MODULE_REGISTRY.length);

    for (const def of MODULE_REGISTRY) {
      expect(MODULE_REGISTRY_BY_KEY[def.key]).toBe(def);
      expect(getModuleDefinition(def.key)).toBe(def);
    }
  });

  it('has valid parentModuleKey references for all submodules', () => {
    for (const def of MODULE_REGISTRY) {
      if (def.parentModuleKey) {
        expect(MODULE_REGISTRY_BY_KEY[def.parentModuleKey]).toBeDefined();
      }
    }
  });

  it('identifies global module keys accurately', () => {
    for (const key of GLOBAL_MODULE_KEYS) {
      expect(isGlobalModuleKey(key)).toBe(true);
    }
    expect(isGlobalModuleKey('inventory')).toBe(false);
    expect(isGlobalModuleKey('products')).toBe(false);
    expect(isGlobalModuleKey('shop_order')).toBe(false);
    expect(TENANT_STOCK_MODULE_KEY).toBe('inventory');
  });

  it('resolves module nav families (global modules stay standalone)', () => {
    for (const key of GLOBAL_MODULE_KEYS) {
      expect(getModuleNavFamily(key)).toBe('standalone');
    }
    expect(getModuleNavFamily('products')).toBe('products');
    expect(getModuleNavFamily('koba_retail')).toBe('koba_retail');
    expect(getModuleNavFamily('cashbook')).toBe('standalone');
  });

  describe('buildModuleRoutePath', () => {
    it('builds app scope paths regardless of tenantSlug', () => {
      expect(
        buildModuleRoutePath({ scope: 'app', routeSegment: 'bills', tenantSlug: 'acme' }),
      ).toBe('/app/bills');
      expect(buildModuleRoutePath({ scope: 'app', routeSegment: 'products' })).toBe(
        '/app/products',
      );
    });

    it('builds shop scope paths with and without tenantSlug', () => {
      expect(
        buildModuleRoutePath({ scope: 'shop', routeSegment: 'orders', tenantSlug: 'acme' }),
      ).toBe('/shop/acme/catalog/orders');
      expect(
        buildModuleRoutePath({ scope: 'shop', routeSegment: 'orders', tenantSlug: null }),
      ).toBe('/shop/catalog/orders');
      expect(
        buildModuleRoutePath({ scope: 'shop', routeSegment: 'browse', tenantSlug: '' }),
      ).toBe('/shop/catalog/browse');
    });
  });

  describe('getModuleRoutesForScope', () => {
    it('returns only app routes for app scope, sorted alphabetically by title', () => {
      const appRoutes = getModuleRoutesForScope('app');
      expect(appRoutes.length).toBeGreaterThan(0);
      expect(appRoutes.every((r) => r.scope === 'app')).toBe(true);
      expect(appRoutes.every((r) => r.to.startsWith('/app/'))).toBe(true);

      const nonDashboardTitles = appRoutes
        .filter((r) => r.title.trim().toLowerCase() !== 'dashboard')
        .map((r) => r.title);
      const sorted = [...nonDashboardTitles].sort((a, b) =>
        a.localeCompare(b, undefined, { sensitivity: 'base' }),
      );
      expect(nonDashboardTitles).toEqual(sorted);
    });

    it('returns only shop routes for shop scope with tenantSlug interpolated', () => {
      const shopRoutes = getModuleRoutesForScope('shop', { tenantSlug: 'brand-a' });
      expect(shopRoutes.length).toBeGreaterThan(0);
      expect(shopRoutes.every((r) => r.scope === 'shop')).toBe(true);
      expect(shopRoutes.every((r) => r.to.startsWith('/shop/brand-a/catalog/'))).toBe(true);
      expect(shopRoutes.some((r) => r.moduleKey === 'shop_storefront' && r.to === '/shop/brand-a/catalog/browse')).toBe(true);
    });
  });
});
