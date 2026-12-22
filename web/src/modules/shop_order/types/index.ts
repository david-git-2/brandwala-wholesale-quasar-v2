// =========================================================
// shop_order domain types
// =========================================================

import type { CatalogRefreshLogRow } from '../utils/catalogRefreshByVendor';

export type ShopType = 'vendor_catalog' | 'fixed_price' | 'dropship';
export type ShopOrderMode = 'procurement_intent' | 'checkout_fixed' | 'checkout_wholesale';
export type ShopStorefrontListingStatus = 'active' | 'inactive';

/** Stock grade tag snapshot for admin storefront preview. */
export interface ShopCatalogStockGrade {
  slug: string;
  label: string;
  color?: string | null;
}

/** Nested price object from browse/detail catalog RPCs. */
export interface ShopCatalogPrice {
  amount: number | null;
  currency_id: number | null;
  code: string | null;
  symbol: string | null;
}

/** Row from `browse_shop_catalog_for_customer` RPC. */
export interface ShopCatalogItem {
  product_id: number;
  product_name: string;
  product_image_url: string | null;
  product_barcode: string | null;
  product_code: string | null;
  product_brand: string | null;
  product_category: string | null;
  vendor_code: string | null;
  is_available: boolean;
  unit_price: ShopCatalogPrice | null;
  /** Flat list price from products table (vendor_catalog browse/detail). */
  unit_price_amount?: number | string | null;
  unit_price_currency_id?: number | null;
  unit_price_currency_code?: string | null;
  unit_price_currency_symbol?: string | null;
  sell_price: ShopCatalogPrice | null;
  resell_minimum_price: ShopCatalogPrice | null;
  available_units: number | null;
  /** Real stock ATP (admin storefront preview). */
  real_available_units?: number | null;
  /** Listing display qty override; null falls back to real available. */
  display_quantity_override?: number | null;
  /** Admin storefront preview: average landed unit cost. */
  avg_cost?: ShopCatalogPrice | null;
  /** Admin storefront preview: listing on/off shop status. */
  listing_status?: ShopStorefrontListingStatus | null;
  /** Warehouse stock grade (fixed_price / dropship customer catalog). */
  stock_grade?: ShopCatalogStockGrade | null;
  /** shop_product_listings.id — preferred add-to-cart key for stock-backed shops. */
  listing_id?: number | null;
  global_stock_allocation_id: number | null;
  global_stock_id: number | null;
  minimum_order_quantity: number | null;
}

/** Admin catalog storefront preview card (vendor_catalog shop settings tab). */
export interface ShopCatalogStorefrontProduct {
  product_id: number;
  product_name: string;
  product_image_url: string | null;
  product_brand: string | null;
  product_barcode: string | null;
  vendor_code: string | null;
  country_of_origin: string | null;
  batch_code_manufacture_date: string | null;
  expire_date: string | null;
  available_units: number | null;
  languages: string | null;
  units_per_case?: number | null;
  pallet_qty?: number | null;
  case_size?: string | null;
  case_price_amount?: number | string | null;
  unit_price_amount: number | string | null;
  unit_price_currency_id: number | null;
  unit_price_currency_code?: string | null;
  unit_price_currency_symbol?: string | null;
}

/** Row from `list_shop_storefront_listings_for_admin` RPC (admin Storefront tab). */
export interface ShopStorefrontAdminListing extends ShopCatalogItem {
  listing_id: number;
  show_quantity?: boolean | null;
  sell_price_amount?: number;
  sell_price_currency_id?: number;
  minimum_sell_price_amount?: number | null;
  minimum_sell_price_currency_id?: number | null;
}

export type ShopStorefrontAdminListingsCursor = {
  name: string;
  grade: string;
  listing_id: number;
};

export interface ShopStorefrontAdminListingsResult {
  data: ShopStorefrontAdminListing[];
  meta: {
    has_more: boolean;
    page_size: number;
    next_cursor: ShopStorefrontAdminListingsCursor | null;
    shop?: Pick<
      Shop,
      | 'id'
      | 'name'
      | 'slug'
      | 'shop_type'
      | 'sell_currency_id'
      | 'buy_currency_id'
      | 'pricing_method'
      | 'markup_percentage'
      | 'quantity_display_mode'
    > | null;
  };
}

/** Row from `list_allocated_stock_for_shop` RPC (shop Stock tab). */
export interface ShopAllocatedStockRow {
  global_stock_id: number;
  shipment_item_id: number;
  shipment_id: number;
  shipment_name: string;
  item_name: string;
  product_id: number;
  product_code: string | null;
  barcode: string | null;
  image_url: string | null;
  product_brand: string | null;
  product_category: string | null;
  available_atp: number;
  total_stock_qty: number;
  unit_cost_amount: number;
  stock_grade: ShopCatalogStockGrade | null;
  is_listed_on_shop: boolean;
  listing_id: number | null;
}

export interface ShopAllocatedStockResult {
  data: ShopAllocatedStockRow[];
  meta: {
    total: number;
    page: number;
    page_size: number;
    total_pages: number;
  };
}

export interface ShopStorefrontShipmentCostRow {
  shipment_id: number;
  shipment_no: string;
  shipment_name: string;
  quantity: number;
  unit_cost_amount: number;
}

/** Response from `get_shop_storefront_listing_price_calculation` RPC. */
export interface ShopStorefrontListingPriceCalculation {
  listing: {
    listing_id: number;
    shop_id: number;
    product_id: number;
    product_name: string;
    product_code: string | null;
    product_image_url: string | null;
    global_stock_id: number | null;
    grade_tag_id: number | null;
    stock_grade: ShopCatalogStockGrade | null;
    is_active: boolean;
    is_price_locked: boolean;
  };
  shipment_costs: ShopStorefrontShipmentCostRow[];
  totals: {
    total_quantity: number;
    real_available_units: number;
    weighted_avg_cost: ShopCatalogPrice | null;
  };
  pricing: {
    display_quantity_override: number | null;
    suggested_display_quantity: number;
    sell_price: ShopCatalogPrice | null;
    suggested_sell_price: ShopCatalogPrice | null;
    resell_minimum_price: ShopCatalogPrice | null;
  };
  shop: Pick<
    Shop,
    'id' | 'shop_type' | 'pricing_method' | 'markup_percentage' | 'sell_currency_id' | 'buy_currency_id'
  >;
}

/** Row from `get_shop_catalog_product_for_customer` RPC. */
export interface ShopCatalogProductDetail extends ShopCatalogItem {
  country_of_origin: string | null;
  expire_date: string | null;
  unit_price_currency_code?: string | null;
  unit_price_currency_symbol?: string | null;
  minimum_sell_price_amount?: number | null;
  minimum_sell_price_currency_id?: number | null;
  minimum_sell_price_currency_code?: string | null;
  minimum_sell_price_currency_symbol?: string | null;
}

export type ShopCatalogListCursor = {
  name: string;
  id: number;
};

export type ShopCatalogBrowseMeta = {
  has_more: boolean;
  next_cursor: ShopCatalogListCursor | null;
  limit: number;
  shop?: Shop | null;
  permissions?: Record<string, unknown> | null;
};

export interface ShopCatalogProductDetailResult {
  data: ShopCatalogProductDetail;
  meta: Pick<ShopCatalogBrowseMeta, 'shop' | 'permissions'> & {
    total?: number;
    page?: number;
    page_size?: number;
    total_pages?: number;
  };
}

export interface ShopCatalogRelatedResult {
  data: ShopCatalogItem[];
  meta: {
    category: string | null;
  };
}

export interface ShopCatalogBrowseResult {
  data: ShopCatalogItem[];
  meta: ShopCatalogBrowseMeta;
}

/** Row from `search_shop_catalog_for_customer` RPC. */
export interface ShopCatalogSearchItem {
  shop_id: number;
  shop_slug: string;
  shop_name: string;
  product_id: number;
  product_name: string;
  product_image_url: string | null;
  product_barcode: string | null;
  product_code: string | null;
  product_brand: string | null;
  product_category: string | null;
  unit_price_amount: number | null;
  unit_price_currency_id: number | null;
  unit_price_currency_symbol: string | null;
}

export interface ShopCatalogSearchResult {
  data: ShopCatalogSearchItem[];
  meta: {
    total: number;
    page: number;
    page_size: number;
    total_pages: number;
  };
}

/** Bundled first page of app shops list (includes catalog refresh log). */
export interface ShopsAppPageResult {
  shops: Shop[];
  total_count: number;
  catalog_refresh_log: CatalogRefreshLogRow[];
}

export interface Shop {
  id: number;
  tenant_id: number;
  tenant_name?: string | null;
  tenant_slug?: string | null;
  name: string;
  slug: string;
  shop_type: ShopType;
  vendor_code: string | null;
  order_mode: ShopOrderMode;
  is_negotiable: boolean;
  show_stock_quantity: boolean;
  default_currency_id: number | null;
  global_stock_type_id: number | null;
  is_active: boolean;
  allow_delivery: boolean;
  buy_currency_id: number;
  sell_currency_id: number;
  pricing_method: 'direct_cost' | 'markup';
  markup_percentage: number;
  quantity_display_mode: 'original' | 'custom_override';
  display_quantity_add?: number;
  default_print_charge_amount?: number;
  default_packing_charge_amount?: number;
  deduct_charges_from_margin?: boolean;
  deduct_print_from_margin?: boolean;
  deduct_packing_from_margin?: boolean;
  vendor_filters?: Array<{ vendor_code: string; brands: string[] }> | null;
  description?: string | null;
  category_ids?: number[];
  min_available_units?: number;
  created_at: string;
  updated_at: string;
  /** Present on `list_shops` RPC rows for pagination. */
  total_count?: number;
}

export interface ShopCategory {
  id: number;
  tenant_id: number;
  name: string;
  slug: string;
  description: string | null;
  icon: string;
  is_active: boolean;
  created_at: string;
  updated_at: string;
}

/** Shared setup lookups (vendors, categories, brands) for a tenant. */
export type ShopSetupTenantLookups = {
  categories: ShopCategory[];
  vendors: import('src/modules/people/submodules/vendor/types').Vendor[];
  brandsByVendor: Record<string, string[]>;
};

export type ShopSetupBundle = ShopSetupTenantLookups & {
  shop: Shop;
};

export interface CreateShopCategoryPayload {
  tenant_id: number;
  name: string;
  slug: string;
  description?: string | null;
  icon?: string;
  is_active?: boolean;
}

export interface UpdateShopCategoryPayload {
  id: number;
  tenant_id: number;
  name: string;
  slug: string;
  description?: string | null;
  icon?: string;
  is_active?: boolean;
}

// ---- Payloads -------------------------------------------------------

export interface CreateShopPayload {
  tenant_id: number;
  name: string;
  slug: string;
  shop_type: ShopType;
  vendor_code?: string | null;
  order_mode: ShopOrderMode;
  is_negotiable: boolean;
  show_stock_quantity: boolean;
  default_currency_id?: number | null;
  global_stock_type_id?: number | null;
  is_active: boolean;
  allow_delivery: boolean;
  buy_currency_id?: number | null;
  sell_currency_id?: number | null;
  pricing_method?: 'direct_cost' | 'markup' | null;
  markup_percentage?: number;
  quantity_display_mode?: 'original' | 'custom_override' | null;
  display_quantity_add?: number;
  default_print_charge_amount?: number;
  default_packing_charge_amount?: number;
  deduct_charges_from_margin?: boolean;
  deduct_print_from_margin?: boolean;
  deduct_packing_from_margin?: boolean;
  vendor_filters?: Array<{ vendor_code: string; brands: string[] }> | null;
  description?: string | null;
  category_ids?: number[];
  min_available_units?: number;
}

export interface UpdateShopPayload {
  id: number;
  tenant_id: number;
  name: string;
  slug: string;
  order_mode: ShopOrderMode;
  is_negotiable: boolean;
  show_stock_quantity: boolean;
  default_currency_id?: number | null;
  global_stock_type_id?: number | null;
  is_active: boolean;
  allow_delivery: boolean;
  buy_currency_id?: number | null;
  sell_currency_id?: number | null;
  pricing_method?: 'direct_cost' | 'markup' | null;
  markup_percentage?: number;
  quantity_display_mode?: 'original' | 'custom_override' | null;
  display_quantity_add?: number;
  default_print_charge_amount?: number;
  default_packing_charge_amount?: number;
  deduct_charges_from_margin?: boolean;
  deduct_print_from_margin?: boolean;
  deduct_packing_from_margin?: boolean;
  vendor_code?: string | null;
  vendor_filters?: Array<{ vendor_code: string; brands: string[] }> | null;
  description?: string | null;
  category_ids?: number[];
  min_available_units?: number;
}

// ---- Service result wrapper -----------------------------------------

export type ShopServiceResult<T> = { success: true; data: T } | { success: false; error: string };

// ---- Pinia state ----------------------------------------------------

export interface ShopOrderState {
  shops: Shop[];
  loadingShops: boolean;
  saving: boolean;
  error: string | null;
}

export type ShopOrderStatus =
  | 'draft'
  | 'submitted'
  | 'costing_pending'
  | 'priced'
  | 'countered'
  | 'final_offered'
  | 'confirmed'
  | 'procuring'
  | 'packed'
  | 'ordered'
  | 'cancelled'
  | 'negotiating'
  | 'revised'
  | 'rejected'
  | 'expired'
  | 'placed'
  | 'fulfilled'
  | 'resell_discount_requested'
  | 'processing'
  | 'ready_for_pickup'
  | 'shipped'
  | 'delivered'
  | 'returned'
  | 'payment_received'
  | 'reseller_paid';

export type ShopOrderPlacementScope = 'shop' | 'app';

export interface CustomerOrderListItem {
  id: number;
  shop_id: number;
  shop_name: string;
  shop_slug: string;
  shop_type_snapshot: ShopType;
  is_negotiable_snapshot: boolean;
  order_no: string;
  status: ShopOrderStatus;
  item_count: number;
  can_see_buy_price: boolean;
  can_see_sell_price: boolean;
  sell_currency_id: number | null;
  total_amount: number | null;
  currency_symbol: string | null;
  created_at: string;
  placement_scope?: ShopOrderPlacementScope;
  created_by_email?: string;
}

export interface CustomerOrderDetailOrder {
  id: number;
  tenant_id: number;
  shop_id: number;
  shop_name: string | null;
  shop_slug: string | null;
  customer_group_id: number;
  cart_id: number | null;
  order_no: string;
  name: string;
  shop_type_snapshot: ShopType;
  order_mode_snapshot: ShopOrderMode;
  is_negotiable_snapshot: boolean;
  status: ShopOrderStatus;
  negotiate_round: number;
  cargo_rate: number | null;
  conversion_rate: number | null;
  profit_rate: number | null;
  first_offer_rate: number | null;
  final_offer_rate: number | null;
  profit_basis: 'purchase' | 'total_cost' | 'sale_price' | null;
  package_weight_kg: number | null;
  can_see_buy_price?: boolean;
  can_see_sell_price?: boolean;
  recipient_name: string | null;
  recipient_phone: string | null;
  recipient_phone_secondary: string | null;
  shipping_address: string | null;
  shipping_district: string | null;
  shipping_thana: string | null;
  recipient_profile_id: number | null;
  profile_id: number | null;
  placed_at: string | null;
  fulfilled_at: string | null;
  shop_sell_currency_id: number | null;
  shop_buy_currency_id: number | null;
  shop_sell_currency_symbol: string | null;
  shop_buy_currency_symbol: string | null;
  created_at: string;
  updated_at: string;
  cod_charge_amount: number;
  delivery_charge_amount: number;
  print_charge_amount: number;
  packing_charge_amount: number;
  discount_amount: number;
  is_prepaid_snapshot: boolean;
  delivery_instructions: string | null;
  deduct_charges_from_margin: boolean;
  deduct_cod_from_margin: boolean;
  deduct_delivery_from_margin: boolean;
  deduct_print_from_margin: boolean;
  deduct_packing_from_margin: boolean;
  item_count: number;
  total_amount: number | null;
  cod_collect_amount: number | null;
  courier_name: string | null;
  courier_awb_number: string | null;
  tracking_url: string | null;
  payout_settlement_status: string | null;
  cancel_reason?: string | null;
  recipient_call_attempt_count?: number;
  recipient_verified_at?: string | null;
  placement_scope?: ShopOrderPlacementScope;
  created_by_email?: string;
}

export interface CustomerOrderDetail {
  order: CustomerOrderDetailOrder;
  items: ShopOrderItem[];
}

/** Shop row bundled on the first staff orders page load (filter dropdown). */
export type StaffOrdersPageShop = Pick<
  Shop,
  'id' | 'tenant_id' | 'name' | 'slug' | 'shop_type' | 'tenant_name'
>;

export interface StaffOrdersPageCursor {
  created_at: string;
  id: number;
}

export interface StaffOrdersPageMeta {
  limit: number;
  has_more: boolean;
  next_cursor: StaffOrdersPageCursor | null;
}

export interface StaffOrdersStaffPageResult {
  shops: StaffOrdersPageShop[];
  orders: ShopOrder[];
  meta: StaffOrdersPageMeta;
}

export interface ShopOrder {
  id: number;
  tenant_id: number;
  tenant_name?: string | null;
  shop_id: number;
  shop_name?: string;
  shop_vendor_code?: string | null;
  customer_group_id: number;
  customer_group_name?: string;
  cart_id: number | null;
  order_no: string;
  name: string;
  shop_type_snapshot: ShopType;
  order_mode_snapshot: ShopOrderMode;
  is_negotiable_snapshot: boolean;
  status: ShopOrderStatus;
  negotiate_round: number;
  cargo_rate: number | null;
  conversion_rate: number | null;
  profit_rate: number | null;
  first_offer_rate?: number | null;
  final_offer_rate?: number | null;
  profit_basis?: 'purchase' | 'total_cost' | 'sale_price' | null;
  package_weight_kg?: number | null;
  package_weight_band?: string | null;
  can_see_buy_price?: boolean;
  can_see_sell_price?: boolean;
  recipient_name: string | null;
  recipient_phone: string | null;
  recipient_phone_secondary?: string | null;
  shipping_address: string | null;
  shipping_district?: string | null;
  shipping_thana?: string | null;
  recipient_profile_id?: number | null;
  profile_id: number | null;
  placed_at: string | null;
  fulfilled_at: string | null;
  global_invoice_id: number | null;
  courier_ap_bill_id?: number | null;
  shop_sell_currency_id?: number | null;
  shop_buy_currency_id?: number | null;
  shop_sell_currency_symbol?: string | null;
  shop_buy_currency_symbol?: string | null;
  created_by_email: string;
  status_set_at?: Record<string, string> | null;
  created_at: string;
  updated_at: string;
  cod_charge_amount?: number;
  delivery_charge_amount?: number;
  print_charge_amount?: number;
  packing_charge_amount?: number;
  discount_amount?: number;
  is_prepaid_snapshot?: boolean;
  delivery_instructions?: string | null;
  deduct_charges_from_margin?: boolean;
  deduct_cod_from_margin?: boolean;
  deduct_delivery_from_margin?: boolean;
  deduct_print_from_margin?: boolean;
  deduct_packing_from_margin?: boolean;
  item_count?: number;
  hidden_from_customer?: boolean;
  catalog_manual_price_entry?: boolean;
  placement_scope?: ShopOrderPlacementScope;
  total_amount?: number;
  /** List RPC: settlement collected COD or order COD face */
  collected_cod_amount?: number | null;
  /** Customer AR total (B2B bill or reseller purchase fallback) */
  dropshipper_bill_amount?: number | null;
  customer_invoice_no?: string | null;
  customer_invoice_status?: string | null;
  courier_ar_bill_id?: number | null;
  courier_ar_invoice_status?: string | null;
  cod_collect_amount?: number | null;
  courier_name?: string | null;
  courier_awb_number?: string | null;
  tracking_url?: string | null;
  courier_remittance_ref?: string | null;
  courier_bank_trx_id?: string | null;
  collection_source?: string | null;
  payout_settlement_status?: string | null;
  recipient_call_attempt_count?: number;
  recipient_verified_at?: string | null;
  cancel_reason?: string | null;
  auto_gifts_applied_at?: string | null;
  auto_gifts_apply_result?: { skipped?: Array<{ product_id?: number; error?: string }> } | null;
}

export interface ShopCustomerStockRow {
  id: number;
  shop_id: number;
  customer_group_id: number | null;
  product_id: number | null;
  product_name: string;
  product_code: string | null;
  item_label: string | null;
  quantity_on_hand: number;
  updated_at: string;
}

export interface ShopAutoGiftItemRow {
  id: number;
  shop_id: number;
  product_id: number;
  quantity: number;
  gift_source: 'stock' | 'customer_stock';
  gift_cost_amount: number;
  gift_cost_charged_to: 'reseller' | 'tenant' | null;
  is_active: boolean;
}

export interface ShopOrderItemStockPick {
  id: number;
  global_stock_id: number;
  held_stock_id?: number | null;
  shipment_id: number;
  shipment_name?: string | null;
  shipment_item_id: number;
  quantity: number;
  unit_cost_amount?: number | null;
}

export interface ShopOrderItem {
  id: number;
  order_id: number;
  product_id: number;
  global_stock_id: number | null;
  global_stock_allocation_id: number | null;
  name: string;
  image_url: string | null;
  quantity: number;
  unit_list_price_amount: number | null;
  unit_list_price_currency_id: number | null;
  unit_sell_price_amount: number | null;
  unit_sell_price_currency_id: number | null;
  unit_minimum_sell_price_amount: number | null;
  unit_minimum_sell_price_currency_id: number | null;
  customer_sell_price_amount: number | null;
  customer_sell_price_currency_id: number | null;
  requested_resell_discount_price_amount?: number | null;
  requested_resell_discount_price_currency_id?: number | null;
  resell_discount_request_reason?: string | null;
  resell_discount_requested_at?: string | null;
  customer_offer_amount: number | null;
  customer_offer_currency_id: number | null;
  staff_offer_amount: number | null;
  staff_offer_currency_id: number | null;
  is_first_offer_manual?: boolean | null;
  final_price_amount: number | null;
  final_price_currency_id: number | null;
  final_offer_amount?: number | null;
  final_offer_currency_id?: number | null;
  is_final_offer_manual?: boolean | null;
  confirmed_quantity?: number | null;
  shortfall_quantity?: number | null;
  is_fulfillment_unavailable?: boolean;
  unavailable_reason?: string | null;
  fulfillment_resolved?: boolean;
  stock_picks?: ShopOrderItemStockPick[];
  weight_kg?: number | null;
  cost_price_amount?: number | null;
  cost_price_currency_id?: number | null;
  cost_price_currency_symbol?: string | null;
  unit_list_price_currency_symbol?: string | null;
  customer_decision_status?: string | null;
  customer_decision_at?: string | null;
  negotiation_status?: string | null;
  staff_offer_at?: string | null;
  customer_counter_at?: string | null;
  final_offer_at?: string | null;
  returned_quantity: number;
  is_gift?: boolean;
  gift_source?: 'stock' | 'customer_stock' | null;
  gift_cost_amount?: number | null;
  gift_cost_charged_to?: 'reseller' | 'tenant' | null;
  gift_added_by?: 'manual' | 'auto' | null;
  shop_customer_stock_id?: number | null;
  procurement_pulled: boolean;
  sku?: string | null;
  brand?: string | null;
  barcode?: string | null;
  note?: string | null;
  product_weight_gm?: number | null;
  package_weight_gm?: number | null;
  minimum_order_quantity?: number | null;
  created_at: string;
  updated_at: string;
}

export * from './permissions';
export * from './pricing';
export * from './courierRemittance';
export * from './staffShopOrderDetail';

