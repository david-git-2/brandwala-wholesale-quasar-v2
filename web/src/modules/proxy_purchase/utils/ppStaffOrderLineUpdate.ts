import type {
  PpOrderLine,
  PpStaffOrderLineUpdatePayload,
  PpStaffOrderLineWritePayload,
} from '../types/ppPurchaseRequest';
import {
  derivePpLineStatusFromPlacement,
  ppPlacementImpliesAddedToCart,
} from './ppOrderLinePlacement';
import { normalizePpTrackingUrls } from './ppOrderLineUrl';

export type PpStaffOrderLineFormInput = {
  url: string;
  tracking_url?: string | null;
  tracking_urls?: string[] | null;
  tracking_id?: string | null;
  tracking_ids?: string[] | null;
  origin_order_number?: string | null;
  needed_qty: number;
  description?: string | null;
  product_name?: string | null;
  image_url?: string | null;
  unit_price?: number | null;
  currency_code?: string | null;
  pp_supplier_group_id?: number | null;
  placement_status: PpOrderLine['placement_status'];
  placed_qty?: number | null;
  received_qty?: number | null;
  cart_qty?: number | null;
  uk_refund_qty?: number | null;
  uk_lost_qty?: number | null;
  in_flight_qty?: number | null;
  local_warehouse_qty?: number | null;
  delivered_qty?: number | null;
  local_lost_qty?: number | null;
  local_damaged_qty?: number | null;
};

export function buildPpStaffOrderLineWrite(
  form: PpStaffOrderLineFormInput,
): PpStaffOrderLineWritePayload {
  const placement_status =
    form.placement_status === 'none' ? 'requested' : form.placement_status;
  const tracking_urls = normalizePpTrackingUrls(form.tracking_urls, form.tracking_url);
  const tracking_ids = normalizePpTrackingUrls(form.tracking_ids, form.tracking_id);
  return {
    url: form.url.trim(),
    tracking_url: tracking_urls[0] ?? null,
    tracking_urls,
    tracking_id: tracking_ids[0] ?? null,
    tracking_ids,
    origin_order_number: form.origin_order_number?.trim() || null,
    needed_qty: form.needed_qty,
    description: form.description?.trim() || null,
    product_name: form.product_name?.trim() || null,
    image_url: form.image_url?.trim() || null,
    unit_price: form.unit_price,
    currency_code: form.currency_code ?? null,
    pp_supplier_group_id: form.pp_supplier_group_id ?? null,
    placement_status,
    placed_qty: form.placed_qty ?? null,
    received_qty: form.received_qty ?? null,
    cart_qty: form.cart_qty ?? null,
    uk_refund_qty: form.uk_refund_qty ?? null,
    uk_lost_qty: form.uk_lost_qty ?? null,
    in_flight_qty: form.in_flight_qty ?? null,
    local_warehouse_qty: form.local_warehouse_qty ?? null,
    delivered_qty: form.delivered_qty ?? null,
    local_lost_qty: form.local_lost_qty ?? null,
    local_damaged_qty: form.local_damaged_qty ?? null,
    is_added_to_cart: ppPlacementImpliesAddedToCart(placement_status),
    status: derivePpLineStatusFromPlacement(placement_status),
  };
}

export function buildPpStaffOrderLineUpdate(
  line: PpOrderLine,
  patch: Partial<Omit<PpStaffOrderLineUpdatePayload, 'lineId'>> = {},
): PpStaffOrderLineUpdatePayload {
  const out: PpStaffOrderLineUpdatePayload = { lineId: line.id };

  if ('url' in patch && patch.url !== undefined) {
    out.url = patch.url.trim();
  }
  if ('needed_qty' in patch && patch.needed_qty !== undefined) {
    out.needed_qty = patch.needed_qty;
  }
  if ('description' in patch) {
    out.description = patch.description?.trim() || null;
  }
  if ('product_name' in patch) {
    out.product_name = patch.product_name?.trim() || null;
  }
  if ('image_url' in patch) {
    out.image_url = patch.image_url?.trim() || null;
  }
  if ('unit_price' in patch) {
    out.unit_price = patch.unit_price ?? null;
  }
  if ('currency_code' in patch) {
    out.currency_code = patch.currency_code ?? null;
  }
  if ('pp_supplier_group_id' in patch) {
    out.pp_supplier_group_id = patch.pp_supplier_group_id ?? null;
  }
  if ('placement_status' in patch && patch.placement_status !== undefined) {
    out.placement_status = patch.placement_status;
    out.is_added_to_cart = ppPlacementImpliesAddedToCart(patch.placement_status);
    out.status = derivePpLineStatusFromPlacement(patch.placement_status);
  }
  if ('is_added_to_cart' in patch && patch.is_added_to_cart !== undefined) {
    out.is_added_to_cart = patch.is_added_to_cart;
  }
  if ('placed_qty' in patch) {
    out.placed_qty = patch.placed_qty ?? null;
  }
  if ('received_qty' in patch) {
    out.received_qty = patch.received_qty ?? null;
  }
  if ('cart_qty' in patch) {
    out.cart_qty = patch.cart_qty ?? null;
  }
  if ('uk_refund_qty' in patch) {
    out.uk_refund_qty = patch.uk_refund_qty ?? null;
  }
  if ('uk_lost_qty' in patch) {
    out.uk_lost_qty = patch.uk_lost_qty ?? null;
  }
  if ('in_flight_qty' in patch) {
    out.in_flight_qty = patch.in_flight_qty ?? null;
  }
  if ('local_warehouse_qty' in patch) {
    out.local_warehouse_qty = patch.local_warehouse_qty ?? null;
  }
  if ('delivered_qty' in patch) {
    out.delivered_qty = patch.delivered_qty ?? null;
  }
  if ('local_lost_qty' in patch) {
    out.local_lost_qty = patch.local_lost_qty ?? null;
  }
  if ('local_damaged_qty' in patch) {
    out.local_damaged_qty = patch.local_damaged_qty ?? null;
  }

  const hasBatches = (line.purchase_batches?.length ?? 0) > 0;
  if (!hasBatches) {
    if ('origin_order_number' in patch) {
      out.origin_order_number = patch.origin_order_number?.trim() || null;
    }
    if ('tracking_urls' in patch || 'tracking_url' in patch) {
      const tracking_urls =
        patch.tracking_urls !== undefined
          ? normalizePpTrackingUrls(patch.tracking_urls)
          : normalizePpTrackingUrls(null, patch.tracking_url);
      out.tracking_urls = tracking_urls;
      out.tracking_url = tracking_urls[0] ?? null;
    }
    if ('tracking_ids' in patch || 'tracking_id' in patch) {
      const tracking_ids =
        patch.tracking_ids !== undefined
          ? normalizePpTrackingUrls(patch.tracking_ids)
          : normalizePpTrackingUrls(null, patch.tracking_id);
      out.tracking_ids = tracking_ids;
      out.tracking_id = tracking_ids[0] ?? null;
    }
  }

  return out;
}