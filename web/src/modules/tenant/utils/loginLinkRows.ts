import type { ShopType } from 'src/modules/shop_order/types';
import { shopTypeToPathSegment } from 'src/modules/shop_order/utils/shopRouteTypes';

export type LoginLinkRow = {
  id: string;
  label: string;
  caption: string;
  url: string;
};

export type LoginLinkShopInput = {
  name: string;
  shop_type: ShopType;
};

const SHOP_TYPE_CAPTION: Record<ShopType, string> = {
  vendor_catalog: 'Catalog shop',
  fixed_price: 'Stock shop',
  dropship: 'Dropship shop',
};

function joinOrigin(origin: string, path: string): string {
  const base = origin.replace(/\/$/, '');
  const normalized = path.startsWith('/') ? path : `/${path}`;
  return `${base}${normalized}`;
}

export function buildLoginLinkRows(params: {
  origin: string;
  tenantSlug: string;
  shops: readonly LoginLinkShopInput[];
  showInvestor: boolean;
}): LoginLinkRow[] {
  const slug = params.tenantSlug.trim();
  if (!slug) {
    return [];
  }

  const rows: LoginLinkRow[] = [
    {
      id: 'app',
      label: 'App staff',
      caption: 'Internal workspace login',
      url: joinOrigin(params.origin, `/${slug}/app/login`),
    },
  ];

  for (const shop of params.shops) {
    const typePath = shopTypeToPathSegment(shop.shop_type) ?? 'catalog';
    rows.push({
      id: `shop-${typePath}-${shop.name}`,
      label: shop.name,
      caption: SHOP_TYPE_CAPTION[shop.shop_type] ?? typePath,
      url: joinOrigin(params.origin, `/shop/${slug}/${typePath}/login`),
    });
  }

  if (params.showInvestor) {
    rows.push({
      id: 'investor',
      label: 'Investor portal',
      caption: 'Read-only investor login',
      url: joinOrigin(params.origin, `/${slug}/investor/login`),
    });
  }

  return rows;
}