import type { Json } from 'src/types/database.types';
import type { BillFromPayloadInput, BillPayloadItem } from '../repositories/billsRepository';

function lineItemKind(item: BillPayloadItem): string {
  if (item.line_kind === 'stock' || (item.global_stock_id != null && item.global_stock_id > 0)) {
    return 'stock';
  }
  if (item.line_kind === 'description' || item.line_kind === 'service') {
    return item.line_kind;
  }
  return 'charge';
}

function toFiniteNumber(val: unknown, fallback: number): number {
  if (val === null || val === undefined || val === '') return fallback;
  const n = Number(val);
  return Number.isFinite(n) ? n : fallback;
}

function mapLine(item: BillPayloadItem, currencyCode: string) {
  const qty = toFiniteNumber(item.quantity, 1);
  const price = toFiniteNumber(item.sell_price_amount, 0);
  const lineDiscount = toFiniteNumber(item.line_discount_amount, 0);
  const lineTotal =
    item.line_total_amount !== null &&
    item.line_total_amount !== undefined &&
    (item.line_total_amount as unknown) !== ''
      ? toFiniteNumber(item.line_total_amount, Math.max(0, qty * price - lineDiscount))
      : Math.max(0, qty * price - lineDiscount);
  return {
    item_kind: lineItemKind(item),
    description: item.name_snapshot ?? 'Line',
    quantity: qty,
    unit_price: price,
    line_discount_amount: lineDiscount,
    line_total: lineTotal,
    product_id: item.product_id ?? undefined,
    global_stock_id: item.global_stock_id ?? undefined,
    shipment_item_id: item.shipment_item_id ?? undefined,
    shipment_id: item.shipment_id ?? undefined,
    meta: {
      currency_code: currencyCode,
      ...(item.line_meta ?? {}),
    },
  };
}

function resolveKind(invoiceType: string): string {
  if (invoiceType === 'manual_warehouse_sale') return 'manual_warehouse_sale';
  if (invoiceType === 'manual_ar') return 'manual_ar';
  if (invoiceType === 'manual_ap') return 'manual_ap';
  if (invoiceType === 'ap') return 'shipment_cost_ap';
  if (invoiceType === 'retail') return 'sales_invoice_retail';
  return 'sales_invoice_wholesale';
}

export function composePayloadHasStock(payload: BillFromPayloadInput): boolean {
  return payload.items.some(
    (i) => i.global_stock_id != null && Number(i.global_stock_id) > 0,
  );
}

export function buildKernelCreateBillPayload(
  tenantId: number,
  payload: BillFromPayloadInput,
  options?: { autoIssue?: boolean },
): Json {
  const inv = payload.invoice;
  const invoiceType = inv.invoice_type ?? 'wholesale';
  const kind = resolveKind(invoiceType);
  const currencyCode = 'BDT';

  const channelMeta = (inv.channel_meta ?? {}) as Record<string, unknown>;
  const letterheadProfileId = channelMeta.letterhead_profile_id;

  const tenantCreditorId =
    typeof letterheadProfileId === 'number' ? letterheadProfileId : undefined;
  const counterpartyId =
    inv.profile_id != null && inv.profile_id > 0 ? inv.profile_id : undefined;

  let fromProfileId: number | undefined =
    inv.from_profile_id != null && inv.from_profile_id > 0 ? inv.from_profile_id : undefined;
  let toProfileId: number | undefined =
    inv.to_profile_id != null && inv.to_profile_id > 0 ? inv.to_profile_id : undefined;

  if (fromProfileId === undefined && toProfileId === undefined) {
    if (invoiceType === 'ap' || invoiceType === 'manual_ap') {
      fromProfileId = tenantCreditorId;
      toProfileId = counterpartyId;
    } else {
      fromProfileId = counterpartyId;
      toProfileId = tenantCreditorId;
    }
  }

  const meta: Record<string, unknown> = {
    channel_meta: channelMeta,
    ...(channelMeta.external_from_description
      ? {
          from_is_external: true,
          external_from_description: channelMeta.external_from_description,
        }
      : {}),
    ...(channelMeta.external_to_description
      ? {
          to_is_external: true,
          external_to_description: channelMeta.external_to_description,
        }
      : {}),
    ...(invoiceType === 'retail' && inv.retail_billing_mode
      ? { retail_billing_mode: inv.retail_billing_mode }
      : {}),
    ...(invoiceType === 'ap'
      ? { ap_kind: 'desk_compose', shipment_id: 0, delivery_kind: 'take' }
      : { delivery_kind: channelMeta.delivery_kind ?? 'take' }),
  };

  const lines = payload.items.map((item) => mapLine(item, currencyCode));

  return {
    tenant_id: tenantId,
    kind,
    invoice_date: inv.invoice_date,
    due_date: inv.due_date ?? null,
    from_profile_id: fromProfileId,
    to_profile_id: toProfileId,
    counterparty_profile_id: counterpartyId ?? fromProfileId ?? null,
    currency_code: currencyCode,
    discount_amount: toFiniteNumber(inv.discount_amount, 0),
    note: inv.note ?? null,
    source_type: 'compose',
    source_id: null,
    source_key: null,
    meta,
    lines,
    auto_issue: options?.autoIssue === true,
  } as Json;
}

export function buildKernelUpdateDraftPayload(
  payload: BillFromPayloadInput,
): Json {
  const inv = payload.invoice;
  const currencyCode = 'BDT';
  const channelMeta = (inv.channel_meta ?? {}) as Record<string, unknown>;
  const lines = payload.items.map((item) => mapLine(item, currencyCode));
  return {
    invoice_date: inv.invoice_date,
    due_date: inv.due_date ?? null,
    from_profile_id:
      inv.from_profile_id != null && inv.from_profile_id > 0 ? inv.from_profile_id : undefined,
    to_profile_id:
      inv.to_profile_id != null && inv.to_profile_id > 0 ? inv.to_profile_id : undefined,
    discount_amount: toFiniteNumber(inv.discount_amount, 0),
    note: inv.note ?? null,
    currency_code: currencyCode,
    lines,
    meta: {
      channel_meta: channelMeta,
      ...(channelMeta.external_from_description
        ? {
            from_is_external: true,
            external_from_description: channelMeta.external_from_description,
          }
        : {}),
      ...(channelMeta.external_to_description
        ? {
            to_is_external: true,
            external_to_description: channelMeta.external_to_description,
          }
        : {}),
    },
  } as unknown as Json;
}
