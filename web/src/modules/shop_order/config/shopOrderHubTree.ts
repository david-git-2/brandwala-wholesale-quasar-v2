import type { ModuleKey } from 'src/modules/workspace/submodules/navigation/modulePermissions';

export type ShopHubCardLinkDef = {
  key: string;
  labelKey: string;
  captionKey: string;
  icon: string;
  routeName: string;
  routeQuery?: Record<string, string>;
  moduleKey: ModuleKey;
  weight?: number;
};

export const SHOP_ORDER_MORE_LINKS: ShopHubCardLinkDef[] = [
  {
    key: 'categories',
    labelKey: 'navigation.categories',
    captionKey: 'shop_admin.shop_hub_categories_caption',
    icon: 'ph ph-squares-four',
    routeName: 'app-shop-categories-page',
    moduleKey: 'shop_category',
    weight: 10,
  },
  {
    key: 'pickup_locations',
    labelKey: 'shop_admin.shipping_pickup_locations',
    captionKey: 'shop_admin.shipping_pickup_locations_caption',
    icon: 'ph ph-map-pin',
    routeName: 'app-shop-dropship-pickup-locations-page',
    moduleKey: 'shop_shipping',
    weight: 35,
  },
];

export function filterMoreHubLinks(
  links: ShopHubCardLinkDef[],
  canView: (moduleKey: ModuleKey) => boolean,
): ShopHubCardLinkDef[] {
  return links
    .filter((link) => canView(link.moduleKey))
    .sort((a, b) => (a.weight ?? 99) - (b.weight ?? 99));
}
