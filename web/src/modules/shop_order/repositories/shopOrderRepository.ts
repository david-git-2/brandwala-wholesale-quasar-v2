import { supabase } from 'src/boot/supabase';
import type {
  Shop,
  ShopType,
  CreateShopPayload,
  UpdateShopPayload,
  ShopOrder,
  ShopOrderItem,
  ShopCatalogBrowseResult,
  ShopCatalogSearchResult,
  ShopCatalogProductDetailResult,
  ShopCatalogRelatedResult,
  CustomerOrderListItem,
  CustomerOrderDetail,
  StaffOrdersStaffPageResult,
  ShopsAppPageResult,
  ShopSetupBundle,
  ShopCategory,
} from '../types';
import type { ShopCustomerAccessPageBundle } from '../types/shopCustomerAccessPage';
import type { Vendor } from 'src/modules/people/submodules/vendor/types';
import type { StaffShopOrderDetailResponse, StaffShopOrderItemsPageCursor } from '../types/staffShopOrderDetail';
import {
  mapStaffShopOrderDetailToFlat,
  parseStaffShopOrderDetailResponse,
} from '../utils/staffShopOrderDetailMapper';
import { mapDropshipOrderDetailV2Response } from '../utils/dropshipOrderDetailV2Mapper';
import { mapDropshipManagementOrderResponse } from '../utils/dropshipManagementOrderMapper';
import { moneyKernelRepository } from 'src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository';
import { buildShopOrderKernelDraftBillPayload } from '../utils/buildShopOrderKernelDraftBillPayload';
import {
  buildCatalogBillChargeKernelLine,
  buildCatalogBillKernelLineFromPick,
  catalogBillLineRowToKernelLine,
  type CatalogBillLineSourceRow,
  isCatalogBillChargeLine,
  kernelLinesToJson,
  kernelLinesWithoutStockPick,
  mergeCatalogPickIntoKernelLines,
  findCatalogBillLineForProductStock,
  findCatalogBillLineForSourceStock,
  removeCatalogKernelLineForProductStock,
  setCatalogKernelLineQtyAbsolute,
} from '../utils/catalogBillKernelLines';
import type {
  DropshipCourierBankTransferPayload,
  DropshipManagementOrderView,
  DropshipManagementListSettlementPayload,
  DropshipReturnFinalizePayload,
  DropshipSettlementDraftPayload,
} from '../types/dropshipManagementOrder';

const listShops = async (
  tenantId: number,
  opts: {
    limit?: number;
    offset?: number;
    search?: string | null;
    active?: boolean | null;
  } = {},
): Promise<Shop[]> => {
  const { data, error } = await supabase.rpc('list_shops', {
    p_tenant_id: tenantId,
    p_limit: opts.limit ?? 200,
    p_offset: opts.offset ?? 0,
    p_search: opts.search ?? null,
    p_active: opts.active ?? null,
  });

  if (error) {
    throw error;
  }

  return (data as Shop[] | null) ?? [];
};

const listShopsAppPage = async (
  tenantId: number,
  opts: {
    limit?: number;
    offset?: number;
    search?: string | null;
    active?: boolean | null;
    catalogParentTenantId?: number | null;
  } = {},
): Promise<ShopsAppPageResult> => {
  const { data, error } = await supabase.rpc('list_shops_app_page', {
    p_tenant_id: tenantId,
    p_limit: opts.limit ?? 20,
    p_offset: opts.offset ?? 0,
    p_search: opts.search ?? null,
    p_active: opts.active ?? null,
    p_catalog_tenant_id: opts.catalogParentTenantId ?? null,
  });
  if (error) {
    throw error;
  }
  const raw = (data as Record<string, unknown> | null) ?? {};
  return {
    shops: (raw.shops as Shop[] | undefined) ?? [],
    total_count: Number(raw.total_count ?? 0),
    catalog_refresh_log:
      (raw.catalog_refresh_log as ShopsAppPageResult['catalog_refresh_log'] | undefined) ?? [],
  };
};

const SHOP_DETAIL_SELECT =
  'id, tenant_id, name, slug, shop_type, vendor_code, order_mode, is_negotiable, show_stock_quantity, default_currency_id, global_stock_type_id, is_active, allow_delivery, buy_currency_id, sell_currency_id, pricing_method, markup_percentage, quantity_display_mode, display_quantity_add, default_print_charge_amount, default_packing_charge_amount, deduct_charges_from_margin, vendor_filters, deduct_print_from_margin, deduct_packing_from_margin, description, category_ids, min_available_units, created_at, updated_at, tenant:tenant_id(slug)';

type ShopDetailRow = Shop & {
  tenant?: { slug: string | null } | null;
};

const mapShopSetupBundleShop = (raw: Record<string, unknown>): Shop => {
  const tenantSlug =
    typeof raw.tenant_slug === 'string' ? raw.tenant_slug : (raw.tenant_slug as string | null);
  const { tenant_slug: _drop, tenant: _tenant, ...rest } = raw;
  return {
    ...(rest as unknown as Shop),
    tenant_slug: tenantSlug ?? null,
  };
};

const getShopSetupBundle = async (shopId: number, tenantId: number): Promise<ShopSetupBundle> => {
  const { data, error } = await supabase.rpc('get_shop_setup_bundle', {
    p_shop_id: shopId,
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  const raw = (data as Record<string, unknown> | null) ?? {};
  const brandsRaw = (raw.brands_by_vendor as Record<string, string[]> | undefined) ?? {};
  const brandsByVendor: Record<string, string[]> = {};
  for (const [code, names] of Object.entries(brandsRaw)) {
    brandsByVendor[code.toUpperCase()] = names ?? [];
  }
  return {
    shop: mapShopSetupBundleShop((raw.shop as Record<string, unknown>) ?? {}),
    categories: (raw.categories as ShopCategory[] | undefined) ?? [],
    vendors: (raw.vendors as Vendor[] | undefined) ?? [],
    brandsByVendor,
  };
};

const getShopCustomerAccessPage = async (
  shopId: number,
  tenantId: number,
): Promise<ShopCustomerAccessPageBundle> => {
  const { data, error } = await supabase.rpc('get_shop_customer_access_page', {
    p_shop_id: shopId,
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  const raw = (data as Record<string, unknown> | null) ?? {};
  return {
    customer_groups: (raw.customer_groups as ShopCustomerAccessPageBundle['customer_groups']) ?? [],
    access_overrides:
      (raw.access_overrides as ShopCustomerAccessPageBundle['access_overrides']) ?? [],
  };
};

const getShop = async (shopId: number, tenantId: number): Promise<Shop> => {
  const { data, error } = await supabase
    .from('shops')
    .select(SHOP_DETAIL_SELECT)
    .eq('id', shopId)
    .eq('tenant_id', tenantId)
    .is('deleted_at', null)
    .maybeSingle();
  if (error) throw error;
  if (!data) throw new Error('Shop not found.');
  const row = data as unknown as ShopDetailRow;
  const { tenant, ...shop } = row;
  return {
    ...shop,
    tenant_slug: tenant?.slug ?? null,
  };
};

const upsertShop = async (payload: CreateShopPayload | UpdateShopPayload): Promise<Shop> => {
  const isEdit = 'id' in payload && typeof (payload as UpdateShopPayload).id === 'number';

  const { data, error } = await supabase.rpc('upsert_shop', {
    p_tenant_id: payload.tenant_id,
    p_name: payload.name.trim(),
    p_slug: payload.slug.trim().toLowerCase(),
    p_order_mode: payload.order_mode,
    p_is_negotiable: payload.is_negotiable,
    p_show_stock_quantity: payload.show_stock_quantity,
    p_is_active: payload.is_active,
    // create-only
    p_shop_type: isEdit ? null : (payload as CreateShopPayload).shop_type,
    p_vendor_code: payload.vendor_code?.trim() || null,
    // optional
    p_id: isEdit ? (payload as UpdateShopPayload).id : null,
    p_default_currency_id: payload.default_currency_id ?? null,
    p_global_stock_type_id: payload.global_stock_type_id ?? null,
    p_allow_delivery: payload.allow_delivery,
    p_buy_currency_id: payload.buy_currency_id ?? null,
    p_sell_currency_id: payload.sell_currency_id ?? null,
    p_pricing_method: payload.pricing_method ?? null,
    p_markup_percentage: payload.markup_percentage ?? 0,
    p_quantity_display_mode: payload.quantity_display_mode ?? null,
    p_default_print_charge_amount: (payload as any).default_print_charge_amount ?? 0,
    p_default_packing_charge_amount: (payload as any).default_packing_charge_amount ?? 0,
    p_deduct_charges_from_margin: payload.deduct_charges_from_margin ?? false,
    p_vendor_filters: payload.vendor_filters ?? null,
    p_deduct_print_from_margin: (payload as any).deduct_print_from_margin ?? false,
    p_deduct_packing_from_margin: (payload as any).deduct_packing_from_margin ?? false,
    p_description: payload.description?.trim() || null,
    p_category_ids: payload.category_ids ?? [],
    p_min_available_units: payload.min_available_units ?? 0,
    p_display_quantity_add: payload.display_quantity_add ?? 6,
  });

  if (error) {
    throw error;
  }

  if (!data || (Array.isArray(data) && data.length === 0)) {
    throw new Error('Shop was not saved.');
  }

  return (Array.isArray(data) ? data[0] : data) as Shop;
};

const browseShopCatalogForAdmin = async (
  tenantId: number,
  shopId: number,
  opts: {
    search?: string | null;
    limit?: number;
    cursor?: { name: string; id: number } | null;
    includeBelowMinUnits?: boolean;
  } = {},
): Promise<ShopCatalogBrowseResult> => {
  const { data, error } = await supabase.rpc('browse_shop_catalog_for_admin', {
    p_tenant_id: tenantId,
    p_shop_id: shopId,
    p_search: opts.search ?? null,
    p_limit: opts.limit ?? 24,
    p_cursor_name: opts.cursor?.name ?? null,
    p_cursor_id: opts.cursor?.id ?? null,
    p_include_below_min_units: opts.includeBelowMinUnits ?? false,
  });

  if (error) {
    throw error;
  }

  const payload = (data ?? {}) as ShopCatalogBrowseResult;
  const meta = payload.meta ?? {};
  return {
    data: payload.data ?? [],
    meta: {
      has_more: meta.has_more ?? false,
      next_cursor: meta.next_cursor ?? null,
      limit: meta.limit ?? opts.limit ?? 24,
    },
  };
};

const browseShopCatalog = async (
  tenantId: number,
  shopSlug: string,
  opts: {
    search?: string | null;
    category?: string | null;
    brand?: string | null;
    limit?: number;
    cursor?: { name: string; id: number } | null;
  } = {},
): Promise<ShopCatalogBrowseResult> => {
  const { data, error } = await supabase.rpc('browse_shop_catalog_for_customer', {
    p_tenant_id: tenantId,
    p_shop_slug: shopSlug,
    p_search: opts.search ?? null,
    p_category: opts.category ?? null,
    p_brand: opts.brand ?? null,
    p_limit: opts.limit ?? 20,
    p_cursor_name: opts.cursor?.name ?? null,
    p_cursor_id: opts.cursor?.id ?? null,
  });

  if (error) {
    throw error;
  }

  const payload = (data ?? {}) as ShopCatalogBrowseResult;
  const meta = payload.meta ?? {};
  return {
    data: payload.data ?? [],
    meta: {
      has_more: meta.has_more ?? false,
      next_cursor: meta.next_cursor ?? null,
      limit: meta.limit ?? opts.limit ?? 20,
      shop: meta.shop ?? null,
      permissions: meta.permissions ?? null,
    },
  };
};

const searchShopCatalog = async (
  tenantId: number,
  search: string,
  opts: { limit?: number; offset?: number } = {},
): Promise<ShopCatalogSearchResult> => {
  const { data, error } = await supabase.rpc('search_shop_catalog_for_customer', {
    p_tenant_id: tenantId,
    p_search: search,
    p_limit: opts.limit ?? 15,
    p_offset: opts.offset ?? 0,
  });

  if (error) {
    throw error;
  }

  const payload = (data ?? {}) as ShopCatalogSearchResult;
  return {
    data: payload.data ?? [],
    meta: payload.meta ?? {
      total: 0,
      page: 1,
      page_size: opts.limit ?? 15,
      total_pages: 1,
    },
  };
};

const getShopCatalogProduct = async (
  tenantId: number,
  shopSlug: string,
  productId: number,
  listingId?: number | null,
): Promise<ShopCatalogProductDetailResult> => {
  const { data, error } = await supabase.rpc('get_shop_catalog_product_for_customer', {
    p_tenant_id: tenantId,
    p_shop_slug: shopSlug,
    p_product_id: productId,
    p_listing_id: listingId ?? null,
  });

  if (error) {
    throw error;
  }

  const payload = (data ?? {}) as ShopCatalogProductDetailResult;
  if (!payload.data) {
    throw new Error('Product not found.');
  }

  return payload;
};

const listRelatedShopCatalogProducts = async (
  tenantId: number,
  shopSlug: string,
  productId: number,
  limit = 4,
): Promise<ShopCatalogRelatedResult> => {
  const { data, error } = await supabase.rpc('list_related_shop_catalog_products_for_customer', {
    p_tenant_id: tenantId,
    p_shop_slug: shopSlug,
    p_product_id: productId,
    p_limit: limit,
  });

  if (error) {
    throw error;
  }

  const payload = (data ?? {}) as ShopCatalogRelatedResult;
  return {
    data: payload.data ?? [],
    meta: {
      category: payload.meta?.category ?? null,
    },
  };
};

export type CustomerAccessibleShop = {
  id: number;
  tenant_id: number;
  name: string;
  slug: string;
  shop_type: ShopType;
  order_mode: string;
  is_negotiable: boolean;
  can_see_buy_price: boolean;
  can_see_sell_price: boolean;
  description?: string | null;
  category_ids?: number[] | null;
  categories?: Array<{ id: number; name: string; slug: string; icon: string }> | null;
  sell_currency_id?: number | null;
  sell_currency_code?: string | null;
  sell_currency_symbol?: string | null;
};

const listCustomerShops = async (tenantId: number): Promise<CustomerAccessibleShop[]> => {
  const { data, error } = await supabase.rpc('list_customer_shops', {
    p_tenant_id: tenantId,
  });

  if (error) {
    throw error;
  }

  return (data as CustomerAccessibleShop[] | null) ?? [];
};

// ---- Order Management RPCs (P7) ---------------------------------------

const submitShopOrderFromCart = async (
  cartId: number,
  recipientName: string,
  recipientPhone: string,
  shippingAddress: string,
  profileId: number | null,
  isPrepaid?: boolean,
  deliveryInstructions?: string | null,
  codChargeAmount?: number,
  deliveryChargeAmount?: number,
  printChargeAmount?: number,
  packingChargeAmount?: number,
  discountAmount?: number,
  recipientPhoneSecondary?: string | null,
  shippingDistrict?: string | null,
  shippingThana?: string | null,
): Promise<{ order_id: number; order_no: string; status: string }> => {
  const { data, error } = await supabase.rpc('submit_shop_order_from_cart', {
    p_cart_id: cartId,
    p_recipient_name: recipientName,
    p_recipient_phone: recipientPhone,
    p_shipping_address: shippingAddress,
    p_recipient_phone_secondary: recipientPhoneSecondary ?? null,
    p_shipping_district: shippingDistrict ?? null,
    p_shipping_thana: shippingThana ?? null,
    p_profile_id: profileId || null,
    p_is_prepaid: isPrepaid ?? false,
    p_delivery_instructions: deliveryInstructions ?? null,
    p_cod_charge_amount: codChargeAmount ?? 0,
    p_delivery_charge_amount: deliveryChargeAmount ?? 0,
    p_print_charge_amount: printChargeAmount ?? 0,
    p_packing_charge_amount: packingChargeAmount ?? 0,
    p_discount_amount: discountAmount ?? 0,
  });

  if (error) throw error;
  return data as { order_id: number; order_no: string; status: string };
};

const staffPriceShopOrder = async (
  orderId: number,
  items: Array<{
    id: number;
    staff_offer_amount: number;
    staff_offer_currency_id: number;
    is_first_offer_manual?: boolean | null;
    weight_kg?: number | null;
    cbm?: number | null;
    cost_price_amount?: number | null;
    product_id?: number | null;
    product_weight_gm?: number | null;
    package_weight_gm?: number | null;
  }>,
  profitBasis?: string | null,
  rates?: {
    conversion_rate?: number | null;
    cargo_rate?: number | null;
    profit_rate?: number | null;
  },
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('staff_price_shop_order', {
    p_order_id: orderId,
    p_items: items,
    p_profit_basis: profitBasis ?? null,
    p_fx_rate: rates?.conversion_rate ?? null,
    p_cargo_rate: rates?.cargo_rate ?? null,
    p_profit_pct: rates?.profit_rate ?? null,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const staffFinalizeCatalogPrices = async (
  orderId: number,
  items: Array<{ id: number; final_offer_amount: number; final_offer_currency_id: number }>,
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('staff_finalize_catalog_prices', {
    p_order_id: orderId,
    p_items: items,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const customerCounterOffer = async (
  orderId: number,
  items: Array<{ id: number; customer_offer_amount: number; customer_offer_currency_id: number }>,
): Promise<void> => {
  const { error } = await supabase.rpc('customer_counter_offer', {
    p_order_id: orderId,
    p_items: items,
  });
  if (error) throw error;
};

const staffCounterOffer = async (
  orderId: number,
  items: Array<{ id: number; staff_offer_amount: number; staff_offer_currency_id: number }>,
): Promise<void> => {
  const { error } = await supabase.rpc('staff_counter_offer', {
    p_order_id: orderId,
    p_items: items,
  });
  if (error) throw error;
};

const confirmShopOrder = async (orderId: number): Promise<void> => {
  const { error } = await supabase.rpc('confirm_shop_order', {
    p_order_id: orderId,
  });
  if (error) throw error;
};

const customerConfirmShopOrder = async (orderId: number): Promise<void> => {
  const { error } = await supabase.rpc('customer_confirm_shop_order', {
    p_order_id: orderId,
  });
  if (error) throw error;
};

const listCustomerShopOrders = async (
  tenantId: number,
  opts: {
    limit?: number;
    offset?: number;
    statusBucket?: string | null;
    shopType?: import('../types').ShopType | null;
  } = {},
): Promise<CustomerOrderListItem[]> => {
  const { data, error } = await supabase.rpc('list_customer_shop_orders', {
    p_tenant_id: tenantId,
    p_limit: opts.limit ?? 20,
    p_offset: opts.offset ?? 0,
    p_status_bucket: opts.statusBucket ?? null,
    ...(opts.shopType ? { p_shop_type: opts.shopType } : {}),
  });
  if (error) throw error;
  return (data as CustomerOrderListItem[] | null) ?? [];
};

const listShopOrdersStaffPage = async (
  tenantId: number,
  opts: {
    limit?: number;
    search?: string | null;
    status?: string | null;
    shopId?: number | null;
    shopType?: string | null;
    profileId?: number | null;
    cursor?: { created_at: string; id: number } | null;
  } = {},
): Promise<StaffOrdersStaffPageResult> => {
  const { data, error } = await supabase.rpc('list_shop_orders_staff_page', {
    p_tenant_id: tenantId,
    p_limit: opts.limit ?? 30,
    p_search: opts.search ?? null,
    p_status: opts.status ?? null,
    p_shop_id: opts.shopId ?? null,
    p_shop_type: opts.shopType ?? null,
    p_profile_id: opts.profileId ?? null,
    p_cursor_created_at: opts.cursor?.created_at ?? null,
    p_cursor_id: opts.cursor?.id ?? null,
  });
  if (error) throw error;
  const raw = (data as Record<string, unknown> | null) ?? {};
  const meta = (raw.meta as StaffOrdersStaffPageResult['meta'] | undefined) ?? {
    limit: opts.limit ?? 30,
    has_more: false,
    next_cursor: null,
  };
  return {
    shops: (raw.shops as StaffOrdersStaffPageResult['shops'] | undefined) ?? [],
    orders: (raw.orders as ShopOrder[] | undefined) ?? [],
    meta,
  };
};

const listDropshipShopOrdersForStaff = async (
  tenantId: number,
  opts: {
    limit?: number;
    offset?: number;
    search?: string | null;
    status?: string | null;
    statuses?: string[] | null;
  } = {},
): Promise<ShopOrder[]> => {
  const { data, error } = await supabase.rpc('list_dropship_shop_orders_for_staff', {
    p_tenant_id: tenantId,
    p_limit: opts.limit ?? 20,
    p_offset: opts.offset ?? 0,
    p_status: opts.status ?? null,
    p_search: opts.search ?? null,
    p_statuses: opts.statuses ?? null,
  });
  if (error) throw error;
  return (data as ShopOrder[] | null) ?? [];
};

const getShopOrderById = async (
  tenantId: number,
  orderId: number,
  opts: {
    itemsLimit?: number | null;
    itemsCursor?: StaffShopOrderItemsPageCursor | null;
  } = {},
): Promise<{
  order: ShopOrder & { shop_sell_currency_id?: number | null; shop_buy_currency_id?: number | null };
  items: ShopOrderItem[];
  itemsMeta: StaffShopOrderDetailResponse['items_meta'];
}> => {
  const rpcArgs: {
    p_tenant_id: number;
    p_order_id: number;
    p_items_limit?: number;
    p_items_cursor_created_at?: string;
    p_items_cursor_id?: number;
  } = {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  };
  if (opts.itemsLimit != null) {
    rpcArgs.p_items_limit = opts.itemsLimit;
  }
  if (opts.itemsCursor?.created_at != null && opts.itemsCursor.id != null) {
    rpcArgs.p_items_cursor_created_at = opts.itemsCursor.created_at;
    rpcArgs.p_items_cursor_id = opts.itemsCursor.id;
  }

  const { data, error } = await supabase.rpc('get_shop_order_for_staff', rpcArgs);
  if (error) throw error;

  return mapStaffShopOrderDetailToFlat(parseStaffShopOrderDetailResponse(data));
};

const getDropshipOrderDetailV2 = async (tenantId: number, orderId: number) => {
  const { data, error } = await supabase.rpc('get_dropship_order_detail_v2', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  });
  if (error) throw error;

  return mapDropshipOrderDetailV2Response(data);
};

const getDropshipManagementOrder = async (
  tenantId: number,
  orderId: number,
): Promise<DropshipManagementOrderView> => {
  const { data, error } = await supabase.rpc('get_dropship_management_order', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  });
  if (error) throw error;
  return mapDropshipManagementOrderResponse(data);
};

const saveDropshipSettlementDraft = async (
  tenantId: number,
  orderId: number,
  payload: DropshipSettlementDraftPayload,
) => {
  const { data, error } = await supabase.rpc('save_dropship_settlement_draft', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload,
  });
  if (error) throw error;
  return data;
};

const saveDropshipManagementListSettlement = async (
  tenantId: number,
  orderId: number,
  payload: DropshipManagementListSettlementPayload,
) => {
  const { data, error } = await supabase.rpc('save_dropship_management_list_settlement', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload,
  });
  if (error) throw error;
  return data;
};

const previewDropshipDeliverBillNotes = async (tenantId: number, orderId: number) => {
  const { data, error } = await supabase.rpc(
    'preview_dropship_issued_bill_notes_at_deliver_for_staff',
    {
      p_tenant_id: tenantId,
      p_order_id: orderId,
    },
  );
  if (error) throw error;
  return data;
};

const markDropshipOrderDelivered = async (
  tenantId: number,
  orderId: number,
  payload: DropshipSettlementDraftPayload,
) => {
  const { data, error } = await supabase.rpc('mark_dropship_order_delivered', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload,
  });
  if (error) throw error;
  return data;
};

const markDropshipOrderReturnedFromSettlement = async (
  tenantId: number,
  orderId: number,
  payload: DropshipReturnFinalizePayload,
) => {
  const { data, error } = await supabase.rpc('mark_dropship_order_returned_from_settlement', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload,
  });
  if (error) throw error;
  return data;
};

const issueDropshipTenantB2bInvoice = async (tenantId: number, orderId: number) => {
  const { data, error } = await supabase.rpc('issue_dropship_tenant_b2b_invoice', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  });
  if (error) throw error;
  return data;
};

const issueDropshipCourierArForOrder = async (tenantId: number, orderId: number) => {
  const { data, error } = await supabase.rpc('issue_dropship_courier_ar_for_order', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  });
  if (error) throw error;
  return data;
};

const shipDropshipOrderAndIssueMerchantBill = async (tenantId: number, orderId: number) => {
  const { data, error } = await supabase.rpc('ship_dropship_order_and_issue_merchant_bill', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  });
  if (error) throw error;
  return data;
};

const recordDropshipCourierBankTransfer = async (
  tenantId: number,
  orderId: number,
  payload: DropshipCourierBankTransferPayload,
) => {
  const { data, error } = await supabase.rpc('record_dropship_courier_bank_transfer', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload,
  });
  if (error) throw error;
  return data;
};

const transferDropshipResellerProfit = async (
  tenantId: number,
  orderId: number,
  payload?: DropshipSettlementDraftPayload,
) => {
  const { data, error } = await supabase.rpc('transfer_dropship_reseller_profit', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload ?? {},
  });
  if (error) throw error;
  return data;
};

export type SaveDropshipProcessingDeskInput = {
  tenantId: number;
  orderId: number;
  order: ShopOrder;
  summary: {
    delivery_charge_amount: number;
    deduct_delivery_from_margin: boolean;
    cod_charge_amount: number;
    deduct_cod_from_margin: boolean;
    print_charge_amount: number;
    deduct_print_from_margin: boolean;
    packing_charge_amount: number;
    deduct_packing_from_margin: boolean;
    discount_amount: number;
    cod_collect_amount: number;
  };
  pickup: {
    sender_name: string;
    pickup_phone: string;
    pickup_address: string;
  };
  courier: {
    courier_service_id: string | null;
    courier_awb_number: string;
    tracking_url: string;
    allow_open_box: boolean;
  };
  deliveredQuantities: Record<number, number>;
  deliveryZone: 'inside_dhaka' | 'outside_dhaka';
};

const saveDropshipProcessingDesk = async (input: SaveDropshipProcessingDeskInput): Promise<void> => {
  const {
    tenantId,
    orderId,
    order,
    summary,
    pickup,
    courier,
    deliveredQuantities: _deliveredQuantities,
    deliveryZone,
  } = input;

  const { error: chargesError } = await supabase.rpc('update_shop_order_charges_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: {
      delivery_charge_amount: summary.delivery_charge_amount,
      deduct_delivery_from_margin: summary.deduct_delivery_from_margin,
      cod_charge_amount: summary.cod_charge_amount,
      deduct_cod_from_margin: summary.deduct_cod_from_margin,
      print_charge_amount: summary.print_charge_amount,
      deduct_print_from_margin: summary.deduct_print_from_margin,
      packing_charge_amount: summary.packing_charge_amount,
      deduct_packing_from_margin: summary.deduct_packing_from_margin,
    },
  });
  if (chargesError) throw chargesError;

  const { error: orderError } = await supabase
    .from('shop_orders')
    .update({
      discount_amount: summary.discount_amount,
      cod_collect_amount: summary.cod_collect_amount,
      updated_at: new Date().toISOString(),
    })
    .eq('id', orderId);
  if (orderError) throw orderError;

  const { error: consignmentError } = await supabase.rpc('update_dropship_consignment', {
    p_order_id: orderId,
    p_cod_collect_amount: summary.cod_collect_amount,
    p_package_weight_band: order.package_weight_band ?? 'under_1kg',
    p_delivery_zone: deliveryZone,
    p_sender_name: pickup.sender_name,
    p_pickup_phone: pickup.pickup_phone,
    p_pickup_address: pickup.pickup_address,
    p_allow_open_box: courier.allow_open_box,
    p_courier_service_id: courier.courier_service_id,
    p_courier_awb_number: courier.courier_awb_number,
    p_tracking_url: courier.tracking_url,
    p_courier_tracking_number: courier.courier_awb_number,
    p_courier_cost_amount: summary.delivery_charge_amount,
    p_delivery_charge_amount: summary.delivery_charge_amount,
    p_cod_charge_amount: summary.cod_charge_amount,
    p_courier_order_ref: order.order_no,
    p_recipient_name: order.recipient_name,
    p_recipient_phone: order.recipient_phone,
    p_recipient_phone_secondary: order.recipient_phone_secondary,
    p_shipping_address: order.shipping_address,
    p_shipping_district: order.shipping_district,
    p_shipping_thana: order.shipping_thana,
  });
  if (consignmentError) throw consignmentError;
};

export type DropshipReadyForPickupDeskPayload = {
  charges: {
    delivery_charge_amount: number;
    deduct_delivery_from_margin: boolean;
    cod_charge_amount: number;
    deduct_cod_from_margin: boolean;
    print_charge_amount: number;
    deduct_print_from_margin: boolean;
    packing_charge_amount: number;
    deduct_packing_from_margin: boolean;
  };
  summary: {
    discount_amount: number;
    cod_collect_amount: number;
  };
  consignment: {
    cod_collect_amount: number;
    package_weight_band: string;
    delivery_zone: string;
    sender_name: string;
    pickup_phone: string;
    pickup_address: string;
    allow_open_box: boolean;
    courier_service_id: string | null;
    courier_awb_number: string;
    courier_tracking_number: string;
    tracking_url: string;
    courier_cost_amount: number;
    delivery_charge_amount: number;
    cod_charge_amount: number;
    courier_order_ref: string;
    recipient_name: string | null;
    recipient_phone: string | null;
    recipient_phone_secondary: string | null;
    shipping_address: string | null;
    shipping_district: string | null;
    shipping_thana: string | null;
  };
};

const buildDropshipReadyForPickupDeskPayload = (
  input: SaveDropshipProcessingDeskInput,
): DropshipReadyForPickupDeskPayload => ({
  charges: {
    delivery_charge_amount: input.summary.delivery_charge_amount,
    deduct_delivery_from_margin: input.summary.deduct_delivery_from_margin,
    cod_charge_amount: input.summary.cod_charge_amount,
    deduct_cod_from_margin: input.summary.deduct_cod_from_margin,
    print_charge_amount: input.summary.print_charge_amount,
    deduct_print_from_margin: input.summary.deduct_print_from_margin,
    packing_charge_amount: input.summary.packing_charge_amount,
    deduct_packing_from_margin: input.summary.deduct_packing_from_margin,
  },
  summary: {
    discount_amount: input.summary.discount_amount,
    cod_collect_amount: input.summary.cod_collect_amount,
  },
  consignment: {
    cod_collect_amount: input.summary.cod_collect_amount,
    package_weight_band: input.order.package_weight_band ?? 'under_1kg',
    delivery_zone: input.deliveryZone,
    sender_name: input.pickup.sender_name,
    pickup_phone: input.pickup.pickup_phone,
    pickup_address: input.pickup.pickup_address,
    allow_open_box: input.courier.allow_open_box,
    courier_service_id: input.courier.courier_service_id,
    courier_awb_number: input.courier.courier_awb_number,
    courier_tracking_number: input.courier.courier_awb_number,
    tracking_url: input.courier.tracking_url,
    courier_cost_amount: input.summary.delivery_charge_amount,
    delivery_charge_amount: input.summary.delivery_charge_amount,
    cod_charge_amount: input.summary.cod_charge_amount,
    courier_order_ref: input.order.order_no,
    recipient_name: input.order.recipient_name,
    recipient_phone: input.order.recipient_phone,
    recipient_phone_secondary: input.order.recipient_phone_secondary ?? null,
    shipping_address: input.order.shipping_address,
    shipping_district: input.order.shipping_district ?? null,
    shipping_thana: input.order.shipping_thana ?? null,
  },
});

const commitDropshipReadyForPickupBundle = async (params: {
  tenantId: number;
  orderId: number;
  fulfillment: { lines: Array<{
    order_item_id: number;
    unavailable: boolean;
    picks: Array<{ global_stock_id: number; quantity: number }>;
  }> } | null;
  desk: DropshipReadyForPickupDeskPayload | null;
}): Promise<{ success?: boolean; error?: string; dropship_detail?: unknown }> => {
  const { data, error } = await supabase.rpc('commit_dropship_ready_for_pickup_bundle', {
    p_tenant_id: params.tenantId,
    p_order_id: params.orderId,
    p_fulfillment: params.fulfillment,
    p_desk: params.desk,
  });
  if (error) throw error;
  return (data ?? {}) as { success?: boolean; error?: string; dropship_detail?: unknown };
};

export type ActiveStockPick = {
  id: number;
  global_stock_id: number;
  shipment_id: number;
  shipment_name: string;
  item_name?: string;
  product_code?: string | null;
  barcode?: string | null;
  quantity: number;
  unit_cost_amount?: number;
  created_at: string;
};

export type OrderItemPickStockRow = {
  global_stock_id: number;
  shipment_item_id: number;
  shipment_id: number;
  shipment_name: string;
  item_name: string;
  product_id: number;
  product_code: string | null;
  barcode: string | null;
  available_atp: number;
  unit_cost_amount: number;
  already_picked: number;
  pick_id?: number | null;
  stock_grade?: {
    slug: string;
    label: string;
    color?: string;
  } | null;
};

export type ListStockForOrderItemPickMeta = {
  total?: number;
  page?: number;
  page_size?: number;
  total_pages?: number;
  already_picked_total?: number;
  ordered_quantity?: number;
  remaining_to_pick?: number;
  active_picks?: ActiveStockPick[];
  [key: string]: unknown;
};

export type ShopOrderBillLineForProductStockRow = {
  bill_id: number;
  line_id: number;
  product_id: number;
  global_stock_id: number | null;
  quantity: number;
  invoice_status: string;
  line_meta?: Record<string, unknown> | null;
};

export type ShopOrderBillLinesForProductStockResult = {
  success?: boolean;
  error?: string;
  order_id?: number;
  product_id?: number;
  global_stock_id?: number;
  lines?: ShopOrderBillLineForProductStockRow[];
  total_quantity?: number;
};

const parseShopOrderBillLinesForProductStock = (
  raw: unknown,
): ShopOrderBillLinesForProductStockResult => {
  const payload = (raw ?? {}) as Record<string, unknown>;
  const linesRaw = payload.lines;
  const lines = Array.isArray(linesRaw)
    ? linesRaw.map((row) => {
        const r = row as Record<string, unknown>;
        return {
          bill_id: Number(r.bill_id),
          line_id: Number(r.line_id),
          product_id: Number(r.product_id),
          global_stock_id: r.global_stock_id == null ? null : Number(r.global_stock_id),
          quantity: Number(r.quantity ?? 0),
          invoice_status: typeof r.invoice_status === 'string' ? r.invoice_status : 'draft',
          line_meta: (r.line_meta as Record<string, unknown> | null) ?? null,
        };
      })
    : [];
  return {
    success: payload.success as boolean | undefined,
    error: typeof payload.error === 'string' ? payload.error : undefined,
    order_id: typeof payload.order_id === 'number' ? payload.order_id : undefined,
    product_id: typeof payload.product_id === 'number' ? payload.product_id : undefined,
    global_stock_id:
      typeof payload.global_stock_id === 'number' ? payload.global_stock_id : undefined,
    lines,
    total_quantity:
      typeof payload.total_quantity === 'number' ? Number(payload.total_quantity) : undefined,
  };
};

const listShopOrderBillLinesForProductStock = async (params: {
  tenantId: number;
  orderId: number;
  productId: number;
  globalStockId: number;
}): Promise<ShopOrderBillLinesForProductStockResult> => {
  const { data, error } = await supabase.rpc('list_shop_order_bill_lines_for_product_stock', {
    p_tenant_id: params.tenantId,
    p_order_id: params.orderId,
    p_product_id: params.productId,
    p_global_stock_id: params.globalStockId,
  });
  if (error) throw error;
  return parseShopOrderBillLinesForProductStock(data);
};

const listStockForOrderItemPick = async (
  orderItemId: number,
  opts: { productId?: number | null; search?: string | null; limit?: number; offset?: number } = {},
): Promise<{ data: OrderItemPickStockRow[]; meta: ListStockForOrderItemPickMeta }> => {
  const { data, error } = await supabase.rpc('list_stock_for_order_item_pick', {
    p_order_item_id: orderItemId,
    p_search: opts.search?.trim() || null,
    p_limit: opts.limit ?? 50,
    p_offset: opts.offset ?? 0,
    p_product_id: opts.productId ?? undefined,
  });
  if (error) throw error;
  const payload = (data ?? {}) as { data?: OrderItemPickStockRow[]; meta?: ListStockForOrderItemPickMeta };
  return { data: payload.data ?? [], meta: payload.meta ?? {} };
};

export type StockPickMutationResult = {
  success?: boolean;
  pick_id?: number;
  confirmed_quantity?: number;
  cod_collect_amount?: number | null;
  order_line?: {
    id: number;
    confirmed_quantity?: number | null;
    fulfillment_resolved?: boolean;
  };
  pick_list?: {
    data?: OrderItemPickStockRow[];
    meta?: ListStockForOrderItemPickMeta;
  };
};

const parseStockPickMutationResult = (raw: unknown): StockPickMutationResult => {
  const payload = (raw ?? {}) as Record<string, unknown>;
  const pickListRaw = payload.pick_list as Record<string, unknown> | undefined;
  return {
    success: payload.success as boolean | undefined,
    pick_id: payload.pick_id as number | undefined,
    confirmed_quantity: payload.confirmed_quantity as number | undefined,
    cod_collect_amount: (payload.cod_collect_amount as number | null) ?? null,
    order_line: payload.order_line as StockPickMutationResult['order_line'],
    pick_list: pickListRaw
      ? {
          data: (pickListRaw.data as OrderItemPickStockRow[] | undefined) ?? [],
          meta: (pickListRaw.meta as ListStockForOrderItemPickMeta | undefined) ?? {},
        }
      : undefined,
  };
};

const addShopOrderItemStockPick = async (
  orderItemId: number,
  globalStockId: number,
  quantity: number,
  opts: { search?: string | null; limit?: number; offset?: number } = {},
): Promise<StockPickMutationResult> => {
  const { data, error } = await supabase.rpc('add_shop_order_item_stock_pick', {
    p_order_item_id: orderItemId,
    p_global_stock_id: globalStockId,
    p_quantity: quantity,
    p_search: opts.search?.trim() || null,
    p_limit: opts.limit ?? 50,
    p_offset: opts.offset ?? 0,
  });
  if (error) throw error;
  return parseStockPickMutationResult(data);
};

const listShopCustomerStocks = async (shopId: number, customerGroupId?: number | null) => {
  const { data, error } = await supabase.rpc('list_shop_customer_stocks', {
    p_shop_id: shopId,
    p_customer_group_id: customerGroupId ?? undefined,
  });
  if (error) throw error;
  return (data ?? []) as import('../types').ShopCustomerStockRow[];
};

const receiveShopCustomerStock = async (params: {
  shopId: number;
  customerGroupId: number;
  quantity: number;
  productId?: number | null;
  itemLabel?: string | null;
}) => {
  const { data, error } = await supabase.rpc('receive_shop_customer_stock', {
    p_shop_id: params.shopId,
    p_customer_group_id: params.customerGroupId,
    p_quantity: params.quantity,
    p_product_id: params.productId ?? undefined,
    p_item_label: params.itemLabel?.trim() || undefined,
  });
  if (error) throw error;
  return data as { success?: boolean; error?: string };
};

const listShopAutoGiftItems = async (shopId: number) => {
  const { data, error } = await supabase.rpc('list_shop_auto_gift_items', { p_shop_id: shopId });
  if (error) throw error;
  return (data ?? []) as import('../types').ShopAutoGiftItemRow[];
};

const upsertShopAutoGiftItem = async (shopId: number, payload: Record<string, unknown>) => {
  const { data, error } = await supabase.rpc('upsert_shop_auto_gift_item', {
    p_shop_id: shopId,
    p_payload: payload,
  });
  if (error) throw error;
  return data as { success?: boolean; error?: string };
};

const deleteShopAutoGiftItem = async (id: number) => {
  const { data, error } = await supabase.rpc('delete_shop_auto_gift_item', { p_id: id });
  if (error) throw error;
  return data as { success?: boolean; error?: string };
};

const addDropshipOrderGiftItem = async (params: {
  orderId: number;
  productId?: number | null;
  quantity: number;
  giftSource: 'stock' | 'customer_stock';
  giftCostAmount?: number;
  giftCostChargedTo?: 'reseller' | 'tenant' | null;
  shopCustomerStockId?: number | null;
}) => {
  const { data, error } = await supabase.rpc('add_dropship_order_gift_item', {
    p_order_id: params.orderId,
    p_product_id: params.productId ?? undefined,
    p_quantity: params.quantity,
    p_gift_source: params.giftSource,
    p_gift_cost_amount: params.giftCostAmount ?? 0,
    p_gift_cost_charged_to: params.giftCostChargedTo ?? null,
    p_gift_added_by: 'manual',
    p_shop_customer_stock_id: params.shopCustomerStockId ?? undefined,
  });
  if (error) throw error;
  return data as { success?: boolean; error?: string; order_item_id?: number };
};

const removeDropshipOrderGiftItem = async (orderItemId: number) => {
  const { data, error } = await supabase.rpc('remove_dropship_order_gift_item', {
    p_order_item_id: orderItemId,
  });
  if (error) throw error;
  return data as { success?: boolean; error?: string };
};

const updateDropshipOrderGiftItemCost = async (
  orderItemId: number,
  giftCostAmount: number,
  giftCostChargedTo: 'reseller' | 'tenant' | null,
) => {
  const { data, error } = await supabase.rpc('update_dropship_order_gift_item_cost', {
    p_order_item_id: orderItemId,
    p_gift_cost_amount: giftCostAmount,
    p_gift_cost_charged_to: giftCostChargedTo,
  });
  if (error) throw error;
  return data as { success?: boolean; error?: string };
};

const removeShopOrderItemStockPick = async (
  pickId: number,
  opts: { search?: string | null; limit?: number; offset?: number } = {},
): Promise<StockPickMutationResult> => {
  const { data, error } = await supabase.rpc('remove_shop_order_item_stock_pick', {
    p_pick_id: pickId,
    p_search: opts.search?.trim() || null,
    p_limit: opts.limit ?? 50,
    p_offset: opts.offset ?? 0,
  });
  if (error) throw error;
  return parseStockPickMutationResult(data);
};

const markShopOrderItemUnavailable = async (
  orderItemId: number,
  reason: string | null,
  addToDemandBucket = true,
) => {
  const { data, error } = await supabase.rpc('mark_shop_order_item_unavailable', {
    p_order_item_id: orderItemId,
    p_reason: reason,
    p_add_to_demand_bucket: addToDemandBucket,
  });
  if (error) throw error;
  return data as { success?: boolean };
};

const clearShopOrderItemUnavailable = async (orderItemId: number) => {
  const { data, error } = await supabase.rpc('clear_shop_order_item_unavailable', {
    p_order_item_id: orderItemId,
  });
  if (error) throw error;
  return data as { success?: boolean };
};

export type DropshipResellDiscountLineResolution = 'use_requested' | 'use_listed' | 'custom';

export type FinalizeDropshipResellDiscountLineInput = {
  order_item_id: number;
  resolution: DropshipResellDiscountLineResolution;
  approved_resell_amount?: number | null;
};

const finalizeDropshipResellDiscountReview = async (
  tenantId: number,
  orderId: number,
  lines: FinalizeDropshipResellDiscountLineInput[],
) => {
  const { data, error } = await supabase.rpc('finalize_dropship_resell_discount_review', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_lines: lines,
  });
  if (error) throw error;
  return data;
};

const cancelShopOrderDropship = async (orderId: number, reason: string | null) => {
  const { data, error } = await supabase.rpc('cancel_shop_order_dropship', {
    p_order_id: orderId,
    p_reason: reason,
  });
  if (error) throw error;
  const payload = data as {
    success?: boolean;
    error?: string;
    restock_summary?: { pick_rows_released?: number; reason?: string | null };
  };
  if (payload.success === false) {
    throw new Error(payload.error || 'Failed to cancel order');
  }
  return payload;
};

const cancelShopOrder = async (
  orderId: number,
  reason: string | null,
  keepDraftBills = false,
) => {
  const { data, error } = await supabase.rpc('cancel_shop_order', {
    p_order_id: orderId,
    p_reason: reason,
    p_keep_draft_bills: keepDraftBills,
  });
  if (error) throw error;
  const payload = data as {
    success?: boolean;
    error?: string;
    restock_summary?: { pick_rows_released?: number; reason?: string | null };
  };
  if (payload.success === false) {
    throw new Error(payload.error || 'Failed to cancel order');
  }
  return payload;
};

const recordDropshipRecipientCallNoAnswer = async (orderId: number) => {
  const { data, error } = await supabase.rpc('record_dropship_recipient_call_no_answer', {
    p_order_id: orderId,
  });
  if (error) throw error;
  const payload = data as {
    success?: boolean;
    error?: string;
    recipient_call_attempt_count?: number;
  };
  if (payload.success === false) {
    throw new Error(payload.error || 'Failed to log call attempt');
  }
  return payload;
};

const confirmDropshipRecipientCall = async (tenantId: number, orderId: number) => {
  const { data, error } = await supabase.rpc('confirm_dropship_recipient_call', {
    p_order_id: orderId,
    p_tenant_id: tenantId,
  });
  if (error) throw error;
  const payload = data as {
    success?: boolean;
    error?: string;
    new_status?: string;
    dropship_detail?: unknown;
  };
  if (payload.success === false) {
    throw new Error(payload.error || 'Failed to confirm recipient');
  }
  return payload;
};

const getCustomerShopOrder = async (
  tenantId: number,
  orderId: number,
): Promise<CustomerOrderDetail> => {
  const { data, error } = await supabase.rpc('get_customer_shop_order', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  });
  if (error) throw error;

  const payload = data as { order?: CustomerOrderDetail['order']; items?: ShopOrderItem[] } | null;
  if (!payload?.order) {
    throw new Error('Order not found');
  }

  const items: ShopOrderItem[] = (payload.items ?? []).map((item) => ({
    ...item,
    final_offer_amount: item.final_offer_amount ?? item.final_price_amount ?? null,
    procurement_pulled: item.procurement_pulled ?? false,
    returned_quantity: item.returned_quantity ?? 0,
  }));

  return { order: payload.order, items };
};

const placeShopOrderForProcurement = async (orderId: number): Promise<void> => {
  const { error } = await supabase.rpc('place_shop_order_for_procurement', {
    p_order_id: orderId,
  });
  if (error) throw error;
};

const fulfillShopOrderToInvoice = async (orderId: number): Promise<void> => {
  const { error } = await supabase.rpc('fulfill_shop_order_to_invoice', {
    p_order_id: orderId,
  });
  if (error) throw error;
};

const updateOrderHiddenFromCustomer = async (
  tenantId: number,
  orderId: number,
  hiddenFromCustomer: boolean,
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('update_shop_order_hidden_from_customer_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_hidden_from_customer: hiddenFromCustomer,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const updateOrderCharges = async (
  tenantId: number,
  orderId: number,
  payload: {
    delivery_charge_amount: number;
    deduct_delivery_from_margin: boolean;
    cod_charge_amount: number;
    deduct_cod_from_margin: boolean;
    print_charge_amount: number;
    deduct_print_from_margin: boolean;
    packing_charge_amount: number;
    deduct_packing_from_margin: boolean;
  },
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('update_shop_order_charges_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const deleteShopOrder = async (orderId: number): Promise<void> => {
  const { error } = await supabase.rpc('delete_shop_order', {
    p_order_id: orderId,
  });
  if (error) throw error;
};

export type DeleteShopOrdersForStaffResult = {
  deleted_count: number;
  deleted_ids: number[];
};

const deleteShopOrdersForStaff = async (
  tenantId: number,
  orderIds: number[],
): Promise<DeleteShopOrdersForStaffResult> => {
  if (!orderIds.length) {
    return { deleted_count: 0, deleted_ids: [] };
  }
  const { data, error } = await supabase.rpc('delete_shop_orders_for_staff', {
    p_tenant_id: tenantId,
    p_order_ids: orderIds,
  });
  if (error) throw error;
  const row = (data ?? {}) as Record<string, unknown>;
  const deletedIds = Array.isArray(row.deleted_ids)
    ? (row.deleted_ids as number[])
    : [];
  const deletedCount =
    typeof row.deleted_count === 'number' ? row.deleted_count : deletedIds.length;
  return { deleted_count: deletedCount, deleted_ids: deletedIds };
};

const isRpcMissingInSchemaCache = (error: { code?: string; message?: string } | null) => {
  if (!error) return false;
  if (error.code === 'PGRST202') return true;
  const msg = error.message ?? '';
  return msg.includes('schema cache') && msg.includes('Could not find the function');
};

const deleteShopOrderItemsForStaff = async (
  orderId: number,
  orderItemIds: number[],
): Promise<void> => {
  if (!orderItemIds.length) return;
  const bulk = await supabase.rpc('delete_shop_order_items_for_staff', {
    p_order_id: orderId,
    p_order_item_ids: orderItemIds,
  });
  if (!bulk.error) return;

  if (isRpcMissingInSchemaCache(bulk.error)) {
    for (const orderItemId of orderItemIds) {
      const one = await supabase.rpc('delete_shop_order_item', { p_order_item_id: orderItemId });
      if (one.error) throw one.error;
    }
    return;
  }
  throw bulk.error;
};

const processDropshipShopOrder = async (orderId: number): Promise<{ success: boolean; order_id?: number; new_status?: string; error?: string }> => {
  const { data, error } = await supabase.rpc('process_dropship_shop_order', {
    p_order_id: orderId,
  });
  if (error) throw error;
  return data as { success: boolean; order_id?: number; new_status?: string; error?: string };
};

const updateShopExtraAttributes = async (
  shopId: number,
  tenantId: number,
  description: string | null,
  categoryIds: number[],
): Promise<void> => {
  const { error } = await supabase
    .from('shops')
    .update({
      description,
      category_ids: categoryIds,
      updated_at: new Date().toISOString(),
    })
    .eq('id', shopId)
    .eq('tenant_id', tenantId);

  if (error) {
    throw error;
  }
};

const deleteShop = async (shopId: number, tenantId: number): Promise<void> => {
  const { error } = await supabase.rpc('delete_shop', {
    p_shop_id: shopId,
    p_tenant_id: tenantId,
  });

  if (error) {
    throw error;
  }
};

const updateOrderStatus = async (
  tenantId: number,
  orderId: number,
  status: string,
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('update_shop_order_status_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_status: status,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const getShopCurrencies = async (
  shopId: number,
): Promise<{ sell_currency_id: number | null; buy_currency_id: number | null }> => {
  const { data, error } = await supabase
    .from('shops')
    .select('sell_currency_id, buy_currency_id')
    .eq('id', shopId)
    .maybeSingle();
  if (error) return { sell_currency_id: null, buy_currency_id: null };
  return {
    sell_currency_id: data?.sell_currency_id ?? null,
    buy_currency_id: data?.buy_currency_id ?? null,
  };
};

const getShopSellCurrencyId = async (shopId: number): Promise<number | null> => {
  const currencies = await getShopCurrencies(shopId);
  return currencies.sell_currency_id;
};

const updateCatalogOrderRates = async (
  tenantId: number,
  orderId: number,
  payload: {
    conversion_rate?: number | null;
    cargo_rate?: number | null;
    profit_rate?: number | null;
    first_offer_rate?: number | null;
    final_offer_rate?: number | null;
    profit_basis?: 'purchase' | 'total_cost' | null;
  },
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('update_catalog_order_rates_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_payload: payload,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const staffStartCatalogProcurement = async (orderId: number): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('staff_start_catalog_procurement', {
    p_order_id: orderId,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const staffSetCatalogOrderedQty = async (
  orderId: number,
  items: Array<{ id: number; ordered_quantity: number }>,
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('staff_set_catalog_ordered_qty', {
    p_order_id: orderId,
    p_items: items,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const staffSetCatalogDeliveredQty = async (
  orderId: number,
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('staff_set_catalog_delivered_qty', {
    p_order_id: orderId,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const staffCloseCatalogProcurement = async (
  orderId: number,
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('staff_close_catalog_procurement', {
    p_order_id: orderId,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

const listCustomerOrderBacklogItems = async (
  tenantId: number,
  profileId: number,
): Promise<any[]> => {
  const { data, error } = await supabase.rpc('list_customer_order_backlog_items', {
    p_tenant_id: tenantId,
    p_profile_id: profileId,
  });
  if (error) throw error;
  return (data as any[] | null) ?? [];
};

const updateCatalogOrderItemForStaff = async (
  tenantId: number,
  orderId: number,
  itemId: number,
  payload: {
    product_weight_gm?: number | null;
    package_weight_gm?: number | null;
    weight_kg?: number | null;
    cost_price_amount?: number | null;
    staff_offer_amount?: number | null;
    is_first_offer_manual?: boolean | null;
    final_price_amount?: number | null;
    is_final_offer_manual?: boolean | null;
    customer_offer_amount?: number | null;
    customer_offer_currency_id?: number | null;
    confirmed_quantity?: number | null;
    quantity?: number | null;
  },
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('update_catalog_order_item_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_item_id: itemId,
    p_payload: payload,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

export type CatalogOrderItemStaffUpdatePayload = {
  product_weight_gm?: number | null;
  package_weight_gm?: number | null;
  weight_kg?: number | null;
  cost_price_amount?: number | null;
  staff_offer_amount?: number | null;
  is_first_offer_manual?: boolean | null;
  final_price_amount?: number | null;
  is_final_offer_manual?: boolean | null;
  customer_offer_amount?: number | null;
  customer_offer_currency_id?: number | null;
  confirmed_quantity?: number | null;
  quantity?: number | null;
};

const bulkUpdateCatalogOrderItemsForStaff = async (
  tenantId: number,
  orderId: number,
  updates: Array<{ item_id: number; payload: CatalogOrderItemStaffUpdatePayload }>,
): Promise<StaffShopOrderDetailResponse> => {
  const { data, error } = await supabase.rpc('bulk_update_catalog_order_items_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_updates: updates as unknown as Record<string, unknown>,
  });
  if (error) throw error;
  return parseStaffShopOrderDetailResponse(data);
};

/** Customer-scope inline edits (shop RLS). Staff catalog edits use updateCatalogOrderItemForStaff. */
const updateCatalogOrderItem = async (
  orderId: number,
  itemId: number,
  productId: number | null,
  payload: {
    product_weight_gm?: number | null;
    package_weight_gm?: number | null;
    weight_kg?: number | null;
    cost_price_amount?: number | null;
    staff_offer_amount?: number | null;
    is_first_offer_manual?: boolean | null;
    final_price_amount?: number | null;
    is_final_offer_manual?: boolean | null;
    customer_offer_amount?: number | null;
    customer_offer_currency_id?: number | null;
    confirmed_quantity?: number | null;
    quantity?: number | null;
  },
): Promise<void> => {
  const itemUpdates: Record<string, any> = {};
  if (payload.product_weight_gm !== undefined) itemUpdates.product_weight_gm = payload.product_weight_gm;
  if (payload.package_weight_gm !== undefined) itemUpdates.package_weight_gm = payload.package_weight_gm;
  if (payload.weight_kg !== undefined) itemUpdates.weight_kg = payload.weight_kg;
  if (payload.cost_price_amount !== undefined) itemUpdates.cost_price_amount = payload.cost_price_amount;
  if (payload.staff_offer_amount !== undefined) itemUpdates.staff_offer_amount = payload.staff_offer_amount;
  if (payload.is_first_offer_manual !== undefined) itemUpdates.is_first_offer_manual = payload.is_first_offer_manual;
  if (payload.customer_offer_amount !== undefined) itemUpdates.customer_offer_amount = payload.customer_offer_amount;
  if (payload.customer_offer_currency_id !== undefined) itemUpdates.customer_offer_currency_id = payload.customer_offer_currency_id;
  if (payload.final_price_amount !== undefined) itemUpdates.final_price_amount = payload.final_price_amount;
  if (payload.is_final_offer_manual !== undefined) itemUpdates.is_final_offer_manual = payload.is_final_offer_manual;
  if (payload.confirmed_quantity !== undefined) itemUpdates.confirmed_quantity = payload.confirmed_quantity;
  if (payload.quantity !== undefined) itemUpdates.quantity = payload.quantity;

  if (Object.keys(itemUpdates).length > 0) {
    const { error: itemErr } = await supabase
      .from('shop_order_items')
      .update(itemUpdates)
      .eq('id', itemId);
    if (itemErr) throw itemErr;
  }
};

export type ShopOrderBillItemCoverageRow = {
  order_item_id: number;
  target_quantity: number;
  billed_quantity: number;
  remaining_quantity: number;
  picked_quantity: number;
};

export type ShopOrderBillItemCoverageResult = {
  success?: boolean;
  error?: string;
  order_id?: number;
  bills_count?: number;
  items?: ShopOrderBillItemCoverageRow[];
};

const parseShopOrderBillItemCoverage = (raw: unknown): ShopOrderBillItemCoverageResult => {
  const payload = (raw ?? {}) as Record<string, unknown>;
  return {
    success: payload.success as boolean | undefined,
    error: typeof payload.error === 'string' ? payload.error : undefined,
    order_id: typeof payload.order_id === 'number' ? payload.order_id : undefined,
    bills_count: typeof payload.bills_count === 'number' ? payload.bills_count : undefined,
    items: Array.isArray(payload.items) ? (payload.items as ShopOrderBillItemCoverageRow[]) : [],
  };
};

const getShopOrderBillItemCoverage = async (
  tenantId: number,
  orderId: number,
): Promise<ShopOrderBillItemCoverageResult> => {
  const { data, error } = await supabase.rpc('get_shop_order_bill_item_coverage_for_staff', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
  });
  if (error) throw error;
  return parseShopOrderBillItemCoverage(data);
};

export type CreateCatalogShopOrderDraftBillResult = {
  success?: boolean;
  error?: string;
  invoice_id?: number;
  invoice_no?: string | null;
  invoice_status?: string | null;
  settlement_kind?: string | null;
  order_id?: number;
};

const createCatalogShopOrderWholesaleDraftBill = async (
  tenantId: number,
  orderId: number,
  settlementKind: 'take' | 'condition',
): Promise<CreateCatalogShopOrderDraftBillResult> => {
  const { data, error } = await supabase.rpc('create_catalog_shop_order_wholesale_draft_bill', {
    p_tenant_id: tenantId,
    p_order_id: orderId,
    p_settlement_kind: settlementKind,
  });
  if (error) throw error;
  return (data ?? {}) as CreateCatalogShopOrderDraftBillResult;
};

export type CreateShopOrderKernelDraftBillResult = {
  success: boolean;
  error?: string;
  bill_id?: number;
  invoice_no?: string | null;
  status?: string | null;
};

type ShopOrderKernelDraftBillSource = Pick<
  ShopOrder,
  'id' | 'profile_id' | 'recipient_name' | 'recipient_phone' | 'shipping_address'
>;

const createShopOrderKernelDraftBill = async (
  deskTenantId: number,
  order: ShopOrderKernelDraftBillSource,
): Promise<CreateShopOrderKernelDraftBillResult> => {
  if (order.profile_id == null || order.profile_id <= 0) {
    return { success: false, error: 'order billing profile is required' };
  }

  const { data: booksRaw, error: booksErr } = await supabase.rpc('resolve_books_tenant_id', {
    p_tenant_id: deskTenantId,
  });
  if (booksErr) throw booksErr;
  const booksTenantId = Number(booksRaw);
  if (!Number.isFinite(booksTenantId) || booksTenantId <= 0) {
    return { success: false, error: 'books tenant could not be resolved' };
  }

  const { data: mirrorRaw, error: mirrorErr } = await supabase.rpc(
    '_kernel_tenant_mirror_profile_id',
    { p_books_tenant_id: booksTenantId },
  );
  if (mirrorErr) throw mirrorErr;
  const tenantMirrorProfileId = Number(mirrorRaw);
  if (!Number.isFinite(tenantMirrorProfileId) || tenantMirrorProfileId <= 0) {
    return { success: false, error: 'tenant billing profile is required' };
  }

  const sourceKey = `catalog_wholesale:${crypto.randomUUID()}`;
  const payload = buildShopOrderKernelDraftBillPayload({
    booksTenantId,
    orderId: order.id,
    customerProfileId: order.profile_id,
    tenantMirrorProfileId,
    sourceKey,
    recipientName: order.recipient_name,
    recipientPhone: order.recipient_phone,
    recipientAddress: order.shipping_address,
  });

  const created = await moneyKernelRepository.createBill(payload);
  if (!created.bill_id) {
    return { success: false, error: created.error ?? 'rpc_create_bill failed' };
  }
  if (created.status && created.status !== 'draft') {
    return { success: false, error: 'bill was not created as draft' };
  }

  return {
    success: true,
    bill_id: created.bill_id,
    invoice_no: created.invoice_no ?? null,
    status: created.status ?? 'draft',
  };
};

const parseCatalogBillLineMeta = (rawMeta: unknown): Record<string, unknown> | null => {
  if (rawMeta && typeof rawMeta === 'object' && !Array.isArray(rawMeta)) {
    return rawMeta as Record<string, unknown>;
  }
  if (typeof rawMeta === 'string' && rawMeta.trim()) {
    try {
      const parsed = JSON.parse(rawMeta) as unknown;
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        return parsed as Record<string, unknown>;
      }
    } catch {
      return null;
    }
  }
  return null;
};

const mapCatalogBillLineRows = (
  lines: Array<Record<string, unknown>> | undefined,
): CatalogBillLineSourceRow[] =>
  (lines ?? []).map((row) => {
    const rawKind = typeof row.item_kind === 'string' ? row.item_kind.trim().toLowerCase() : '';
    const item_kind = rawKind === 'charge' ? 'charge' : 'stock';
    return {
      id: row.id == null ? null : Number(row.id),
      item_kind,
      global_stock_id: row.global_stock_id == null ? null : Number(row.global_stock_id),
      name_snapshot: (row.name_snapshot as string | null | undefined) ?? null,
      quantity: Number(row.quantity ?? 0),
      sell_price_amount: Number(row.sell_price_amount ?? 0),
      line_total_amount: Number(row.line_total_amount ?? 0),
      shipment_item_id: row.shipment_item_id == null ? null : Number(row.shipment_item_id),
      shipment_id: row.shipment_id == null ? null : Number(row.shipment_id),
      shipment_name: typeof row.shipment_name === 'string' ? row.shipment_name : null,
      product_id: row.product_id == null ? null : Number(row.product_id),
      source_entity: (row.source_entity as string | null | undefined) ?? null,
      source_id: (row.source_id as string | null | undefined) ?? null,
      line_meta: parseCatalogBillLineMeta(row.line_meta),
    } satisfies CatalogBillLineSourceRow;
  });

const loadCatalogDraftBillLineRows = async (billId: number): Promise<CatalogBillLineSourceRow[]> => {
  const { data, error } = await supabase.rpc('list_catalog_draft_bill_lines', {
    p_bill_id: billId,
  });
  if (error) throw error;
  const payload = (data ?? {}) as {
    success?: boolean;
    error?: string;
    lines?: Array<Record<string, unknown>>;
  };
  if (!payload.success) {
    throw new Error(payload.error ?? 'list_catalog_draft_bill_lines failed');
  }
  return mapCatalogBillLineRows(payload.lines);
};

export type CatalogBillStockQtyLine = {
  global_stock_id: number;
  quantity: number;
};

export type CatalogBillStockQtysResult = {
  success: boolean;
  error?: string;
  bill_id?: number;
  catalogLines: CatalogBillLineSourceRow[];
  coverage: ShopOrderBillItemCoverageResult;
  pick_list?: unknown;
};

const setCatalogDraftBillStockQtys = async (params: {
  deskTenantId: number;
  billId: number;
  orderItemId: number;
  lines: CatalogBillStockQtyLine[];
}): Promise<CatalogBillStockQtysResult> => {
  const { data, error } = await supabase.rpc('set_catalog_draft_bill_stock_qtys', {
    p_tenant_id: params.deskTenantId,
    p_bill_id: params.billId,
    p_order_item_id: params.orderItemId,
    p_lines: params.lines,
  });
  if (error) throw error;
  const payload = (data ?? {}) as Record<string, unknown>;
  if (!payload.success) {
    throw new Error(
      typeof payload.error === 'string' ? payload.error : 'set_catalog_draft_bill_stock_qtys failed',
    );
  }
  const catalogPayload = (payload.catalog_bill_lines ?? {}) as {
    lines?: Array<Record<string, unknown>>;
  };
  return {
    success: true,
    bill_id: typeof payload.bill_id === 'number' ? payload.bill_id : params.billId,
    catalogLines: mapCatalogBillLineRows(catalogPayload.lines),
    coverage: parseShopOrderBillItemCoverage(payload.coverage),
    pick_list: payload.pick_list,
  };
};

const syncCatalogDraftBillKernelLines = async (
  booksTenantId: number,
  billId: number,
  kernelLines: Record<string, unknown>[],
  metaPatch?: Record<string, unknown>,
) => {
  const updated = await moneyKernelRepository.updateDraftBillV2(booksTenantId, billId, {
    lines: kernelLinesToJson(kernelLines),
    currency_code: 'BDT',
    ...(metaPatch ? { meta: metaPatch as import('src/types/database.types').Json } : {}),
  });
  if (!updated.bill_id) {
    throw new Error(updated.error ?? 'rpc_update_draft_bill_v2 failed');
  }
};

const appendCatalogDraftBillChargeLine = async (params: {
  booksTenantId: number;
  billId: number;
  description: string;
  amount: number;
}): Promise<void> => {
  const existingRows = await loadCatalogDraftBillLineRows(params.billId);
  const kernelLines = existingRows.map(catalogBillLineRowToKernelLine);
  const chargeLine = buildCatalogBillChargeKernelLine(params.description, params.amount);
  await syncCatalogDraftBillKernelLines(params.booksTenantId, params.billId, [...kernelLines, chargeLine]);
};

const removeCatalogDraftBillChargeLine = async (params: {
  booksTenantId: number;
  billId: number;
  lineId: number;
}): Promise<void> => {
  const existingRows = await loadCatalogDraftBillLineRows(params.billId);
  const target = existingRows.find((r) => isCatalogBillChargeLine(r) && Number(r.id) === params.lineId);
  if (!target) {
    throw new Error('Charge line not found');
  }
  const kernelLines = existingRows
    .filter((r) => !(isCatalogBillChargeLine(r) && Number(r.id) === params.lineId))
    .map(catalogBillLineRowToKernelLine);
  await syncCatalogDraftBillKernelLines(params.booksTenantId, params.billId, kernelLines);
};

export type CatalogDraftBillSettlement = {
  settlement_kind: 'take' | 'condition';
  invoice_status: string | null;
};

const parseCatalogBillSettlementKind = (
  raw: string | null | undefined,
): 'take' | 'condition' => (raw === 'condition' ? 'condition' : 'take');

const getCatalogDraftBillSettlement = async (
  deskTenantId: number,
  billId: number,
): Promise<CatalogDraftBillSettlement> => {
  const { data, error } = await supabase.rpc('get_catalog_shop_order_bill_summary', {
    p_tenant_id: deskTenantId,
    p_bill_id: billId,
  });
  if (error) throw error;
  const payload = (data ?? {}) as {
    success?: boolean;
    error?: string;
    settlement_kind?: string | null;
    invoice_status?: string | null;
  };
  if (!payload.success) {
    throw new Error(payload.error ?? 'get_catalog_shop_order_bill_summary failed');
  }
  return {
    settlement_kind: parseCatalogBillSettlementKind(payload.settlement_kind),
    invoice_status: payload.invoice_status ?? null,
  };
};

export type PatchCatalogDraftBillSettlementResult = {
  success?: boolean;
  error?: string;
  bill_id?: number;
  settlement_kind?: 'take' | 'condition';
};

const patchCatalogDraftBillSettlement = async (
  deskTenantId: number,
  billId: number,
  settlementKind: 'take' | 'condition',
): Promise<PatchCatalogDraftBillSettlementResult> => {
  const { data, error } = await supabase.rpc('patch_catalog_draft_bill_settlement', {
    p_tenant_id: deskTenantId,
    p_bill_id: billId,
    p_settlement_kind: settlementKind,
  });
  if (error) throw error;
  return (data ?? {}) as PatchCatalogDraftBillSettlementResult;
};

type ResolvedOrderItemStockPick = { pickId: number; pickedQty: number };

const getOrderItemStockPick = async (
  orderItemId: number,
  globalStockId: number,
): Promise<ResolvedOrderItemStockPick | null> => {
  const { data, error } = await supabase
    .from('shop_order_item_stock_picks')
    .select('id, quantity')
    .eq('order_item_id', orderItemId)
    .eq('global_stock_id', globalStockId)
    .maybeSingle();
  if (error) throw error;
  if (!data?.id) return null;
  return {
    pickId: Number(data.id),
    pickedQty: Math.max(0, Math.trunc(Number(data.quantity ?? 0))),
  };
};

const resolveOrderItemStockPick = async (
  orderItemId: number,
  stockRow: OrderItemPickStockRow,
  billLinePickId?: number,
): Promise<ResolvedOrderItemStockPick | null> => {
  const rowPickId = Number(stockRow.pick_id ?? 0);
  const rowPicked = Math.max(0, Math.trunc(Number(stockRow.already_picked ?? 0)));
  if (rowPickId > 0) {
    return { pickId: rowPickId, pickedQty: rowPicked };
  }
  const fromDb = await getOrderItemStockPick(orderItemId, stockRow.global_stock_id);
  if (fromDb) return fromDb;
  if (billLinePickId != null && billLinePickId > 0) {
    return { pickId: billLinePickId, pickedQty: rowPicked };
  }
  return null;
};

/** Add warehouse hold only when existing pick qty is below the bill line qty needed. */
const ensureCatalogBillStockPick = async (
  orderItemId: number,
  stockRow: OrderItemPickStockRow,
  billLineQty: number,
  billLinePickId?: number,
): Promise<{ pickId: number; pickRes?: StockPickMutationResult }> => {
  const target = Math.max(1, Math.trunc(billLineQty));
  const resolved = await resolveOrderItemStockPick(orderItemId, stockRow, billLinePickId);
  if (resolved && resolved.pickedQty >= target) {
    return { pickId: resolved.pickId };
  }

  const existingPickId = resolved?.pickId ?? 0;
  const existingPicked = resolved?.pickedQty ?? 0;
  const addQty = existingPickId > 0 && existingPicked > 0 ? target - existingPicked : target;
  if (addQty <= 0 && existingPickId > 0) {
    return { pickId: existingPickId };
  }

  const pickRes = await addShopOrderItemStockPick(orderItemId, stockRow.global_stock_id, addQty);
  if (!pickRes.success) {
    throw new Error('Pick failed');
  }
  const pickId = pickRes.pick_id ?? existingPickId;
  if (pickId <= 0) {
    throw new Error('Pick id missing');
  }
  return { pickId, pickRes };
};

const syncCatalogBillKernelLineQty = async (params: {
  booksTenantId: number;
  billId: number;
  orderItem: ShopOrderItem;
  stockRow: OrderItemPickStockRow;
  productId: number;
  stockId: number;
  targetQty: number;
  pickId: number;
  existingRows?: CatalogBillLineSourceRow[];
}): Promise<void> => {
  const existingRows = params.existingRows ?? (await loadCatalogDraftBillLineRows(params.billId));
  const kernelLines = existingRows.map(catalogBillLineRowToKernelLine);
  const match = findCatalogBillLineForProductStock(
    existingRows,
    params.productId,
    params.stockId,
    params.orderItem.id,
  );

  if (match && params.targetQty > 0) {
    const updated = setCatalogKernelLineQtyAbsolute(
      kernelLines,
      params.orderItem.id,
      params.stockId,
      params.targetQty,
      {
        shop_order_item_id: params.orderItem.id,
        shop_order_item_stock_pick_id: params.pickId,
        source_global_stock_id: params.stockId,
      },
    );
    await syncCatalogDraftBillKernelLines(params.booksTenantId, params.billId, updated);
    return;
  }

  if (params.targetQty <= 0) {
    const without = removeCatalogKernelLineForProductStock(
      kernelLines,
      params.productId,
      params.stockId,
      params.orderItem.id,
    );
    await syncCatalogDraftBillKernelLines(params.booksTenantId, params.billId, without);
    return;
  }

  const newLine = buildCatalogBillKernelLineFromPick({
    orderItem: params.orderItem,
    stockRow: params.stockRow,
    quantity: params.targetQty,
    pickId: params.pickId,
    billStockId: params.stockId,
  });
  const merged = mergeCatalogPickIntoKernelLines(
    kernelLines,
    params.orderItem.id,
    params.stockId,
    newLine,
  );
  await syncCatalogDraftBillKernelLines(params.booksTenantId, params.billId, merged);
};

const appendCatalogDraftBillLineFromPick = async (params: {
  booksTenantId: number;
  billId: number;
  orderItem: ShopOrderItem;
  stockRow: OrderItemPickStockRow;
  quantity: number;
}): Promise<StockPickMutationResult> => {
  const { pickId, pickRes } = await ensureCatalogBillStockPick(
    params.orderItem.id,
    params.stockRow,
    params.quantity,
    undefined,
  );
  const resolvedPickRes: StockPickMutationResult = pickRes ?? { success: true, pick_id: pickId };

  await syncCatalogBillKernelLineQty({
    booksTenantId: params.booksTenantId,
    billId: params.billId,
    orderItem: params.orderItem,
    stockRow: { ...params.stockRow, pick_id: pickId, already_picked: params.quantity },
    productId: Number(params.orderItem.product_id ?? 0),
    stockId: Number(params.stockRow.global_stock_id),
    targetQty: params.quantity,
    pickId,
  });
  return resolvedPickRes;
};

const removeCatalogDraftBillLineFromPick = async (params: {
  booksTenantId: number;
  billId: number;
  pickId: number;
}): Promise<StockPickMutationResult> => {
  const pickRes = await removeShopOrderItemStockPick(params.pickId);
  if (!pickRes.success) {
    throw new Error('Remove pick failed');
  }
  const existingRows = await loadCatalogDraftBillLineRows(params.billId);
  const kernelLines = kernelLinesWithoutStockPick(
    existingRows.map(catalogBillLineRowToKernelLine),
    params.pickId,
  );
  await syncCatalogDraftBillKernelLines(params.booksTenantId, params.billId, kernelLines);
  return pickRes;
};

const setCatalogDraftBillLineQtyFromStock = async (params: {
  booksTenantId: number;
  billId: number;
  orderItem: ShopOrderItem;
  stockRow: OrderItemPickStockRow;
  quantity: number | null | undefined;
}): Promise<StockPickMutationResult | { success: true; noop?: true }> => {
  const raw = params.quantity;
  const parsed =
    raw == null || String(raw).trim() === '' ? 0 : Math.trunc(Number(raw));
  const targetQty = Number.isFinite(parsed) && parsed > 0 ? parsed : 0;

  const existingRows = await loadCatalogDraftBillLineRows(params.billId);
  const productId = Number(params.orderItem.product_id ?? 0);
  const stockId = Number(params.stockRow.global_stock_id);
  const match = findCatalogBillLineForProductStock(
    existingRows,
    productId,
    stockId,
    params.orderItem.id,
  );
  const currentQty = match ? Number(match.quantity ?? 0) : 0;
  const pickId = match ? Number(match.line_meta?.shop_order_item_stock_pick_id ?? 0) : 0;

  if (targetQty === 0) {
    await syncCatalogBillKernelLineQty({
      booksTenantId: params.booksTenantId,
      billId: params.billId,
      orderItem: params.orderItem,
      stockRow: params.stockRow,
      productId,
      stockId,
      targetQty: 0,
      pickId: pickId > 0 ? pickId : 0,
      existingRows,
    });
    return { success: true };
  }

  if (targetQty === currentQty) return { success: true, noop: true };

  const { pickId: nextPickId, pickRes } = await ensureCatalogBillStockPick(
    params.orderItem.id,
    params.stockRow,
    targetQty,
    pickId > 0 ? pickId : undefined,
  );

  await syncCatalogBillKernelLineQty({
    booksTenantId: params.booksTenantId,
    billId: params.billId,
    orderItem: params.orderItem,
    stockRow: params.stockRow,
    productId,
    stockId,
    targetQty,
    pickId: nextPickId,
    existingRows,
  });

  return pickRes ?? { success: true, pick_id: nextPickId };
};

export type BulkFifoPickCatalogDraftBillResult = {
  success?: boolean;
  error?: string;
  bill_id?: number;
  shortfalls?: Array<{ order_item_id: number; remaining: number }>;
};

export type BulkClearCatalogDraftBillPicksResult = {
  success?: boolean;
  error?: string;
  bill_id?: number;
  released_pick_ids?: number[];
};

const bulkFifoPickCatalogDraftBill = async (params: {
  deskTenantId: number;
  billId: number;
  orderItemIds: number[];
}): Promise<BulkFifoPickCatalogDraftBillResult> => {
  const { data, error } = await supabase.rpc('bulk_fifo_pick_catalog_draft_bill', {
    p_tenant_id: params.deskTenantId,
    p_bill_id: params.billId,
    p_order_item_ids: params.orderItemIds,
  });
  if (error) throw error;
  const payload = (data ?? {}) as BulkFifoPickCatalogDraftBillResult;
  if (!payload.success) {
    throw new Error(payload.error ?? 'bulk_fifo_pick_catalog_draft_bill failed');
  }
  return payload;
};

const bulkClearCatalogDraftBillPicks = async (params: {
  deskTenantId: number;
  billId: number;
  orderItemIds: number[];
}): Promise<BulkClearCatalogDraftBillPicksResult> => {
  const { data, error } = await supabase.rpc('bulk_clear_catalog_draft_bill_picks', {
    p_tenant_id: params.deskTenantId,
    p_bill_id: params.billId,
    p_order_item_ids: params.orderItemIds,
  });
  if (error) throw error;
  const payload = (data ?? {}) as BulkClearCatalogDraftBillPicksResult;
  if (!payload.success) {
    throw new Error(payload.error ?? 'bulk_clear_catalog_draft_bill_picks failed');
  }
  return payload;
};

/** Release picks on draft bill lines (held → sellable), then delete the kernel draft. */
const deleteCatalogShopOrderDraftBill = async (billId: number): Promise<void> => {
  const { data, error } = await supabase.rpc('delete_catalog_shop_order_draft_bill', {
    p_bill_id: billId,
  });
  if (error) throw error;
  const payload = (data ?? {}) as { success?: boolean };
  if (!payload.success) {
    throw new Error('Failed to delete catalog draft bill');
  }
};

const recalcShopDisplayQuantities = async (shopId: number): Promise<number> => {
  const { data, error } = await supabase.rpc('recalc_shop_display_quantities', {
    p_shop_id: shopId,
  });
  if (error) throw error;
  return Number(data ?? 0);
};

export interface ShopOrderVendorStatusRow {
  vendor_code: string | null;
  vendor_name: string;
  confirmed: number;
}

export interface ShopOrdersDashboardSummary {
  submitted: number;
  countered: number;
  confirmed: number;
  attention_total: number;
  priced: number;
  final_offered: number;
  with_customer_total: number;
  by_vendor: ShopOrderVendorStatusRow[];
}

export interface DropshipOrdersDashboardSummary {
  confirmed: number;
  processing: number;
  ready_for_pickup: number;
  shipped: number;
  delivered: number;
  returned: number;
  in_pipeline_total: number;
  awaiting_payout_total: number;
}

export async function getShopOrdersDashboardSummary(
  tenantId: number,
): Promise<ShopOrdersDashboardSummary> {
  const { data, error } = await (supabase.rpc as unknown as (
    fn: string,
    args: Record<string, unknown>,
  ) => Promise<{ data: Record<string, unknown> | null; error: Error | null }>)(
    'rpc_shop_orders_dashboard_summary',
    { p_tenant_id: tenantId },
  );
  if (error) throw error;
  const rawVendors = Array.isArray(data?.by_vendor) ? (data.by_vendor as Record<string, unknown>[]) : [];
  return {
    submitted: Number(data?.submitted ?? 0),
    countered: Number(data?.countered ?? 0),
    confirmed: Number(data?.confirmed ?? 0),
    attention_total: Number(data?.attention_total ?? 0),
    priced: Number(data?.priced ?? 0),
    final_offered: Number(data?.final_offered ?? 0),
    with_customer_total: Number(data?.with_customer_total ?? 0),
    by_vendor: rawVendors.map((v) => ({
      vendor_code: v.vendor_code == null ? null : String(v.vendor_code),
      vendor_name: String(v.vendor_name ?? 'Multi-vendor / Other'),
      confirmed: Number(v.confirmed ?? 0),
    })),
  };
}

export async function getDropshipOrdersDashboardSummary(
  tenantId: number,
): Promise<DropshipOrdersDashboardSummary> {
  const { data, error } = await (supabase.rpc as unknown as (
    fn: string,
    args: Record<string, unknown>,
  ) => Promise<{ data: Record<string, unknown> | null; error: Error | null }>)(
    'rpc_dropship_orders_dashboard_summary',
    { p_tenant_id: tenantId },
  );
  if (error) throw error;
  return {
    confirmed: Number(data?.confirmed ?? 0),
    processing: Number(data?.processing ?? 0),
    ready_for_pickup: Number(data?.ready_for_pickup ?? 0),
    shipped: Number(data?.shipped ?? 0),
    delivered: Number(data?.delivered ?? 0),
    returned: Number(data?.returned ?? 0),
    in_pipeline_total: Number(data?.in_pipeline_total ?? 0),
    awaiting_payout_total: Number(data?.awaiting_payout_total ?? 0),
  };
}

export const shopOrderRepository = {
  listShops,
  listShopsAppPage,
  getShopSetupBundle,
  getShopCustomerAccessPage,
  getShop,
  upsertShop,
  recalcShopDisplayQuantities,
  deleteShop,
  updateShopExtraAttributes,
  browseShopCatalog,
  browseShopCatalogForAdmin,
  searchShopCatalog,
  getShopCatalogProduct,
  listRelatedShopCatalogProducts,
  listCustomerShops,
  submitShopOrderFromCart,
  staffPriceShopOrder,
  staffFinalizeCatalogPrices,
  customerCounterOffer,
  staffCounterOffer,
  confirmShopOrder,
  customerConfirmShopOrder,
  staffStartCatalogProcurement,
  staffSetCatalogOrderedQty,
  staffSetCatalogDeliveredQty,
  staffCloseCatalogProcurement,
  listCustomerOrderBacklogItems,
  listCustomerShopOrders,
  listShopOrdersStaffPage,
  getShopOrdersDashboardSummary,
  getDropshipOrdersDashboardSummary,
  listDropshipShopOrdersForStaff,
  getShopOrderById,
  getDropshipOrderDetailV2,
  getDropshipManagementOrder,
  saveDropshipSettlementDraft,
  saveDropshipManagementListSettlement,
  previewDropshipDeliverBillNotes,
  markDropshipOrderDelivered,
  markDropshipOrderReturnedFromSettlement,
  issueDropshipTenantB2bInvoice,
  issueDropshipCourierArForOrder,
  shipDropshipOrderAndIssueMerchantBill,
  recordDropshipCourierBankTransfer,
  transferDropshipResellerProfit,
  saveDropshipProcessingDesk,
  buildDropshipReadyForPickupDeskPayload,
  commitDropshipReadyForPickupBundle,
  listStockForOrderItemPick,
  listShopOrderBillLinesForProductStock,
  addShopOrderItemStockPick,
  removeShopOrderItemStockPick,
  getShopOrderBillItemCoverage,
  createCatalogShopOrderWholesaleDraftBill,
  createShopOrderKernelDraftBill,
  loadCatalogDraftBillLineRows,
  getCatalogDraftBillSettlement,
  patchCatalogDraftBillSettlement,
  appendCatalogDraftBillLineFromPick,
  removeCatalogDraftBillLineFromPick,
  setCatalogDraftBillLineQtyFromStock,
  setCatalogDraftBillStockQtys,
  bulkFifoPickCatalogDraftBill,
  bulkClearCatalogDraftBillPicks,
  appendCatalogDraftBillChargeLine,
  removeCatalogDraftBillChargeLine,
  deleteCatalogShopOrderDraftBill,
  markShopOrderItemUnavailable,
  clearShopOrderItemUnavailable,
  finalizeDropshipResellDiscountReview,
  cancelShopOrderDropship,
  cancelShopOrder,
  recordDropshipRecipientCallNoAnswer,
  confirmDropshipRecipientCall,
  getCustomerShopOrder,
  placeShopOrderForProcurement,
  fulfillShopOrderToInvoice,
  deleteShopOrder,
  deleteShopOrdersForStaff,
  deleteShopOrderItemsForStaff,
  updateOrderCharges,
  updateOrderHiddenFromCustomer,
  processDropshipShopOrder,
  updateOrderStatus,
  getShopCurrencies,
  getShopSellCurrencyId,
  updateCatalogOrderRates,
  updateCatalogOrderItem,
  updateCatalogOrderItemForStaff,
  bulkUpdateCatalogOrderItemsForStaff,
  listShopCustomerStocks,
  receiveShopCustomerStock,
  listShopAutoGiftItems,
  upsertShopAutoGiftItem,
  deleteShopAutoGiftItem,
  addDropshipOrderGiftItem,
  removeDropshipOrderGiftItem,
  updateDropshipOrderGiftItemCost,
};




