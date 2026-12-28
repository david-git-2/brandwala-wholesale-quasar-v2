import { supabase } from 'src/boot/supabase';
import { assertPbcItemQtyAndPrice } from '../utils/pbcItemQtyPrice';

import type {
  ProductBasedCostingFile,
  ProductBasedCostingFileListInput,
  ProductBasedCostingFileListPage,
  ProductBasedCostingFileListRow,
  ProductBasedCostingFileCreateInput,
  ProductBasedCostingFileUpdateInput,
  ProductBasedCostingItem,
  ProductBasedCostingItemCreateInput,
  ProductBasedCostingItemListInput,
  ProductBasedCostingItemListPage,
  ProductBasedCostingItemUpdateInput,
  PbcItemProductCatalog,
  PbcFileDetailsBundlePage,
  PbcFileDetailsBundleProductCatalogRow,
} from '../types';

const PBC_FILE_STATUSES = new Set([
  'pending',
  'offered',
  'confirmed',
  'procuring',
  'dispatch',
  'delivered',
  'closed',
  'cancelled',
]);

const PBC_STATUS_ALIASES: Record<string, string> = {
  placing_order: 'procuring',
  packed: 'dispatch',
  ready_for_shipment: 'dispatch',
  invoicing: 'delivered',
  completed: 'closed',
};

const canonicalPbcFileStatus = (value: string | null | undefined) => {
  const raw = normalizeText(value);
  if (!raw) return raw;
  const mapped = PBC_STATUS_ALIASES[raw.toLowerCase()] ?? raw.toLowerCase();
  if (!PBC_FILE_STATUSES.has(mapped)) {
    throw new Error(`Unknown costing file status: ${raw}`);
  }
  return mapped;
};

const normalizeText = (value: string | null | undefined) => {
  if (typeof value !== 'string') {
    return value ?? null;
  }

  const trimmed = value.trim();

  return trimmed.length > 0 ? trimmed : null;
};

const buildProductBasedCostingFileCreatePayload = (
  payload: ProductBasedCostingFileCreateInput,
) => ({
  tenant_id: payload.tenant_id ?? null,
  name: normalizeText(payload.name),
  customer_group_id: payload.customer_group_id ?? null,
  note: normalizeText(payload.note),
  vendor_code: normalizeText(payload.vendor_code),
  market_code: normalizeText(payload.market_code),
  cargo_rate_kg_gbp: payload.cargo_rate_kg_gbp ?? null,
  profit_rate: payload.profit_rate ?? null,
  vat_rate: payload.vat_rate ?? null,
  offer_pricing_mode: payload.offer_pricing_mode ?? 'landed_cost_plus',
  conversion_rate: payload.conversion_rate ?? null,
  status: canonicalPbcFileStatus(payload.status),
  default_shipment_id: payload.default_shipment_id ?? null,
  buy_currency_id: payload.buy_currency_id ?? null,
  sell_currency_id: payload.sell_currency_id ?? null,
  vendor_shipping_charge: payload.vendor_shipping_charge ?? 0,
  vendor_tax_charge: payload.vendor_tax_charge ?? 0,
  vendor_other_charge: payload.vendor_other_charge ?? 0,
  vendor_charges_distributed_total: payload.vendor_charges_distributed_total ?? null,
  vendor_charges_distributed_qty: payload.vendor_charges_distributed_qty ?? null,
  vendor_charges_distributed_at: payload.vendor_charges_distributed_at ?? null,
});

const buildProductBasedCostingFileUpdatePayload = (
  payload: Omit<ProductBasedCostingFileUpdateInput, 'id'>,
) => {
  const updatePayload: Record<string, unknown> = {};

  if (payload.tenant_id !== undefined) {
    updatePayload.tenant_id = payload.tenant_id;
  }

  if (payload.name !== undefined) {
    updatePayload.name = normalizeText(payload.name);
  }

  if (payload.customer_group_id !== undefined) {
    updatePayload.customer_group_id = payload.customer_group_id;
  }

  if (payload.note !== undefined) {
    updatePayload.note = normalizeText(payload.note);
  }

  if (payload.vendor_code !== undefined) {
    updatePayload.vendor_code = normalizeText(payload.vendor_code);
  }

  if (payload.market_code !== undefined) {
    updatePayload.market_code = normalizeText(payload.market_code);
  }

  if (payload.cargo_rate_kg_gbp !== undefined) {
    updatePayload.cargo_rate_kg_gbp = payload.cargo_rate_kg_gbp;
  }

  if (payload.profit_rate !== undefined) {
    updatePayload.profit_rate = payload.profit_rate;
  }

  if (payload.vat_rate !== undefined) {
    updatePayload.vat_rate = payload.vat_rate;
  }

  if (payload.offer_pricing_mode !== undefined) {
    updatePayload.offer_pricing_mode = payload.offer_pricing_mode;
  }

  if (payload.conversion_rate !== undefined) {
    updatePayload.conversion_rate = payload.conversion_rate;
  }

  if (payload.status !== undefined) {
    updatePayload.status = canonicalPbcFileStatus(payload.status);
  }

  if (payload.default_shipment_id !== undefined) {
    updatePayload.default_shipment_id = payload.default_shipment_id;
  }

  if (payload.buy_currency_id !== undefined) {
    updatePayload.buy_currency_id = payload.buy_currency_id;
  }

  if (payload.sell_currency_id !== undefined) {
    updatePayload.sell_currency_id = payload.sell_currency_id;
  }

  if (payload.vendor_shipping_charge !== undefined) {
    updatePayload.vendor_shipping_charge = payload.vendor_shipping_charge;
  }

  if (payload.vendor_tax_charge !== undefined) {
    updatePayload.vendor_tax_charge = payload.vendor_tax_charge;
  }

  if (payload.vendor_other_charge !== undefined) {
    updatePayload.vendor_other_charge = payload.vendor_other_charge;
  }

  if (payload.vendor_charges_distributed_total !== undefined) {
    updatePayload.vendor_charges_distributed_total = payload.vendor_charges_distributed_total;
  }

  if (payload.vendor_charges_distributed_qty !== undefined) {
    updatePayload.vendor_charges_distributed_qty = payload.vendor_charges_distributed_qty;
  }

  if (payload.vendor_charges_distributed_at !== undefined) {
    updatePayload.vendor_charges_distributed_at = payload.vendor_charges_distributed_at;
  }

  return updatePayload;
};

const buildProductBasedCostingItemCreatePayload = (
  payload: ProductBasedCostingItemCreateInput,
) => ({
  product_based_costing_file_id: payload.product_based_costing_file_id ?? null,
  name: normalizeText(payload.name),
  image_url: normalizeText(payload.image_url),
  note: normalizeText(payload.note),
  quantity: payload.quantity ?? null,
  barcode: normalizeText(payload.barcode),
  product_code: normalizeText(payload.product_code),
  brand: normalizeText(payload.brand),
  vendor_code: normalizeText(payload.vendor_code),
  market_code: normalizeText(payload.market_code),
  web_link: normalizeText(payload.web_link),
  price_gbp: payload.price_gbp ?? null,
  net_price_gbp: payload.net_price_gbp ?? null,
  product_weight: payload.product_weight ?? null,
  package_weight: payload.package_weight ?? null,
  offer_price: payload.offer_price ?? null,
  is_offer_price_manual: payload.is_offer_price_manual ?? false,
  product_id: payload.product_id,
  input_type: normalizeText(payload.input_type),
  assigned_shipment_id: payload.assigned_shipment_id ?? null,
});

const sanitizeNumeric = (value: unknown): number | null => {
  if (value === null || value === undefined || value === '') return null;
  const num = Number(value);
  return Number.isFinite(num) ? num : null;
};

const buildProductBasedCostingItemUpdatePayload = (
  payload: Omit<ProductBasedCostingItemUpdateInput, 'id'>,
) => {
  const updatePayload: Record<string, unknown> = {};

  if (payload.product_based_costing_file_id !== undefined) {
    updatePayload.product_based_costing_file_id = payload.product_based_costing_file_id;
  }

  if (payload.name !== undefined) {
    updatePayload.name = normalizeText(payload.name);
  }

  if (payload.image_url !== undefined) {
    updatePayload.image_url = normalizeText(payload.image_url);
  }

  if (payload.note !== undefined) {
    updatePayload.note = normalizeText(payload.note);
  }

  if (payload.quantity !== undefined) {
    updatePayload.quantity = sanitizeNumeric(payload.quantity);
  }

  if (payload.barcode !== undefined) {
    updatePayload.barcode = normalizeText(payload.barcode);
  }

  if (payload.product_code !== undefined) {
    updatePayload.product_code = normalizeText(payload.product_code);
  }

  if (payload.brand !== undefined) {
    updatePayload.brand = normalizeText(payload.brand);
  }

  if (payload.vendor_code !== undefined) {
    updatePayload.vendor_code = normalizeText(payload.vendor_code);
  }

  if (payload.market_code !== undefined) {
    updatePayload.market_code = normalizeText(payload.market_code);
  }

  if (payload.web_link !== undefined) {
    updatePayload.web_link = normalizeText(payload.web_link);
  }

  if (payload.price_gbp !== undefined) {
    updatePayload.price_gbp = sanitizeNumeric(payload.price_gbp);
  }

  if (payload.net_price_gbp !== undefined) {
    updatePayload.net_price_gbp = sanitizeNumeric(payload.net_price_gbp);
  }

  if (payload.product_weight !== undefined) {
    updatePayload.product_weight = sanitizeNumeric(payload.product_weight);
  }

  if (payload.package_weight !== undefined) {
    updatePayload.package_weight = sanitizeNumeric(payload.package_weight);
  }

  if (payload.confirmed_quantity !== undefined) {
    updatePayload.confirmed_quantity = sanitizeNumeric(payload.confirmed_quantity);
  }

  if (payload.offer_price !== undefined) {
    updatePayload.offer_price = sanitizeNumeric(payload.offer_price);
  }

  if (payload.is_offer_price_manual !== undefined) {
    updatePayload.is_offer_price_manual = payload.is_offer_price_manual;
  }

  if (payload.input_type !== undefined) {
    updatePayload.input_type = normalizeText(payload.input_type);
  }

  if (payload.assigned_shipment_id !== undefined) {
    updatePayload.assigned_shipment_id = payload.assigned_shipment_id;
  }

  return updatePayload;
};

const parseFilesListCursor = (
  raw: unknown,
): ProductBasedCostingFileListPage['meta']['next_cursor'] => {
  if (!raw || typeof raw !== 'object') return null;
  const cursor = raw as { created_at?: unknown; id?: unknown };
  const id = Number(cursor.id);
  if (!cursor.created_at || typeof cursor.created_at !== 'string' || !Number.isFinite(id)) {
    return null;
  }
  return { created_at: cursor.created_at, id };
};

const listProductBasedCostingFiles = async (
  payload: ProductBasedCostingFileListInput = {},
): Promise<ProductBasedCostingFileListPage> => {
  const limit = Math.max(1, Number(payload.limit ?? 20) || 20);
  const cursor = payload.cursor ?? null;
  const { data, error } = await supabase.rpc('list_product_based_costing_files', {
    p_search: payload.search?.trim() || null,
    p_status: payload.status?.trim() || null,
    p_tenant_id: null,
    p_limit: limit,
    p_cursor_created_at: cursor?.created_at ?? undefined,
    p_cursor_id: cursor?.id ?? undefined,
  });

  if (error) {
    throw error;
  }

  const envelope =
    (data as { data?: ProductBasedCostingFileListRow[]; meta?: Record<string, unknown> } | null) ??
    {};
  const rows = (envelope.data ?? []) as ProductBasedCostingFileListRow[];
  const meta = envelope.meta ?? {};

  return {
    data: rows,
    meta: {
      has_more: Boolean(meta.has_more),
      next_cursor: parseFilesListCursor(meta.next_cursor),
      limit: Number(meta.limit ?? limit) || limit,
    },
  };
};

const createProductBasedCostingFile = async (
  payload: ProductBasedCostingFileCreateInput,
): Promise<ProductBasedCostingFile> => {
  const { data, error } = await supabase.rpc('create_product_based_costing_file_for_tenant', {
    p_payload: buildProductBasedCostingFileCreatePayload(payload),
  });

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Product based costing file was not created.');
  }

  return data as ProductBasedCostingFile;
};

const updateProductBasedCostingFile = async (
  payload: ProductBasedCostingFileUpdateInput,
): Promise<ProductBasedCostingFile> => {
  const { id, ...rest } = payload;

  const { data, error } = await supabase
    .from('product_based_costing_files')
    .update(buildProductBasedCostingFileUpdatePayload(rest))
    .eq('id', id)
    .select()
    .single();

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Product based costing file was not updated.');
  }

  return data as ProductBasedCostingFile;
};

const deleteProductBasedCostingFile = async (id: number): Promise<ProductBasedCostingFile> => {
  const { data, error } = await supabase.rpc('delete_product_based_costing_file_for_tenant', {
    p_file_id: id,
  });

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Product based costing file was not deleted.');
  }

  return data as ProductBasedCostingFile;
};

const getProductBasedCostingFileById = async (id: number): Promise<ProductBasedCostingFile> => {
  const { data, error } = await supabase
    .from('product_based_costing_files')
    .select('*')
    .eq('id', id)
    .single();

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Product based costing file not found.');
  }

  return data as ProductBasedCostingFile;
};

const parseItemsListEnvelope = (
  raw: unknown,
  fallbackLimit?: number,
): ProductBasedCostingItemListPage => {
  const envelope =
    (raw as { data?: ProductBasedCostingItem[]; meta?: Record<string, unknown> } | null) ?? {};
  const rows = (envelope.data ?? []) as ProductBasedCostingItem[];
  const meta = envelope.meta ?? {};
  const limit = Number(meta.limit ?? fallbackLimit ?? rows.length) || rows.length;
  return {
    data: rows,
    meta: {
      has_more: Boolean(meta.has_more),
      next_cursor: parseItemsListCursor(meta.next_cursor),
      limit,
    },
  };
};

const getProductBasedCostingFileDetailsBundle = async (
  fileId: number,
  opts: {
    limit?: number;
    cursor?: { sort_order: number; id: number } | null;
    conversion_rate?: number | null;
    cargo_rate_kg_gbp?: number | null;
    profit_rate?: number | null;
    vat_rate?: number | null;
    offer_pricing_mode?: string | null;
  } = {},
): Promise<PbcFileDetailsBundlePage> => {
  const { data, error } = await supabase.rpc('get_product_based_costing_file_details_bundle', {
    p_file_id: fileId,
    p_limit: opts.limit ?? 25,
    p_cursor_sort_order: opts.cursor?.sort_order ?? undefined,
    p_cursor_id: opts.cursor?.id ?? undefined,
    p_conversion_rate: opts.conversion_rate ?? null,
    p_cargo_rate_kg_gbp: opts.cargo_rate_kg_gbp ?? null,
    p_profit_rate: opts.profit_rate ?? null,
    p_vat_rate: opts.vat_rate ?? null,
    p_offer_pricing_mode: opts.offer_pricing_mode ?? null,
  });
  if (error) {
    throw error;
  }
  const raw = (data as Record<string, unknown> | null) ?? {};
  const catalogRaw = raw.product_catalog;
  const product_catalog = Array.isArray(catalogRaw)
    ? (catalogRaw as PbcFileDetailsBundleProductCatalogRow[])
    : [];
  return {
    file: (raw.file as ProductBasedCostingFile | null) ?? null,
    summary: (raw.summary as Record<string, unknown> | null) ?? null,
    items: parseItemsListEnvelope(raw.items),
    product_catalog,
  };
};

const getProductBasedCostingFileSummary = async (
  fileId: number,
  rates: {
    conversion_rate?: number | null;
    cargo_rate_kg_gbp?: number | null;
    profit_rate?: number | null;
    vat_rate?: number | null;
    offer_pricing_mode?: string | null;
  } = {},
) => {
  const { data, error } = await supabase.rpc('get_product_based_costing_file_summary', {
    p_file_id: fileId,
    p_conversion_rate: rates.conversion_rate ?? null,
    p_cargo_rate_kg_gbp: rates.cargo_rate_kg_gbp ?? null,
    p_profit_rate: rates.profit_rate ?? null,
    p_vat_rate: rates.vat_rate ?? null,
    p_offer_pricing_mode: rates.offer_pricing_mode ?? null,
  });

  if (error) {
    throw error;
  }

  return (data ?? null) as Record<string, unknown> | null;
};

const listProductBasedCostingItems = async (
  productBasedCostingFileId: number,
): Promise<ProductBasedCostingItem[]> => {
  const { data, error } = await supabase
    .from('product_based_costing_items')
    .select('*')
    .eq('product_based_costing_file_id', productBasedCostingFileId)
    .order('sort_order', { ascending: true })
    .order('id', { ascending: true });

  if (error) {
    throw error;
  }

  return (data as ProductBasedCostingItem[] | null) ?? [];
};

const parseItemsListCursor = (
  raw: unknown,
): ProductBasedCostingItemListPage['meta']['next_cursor'] => {
  if (!raw || typeof raw !== 'object') return null;
  const cursor = raw as { sort_order?: unknown; id?: unknown };
  const sortOrder = Number(cursor.sort_order);
  const id = Number(cursor.id);
  if (!Number.isFinite(sortOrder) || !Number.isFinite(id)) {
    return null;
  }
  return { sort_order: sortOrder, id };
};

const listProductBasedCostingItemsPaginated = async (
  productBasedCostingFileId: number,
  payload: ProductBasedCostingItemListInput = {},
): Promise<ProductBasedCostingItemListPage> => {
  const limit = Math.max(1, Number(payload.limit ?? 25) || 25);
  const cursor = payload.cursor ?? null;
  const { data, error } = await supabase.rpc('list_product_based_costing_items', {
    p_file_id: productBasedCostingFileId,
    p_limit: limit,
    p_cursor_sort_order: cursor?.sort_order ?? undefined,
    p_cursor_id: cursor?.id ?? undefined,
  });

  if (error) {
    throw error;
  }

  return parseItemsListEnvelope(data, limit);
};

const reorderProductBasedCostingItemToPosition = async (
  productBasedCostingFileId: number,
  itemId: number,
  targetPosition: number,
): Promise<void> => {
  const { data, error } = await supabase
    .from('product_based_costing_items')
    .select('id')
    .eq('product_based_costing_file_id', productBasedCostingFileId)
    .order('sort_order', { ascending: true })
    .order('id', { ascending: true });

  if (error) {
    throw error;
  }

  const items = data ?? [];
  const total = items.length;
  if (targetPosition < 1 || targetPosition > total) {
    throw new Error(`Position must be between 1 and ${total}.`);
  }

  const currentIndex = items.findIndex((row) => row.id === itemId);
  if (currentIndex === -1) {
    throw new Error('Product based costing item not found.');
  }

  const targetIndex = targetPosition - 1;
  if (currentIndex === targetIndex) {
    return;
  }

  const ordered = [...items];
  const [removed] = ordered.splice(currentIndex, 1);
  ordered.splice(targetIndex, 0, removed);

  await updateProductBasedCostingItemsOrder(
    ordered.map((row, idx) => ({
      id: row.id,
      sort_order: idx * 10,
    })),
  );
};

const createProductBasedCostingItem = async (
  payload: ProductBasedCostingItemCreateInput,
): Promise<ProductBasedCostingItem> => {
  assertPbcItemQtyAndPrice({ quantity: payload.quantity, price_gbp: payload.price_gbp });

  const { data, error } = await supabase
    .from('product_based_costing_items')
    .insert([buildProductBasedCostingItemCreatePayload(payload)])
    .select()
    .single();

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Product based costing item was not created.');
  }

  return data as ProductBasedCostingItem;
};

const updateProductBasedCostingItem = async (
  payload: ProductBasedCostingItemUpdateInput,
): Promise<ProductBasedCostingItem> => {
  const { id, ...rest } = payload;
  assertPbcItemQtyAndPrice({
    quantity: rest.quantity,
    price_gbp: rest.price_gbp,
  });

  const { data, error } = await supabase
    .from('product_based_costing_items')
    .update(buildProductBasedCostingItemUpdatePayload(rest))
    .eq('id', id)
    .select()
    .single();

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Product based costing item was not updated.');
  }

  return data as ProductBasedCostingItem;
};

const updateProductBasedCostingItemsBulk = async (
  payloads: ProductBasedCostingItemUpdateInput[],
): Promise<ProductBasedCostingItem[]> => {
  if (payloads.length === 0) {
    return [];
  }

  const items = payloads.map((payload) => {
    const { id, ...rest } = payload;
    assertPbcItemQtyAndPrice({ quantity: rest.quantity, price_gbp: rest.price_gbp });
    return { id, ...buildProductBasedCostingItemUpdatePayload(rest) };
  });

  const { data, error } = await supabase.rpc('update_product_based_costing_items', {
    p_items: items,
  });

  if (error) {
    throw error;
  }

  return (data || []) as ProductBasedCostingItem[];
};

const deleteProductBasedCostingItem = async (id: number): Promise<ProductBasedCostingItem> => {
  const { data, error } = await supabase
    .from('product_based_costing_items')
    .delete()
    .eq('id', id)
    .select()
    .single();

  if (error) {
    throw error;
  }

  if (!data) {
    throw new Error('Product based costing item was not deleted.');
  }

  return data as ProductBasedCostingItem;
};

const updateProductBasedCostingItemsByFileId = async (
  fileId: number,
  payload: Partial<ProductBasedCostingItem>,
): Promise<ProductBasedCostingItem[]> => {
  const { data, error } = await supabase
    .from('product_based_costing_items')
    .update(payload)
    .eq('product_based_costing_file_id', fileId)
    .select();

  if (error) {
    throw error;
  }

  return (data || []) as ProductBasedCostingItem[];
};

const getProductBasedCostingItemById = async (
  id: number,
): Promise<ProductBasedCostingItem | null> => {
  const { data, error } = await supabase
    .from('product_based_costing_items')
    .select('*')
    .eq('id', id)
    .maybeSingle();

  if (error) {
    throw error;
  }

  if (!data) {
    return null;
  }

  return data as ProductBasedCostingItem;
};

const recalculateProductBasedCostingFileOfferPrices = async (fileId: number): Promise<void> => {
  const { error } = await supabase.rpc('recalculate_product_based_costing_file_offer_prices', {
    p_file_id: fileId,
  });

  if (error) {
    throw error;
  }
};

export type DistributePbcVendorChargesResult = {
  total_charges: number;
  total_quantity: number;
  charge_per_unit: number;
  distributed_at: string | null;
};

const distributePbcVendorCharges = async (
  fileId: number,
): Promise<DistributePbcVendorChargesResult> => {
  const { data, error } = await supabase.rpc('distribute_pbc_vendor_charges', {
    p_file_id: fileId,
  });

  if (error) {
    throw error;
  }

  return (data ?? {
    total_charges: 0,
    total_quantity: 0,
    charge_per_unit: 0,
    distributed_at: null,
  }) as DistributePbcVendorChargesResult;
};

const deleteProductBasedCostingItemsBulk = async (
  ids: number[],
): Promise<ProductBasedCostingItem[]> => {
  if (!ids.length) {
    return [];
  }

  const { data, error } = await supabase
    .from('product_based_costing_items')
    .delete()
    .in('id', ids)
    .select();

  if (error) {
    throw error;
  }

  return (data || []) as ProductBasedCostingItem[];
};

const updateProductBasedCostingItemsOrder = async (
  items: { id: number; sort_order: number }[],
): Promise<void> => {
  const { error } = await supabase.rpc('update_product_based_costing_items_order', {
    p_items: items,
  });

  if (error) {
    throw error;
  }
};

const addCostingItemToShipment = async (
  shipmentId: number,
  costingItemId: number,
): Promise<unknown> => {
  const { data, error } = await supabase.rpc('add_child_line_to_parent_shipment', {
    p_parent_shipment_id: shipmentId,
    p_source_type: 'costing_item',
    p_source_id: costingItemId,
  });

  if (error) {
    throw error;
  }

  return data;
};

const markPbcClosed = async (fileId: number) => {
  const { data, error } = await supabase.rpc('staff_close_pbc_procurement', {
    p_file_id: fileId,
  });

  if (error) {
    throw error;
  }

  return data;
};

const markPbcReadyForShipment = async (fileId: number) => {
  const { data, error } = await supabase.rpc('staff_mark_pbc_packed', {
    p_file_id: fileId,
  });

  if (error) {
    throw error;
  }

  return data;
};

const listProductCatalogByIds = async (ids: number[]): Promise<Map<number, PbcItemProductCatalog>> => {
  const unique = [...new Set(ids.filter((id) => Number.isFinite(id) && id > 0))];
  const map = new Map<number, PbcItemProductCatalog>();
  if (unique.length === 0) {
    return map;
  }

  const { data, error } = await supabase
    .from('products')
    .select(
      'id, languages, country_of_origin, available_units, batch_code_manufacture_date, expire_date',
    )
    .in('id', unique);

  if (error) {
    throw error;
  }

  for (const row of data ?? []) {
    const id = Number(row.id);
    if (!Number.isFinite(id)) continue;
    map.set(id, {
      languages: row.languages ?? null,
      country_of_origin: row.country_of_origin ?? null,
      available_units: row.available_units ?? null,
      batch_code_manufacture_date: row.batch_code_manufacture_date ?? null,
      expire_date: row.expire_date ?? null,
    });
  }

  return map;
};

export const productBasedCostingRepository = {
  listProductBasedCostingFiles,
  createProductBasedCostingFile,
  updateProductBasedCostingFile,
  deleteProductBasedCostingFile,
  getProductBasedCostingFileById,
  getProductBasedCostingFileDetailsBundle,
  getProductBasedCostingFileSummary,

  listProductBasedCostingItems,
  listProductBasedCostingItemsPaginated,
  reorderProductBasedCostingItemToPosition,
  createProductBasedCostingItem,
  updateProductBasedCostingItem,
  updateProductBasedCostingItemsBulk,
  updateProductBasedCostingItemsByFileId,
  deleteProductBasedCostingItem,
  deleteProductBasedCostingItemsBulk,
  updateProductBasedCostingItemsOrder,
  getProductBasedCostingItemById,
  recalculateProductBasedCostingFileOfferPrices,
  distributePbcVendorCharges,
  addCostingItemToShipment,
  markPbcReadyForShipment,
  markPbcClosed,
  listProductCatalogByIds,
};
