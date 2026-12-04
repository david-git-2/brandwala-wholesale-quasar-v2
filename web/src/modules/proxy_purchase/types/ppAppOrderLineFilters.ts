import type { LocationQuery, LocationQueryValue } from 'vue-router';
import type {
  PpOrderLine,
  PpOrderLinePlacementStatus,
  PpOrderLineStatus,
} from './ppPurchaseRequest';

export type PpAppOrderLineGroupBy = 'none' | 'store_url';

export type PpAppOrderLineStageFilter =
  | 'unassigned_supplier'
  | 'unplaced'
  | 'in_cart'
  | 'no_parcel'
  | 'uk_pending'
  | 'uk_ready'
  | 'in_flight'
  | 'local_warehouse'
  | 'delivered'
  | 'open_complaint'
  | 'refunded_lost'
  | 'cancelled';

export const PP_APP_ORDER_LINE_STAGE_OPTIONS: Array<{
  value: PpAppOrderLineStageFilter;
  label: string;
}> = [
  { value: 'unassigned_supplier', label: 'Unassigned supplier' },
  { value: 'unplaced', label: 'Unplaced' },
  { value: 'in_cart', label: 'In cart' },
  { value: 'no_parcel', label: 'No parcel' },
  { value: 'uk_pending', label: 'UK Pending' },
  { value: 'uk_ready', label: 'UK Ready' },
  { value: 'in_flight', label: 'In Flight' },
  { value: 'local_warehouse', label: 'Local Warehouse' },
  { value: 'delivered', label: 'Delivered' },
  { value: 'open_complaint', label: 'Open Complaint' },
  { value: 'refunded_lost', label: 'Refunded / Lost' },
  { value: 'cancelled', label: 'Cancelled' },
];

export const PP_APP_ORDER_LINE_STATUS_OPTIONS: Array<{
  value: PpOrderLineStatus;
  label: string;
}> = [
  { value: 'draft', label: 'Draft' },
  { value: 'requested', label: 'Requested' },
  { value: 'processing', label: 'Processing' },
  { value: 'done', label: 'Done' },
  { value: 'cancelled', label: 'Cancelled' },
];

export type PpAppOrderLineListFilters = {
  pp_customer_group_id: number | null;
  pp_supplier_group_id: number | null;
  shipment_id: number | null;
  purchase_request_id: number | null;
  placement_statuses: PpOrderLinePlacementStatus[];
  stages: PpAppOrderLineStageFilter[];
  statuses: PpOrderLineStatus[];
  order_number: string;
  tracking_number: string;
  url_hosts: string[];
  /** Remaining supplier AP qty > 0 (not “stamp is null”). */
  unbilled_ap: boolean;
  /** Remaining product AR qty (local good) > 0. */
  unbilled_ar: boolean;
};

export const emptyPpAppOrderLineListFilters = (): PpAppOrderLineListFilters => ({
  pp_customer_group_id: null,
  pp_supplier_group_id: null,
  shipment_id: null,
  purchase_request_id: null,
  placement_statuses: [],
  stages: [],
  statuses: [],
  order_number: '',
  tracking_number: '',
  url_hosts: [],
  unbilled_ap: false,
  unbilled_ar: false,
});

export type PpAppOrderLineFilterGroupOption = {
  id: number;
  name: string;
};

export type PpAppOrderLineFilterShipmentOption = {
  id: number;
  name: string;
  shipment_code: string;
};

export type PpAppOrderLineFilterRequestOption = {
  id: number;
  request_number: string | null;
  people_group_name: string;
};

export type PpAppOrderLineStaffFilterOptions = {
  url_hosts: string[];
  placement_statuses: PpOrderLinePlacementStatus[];
  customer_groups: PpAppOrderLineFilterGroupOption[];
  supplier_groups: PpAppOrderLineFilterGroupOption[];
  shipments: PpAppOrderLineFilterShipmentOption[];
  purchase_requests: PpAppOrderLineFilterRequestOption[];
};

export function ppAppOrderLineRequestFilterLabel(
  option: Pick<PpAppOrderLineFilterRequestOption, 'id' | 'request_number'>,
): string {
  const num = option.request_number?.trim();
  return num || `Request #${option.id}`;
}

export function countActivePpAppOrderLineFilters(filters: PpAppOrderLineListFilters): number {
  let count = 0;
  if (filters.pp_customer_group_id != null) count += 1;
  if (filters.pp_supplier_group_id != null) count += 1;
  if (filters.shipment_id != null) count += 1;
  if (filters.purchase_request_id != null) count += 1;
  if (filters.placement_statuses.length > 0) count += 1;
  if (filters.stages.length > 0) count += 1;
  if (filters.statuses.length > 0) count += 1;
  if (filters.order_number.trim()) count += 1;
  if (filters.tracking_number.trim()) count += 1;
  if (filters.url_hosts.length > 0) count += 1;
  if (filters.unbilled_ap) count += 1;
  if (filters.unbilled_ar) count += 1;
  return count;
}

const matchesStageFilter = (line: PpOrderLine, stage: PpAppOrderLineStageFilter): boolean => {
  const n = (v: number | null | undefined) => Number(v ?? 0);
  const batches = line.purchase_batches ?? [];
  switch (stage) {
    case 'unassigned_supplier':
      return line.pp_supplier_group_id == null;
    case 'unplaced':
      return n(line.unplaced_open_qty) > 0;
    case 'in_cart':
      return n(line.cart_qty) > 0 && n(line.placed_qty) < n(line.needed_qty);
    case 'no_parcel':
      return batches.length > 0 && batches.some((b) => !(b.parcels && b.parcels.length > 0));
    case 'uk_pending':
      return n(line.uk_pending_qty) > 0;
    case 'uk_ready':
      return n(line.uk_ready_qty) > 0;
    case 'in_flight':
      return n(line.in_flight_qty) > 0;
    case 'local_warehouse':
      return n(line.local_warehouse_qty) > 0;
    case 'delivered':
      return n(line.delivered_qty) > 0;
    case 'open_complaint':
      return n(line.open_complaint_qty) > 0;
    case 'refunded_lost':
      return (
        n(line.uk_refund_qty) > 0 ||
        n(line.uk_lost_qty) > 0 ||
        n(line.local_lost_qty) > 0 ||
        n(line.local_damaged_qty) > 0
      );
    case 'cancelled':
      return n(line.cancelled_qty) > 0 || line.status === 'cancelled';
  }
};

export function filterPpOrderLines(
  lines: PpOrderLine[],
  filters: PpAppOrderLineListFilters,
): PpOrderLine[] {
  const orderNeedle = filters.order_number.trim().toLowerCase();
  const trackingNeedle = filters.tracking_number.trim().toLowerCase();
  const hasStages = filters.stages.length > 0;
  const hasStatuses = filters.statuses.length > 0;
  if (!hasStages && !hasStatuses && !orderNeedle && !trackingNeedle) {
    return lines;
  }
  const statusSet = hasStatuses ? new Set(filters.statuses) : null;

  return lines.filter((line) => {
    if (statusSet && !statusSet.has(line.status)) {
      return false;
    }
    if (hasStages && !filters.stages.some((stage) => matchesStageFilter(line, stage))) {
      return false;
    }
    if (orderNeedle) {
      const batchMatch = (line.purchase_batches ?? []).some((b) =>
        b.origin_order_number.toLowerCase().includes(orderNeedle),
      );
      const lineMatch = (line.origin_order_number ?? '').toLowerCase().includes(orderNeedle);
      if (!batchMatch && !lineMatch) return false;
    }
    if (trackingNeedle) {
      const parcelMatch = (line.purchase_batches ?? []).some((b) =>
        (b.parcels ?? []).some((p) =>
          p.tracking_number.toLowerCase().includes(trackingNeedle),
        ),
      );
      const lineTrackingMatch = (line.tracking_id ?? '').toLowerCase().includes(trackingNeedle);
      if (!parcelMatch && !lineTrackingMatch) return false;
    }
    return true;
  });
}

export function serializePpAppOrderLineListFilters(
  filters: PpAppOrderLineListFilters,
): string {
  return JSON.stringify({
    c: filters.pp_customer_group_id,
    s: filters.pp_supplier_group_id,
    sh: filters.shipment_id,
    pr: filters.purchase_request_id,
    p: [...filters.placement_statuses].sort(),
    st: [...filters.stages].sort(),
    ss: [...filters.statuses].sort(),
    on: filters.order_number.trim(),
    tn: filters.tracking_number.trim(),
    u: filters.url_hosts.map((h) => h.trim().toLowerCase()).filter(Boolean).sort(),
    ap: filters.unbilled_ap,
    ar: filters.unbilled_ar,
  });
}

export const PP_APP_ORDER_LINE_FILTER_QUERY_KEYS = [
  'customer',
  'supplier',
  'shipment',
  'request',
  'stages',
  'statuses',
  'placements',
  'order',
  'tracking',
  'hosts',
  'unbilled_ap',
  'unbilled_ar',
  'group',
] as const;

const STAGE_VALUES = new Set(PP_APP_ORDER_LINE_STAGE_OPTIONS.map((o) => o.value));
const STATUS_VALUES = new Set(PP_APP_ORDER_LINE_STATUS_OPTIONS.map((o) => o.value));
const PLACEMENT_VALUES = new Set<PpOrderLinePlacementStatus>([
  'none',
  'draft',
  'requested',
  'processing',
  'cancelled',
  'added_to_cart',
  'order_placed',
  'cargo_warehouse',
  'in_flight',
  'local_warehouse',
  'delivered',
  'lost',
]);

const queryScalar = (
  value: LocationQueryValue | LocationQueryValue[] | undefined,
): string => {
  if (Array.isArray(value)) return String(value[0] ?? '').trim();
  return String(value ?? '').trim();
};

const parseId = (raw: string): number | null => {
  if (!raw) return null;
  const n = Number(raw);
  return Number.isInteger(n) && n > 0 ? n : null;
};

const parseCsv = (raw: string): string[] =>
  raw
    .split(',')
    .map((part) => part.trim())
    .filter(Boolean);

export function ppAppOrderLineFiltersFromQuery(query: LocationQuery): {
  filters: PpAppOrderLineListFilters;
  groupBy: PpAppOrderLineGroupBy;
} {
  const stages = parseCsv(queryScalar(query.stages)).filter((v): v is PpAppOrderLineStageFilter =>
    STAGE_VALUES.has(v as PpAppOrderLineStageFilter),
  );
  const statuses = parseCsv(queryScalar(query.statuses)).filter((v): v is PpOrderLineStatus =>
    STATUS_VALUES.has(v as PpOrderLineStatus),
  );
  const placements = parseCsv(queryScalar(query.placements)).filter(
    (v): v is PpOrderLinePlacementStatus => PLACEMENT_VALUES.has(v as PpOrderLinePlacementStatus),
  );
  const groupRaw = queryScalar(query.group);
  return {
    filters: {
      pp_customer_group_id: parseId(queryScalar(query.customer)),
      pp_supplier_group_id: parseId(queryScalar(query.supplier)),
      shipment_id: parseId(queryScalar(query.shipment)),
      purchase_request_id: parseId(queryScalar(query.request)),
      placement_statuses: placements,
      stages,
      statuses,
      order_number: queryScalar(query.order),
      tracking_number: queryScalar(query.tracking),
      url_hosts: normalizePpAppOrderLineUrlHosts(parseCsv(queryScalar(query.hosts))),
      unbilled_ap: queryScalar(query.unbilled_ap) === '1',
      unbilled_ar: queryScalar(query.unbilled_ar) === '1',
    },
    groupBy: groupRaw === 'store_url' ? 'store_url' : 'none',
  };
}

export function ppAppOrderLineFiltersToQuery(
  filters: PpAppOrderLineListFilters,
  groupBy: PpAppOrderLineGroupBy,
): Record<string, string | undefined> {
  return {
    customer: filters.pp_customer_group_id != null ? String(filters.pp_customer_group_id) : undefined,
    supplier: filters.pp_supplier_group_id != null ? String(filters.pp_supplier_group_id) : undefined,
    shipment: filters.shipment_id != null ? String(filters.shipment_id) : undefined,
    request: filters.purchase_request_id != null ? String(filters.purchase_request_id) : undefined,
    stages: filters.stages.length ? [...filters.stages].join(',') : undefined,
    statuses: filters.statuses.length ? [...filters.statuses].join(',') : undefined,
    placements: filters.placement_statuses.length
      ? [...filters.placement_statuses].join(',')
      : undefined,
    order: filters.order_number.trim() || undefined,
    tracking: filters.tracking_number.trim() || undefined,
    hosts: filters.url_hosts.length
      ? normalizePpAppOrderLineUrlHosts(filters.url_hosts).join(',')
      : undefined,
    unbilled_ap: filters.unbilled_ap ? '1' : undefined,
    unbilled_ar: filters.unbilled_ar ? '1' : undefined,
    group: groupBy === 'store_url' ? 'store_url' : undefined,
  };
}

export function normalizePpAppOrderLineUrlHosts(hosts: string[]): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const raw of hosts) {
    const host = raw.trim().toLowerCase();
    if (!host || seen.has(host)) continue;
    seen.add(host);
    out.push(host);
  }
  return out;
}