import { describe, expect, it } from 'vitest';

import { buildLoginLinkRows } from '../loginLinkRows';

const ORIGIN = 'https://app.example.com';
const SLUG = 'acme';

describe('buildLoginLinkRows', () => {
  it('includes app staff URL first', () => {
    const rows = buildLoginLinkRows({
      origin: ORIGIN,
      tenantSlug: SLUG,
      shops: [],
      showInvestor: false,
    });
    expect(rows).toHaveLength(1);
    expect(rows[0]?.url).toBe('https://app.example.com/acme/app/login');
  });

  it('uses correct shop path per shop_type', () => {
    const rows = buildLoginLinkRows({
      origin: ORIGIN,
      tenantSlug: SLUG,
      shops: [
        { name: 'Catalog A', shop_type: 'vendor_catalog' },
        { name: 'Stock B', shop_type: 'fixed_price' },
        { name: 'Drop C', shop_type: 'dropship' },
      ],
      showInvestor: false,
    });
    const urls = rows.map((r) => r.url);
    expect(urls).toContain('https://app.example.com/shop/acme/catalog/login');
    expect(urls).toContain('https://app.example.com/shop/acme/stock/login');
    expect(urls).toContain('https://app.example.com/shop/acme/dropship/login');
  });

  it('omits investor row when showInvestor is false', () => {
    const rows = buildLoginLinkRows({
      origin: ORIGIN,
      tenantSlug: SLUG,
      shops: [],
      showInvestor: false,
    });
    expect(rows.some((r) => r.id === 'investor')).toBe(false);
  });

  it('adds investor row when showInvestor is true', () => {
    const rows = buildLoginLinkRows({
      origin: ORIGIN,
      tenantSlug: SLUG,
      shops: [],
      showInvestor: true,
    });
    const investor = rows.find((r) => r.id === 'investor');
    expect(investor?.url).toBe('https://app.example.com/acme/investor/login');
  });

  it('returns empty when slug is blank', () => {
    expect(
      buildLoginLinkRows({
        origin: ORIGIN,
        tenantSlug: '   ',
        shops: [],
        showInvestor: true,
      }),
    ).toEqual([]);
  });
});