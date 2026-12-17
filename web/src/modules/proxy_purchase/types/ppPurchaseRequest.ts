import type { PpBucketInstruction } from '../utils/ppBucketInstructions';

export type PpPurchaseRequestStatus = 'draft' | 'requested';

export type PpPurchaseRequestProgressStatus =
  | 'draft'
  | 'requested'
  | 'processing'
  | 'done'
  | 'cancelled';

export type PpCustomerRequestStatusFilter = 'all' | PpPurchaseRequestProgressStatus;
export type PpCustomerOrderLineStatusFilter = 'all' | PpOrderLineStatus;

export type PpCreatedAtIdCursor = {
  created_at: string;
  id: number;
} | null;

export type PpCursorPage<T, C> = {
  data: T[];
  meta: {
    has_more: boolean;
    next_cursor: C;
  };
};

export interface PpPurchaseRequestLineSummary {
  requested: number;
  processing: number;
  done: number;
  cancelled: number;
}

export interface PpPurchaseRequestQtySummary {
  needed: number;
  placed: number;
  local_warehouse: number;
  delivered: number;
  cancelled: number;
}

export type PpOrderLineStatus = 'draft' | 'requested' | 'processing' | 'done' | 'cancelled';

/** Stored as `placement_status`; staff UI labels this Fulfillment. */
export type PpOrderLinePlacementStatus =
  | 'none'
  | 'draft'
  | 'requested'
  | 'processing'
  | 'cancelled'
  | 'added_to_cart'
  | 'order_placed'
  | 'cargo_warehouse'
  | 'in_flight'
  | 'local_warehouse'
  | 'delivered'
  | 'lost';

export interface PpPurchaseRequestListItem {
  id: number;
  request_number: string | null;
  status: PpPurchaseRequestStatus;
  progress_status?: PpPurchaseRequestProgressStatus;
  created_at: string;
  updated_at: string;
  line_count: number;
  line_summary?: PpPurchaseRequestLineSummary;
  qty_summary?: PpPurchaseRequestQtySummary;
}

export interface PpPurchaseRequestStaffListItem extends PpPurchaseRequestListItem {
  people_group_id: number;
  people_group_name: string;
  bucket_instructions: PpBucketInstruction[];
  store_hosts: string[];
}

export interface PpPurchaseRequest {
  id: number;
  tenant_id: number;
  people_group_id: number;
  created_by_member_id: number;
  status: PpPurchaseRequestStatus;
  request_number: string | null;
  bucket_instructions: PpBucketInstruction[];
  created_at: string;
  updated_at: string;
}

export type PpOrderLineBillRef = {
  bill_id: number;
  invoice_no: string | null;
  status?: string | null;
};

export type PpOrderLineShipmentAllocation = {
  shipment_line_id?: number;
  shipment_id: number;
  shipment_code: string | null;
  name: string | null;
  status: string | null;
  qty: number;
  cargo_received_qty?: number;
  returned_to_uk_qty?: number;
  cargo_handoff_lost_qty?: number;
  flight_lost_qty?: number;
  local_received_qty?: number;
  local_damaged_qty?: number;
  local_lost_qty?: number;
  liability_party?: string | null;
  claim_amount?: number | null;
};

export interface PpBatchParcel {
  id: number;
  tracking_number: string;
  tracking_url: string | null;
  status: 'pending' | 'received' | 'lost';
  allocated_qty: number;
  dispatched_at: string | null;
  estimated_arrival_at: string | null;
  received_at: string | null;
  received_qty: number;
}

export interface PpPurchaseBatch {
  id: number;
  origin_order_number: string;
  order_url?: string | null;
  placed_qty: number;
  web_purchase_price: number | null;
  currency_code: string | null;
  payment_ref: string | null;
  tracking_urls?: string[];
  tracking_ids?: string[];
  uk_good_received: number;
  uk_refund_qty?: number;
  uk_lost_qty?: number;
  store_delivery_charge?: number;
  store_tax_amount?: number;
  store_other_fee?: number;
  has_issued_ap_bill?: boolean;
  ap_bill_invoice_no?: string | null;
  parcels?: PpBatchParcel[];
  created_at: string;
}

export interface PpOrderLine {
  id: number;
  purchase_request_id: number;
  pp_customer_group_id: number;
  url: string;
  tracking_url: string | null;
  tracking_urls: string[];
  tracking_id: string | null;
  tracking_ids: string[];
  needed_qty: number;
  cart_qty?: number;
  description: string | null;
  product_name: string | null;
  image_url: string | null;
  unit_price: number | null;
  web_purchase_price?: number | null;
  currency_code?: string | null;
  pp_supplier_group_id: number | null;
  shipment_id: number | null;
  shipment_status?: string | null;
  is_added_to_cart: boolean;
  added_to_cart_at: string | null;
  placement_status: PpOrderLinePlacementStatus;
  placed_qty: number | null;
  origin_order_number?: string | null;
  payment_ref?: string | null;
  cancelled_qty?: number;
  unplaced_open_qty?: number;
  uk_pending_qty?: number;
  uk_ready_qty?: number;
  open_complaint_qty?: number;
  in_flight_qty?: number;
  local_warehouse_qty?: number;
  delivered_qty?: number;
  local_lost_qty?: number;
  local_damaged_qty?: number;
  bill_id?: number | null;
  ar_bill_id?: number | null;
  ar_invoice_no?: string | null;
  invoice_no?: string | null;
  ap_bills?: PpOrderLineBillRef[];
  ar_bills?: PpOrderLineBillRef[];
  shipment_allocations?: PpOrderLineShipmentAllocation[];
  shipped_qty?: number | null;
  ap_billed_qty?: number | null;
  ar_billed_qty?: number | null;
  /** Qty on the AR bill being viewed (from get_pp_ar_bill). */
  billed_qty?: number | null;
  status: PpOrderLineStatus;
  created_at: string;
  customer_group_name?: string | null;
  supplier_group_name?: string | null;
  request_number?: string | null;
  request_bucket_instructions?: PpBucketInstruction[];
  purchase_batches?: PpPurchaseBatch[];
}

export type { PpBucketInstruction };

export type PpSupplierOrderLineUpdatePayload = {
  lineId: number;
  placed_qty?: number | null;
  placement_status?: PpOrderLinePlacementStatus;
  origin_order_number?: string | null;
  payment_ref?: string | null;
};

export type PpStaffOrderLineWritePayload = {
  url: string;
  tracking_url?: string | null;
  tracking_urls?: string[];
  tracking_id?: string | null;
  tracking_ids?: string[];
  origin_order_number?: string | null;
  needed_qty: number;
  description?: string | null;
  product_name?: string | null;
  image_url?: string | null;
  unit_price?: number | null;
  currency_code?: string | null;
  pp_supplier_group_id?: number | null;
  is_added_to_cart: boolean;
  placement_status: PpOrderLinePlacementStatus;
  placed_qty?: number | null;
  cart_qty?: number | null;
  in_flight_qty?: number | null;
  local_warehouse_qty?: number | null;
  delivered_qty?: number | null;
  local_lost_qty?: number | null;
  local_damaged_qty?: number | null;
  status: PpOrderLineStatus;
};

export type PpStaffOrderLineUpdatePayload = Partial<PpStaffOrderLineWritePayload> & {
  lineId: number;
};

/** Shared patch applied to all selected lines (staff bulk bar). */
export type PpStaffOrderLineBulkPatch = {
  placement_status?: PpOrderLinePlacementStatus;
  currency_code?: string | null;
  pp_supplier_group_id?: number | null;
  set_placed_qty_from_needed?: boolean;
};