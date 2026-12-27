import { supabase } from 'src/boot/supabase';
import type {
  PpBucketInstruction,
  PpBatchParcel,
  PpCreatedAtIdCursor,
  PpCursorPage,
  PpOrderLine,
  PpOrderLineShipmentAllocation,
  PpOrderLinePlacementStatus,
  PpPurchaseBatch,
  PpPurchaseRequest,
  PpPurchaseRequestListItem,
  PpPurchaseRequestStaffListItem,
  PpStaffOrderLineBulkPatch,
  PpStaffOrderLineUpdatePayload,
  PpStaffOrderLineWritePayload,
  PpSupplierOrderLineUpdatePayload,
} from '../types/ppPurchaseRequest';
import { parsePpBucketInstructions } from '../utils/ppBucketInstructions';
import { ppOrderLineCheckoutWebPrice } from '../utils/ppOrderLineWebPrice';
import type {
  PpAppOrderLineListFilters,
  PpAppOrderLineStaffFilterOptions,
} from '../types/ppAppOrderLineFilters';
import { normalizePpOrderLinePlacementStatus } from '../utils/ppOrderLinePlacement';
import { parsePpOrderLineBillRefs } from '../utils/ppOrderLineBills';

function parseRequest(data: unknown): PpPurchaseRequest {
  if (data == null || typeof data !== 'object') {
    throw new Error('Invalid purchase request response.');
  }
  const row = data as Record<string, unknown>;
  const id = typeof row.id === 'number' ? row.id : Number(row.id);
  const status = typeof row.status === 'string' ? row.status : '';
  if (!Number.isFinite(id) || !status) {
    throw new Error('Invalid purchase request response.');
  }
  return {
    ...(data as PpPurchaseRequest),
    id,
    status,
    bucket_instructions: parsePpBucketInstructions(row.bucket_instructions),
  } as PpPurchaseRequest;
}

export type PpPurchaseRequestPostResult = Pick<
  PpPurchaseRequest,
  'id' | 'status' | 'request_number' | 'bucket_instructions' | 'updated_at'
>;

function parsePostResult(data: unknown): PpPurchaseRequestPostResult {
  if (data == null || typeof data !== 'object') {
    throw new Error('Invalid post response.');
  }
  const row = data as Record<string, unknown>;
  const id = typeof row.id === 'number' ? row.id : Number(row.id);
  const status = typeof row.status === 'string' ? row.status : '';
  if (!Number.isFinite(id) || status !== 'requested') {
    throw new Error('Invalid post response.');
  }
  return {
    id,
    status: 'requested',
    request_number: typeof row.request_number === 'string' ? row.request_number : null,
    bucket_instructions: parsePpBucketInstructions(row.bucket_instructions),
    updated_at: typeof row.updated_at === 'string' ? row.updated_at : '',
  };
}

function parseRequestList(data: unknown): PpPurchaseRequestListItem[] {
  const rows = Array.isArray(data) ? data : [];
  return rows.filter(
    (row): row is PpPurchaseRequestListItem =>
      row != null
      && typeof row === 'object'
      && typeof (row as PpPurchaseRequestListItem).id === 'number'
      && typeof (row as PpPurchaseRequestListItem).status === 'string',
  );
}

function parseStaffRequestList(data: unknown): PpPurchaseRequestStaffListItem[] {
  const rows = Array.isArray(data) ? data : [];
  return rows
    .map((row) => {
      if (row == null || typeof row !== 'object') return null;
      const r = row as Record<string, unknown>;
      const id = typeof r.id === 'number' ? r.id : Number(r.id);
      const peopleGroupId = typeof r.people_group_id === 'number'
        ? r.people_group_id
        : Number(r.people_group_id);
      const status = typeof r.status === 'string' ? r.status : '';
      const peopleGroupName = typeof r.people_group_name === 'string' ? r.people_group_name : '';
      if (!Number.isFinite(id) || !Number.isFinite(peopleGroupId) || !status) return null;
      const base = parseRequestList([row])[0];
      if (!base) return null;
      const storeHosts = Array.isArray(r.store_hosts)
        ? r.store_hosts.filter((host): host is string => typeof host === 'string' && host.trim().length > 0)
        : [];
      return {
        ...base,
        people_group_id: peopleGroupId,
        people_group_name: peopleGroupName,
        bucket_instructions: parsePpBucketInstructions(r.bucket_instructions),
        store_hosts: storeHosts,
      };
    })
    .filter((row): row is PpPurchaseRequestStaffListItem => row != null);
}

function parsePpShipmentAllocations(raw: unknown): PpOrderLineShipmentAllocation[] {
  if (!Array.isArray(raw)) return [];
  const out: PpOrderLineShipmentAllocation[] = [];
  for (const item of raw) {
    if (item == null || typeof item !== 'object') continue;
    const row = item as Record<string, unknown>;
    const shipmentId = typeof row.shipment_id === 'number' ? row.shipment_id : Number(row.shipment_id);
    const qty = typeof row.qty === 'number' ? row.qty : Number(row.qty);
    if (!Number.isFinite(shipmentId) || !Number.isFinite(qty)) continue;
    out.push({
      shipment_line_id:
        row.shipment_line_id == null ? undefined : Number(row.shipment_line_id),
      shipment_id: shipmentId,
      shipment_code: typeof row.shipment_code === 'string' ? row.shipment_code : null,
      name: typeof row.name === 'string' ? row.name : null,
      status: typeof row.status === 'string' ? row.status : null,
      qty,
      cargo_received_qty:
        row.cargo_received_qty == null ? 0 : Number(row.cargo_received_qty),
      returned_to_uk_qty:
        row.returned_to_uk_qty == null ? 0 : Number(row.returned_to_uk_qty),
      cargo_handoff_lost_qty:
        row.cargo_handoff_lost_qty == null ? 0 : Number(row.cargo_handoff_lost_qty),
      flight_lost_qty:
        row.flight_lost_qty == null ? 0 : Number(row.flight_lost_qty),
      local_received_qty:
        row.local_received_qty == null ? 0 : Number(row.local_received_qty),
      local_damaged_qty:
        row.local_damaged_qty == null ? 0 : Number(row.local_damaged_qty),
      local_lost_qty:
        row.local_lost_qty == null ? 0 : Number(row.local_lost_qty),
      liability_party: typeof row.liability_party === 'string' ? row.liability_party : null,
      claim_amount: row.claim_amount == null ? null : Number(row.claim_amount),
    });
  }
  return out;
}

export function parseLineRow(row: Record<string, unknown>): PpOrderLine | null {
  const id = typeof row.id === 'number' ? row.id : Number(row.id);
  if (!Number.isFinite(id) || typeof row.url !== 'string') return null;
  const purchase_batches = parsePurchaseBatches(row.purchase_batches);
  return {
    id,
    purchase_request_id: Number(row.purchase_request_id),
    pp_customer_group_id: Number(row.pp_customer_group_id),
    url: row.url,
    tracking_url: typeof row.tracking_url === 'string' ? row.tracking_url : null,
    tracking_urls: Array.isArray(row.tracking_urls)
      ? row.tracking_urls.filter((v): v is string => typeof v === 'string' && v.trim().length > 0)
      : typeof row.tracking_url === 'string' && row.tracking_url.trim().length > 0
        ? [row.tracking_url.trim()]
        : [],
    tracking_id: typeof row.tracking_id === 'string' ? row.tracking_id : null,
    tracking_ids: Array.isArray(row.tracking_ids)
      ? row.tracking_ids.filter((v): v is string => typeof v === 'string' && v.trim().length > 0)
      : typeof row.tracking_id === 'string' && row.tracking_id.trim().length > 0
        ? [row.tracking_id.trim()]
        : [],
    needed_qty: Number(row.needed_qty),
    cart_qty: row.cart_qty == null ? 0 : Number(row.cart_qty),
    description: typeof row.description === 'string' ? row.description : null,
    product_name: typeof row.product_name === 'string' ? row.product_name : null,
    image_url: typeof row.image_url === 'string' ? row.image_url : null,
    unit_price: row.unit_price == null ? null : Number(row.unit_price),
    web_purchase_price: ppOrderLineCheckoutWebPrice({ purchase_batches }),
    currency_code: typeof row.currency_code === 'string' ? row.currency_code : null,
    pp_supplier_group_id: row.pp_supplier_group_id == null ? null : Number(row.pp_supplier_group_id),
    shipment_id: row.shipment_id == null ? null : Number(row.shipment_id),
    shipment_status: typeof row.shipment_status === 'string' ? row.shipment_status : null,
    is_added_to_cart: Boolean(row.is_added_to_cart),
    added_to_cart_at: typeof row.added_to_cart_at === 'string' ? row.added_to_cart_at : null,
    placement_status: normalizePpOrderLinePlacementStatus(row.placement_status),
    placed_qty: row.placed_qty == null ? null : Number(row.placed_qty),
    origin_order_number:
      typeof row.origin_order_number === 'string' ? row.origin_order_number : null,
    payment_ref: typeof row.payment_ref === 'string' ? row.payment_ref : null,
    in_flight_qty: row.in_flight_qty == null ? 0 : Number(row.in_flight_qty),
    local_warehouse_qty: row.local_warehouse_qty == null ? 0 : Number(row.local_warehouse_qty),
    delivered_qty: row.delivered_qty == null ? 0 : Number(row.delivered_qty),
    local_lost_qty: row.local_lost_qty == null ? 0 : Number(row.local_lost_qty),
    local_damaged_qty: row.local_damaged_qty == null ? 0 : Number(row.local_damaged_qty),
    bill_id: row.bill_id == null ? null : Number(row.bill_id),
    ar_bill_id: row.ar_bill_id == null ? null : Number(row.ar_bill_id),
    ar_invoice_no: typeof row.ar_invoice_no === 'string' ? row.ar_invoice_no : null,
    invoice_no: typeof row.invoice_no === 'string' ? row.invoice_no : null,
    ap_bills: parsePpOrderLineBillRefs(row.ap_bills),
    ar_bills: parsePpOrderLineBillRefs(row.ar_bills),
    shipment_allocations: parsePpShipmentAllocations(row.shipment_allocations),
    shipped_qty: row.shipped_qty == null ? null : Number(row.shipped_qty),
    uk_ready_qty: row.uk_ready_qty == null ? undefined : Number(row.uk_ready_qty),
    ap_billed_qty: row.ap_billed_qty == null ? null : Number(row.ap_billed_qty),
    ar_billed_qty: row.ar_billed_qty == null ? null : Number(row.ar_billed_qty),
    billed_qty: row.billed_qty == null ? null : Number(row.billed_qty),
    status: typeof row.status === 'string' ? (row.status as PpOrderLine['status']) : 'draft',
    created_at: typeof row.created_at === 'string' ? row.created_at : '',
    customer_group_name:
      typeof row.customer_group_name === 'string' ? row.customer_group_name : null,
    supplier_group_name:
      typeof row.supplier_group_name === 'string' ? row.supplier_group_name : null,
    request_number: typeof row.request_number === 'string' ? row.request_number : null,
    request_bucket_instructions: parsePpBucketInstructions(row.request_bucket_instructions),
    purchase_batches,
  };
}

function parsePurchaseBatches(raw: unknown): PpPurchaseBatch[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .map((item): PpPurchaseBatch | null => {
      if (item == null || typeof item !== 'object') return null;
      const b = item as Record<string, unknown>;
      const id = Number(b.id);
      if (!Number.isFinite(id)) return null;
      return {
        id,
        origin_order_number: typeof b.origin_order_number === 'string' ? b.origin_order_number : '',
        order_url: typeof b.order_url === 'string' ? b.order_url : null,
        placed_qty: Number(b.placed_qty ?? 0),
        web_purchase_price: b.web_purchase_price == null ? null : Number(b.web_purchase_price),
        currency_code: typeof b.currency_code === 'string' ? b.currency_code : null,
        payment_ref: typeof b.payment_ref === 'string' ? b.payment_ref : null,
        tracking_urls: Array.isArray(b.tracking_urls)
          ? b.tracking_urls.filter((v): v is string => typeof v === 'string' && v.trim().length > 0)
          : [],
        tracking_ids: Array.isArray(b.tracking_ids)
          ? b.tracking_ids.filter((v): v is string => typeof v === 'string' && v.trim().length > 0)
          : [],
        uk_good_received: Number(b.uk_good_received ?? 0),
        uk_refund_qty: b.uk_refund_qty == null ? 0 : Number(b.uk_refund_qty),
        uk_lost_qty: b.uk_lost_qty == null ? 0 : Number(b.uk_lost_qty),
        store_delivery_charge:
          b.store_delivery_charge == null ? 0 : Number(b.store_delivery_charge),
        store_tax_amount: b.store_tax_amount == null ? 0 : Number(b.store_tax_amount),
        store_other_fee: b.store_other_fee == null ? 0 : Number(b.store_other_fee),
        has_issued_ap_bill: Boolean(b.has_issued_ap_bill),
        ap_bill_invoice_no:
          typeof b.ap_bill_invoice_no === 'string' ? b.ap_bill_invoice_no : null,
        parcels: parseBatchParcels(b.parcels),
        created_at: typeof b.created_at === 'string' ? b.created_at : '',
      };
    })
    .filter((b): b is PpPurchaseBatch => b != null);
}

function parseBatchParcels(raw: unknown): PpBatchParcel[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .map((item): PpBatchParcel | null => {
      if (item == null || typeof item !== 'object') return null;
      const p = item as Record<string, unknown>;
      const id = Number(p.id);
      if (!Number.isFinite(id)) return null;
      return {
        id,
        tracking_number: typeof p.tracking_number === 'string' ? p.tracking_number : '',
        tracking_url: typeof p.tracking_url === 'string' ? p.tracking_url : null,
        status:
          p.status === 'received'
            ? 'received'
            : p.status === 'lost'
              ? 'lost'
              : 'pending',
        allocated_qty: Number(p.allocated_qty ?? 0),
        dispatched_at: typeof p.dispatched_at === 'string' ? p.dispatched_at : null,
        estimated_arrival_at:
          typeof p.estimated_arrival_at === 'string' ? p.estimated_arrival_at : null,
        received_at: typeof p.received_at === 'string' ? p.received_at : null,
        received_qty: Number(p.received_qty ?? 0),
      };
    })
    .filter((p): p is PpBatchParcel => p != null);
}

export function parseLines(data: unknown): PpOrderLine[] {
  const rows = Array.isArray(data) ? data : [];
  return rows
    .map((row) => (row != null && typeof row === 'object' ? parseLineRow(row as Record<string, unknown>) : null))
    .filter((line): line is PpOrderLine => line != null);
}

function parseStaffOrderLineFilterOptions(data: unknown): PpAppOrderLineStaffFilterOptions {
  const row = data != null && typeof data === 'object' ? (data as Record<string, unknown>) : {};
  const urlHosts = Array.isArray(row.url_hosts)
    ? row.url_hosts.filter((h): h is string => typeof h === 'string')
    : [];
  const placementStatuses = Array.isArray(row.placement_statuses)
    ? row.placement_statuses.map((s) => normalizePpOrderLinePlacementStatus(s))
    : [];
  const parseGroups = (raw: unknown) => {
    if (!Array.isArray(raw)) return [];
    return raw
      .map((item) => {
        if (item == null || typeof item !== 'object') return null;
        const g = item as Record<string, unknown>;
        const id = typeof g.id === 'number' ? g.id : Number(g.id);
        const name = typeof g.name === 'string' ? g.name : '';
        if (!Number.isFinite(id) || !name) return null;
        return { id, name };
      })
      .filter((g): g is { id: number; name: string } => g != null);
  };
  const shipments = Array.isArray(row.shipments)
    ? row.shipments
        .map((item) => {
          if (item == null || typeof item !== 'object') return null;
          const s = item as Record<string, unknown>;
          const id = typeof s.id === 'number' ? s.id : Number(s.id);
          const name = typeof s.name === 'string' ? s.name : '';
          const shipmentCode = typeof s.shipment_code === 'string' ? s.shipment_code : '';
          if (!Number.isFinite(id)) return null;
          return { id, name, shipment_code: shipmentCode };
        })
        .filter((s): s is { id: number; name: string; shipment_code: string } => s != null)
    : [];
  const purchaseRequests = Array.isArray(row.purchase_requests)
    ? row.purchase_requests
        .map((item) => {
          if (item == null || typeof item !== 'object') return null;
          const r = item as Record<string, unknown>;
          const id = typeof r.id === 'number' ? r.id : Number(r.id);
          const requestNumber =
            typeof r.request_number === 'string' ? r.request_number : null;
          const peopleGroupName =
            typeof r.people_group_name === 'string' ? r.people_group_name : '';
          if (!Number.isFinite(id)) return null;
          return { id, request_number: requestNumber, people_group_name: peopleGroupName };
        })
        .filter(
          (r): r is {
            id: number;
            request_number: string | null;
            people_group_name: string;
          } => r != null,
        )
    : [];
  return {
    url_hosts: urlHosts,
    placement_statuses: placementStatuses,
    customer_groups: parseGroups(row.customer_groups),
    supplier_groups: parseGroups(row.supplier_groups),
    shipments,
    purchase_requests: purchaseRequests,
  };
}

function parseCreatedAtIdCursor(raw: unknown): PpCreatedAtIdCursor {
  if (!raw || typeof raw !== 'object') return null;
  const r = raw as Record<string, unknown>;
  const createdAt = typeof r.created_at === 'string' ? r.created_at : '';
  const id = typeof r.id === 'number' ? r.id : Number(r.id);
  if (!createdAt || !Number.isFinite(id)) return null;
  return { created_at: createdAt, id };
}

function parseCreatedAtIdPage<T>(
  data: unknown,
  parseRows: (rows: unknown) => T[],
): PpCursorPage<T, PpCreatedAtIdCursor> {
  const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
  const meta = (obj.meta && typeof obj.meta === 'object' ? obj.meta : {}) as Record<string, unknown>;
  return {
    data: parseRows(obj.data),
    meta: {
      has_more: Boolean(meta.has_more),
      next_cursor: parseCreatedAtIdCursor(meta.next_cursor),
    },
  };
}

export const ppPurchaseRequestRepository = {
  async listLinesForCustomer(tenantId: number): Promise<PpOrderLine[]> {
    const { data, error } = await supabase.rpc('list_pp_order_lines_for_customer', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    return parseLines(data);
  },

  async listLinesForCustomerPage(
    tenantId: number,
    options?: {
      search?: string | null;
      status?: string | null;
      limit?: number;
      cursor?: PpCreatedAtIdCursor;
    },
  ): Promise<PpCursorPage<PpOrderLine, PpCreatedAtIdCursor>> {
    const search = options?.search?.trim() || null;
    const status = options?.status && options.status !== 'all' ? options.status : null;
    const { data, error } = await supabase.rpc('list_pp_order_lines_for_customer_page', {
      p_tenant_id: tenantId,
      p_search: search ?? undefined,
      p_status: status ?? undefined,
      p_limit: options?.limit ?? 25,
      p_cursor_created_at: options?.cursor?.created_at ?? undefined,
      p_cursor_id: options?.cursor?.id ?? undefined,
    });
    if (error) throw error;
    return parseCreatedAtIdPage(data, parseLines);
  },

  async listLinesForSupplier(
    tenantId: number,
    peopleGroupMemberId: number,
    options?: {
      excludePlacementStatuses?: readonly PpOrderLinePlacementStatus[];
      placementStatuses?: readonly PpOrderLinePlacementStatus[];
      onlyOrdered?: boolean;
    },
  ): Promise<PpOrderLine[]> {
    const { data, error } = await supabase.rpc('list_pp_order_lines_for_supplier', {
      p_tenant_id: tenantId,
      p_people_group_member_id: peopleGroupMemberId,
      p_exclude_placement_statuses: options?.excludePlacementStatuses?.length
        ? [...options.excludePlacementStatuses]
        : undefined,
      p_placement_statuses: options?.placementStatuses?.length
        ? [...options.placementStatuses]
        : undefined,
      p_only_ordered: options?.onlyOrdered === true ? true : undefined,
    });
    if (error) throw error;
    return parseLines(data);
  },

  async listLinesForSupplierPage(
    tenantId: number,
    peopleGroupMemberId: number,
    options?: {
      excludePlacementStatuses?: readonly PpOrderLinePlacementStatus[];
      placementStatuses?: readonly PpOrderLinePlacementStatus[];
      onlyOrdered?: boolean;
      limit?: number;
      cursor?: PpCreatedAtIdCursor;
    },
  ): Promise<PpCursorPage<PpOrderLine, PpCreatedAtIdCursor>> {
    const { data, error } = await supabase.rpc('list_pp_order_lines_for_supplier_page', {
      p_tenant_id: tenantId,
      p_people_group_member_id: peopleGroupMemberId,
      p_exclude_placement_statuses: options?.excludePlacementStatuses?.length
        ? [...options.excludePlacementStatuses]
        : undefined,
      p_placement_statuses: options?.placementStatuses?.length
        ? [...options.placementStatuses]
        : undefined,
      p_only_ordered: options?.onlyOrdered === true ? true : undefined,
      p_limit: options?.limit ?? 25,
      p_cursor_created_at: options?.cursor?.created_at ?? undefined,
      p_cursor_id: options?.cursor?.id ?? undefined,
    });
    if (error) throw error;
    return parseCreatedAtIdPage(data, parseLines);
  },

  async listForCustomer(tenantId: number): Promise<PpPurchaseRequestListItem[]> {
    const { data, error } = await supabase.rpc('list_pp_purchase_requests_for_customer', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    return parseRequestList(data);
  },

  async listForCustomerPage(
    tenantId: number,
    options?: {
      search?: string | null;
      status?: string | null;
      limit?: number;
      cursor?: PpCreatedAtIdCursor;
    },
  ): Promise<PpCursorPage<PpPurchaseRequestListItem, PpCreatedAtIdCursor>> {
    const search = options?.search?.trim() || null;
    const status = options?.status && options.status !== 'all' ? options.status : null;
    const { data, error } = await supabase.rpc('list_pp_purchase_requests_for_customer_page', {
      p_tenant_id: tenantId,
      p_search: search ?? undefined,
      p_status: status ?? undefined,
      p_limit: options?.limit ?? 25,
      p_cursor_created_at: options?.cursor?.created_at ?? undefined,
      p_cursor_id: options?.cursor?.id ?? undefined,
    });
    if (error) throw error;
    return parseCreatedAtIdPage(data, parseRequestList);
  },

  async listForStaff(tenantId: number): Promise<PpPurchaseRequestStaffListItem[]> {
    const { data, error } = await supabase.rpc('list_pp_purchase_requests', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    return parseStaffRequestList(data);
  },

  async listForStaffPage(
    tenantId: number,
    options?: { limit?: number; cursor?: PpCreatedAtIdCursor },
  ): Promise<PpCursorPage<PpPurchaseRequestStaffListItem, PpCreatedAtIdCursor>> {
    const { data, error } = await supabase.rpc('list_pp_purchase_requests_for_staff_page', {
      p_tenant_id: tenantId,
      p_limit: options?.limit ?? 25,
      p_cursor_created_at: options?.cursor?.created_at ?? undefined,
      p_cursor_id: options?.cursor?.id ?? undefined,
    });
    if (error) throw error;
    return parseCreatedAtIdPage(data, parseStaffRequestList);
  },

  async createRequestForCustomerStaff(
    tenantId: number,
    customerGroupId: number,
  ): Promise<PpPurchaseRequestStaffListItem> {
    const { data, error } = await supabase.rpc('create_pp_purchase_request_staff', {
      p_tenant_id: tenantId,
      p_customer_group_id: customerGroupId,
    });
    if (error) throw error;
    const [parsed] = parseStaffRequestList([data]);
    if (!parsed) throw new Error('Invalid purchase request response.');
    return parsed;
  },

  async listLinesForStaff(
    tenantId: number,
    filters?: PpAppOrderLineListFilters,
  ): Promise<PpOrderLine[]> {
    const { data, error } = await supabase.rpc('list_pp_order_lines', {
      p_tenant_id: tenantId,
      p_pp_customer_group_id: filters?.pp_customer_group_id ?? undefined,
      p_pp_supplier_group_id: filters?.pp_supplier_group_id ?? undefined,
      p_shipment_id: filters?.shipment_id ?? undefined,
      p_purchase_request_id: filters?.purchase_request_id ?? undefined,
      p_placement_statuses:
        filters?.placement_statuses?.length ? filters.placement_statuses : undefined,
      p_url_hosts: filters?.url_hosts?.length ? filters.url_hosts : undefined,
      p_unbilled_ap: filters?.unbilled_ap ? true : undefined,
      p_unbilled_ar: filters?.unbilled_ar ? true : undefined,
      p_stages: filters?.stages?.length ? filters.stages : undefined,
      p_statuses: filters?.statuses?.length ? filters.statuses : undefined,
    });
    if (error) throw error;
    return parseLines(data);
  },

  async listLinesForStaffPage(
    tenantId: number,
    options?: {
      filters?: PpAppOrderLineListFilters;
      limit?: number;
      cursor?: PpCreatedAtIdCursor;
    },
  ): Promise<PpCursorPage<PpOrderLine, PpCreatedAtIdCursor>> {
    const filters = options?.filters;
    const { data, error } = await supabase.rpc('list_pp_order_lines_page', {
      p_tenant_id: tenantId,
      p_pp_customer_group_id: filters?.pp_customer_group_id ?? undefined,
      p_pp_supplier_group_id: filters?.pp_supplier_group_id ?? undefined,
      p_shipment_id: filters?.shipment_id ?? undefined,
      p_purchase_request_id: filters?.purchase_request_id ?? undefined,
      p_placement_statuses:
        filters?.placement_statuses?.length ? filters.placement_statuses : undefined,
      p_url_hosts: filters?.url_hosts?.length ? filters.url_hosts : undefined,
      p_unbilled_ap: filters?.unbilled_ap ? true : undefined,
      p_unbilled_ar: filters?.unbilled_ar ? true : undefined,
      p_stages: filters?.stages?.length ? filters.stages : undefined,
      p_statuses: filters?.statuses?.length ? filters.statuses : undefined,
      p_limit: options?.limit ?? 25,
      p_cursor_created_at: options?.cursor?.created_at ?? undefined,
      p_cursor_id: options?.cursor?.id ?? undefined,
    });
    if (error) throw error;
    return parseCreatedAtIdPage(data, parseLines);
  },

  async listStaffOrderLineFilterOptions(
    tenantId: number,
  ): Promise<PpAppOrderLineStaffFilterOptions> {
    const { data, error } = await supabase.rpc('list_pp_order_lines_staff_filter_options', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    return parseStaffOrderLineFilterOptions(data);
  },

  async listStoresForCustomer(
    tenantId: number,
    customerGroupId: number,
  ): Promise<Array<{ store_code: string }>> {
    const { data, error } = await supabase.rpc('list_pp_stores', {
      p_tenant_id: tenantId,
      p_customer_group_id: customerGroupId,
    });
    if (error) throw error;
    if (!Array.isArray(data)) return [];
    return data
      .map((row) => {
        if (row == null || typeof row !== 'object') return null;
        const code = (row as Record<string, unknown>).store_code;
        return typeof code === 'string' && code.trim() ? { store_code: code.trim() } : null;
      })
      .filter((row): row is { store_code: string } => row != null);
  },

  async updateLineForSupplier(
    tenantId: number,
    peopleGroupMemberId: number,
    payload: PpSupplierOrderLineUpdatePayload,
  ): Promise<PpOrderLine> {
    const { data, error } = await supabase.rpc('update_pp_order_line_supplier', {
      p_tenant_id: tenantId,
      p_people_group_member_id: peopleGroupMemberId,
      p_line_id: payload.lineId,
      p_placed_qty: payload.placed_qty ?? undefined,
      p_placement_status: payload.placement_status ?? undefined,
      p_origin_order_number: payload.origin_order_number ?? undefined,
      p_payment_ref: payload.payment_ref ?? undefined,
    });
    if (error) throw error;
    const parsed = parseLineRow(data as Record<string, unknown>);
    if (!parsed) throw new Error('Invalid order line response.');
    return parsed;
  },

  async bulkPlaceLinesForSupplier(
    tenantId: number,
    peopleGroupMemberId: number,
    lineIds: number[],
    originOrderNumber: string,
    paymentRef: string,
    placedQty?: number | null,
  ): Promise<{ updated_count: number }> {
    const { data, error } = await supabase.rpc('bulk_place_pp_order_lines_supplier', {
      p_tenant_id: tenantId,
      p_people_group_member_id: peopleGroupMemberId,
      p_line_ids: lineIds,
      p_origin_order_number: originOrderNumber,
      p_payment_ref: paymentRef,
      p_placed_qty: placedQty ?? undefined,
    });
    if (error) throw error;
    const row = data as Record<string, unknown> | null;
    const updated_count =
      row?.updated_count == null ? lineIds.length : Number(row.updated_count);
    return {
      updated_count: Number.isFinite(updated_count) ? updated_count : lineIds.length,
    };
  },

  async bulkUpdateLinesForStaff(
    tenantId: number,
    lineIds: number[],
    patch: PpStaffOrderLineBulkPatch,
  ): Promise<{ updated_count: number }> {
    const uniqueIds = [...new Set(lineIds.filter((id) => Number.isFinite(id) && id > 0))];
    const pPatch: Record<string, unknown> = {};
    if (patch.placement_status !== undefined) {
      pPatch.placement_status = patch.placement_status;
    }
    if (patch.pp_supplier_group_id !== undefined) {
      pPatch.pp_supplier_group_id = patch.pp_supplier_group_id;
    }
    if (patch.set_placed_qty_from_needed) {
      pPatch.set_placed_qty_from_needed = true;
    }
    if (patch.currency_code !== undefined) {
      pPatch.currency_code = patch.currency_code;
    }
    const { data, error } = await supabase.rpc('bulk_update_pp_order_lines_staff', {
      p_tenant_id: tenantId,
      p_line_ids: uniqueIds,
      p_patch: pPatch,
    });
    if (error) throw error;
    const row = data as Record<string, unknown> | null;
    const updated_count =
      row != null && row.updated_count != null ? Number(row.updated_count) : uniqueIds.length;
    return { updated_count: Number.isFinite(updated_count) ? updated_count : 0 };
  },

  async updateLineForStaff(
    tenantId: number,
    payload: PpStaffOrderLineUpdatePayload,
  ): Promise<PpOrderLine> {
    const patchFields: string[] = [];
    const args: Record<string, unknown> = {
      p_tenant_id: tenantId,
      p_line_id: payload.lineId,
    };

    const addField = (field: string, argName: string, value: unknown) => {
      patchFields.push(field);
      args[argName] = value;
    };

    if ('url' in payload && payload.url !== undefined) addField('url', 'p_url', payload.url);
    if ('needed_qty' in payload && payload.needed_qty !== undefined) {
      addField('needed_qty', 'p_needed_qty', payload.needed_qty);
    }
    if ('tracking_url' in payload) addField('tracking_url', 'p_tracking_url', payload.tracking_url ?? null);
    if ('tracking_urls' in payload) addField('tracking_urls', 'p_tracking_urls', payload.tracking_urls ?? []);
    if ('tracking_id' in payload) addField('tracking_id', 'p_tracking_id', payload.tracking_id ?? null);
    if ('tracking_ids' in payload) addField('tracking_ids', 'p_tracking_ids', payload.tracking_ids ?? []);
    if ('origin_order_number' in payload) {
      addField('origin_order_number', 'p_origin_order_number', payload.origin_order_number ?? '');
    }
    if ('description' in payload) addField('description', 'p_description', payload.description ?? null);
    if ('product_name' in payload) addField('product_name', 'p_product_name', payload.product_name ?? null);
    if ('image_url' in payload) addField('image_url', 'p_image_url', payload.image_url ?? null);
    if ('unit_price' in payload) addField('unit_price', 'p_unit_price', payload.unit_price ?? null);
    if ('pp_supplier_group_id' in payload) {
      addField('pp_supplier_group_id', 'p_pp_supplier_group_id', payload.pp_supplier_group_id ?? null);
    }
    if ('is_added_to_cart' in payload && payload.is_added_to_cart !== undefined) {
      addField('is_added_to_cart', 'p_is_added_to_cart', payload.is_added_to_cart);
    }
    if ('placement_status' in payload && payload.placement_status !== undefined) {
      addField('placement_status', 'p_placement_status', payload.placement_status);
    }
    if ('placed_qty' in payload) addField('placed_qty', 'p_placed_qty', payload.placed_qty ?? null);
    if ('cart_qty' in payload) addField('cart_qty', 'p_cart_qty', payload.cart_qty ?? null);
    if ('currency_code' in payload) addField('currency_code', 'p_currency_code', payload.currency_code ?? null);
    if ('in_flight_qty' in payload) addField('in_flight_qty', 'p_in_flight_qty', payload.in_flight_qty ?? null);
    if ('local_warehouse_qty' in payload) {
      addField('local_warehouse_qty', 'p_local_warehouse_qty', payload.local_warehouse_qty ?? null);
    }
    if ('delivered_qty' in payload) addField('delivered_qty', 'p_delivered_qty', payload.delivered_qty ?? null);
    if ('local_lost_qty' in payload) addField('local_lost_qty', 'p_local_lost_qty', payload.local_lost_qty ?? null);
    if ('local_damaged_qty' in payload) {
      addField('local_damaged_qty', 'p_local_damaged_qty', payload.local_damaged_qty ?? null);
    }

    args.p_patch_fields = patchFields;

    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      params: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('update_pp_order_line_staff', args);
    if (error) throw error;
    const parsed = parseLineRow(data as Record<string, unknown>);
    if (!parsed) throw new Error('Invalid order line response.');
    return parsed;
  },

  async deleteLineForStaff(tenantId: number, lineId: number): Promise<void> {
    const { error } = await supabase.rpc('delete_pp_order_line_staff', {
      p_tenant_id: tenantId,
      p_line_id: lineId,
    });
    if (error) throw error;
  },

  async addLineForStaff(
    tenantId: number,
    requestId: number,
    payload: PpStaffOrderLineWritePayload,
  ): Promise<PpOrderLine> {
    const { data, error } = await supabase.rpc('add_pp_order_line_staff', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
      p_url: payload.url,
      p_needed_qty: payload.needed_qty,
      p_tracking_url: payload.tracking_url ?? undefined,
      p_tracking_urls: payload.tracking_urls ?? undefined,
      p_origin_order_number: payload.origin_order_number ?? undefined,
      p_description: payload.description ?? undefined,
      p_product_name: payload.product_name ?? undefined,
      p_image_url: payload.image_url ?? undefined,
      p_unit_price: payload.unit_price ?? undefined,
      p_pp_supplier_group_id: payload.pp_supplier_group_id ?? undefined,
      p_is_added_to_cart: payload.is_added_to_cart,
      p_placement_status: payload.placement_status,
      p_placed_qty: payload.placed_qty ?? undefined,
    });
    if (error) throw error;
    const parsed = parseLineRow(data as Record<string, unknown>);
    if (!parsed) throw new Error('Invalid order line response.');
    const cartQty = payload.cart_qty;
    if (cartQty == null || !Number.isFinite(cartQty)) return parsed;
    return this.updateLineForStaff(tenantId, {
      lineId: parsed.id,
      cart_qty: cartQty,
    });
  },

  async createDraft(tenantId: number): Promise<PpPurchaseRequest> {
    const { data, error } = await supabase.rpc('create_pp_purchase_request_draft', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    return parseRequest(data);
  },

  async getRequest(tenantId: number, requestId: number): Promise<PpPurchaseRequest> {
    const { data, error } = await supabase.rpc('get_pp_purchase_request', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
    });
    if (error) throw error;
    return parseRequest(data);
  },

  async listLines(tenantId: number, requestId: number): Promise<PpOrderLine[]> {
    const { data, error } = await supabase.rpc('list_pp_order_lines_for_request', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
    });
    if (error) throw error;
    return parseLines(data);
  },

  async updateLine(
    tenantId: number,
    requestId: number,
    lineId: number,
    payload: { url: string; needed_qty: number; description?: string | null },
  ): Promise<PpOrderLine> {
    const { data, error } = await supabase.rpc('update_pp_order_line', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
      p_line_id: lineId,
      p_url: payload.url,
      p_needed_qty: payload.needed_qty,
      p_description: payload.description ?? undefined,
    });
    if (error) throw error;
    const parsed = parseLineRow(data as Record<string, unknown>);
    if (!parsed) throw new Error('Invalid order line response.');
    return parsed;
  },

  async deleteLine(tenantId: number, requestId: number, lineId: number): Promise<void> {
    const { error } = await supabase.rpc('delete_pp_order_line', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
      p_line_id: lineId,
    });
    if (error) throw error;
  },

  async addLine(
    tenantId: number,
    requestId: number,
    payload: { url: string; needed_qty: number; description?: string | null },
  ): Promise<PpOrderLine> {
    const { data, error } = await supabase.rpc('add_pp_order_line', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
      p_url: payload.url,
      p_needed_qty: payload.needed_qty,
      p_description: payload.description ?? undefined,
    });
    if (error) throw error;
    const parsed = parseLineRow(data as Record<string, unknown>);
    if (!parsed) throw new Error('Invalid order line response.');
    return parsed;
  },

  async updateInstructions(
    tenantId: number,
    requestId: number,
    bucketInstructions: PpBucketInstruction[],
  ): Promise<void> {
    const { error } = await supabase.rpc('update_pp_purchase_request_instructions', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
      p_bucket_instructions: bucketInstructions,
    });
    if (error) throw error;
  },

  async postRequest(tenantId: number, requestId: number): Promise<PpPurchaseRequestPostResult> {
    const { data, error } = await supabase.rpc('post_pp_purchase_request', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
    });
    if (error) throw error;
    return parsePostResult(data);
  },

  async deleteDraft(tenantId: number, requestId: number): Promise<void> {
    const { error } = await supabase.rpc('delete_pp_purchase_request_draft', {
      p_tenant_id: tenantId,
      p_request_id: requestId,
    });
    if (error) throw error;
  },

  async listPurchaseBatchesForLine(
    tenantId: number,
    lineId: number,
  ): Promise<
    Array<{
      id: number;
      origin_order_number: string;
      placed_qty: number;
      web_purchase_price: number | null;
      currency_code: string | null;
      uk_good_received: number;
      created_at: string;
    }>
  > {
    const { data, error } = await supabase
      .from('pp_purchase_batches')
      .select(
        'id, origin_order_number, placed_qty, web_purchase_price, currency_code, uk_good_received, created_at',
      )
      .eq('tenant_id', tenantId)
      .eq('order_line_id', lineId)
      .order('id', { ascending: true });
    if (error) throw error;
    return (data ?? []).map((r) => ({
      id: Number(r.id),
      origin_order_number: String(r.origin_order_number ?? ''),
      placed_qty: Number(r.placed_qty ?? 0),
      web_purchase_price: r.web_purchase_price == null ? null : Number(r.web_purchase_price),
      currency_code: typeof r.currency_code === 'string' ? r.currency_code : null,
      uk_good_received: Number(r.uk_good_received ?? 0),
      created_at: String(r.created_at ?? ''),
    }));
  },

  async upsertOrderLinePurchaseBatch(
    tenantId: number,
    input: {
      orderLineId: number;
      originOrderNumber: string;
      placedQty: number;
      batchId?: number | null;
      paymentRef?: string | null;
      webPurchasePrice?: number | null;
      peopleGroupMemberId?: number | null;
      orderUrl?: string | null;
    },
  ): Promise<PpPurchaseBatch[]> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('upsert_pp_order_line_purchase_batch', {
      p_tenant_id: tenantId,
      p_order_line_id: input.orderLineId,
      p_origin_order_number: input.originOrderNumber,
      p_placed_qty: input.placedQty,
      p_batch_id: input.batchId ?? null,
      p_payment_ref: input.paymentRef ?? null,
      p_web_purchase_price: input.webPurchasePrice ?? null,
      p_people_group_member_id: input.peopleGroupMemberId ?? null,
      p_order_url: input.orderUrl ?? null,
    });
    if (error) throw error;
    return parsePurchaseBatches(data);
  },

  async deleteOrderLinePurchaseBatch(
    tenantId: number,
    batchId: number,
    peopleGroupMemberId?: number | null,
  ): Promise<PpPurchaseBatch[]> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('delete_pp_order_line_purchase_batch', {
      p_tenant_id: tenantId,
      p_batch_id: batchId,
      p_people_group_member_id: peopleGroupMemberId ?? null,
    });
    if (error) throw error;
    return parsePurchaseBatches(data);
  },

  async updatePurchaseBatchTrackers(
    tenantId: number,
    input: {
      batchId: number;
      trackingUrls: string[];
      trackingIds: string[];
      peopleGroupMemberId?: number | null;
    },
  ): Promise<PpPurchaseBatch[]> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('update_pp_purchase_batch_trackers', {
      p_tenant_id: tenantId,
      p_batch_id: input.batchId,
      p_tracking_urls: input.trackingUrls,
      p_tracking_ids: input.trackingIds,
      p_people_group_member_id: input.peopleGroupMemberId ?? null,
    });
    if (error) throw error;
    return parsePurchaseBatches(data);
  },

  async upsertBatchParcel(
    tenantId: number,
    input: {
      batchId: number;
      trackingNumber: string;
      trackingUrl?: string | null;
      dispatchedAt?: string | null;
      estimatedArrivalAt?: string | null;
      parcelId?: number | null;
      allocatedQty?: number | null;
      peopleGroupMemberId?: number | null;
    },
  ): Promise<PpPurchaseBatch[]> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('upsert_pp_batch_parcel', {
      p_tenant_id: tenantId,
      p_batch_id: input.batchId,
      p_tracking_number: input.trackingNumber,
      p_tracking_url: input.trackingUrl ?? null,
      p_dispatched_at: input.dispatchedAt ?? null,
      p_estimated_arrival_at: input.estimatedArrivalAt ?? null,
      p_parcel_id: input.parcelId ?? null,
      p_people_group_member_id: input.peopleGroupMemberId ?? null,
      p_allocated_qty: input.allocatedQty ?? undefined,
    });
    if (error) throw error;
    return parsePurchaseBatches(data);
  },

  async markBatchParcelLost(
    tenantId: number,
    parcelId: number,
    comment?: string | null,
  ): Promise<void> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { error } = await rpc('mark_pp_batch_parcel_lost', {
      p_tenant_id: tenantId,
      p_parcel_id: parcelId,
      p_comment: comment ?? null,
    });
    if (error) throw error;
  },

  async deleteBatchParcel(
    tenantId: number,
    parcelId: number,
    peopleGroupMemberId?: number | null,
  ): Promise<PpPurchaseBatch[]> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('delete_pp_batch_parcel', {
      p_tenant_id: tenantId,
      p_parcel_id: parcelId,
      p_people_group_member_id: peopleGroupMemberId ?? null,
    });
    if (error) throw error;
    return parsePurchaseBatches(data);
  },

  async listParcelsForOrderNumber(
    tenantId: number,
    originOrderNumber: string,
    excludeBatchId?: number | null,
    peopleGroupMemberId?: number | null,
  ): Promise<
    Array<{
      tracking_number: string;
      tracking_url: string | null;
      dispatched_at: string | null;
      estimated_arrival_at: string | null;
      status: 'pending' | 'received';
    }>
  > {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('list_pp_parcels_for_order_number', {
      p_tenant_id: tenantId,
      p_origin_order_number: originOrderNumber,
      p_exclude_batch_id: excludeBatchId ?? null,
      p_people_group_member_id: peopleGroupMemberId ?? null,
    });
    if (error) throw error;
    if (!Array.isArray(data)) return [];
    return data
      .map((row) => {
        if (row == null || typeof row !== 'object') return null;
        const r = row as Record<string, unknown>;
        const tracking = typeof r.tracking_number === 'string' ? r.tracking_number : '';
        if (!tracking) return null;
        return {
          tracking_number: tracking,
          tracking_url: typeof r.tracking_url === 'string' ? r.tracking_url : null,
          dispatched_at: typeof r.dispatched_at === 'string' ? r.dispatched_at : null,
          estimated_arrival_at:
            typeof r.estimated_arrival_at === 'string' ? r.estimated_arrival_at : null,
          status: (r.status === 'received' ? 'received' : 'pending') as 'pending' | 'received',
        };
      })
      .filter((x): x is NonNullable<typeof x> => x != null);
  },

  async getOrderOverview(
    tenantId: number,
    originOrderNumber: string,
    peopleGroupMemberId?: number | null,
  ): Promise<{
    origin_order_number: string;
    order_url: string | null;
    has_issued_ap_bill: boolean;
    ap_bill_invoice_no: string | null;
    items: Array<{
      batch_id: number;
      order_line_id: number;
      product_name: string;
      needed_qty: number;
      placed_qty: number;
      web_purchase_price: number | null;
      currency_code: string | null;
      uk_good_received: number;
      has_issued_ap_bill: boolean;
    }>;
    parcels: Array<{
      id: number;
      purchase_batch_id: number | null;
      order_line_id: number;
      product_name: string;
      tracking_number: string;
      tracking_url: string | null;
      status: 'pending' | 'received';
      dispatched_at: string | null;
      estimated_arrival_at: string | null;
      received_at: string | null;
      received_qty: number;
    }>;
  }> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('get_pp_order_overview', {
      p_tenant_id: tenantId,
      p_origin_order_number: originOrderNumber,
      p_people_group_member_id: peopleGroupMemberId ?? null,
    });
    if (error) throw error;
    const raw = (data ?? {}) as Record<string, unknown>;
    const items = Array.isArray(raw.items) ? (raw.items as never[]) : [];
    const parcels = Array.isArray(raw.parcels) ? (raw.parcels as never[]) : [];
    return {
      origin_order_number:
        typeof raw.origin_order_number === 'string' ? raw.origin_order_number : originOrderNumber,
      order_url: typeof raw.order_url === 'string' ? raw.order_url : null,
      has_issued_ap_bill: Boolean(raw.has_issued_ap_bill),
      ap_bill_invoice_no:
        typeof raw.ap_bill_invoice_no === 'string' ? raw.ap_bill_invoice_no : null,
      items,
      parcels,
    };
  },

  async listOrderNumbersForStoreSupplier(
    tenantId: number,
    supplierGroupId: number,
    urlHost: string,
    peopleGroupMemberId?: number | null,
  ): Promise<
    Array<{
      origin_order_number: string;
      order_url: string | null;
      line_count: number;
      total_qty: number;
    }>
  > {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('list_pp_order_numbers_for_store_supplier', {
      p_tenant_id: tenantId,
      p_supplier_group_id: supplierGroupId,
      p_url_host: urlHost,
      p_people_group_member_id: peopleGroupMemberId ?? null,
    });
    if (error) throw error;
    if (!Array.isArray(data)) return [];
    return data
      .map((row) => {
        if (row == null || typeof row !== 'object') return null;
        const r = row as Record<string, unknown>;
        const orderNo = typeof r.origin_order_number === 'string' ? r.origin_order_number : '';
        if (!orderNo) return null;
        return {
          origin_order_number: orderNo,
          order_url: typeof r.order_url === 'string' ? r.order_url : null,
          line_count: Number(r.line_count ?? 0),
          total_qty: Number(r.total_qty ?? 0),
        };
      })
      .filter((x): x is NonNullable<typeof x> => x != null);
  },

  async listOriginParcels(
    tenantId: number,
    supplierGroupId?: number | null,
  ): Promise<
    Array<{
      id: number;
      order_line_id: number;
      tracking_number: string;
      status: 'pending' | 'received';
      received_at: string | null;
      pp_supplier_group_id: number | null;
      product_name: string | null;
      batches: Array<{
        purchase_batch_id: number;
        origin_order_number: string;
        placed_qty: number;
        uk_good_received: number;
        uk_ready_qty: number;
        received_in_parcel_qty: number;
      }>;
    }>
  > {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('list_pp_origin_parcels', {
      p_tenant_id: tenantId,
      p_supplier_group_id: supplierGroupId ?? null,
    });
    if (error) throw error;
    return Array.isArray(data) ? (data as never[]) : [];
  },

  async receiveOriginParcel(
    tenantId: number,
    parcelId: number,
    items: Array<{
      purchase_batch_id: number;
      received_qty: number;
      item_condition?: 'good' | 'damaged' | 'wrong_item';
      comment?: string;
    }>,
  ): Promise<PpOrderLine[]> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('receive_pp_origin_parcel', {
      p_tenant_id: tenantId,
      p_parcel_id: parcelId,
      p_items: items,
    });
    if (error) throw error;
    const raw = data && typeof data === 'object' ? (data as Record<string, unknown>) : null;
    return raw && Array.isArray(raw.lines) ? parseLines(raw.lines) : [];
  },

  async unreceiveOriginParcel(
    tenantId: number,
    parcelId: number,
    purchaseBatchId?: number | null,
  ): Promise<PpOrderLine[]> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('unreceive_pp_origin_parcel', {
      p_tenant_id: tenantId,
      p_parcel_id: parcelId,
      p_purchase_batch_id: purchaseBatchId ?? null,
    });
    if (error) throw error;
    const raw = data && typeof data === 'object' ? (data as Record<string, unknown>) : null;
    return raw && Array.isArray(raw.lines) ? parseLines(raw.lines) : [];
  },

  async cancelOrderLineUnplacedQty(
    tenantId: number,
    orderLineId: number,
    cancelQty: number,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('cancel_pp_order_line_unplaced_qty', {
      p_tenant_id: tenantId,
      p_order_line_id: orderLineId,
      p_cancel_qty: cancelQty,
    });
    if (error) throw error;
    return data;
  },

  async flagUkComplaint(
    tenantId: number,
    purchaseBatchId: number,
    issueType: 'missing' | 'damaged' | 'wrong_item' | 'parcel_lost' | 'store_cancelled_post_checkout',
    qty: number,
    parcelId?: number | null,
    comment?: string | null,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('flag_pp_uk_complaint', {
      p_tenant_id: tenantId,
      p_purchase_batch_id: purchaseBatchId,
      p_issue_type: issueType,
      p_qty: qty,
      p_parcel_id: parcelId ?? null,
      p_comment: comment ?? null,
    });
    if (error) throw error;
    return data;
  },

  async updateUkComplaintReturn(
    tenantId: number,
    complaintId: number,
    returnTrackingNumber?: string | null,
    returnStatus?: string | null,
    comment?: string | null,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('update_pp_uk_complaint_return', {
      p_tenant_id: tenantId,
      p_complaint_id: complaintId,
      p_return_tracking_number: returnTrackingNumber ?? null,
      p_return_status: returnStatus ?? null,
      p_comment: comment ?? null,
    });
    if (error) throw error;
    return data;
  },

  async resolveUkComplaint(
    tenantId: number,
    complaintId: number,
    resolution: 'replaced' | 'refunded' | 'written_off',
    liabilityParty?: 'store' | 'uk_supplier' | 'brandwala' | null,
    refundedAmount?: number | null,
    comment?: string | null,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('resolve_pp_uk_complaint', {
      p_tenant_id: tenantId,
      p_complaint_id: complaintId,
      p_resolution: resolution,
      p_liability_party: liabilityParty ?? null,
      p_refunded_amount: refundedAmount ?? null,
      p_comment: comment ?? null,
    });
    if (error) throw error;
    return data;
  },

  async listUkComplaints(
    tenantId: number,
    filters?: {
      status?: 'open' | 'resolved' | null;
      issueType?: string | null;
      supplierGroupId?: number | null;
      orderLineId?: number | null;
    },
  ): Promise<Array<Record<string, unknown>>> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: Array<Record<string, unknown>> | null; error: Error | null }>;
    const { data, error } = await rpc('list_pp_uk_complaints', {
      p_tenant_id: tenantId,
      p_status: filters?.status ?? null,
      p_issue_type: filters?.issueType ?? null,
      p_supplier_group_id: filters?.supplierGroupId ?? null,
      p_order_line_id: filters?.orderLineId ?? null,
    });
    if (error) throw error;
    return data ?? [];
  },

  async getOrderLineStageBreakdown(
    tenantId: number,
    orderLineId: number,
  ): Promise<Record<string, number>> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: Record<string, number> | null; error: Error | null }>;
    const { data, error } = await rpc('get_pp_order_line_stage_breakdown', {
      p_tenant_id: tenantId,
      p_order_line_id: orderLineId,
    });
    if (error) throw error;
    return data ?? {};
  },

  async syncApBillDraftFromOrder(tenantId: number, billId: number): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('sync_pp_ap_bill_draft_from_order', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
    return data;
  },

  async createApVendorCreditNote(
    tenantId: number,
    complaintId: number,
    amount?: number | null,
    notes?: string | null,
  ): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('create_pp_ap_vendor_credit_note', {
      p_tenant_id: tenantId,
      p_complaint_id: complaintId,
      p_amount: amount ?? null,
      p_notes: notes ?? null,
    });
    if (error) throw error;
    return data;
  },

  async voidStoreApBill(tenantId: number, billId: number): Promise<unknown> {
    const rpc = supabase.rpc.bind(supabase) as unknown as (
      fn: string,
      args: Record<string, unknown>,
    ) => Promise<{ data: unknown; error: Error | null }>;
    const { data, error } = await rpc('void_pp_store_ap_bill', {
      p_tenant_id: tenantId,
      p_bill_id: billId,
    });
    if (error) throw error;
    return data;
  },

  async getProxyPurchaseDashboardSummary(tenantId: number): Promise<{
    requests: number;
    in_flight: number;
    total: number;
  }> {
    const { data, error } = await supabase.rpc('rpc_proxy_purchase_dashboard_summary', {
      p_tenant_id: tenantId,
    });
    if (error) throw error;
    const obj = (data ?? {}) as Record<string, unknown>;
    return {
      requests: Number(obj.requests ?? 0),
      in_flight: Number(obj.in_flight ?? 0),
      total: Number(obj.total ?? 0),
    };
  },
};