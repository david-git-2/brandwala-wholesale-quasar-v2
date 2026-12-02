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
  const placement_status = patch.placement_status ?? line.placement_status;
  const tracking_urls =
    patch.tracking_urls !== undefined
      ? normalizePpTrackingUrls(patch.tracking_urls)
      : patch.tracking_url !== undefined
        ? normalizePpTrackingUrls(null, patch.tracking_url)
        : normalizePpTrackingUrls(line.tracking_urls, line.tracking_url);
  const tracking_ids =
    patch.tracking_ids !== undefined
      ? normalizePpTrackingUrls(patch.tracking_ids)
      : patch.tracking_id !== undefined
        ? normalizePpTrackingUrls(null, patch.tracking_id)
        : normalizePpTrackingUrls(line.tracking_ids, line.tracking_id);
  const origin_order_number =
    patch.origin_order_number !== undefined
      ? patch.origin_order_number?.trim() || null
      : line.origin_order_number ?? null;
  return {
    lineId: line.id,
    url: patch.url ?? line.url,
    tracking_url: tracking_urls[0] ?? null,
    tracking_urls,
    tracking_id: tracking_ids[0] ?? null,
    tracking_ids,
    origin_order_number,
    needed_qty: patch.needed_qty ?? line.needed_qty,
    description: patch.description !== undefined ? patch.description : line.description,
    product_name: patch.product_name !== undefined ? patch.product_name : line.product_name,
    image_url: patch.image_url !== undefined ? patch.image_url : line.image_url,
    unit_price: patch.unit_price !== undefined ? patch.unit_price : line.unit_price,
    currency_code:
      patch.currency_code !== undefined ? patch.currency_code : line.currency_code ?? null,
    pp_supplier_group_id:
      patch.pp_supplier_group_id !== undefined
        ? patch.pp_supplier_group_id
        : line.pp_supplier_group_id,
    placed_qty: patch.placed_qty !== undefined ? patch.placed_qty : line.placed_qty,
    received_qty: patch.received_qty !== undefined ? patch.received_qty : line.received_qty,
    cart_qty: patch.cart_qty !== undefined ? patch.cart_qty : line.cart_qty ?? 0,
    uk_refund_qty: patch.uk_refund_qty !== undefined ? patch.uk_refund_qty : line.uk_refund_qty ?? 0,
    uk_lost_qty: patch.uk_lost_qty !== undefined ? patch.uk_lost_qty : line.uk_lost_qty ?? 0,
    in_flight_qty: patch.in_flight_qty !== undefined ? patch.in_flight_qty : line.in_flight_qty ?? 0,
    local_warehouse_qty:
      patch.local_warehouse_qty !== undefined
        ? patch.local_warehouse_qty
        : line.local_warehouse_qty ?? 0,
    delivered_qty: patch.delivered_qty !== undefined ? patch.delivered_qty : line.delivered_qty ?? 0,
    local_lost_qty:
      patch.local_lost_qty !== undefined ? patch.local_lost_qty : line.local_lost_qty ?? 0,
    local_damaged_qty:
      patch.local_damaged_qty !== undefined ? patch.local_damaged_qty : line.local_damaged_qty ?? 0,
    placement_status,
    is_added_to_cart: ppPlacementImpliesAddedToCart(placement_status),
    status: derivePpLineStatusFromPlacement(placement_status),
  };
}