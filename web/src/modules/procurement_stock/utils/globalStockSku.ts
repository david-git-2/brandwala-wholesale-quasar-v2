/**
 * Option 1 Warehouse Stock Lot SKU generator.
 *
 * Format: <SHIPMENT>-<PRODUCT_OR_ITEM>-<CONDITION>-<STOCK_ID>
 * Examples:
 *   S104-P552-BDM-891  (linked product + Box Damage grade)
 *   S104-I312-STD-892  (manual shipment item without product_id)
 *   S0-X0-STD-893      (stock lot without shipment or product)
 */

export interface GlobalStockSkuInput {
  id: number | null | undefined;
  shipment_id?: number | null;
  product_id?: number | null;
  shipment_item_id?: number | null;
  grade_slug?: string | null;
  grade_name?: string | null;
  grade_tag_id?: number | null;
}

const KNOWN_CONDITION_CODES: Record<string, string> = {
  standard: 'STD',
  std: 'STD',
  box_damage: 'BDM',
  'box-damage': 'BDM',
  'box damage': 'BDM',
  box_damaged: 'BDM',
  'box-damaged': 'BDM',
  'box damaged': 'BDM',
  box_less: 'BLS',
  'box-less': 'BLS',
  'box less': 'BLS',
  boxless: 'BLS',
  damaged: 'DMG',
  damage: 'DMG',
  expired: 'EXP',
  expire: 'EXP',
  stolen: 'STL',
};

/**
 * Resolve a short uppercase condition code from a stock grade tag.
 * Mirrors `public.format_global_stock_condition_code(...)` in Postgres.
 */
export function formatGlobalStockConditionCode(params?: {
  gradeSlug?: string | null;
  gradeName?: string | null;
  gradeTagId?: number | null;
}): string {
  const rawSlug = params?.gradeSlug?.trim().toLowerCase() ?? '';
  const rawName = params?.gradeName?.trim().toLowerCase() ?? '';

  if (rawSlug && KNOWN_CONDITION_CODES[rawSlug]) {
    return KNOWN_CONDITION_CODES[rawSlug];
  }
  if (rawName && KNOWN_CONDITION_CODES[rawName]) {
    return KNOWN_CONDITION_CODES[rawName];
  }

  const source = rawSlug || rawName;
  if (source) {
    const alnum = source.replace(/[^a-z0-9]/g, '').toUpperCase();
    if (alnum.length > 0) {
      return alnum.slice(0, 3);
    }
  }

  if (params?.gradeTagId != null && params.gradeTagId > 0) {
    return `G${params.gradeTagId}`;
  }

  return 'STD';
}

/**
 * Generate an Option 1 Stock Lot SKU from stock, shipment, product/item, and condition.
 * Mirrors `public.format_global_stock_sku(...)` in Postgres.
 */
export function formatGlobalStockSku(input: GlobalStockSkuInput): string {
  const shipmentPart =
    input.shipment_id != null && input.shipment_id > 0 ? `S${input.shipment_id}` : 'S0';

  let itemPart = 'X0';
  if (input.product_id != null && input.product_id > 0) {
    itemPart = `P${input.product_id}`;
  } else if (input.shipment_item_id != null && input.shipment_item_id > 0) {
    itemPart = `I${input.shipment_item_id}`;
  }

  const conditionPart = formatGlobalStockConditionCode({
    gradeSlug: input.grade_slug ?? null,
    gradeName: input.grade_name ?? null,
    gradeTagId: input.grade_tag_id ?? null,
  });

  const stockPart = input.id != null && input.id > 0 ? String(input.id) : '0';

  return `${shipmentPart}-${itemPart}-${conditionPart}-${stockPart}`;
}
