import type {
  ProductBasedCostingFileCreateInput,
  ProductBasedCostingItemCreateInput,
} from 'src/modules/shop_order/submodules/product_based_costing/types';
import {
  PBC_FALLBACK_BUY_CURRENCY_CODE,
  PBC_FALLBACK_SELL_CURRENCY_CODE,
} from 'src/modules/shop_order/submodules/product_based_costing/utils/pbcFileCurrencies';
import type { ShopOrder, ShopOrderItem } from '../types';
import {
  getFinalOfferUnitAmount,
  getPackageWeightGm,
  getProductWeightGm,
  type CatalogRatesParams,
} from './catalogPricingUtils';
import { resolveCatalogPurchaseCurrencySymbol, resolveCatalogSellCurrencySymbol } from './resolveCatalogOrderCurrency';

const SYMBOL_TO_CODE: Record<string, string> = {
  '£': 'GBP',
  '৳': 'BDT',
  $: 'USD',
  '€': 'EUR',
};

function currencyCodeFromSymbol(symbol: string | null | undefined, fallback: string): string {
  const trimmed = symbol?.trim();
  if (!trimmed) return fallback;
  const mapped = SYMBOL_TO_CODE[trimmed];
  if (mapped) return mapped;
  if (/^[A-Za-z]{3}$/.test(trimmed)) return trimmed.toUpperCase();
  return fallback;
}

function ratesFromOrder(order: ShopOrder): CatalogRatesParams {
  return {
    conversion_rate: order.conversion_rate ?? 140,
    cargo_rate: order.cargo_rate ?? 0,
    first_offer_rate: order.first_offer_rate ?? order.profit_rate,
    final_offer_rate: order.final_offer_rate,
    profit_rate: order.profit_rate,
    profit_basis: order.profit_basis,
  };
}

function pbcFileNameFromOrder(order: ShopOrder): string {
  const base = (order.order_no || order.name || '').trim();
  if (!base) return `Order #${order.id} Copy`;
  return `${base} Copy`;
}

function mapLineToPbcCreateItem(
  item: ShopOrderItem,
  order: ShopOrder,
  rates: CatalogRatesParams,
): ProductBasedCostingItemCreateInput {
  const packageKg = order.package_weight_kg;
  const purchasePrice = Number(item.cost_price_amount ?? item.unit_list_price_amount ?? 0);
  const offerPrice = getFinalOfferUnitAmount(item, rates, packageKg);

  return {
    product_id: item.product_id ?? null,
    name: item.name ?? null,
    image_url: item.image_url ?? null,
    note: item.note ?? null,
    quantity: 1,
    barcode: item.barcode ?? null,
    product_code: item.sku ?? null,
    brand: item.brand ?? null,
    vendor_code: null,
    market_code: null,
    web_link: null,
    price_gbp: purchasePrice,
    product_weight: getProductWeightGm(item),
    package_weight: getPackageWeightGm(item, packageKg),
    offer_price: offerPrice,
    input_type: item.product_id ? 'product_list' : 'manual',
    assigned_shipment_id: null,
  };
}

export type CatalogOrderToPbcCreatePayload = {
  file: Omit<ProductBasedCostingFileCreateInput, 'tenant_id'>;
  items: ProductBasedCostingItemCreateInput[];
};

export function mapCatalogOrderToPbcCreate(
  order: ShopOrder,
  items: ShopOrderItem[],
): CatalogOrderToPbcCreatePayload {
  const buyCode = currencyCodeFromSymbol(
    resolveCatalogPurchaseCurrencySymbol(order, items),
    PBC_FALLBACK_BUY_CURRENCY_CODE,
  );
  const sellCode = currencyCodeFromSymbol(
    resolveCatalogSellCurrencySymbol(order),
    PBC_FALLBACK_SELL_CURRENCY_CODE,
  );

  const rates = ratesFromOrder(order);
  const lineItems = items.map((item) => mapLineToPbcCreateItem(item, order, rates));

  const file: Omit<ProductBasedCostingFileCreateInput, 'tenant_id'> = {
    name: pbcFileNameFromOrder(order),
    order_for: order.customer_group_name?.trim() || order.name?.trim() || null,
    customer_group_id: order.customer_group_id ?? null,
    note: null,
    vendor_code: order.shop_vendor_code?.trim() || null,
    market_code: null,
    cargo_rate_kg_gbp: order.cargo_rate ?? null,
    profit_rate: order.profit_rate ?? null,
    vat_rate: null,
    offer_pricing_mode: 'landed_cost_plus',
    conversion_rate: order.conversion_rate ?? null,
    status: 'pending',
    buy_currency_id: order.shop_buy_currency_id ?? 0,
    sell_currency_id: order.shop_sell_currency_id ?? 0,
    buy_currency_code: buyCode,
    sell_currency_code: sellCode,
  };

  return { file, items: lineItems };
}