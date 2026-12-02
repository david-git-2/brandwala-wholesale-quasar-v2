import type { BillNetBalances } from 'src/modules/finance/submodules/bills_pays/types/billBalances';
import {
  LEGACY_SHIPMENT_AP_KINDS,
  SHIPMENT_AP_COST_BUCKETS,
  type ShipmentApKind,
} from '../constants/shipmentApBuckets';
import type { ShipmentApIssueParties } from '../types/shipmentApIssueParties';

export type { ShipmentApKind };

export type ShipmentApBillCostLine = {
  cost_component: string;
  amount: number;
  description?: string | null;
};

export type ShipmentApBillRow = {
  id: number;
  invoice_no: string;
  invoice_date?: string | null;
  ap_kind: ShipmentApKind | null;
  ap_shipment_id?: number | null;
  source_type: string | null;
  source_id: string | null;
  source_key: string | null;
  invoice_status: string;
  payment_status: string | null;
  total_amount: number;
  due_amount: number;
  net_balances?: BillNetBalances;
  section_id?: number | null;
  section_title?: string | null;
  cost_lines?: ShipmentApBillCostLine[];
};

/** Cost bucket / legacy AP kind from `source_key` + `ap_kind` (incl. per-line `entry:{id}` bills). */
export const resolveShipmentApBillKind = (
  sourceKey: string | null | undefined,
  apKind: string | null | undefined,
): ShipmentApKind | null => {
  const sk = sourceKey?.trim();
  const ak = apKind?.trim();
  if (sk?.toLowerCase().startsWith('entry:')) {
    if (!ak) return null;
    return ak as ShipmentApKind;
  }
  const key = sk ?? ak;
  if (!key) return null;
  const prefix = key.includes(':') ? key.split(':')[0] : key;
  if (
    (SHIPMENT_AP_COST_BUCKETS as readonly string[]).includes(prefix)
    || (LEGACY_SHIPMENT_AP_KINDS as readonly string[]).includes(
      prefix as (typeof LEGACY_SHIPMENT_AP_KINDS)[number],
    )
  ) {
    return prefix as ShipmentApKind;
  }
  if (
    ak
    && ((SHIPMENT_AP_COST_BUCKETS as readonly string[]).includes(ak)
      || (LEGACY_SHIPMENT_AP_KINDS as readonly string[]).includes(
        ak as (typeof LEGACY_SHIPMENT_AP_KINDS)[number],
      ))
  ) {
    return ak as ShipmentApKind;
  }
  return key as ShipmentApKind;
};

export const shipmentApBillBucket = (bill: ShipmentApBillRow): ShipmentApKind | null =>
  resolveShipmentApBillKind(bill.source_key, bill.ap_kind);

/** Currency from `source_key` (`{bucket}:{currency}` or `{bucket}:{currency}:{suffix}`). */
export const shipmentApBillPlugCurrency = (bill: ShipmentApBillRow): string | null => {
  const key = bill.source_key ?? bill.ap_kind;
  if (!key || !key.includes(':')) return null;
  const parts = key.split(':').map((p) => p.trim()).filter(Boolean);
  if (parts.length < 2) return null;
  return parts[1].toUpperCase();
};

export type ShipmentApBucketPaidTotals = {
  bdt_paid: number;
  foreign_paid: number;
  conversion_rate: number;
  payment_count: number;
};

export type ShipmentApFxSnapshot = {
  product_conversion_rate: number;
  cargo_conversion_rate: number;
  cargo_rate: number;
  transaction_rate: number;
  goods_bdt: number;
  freight_bdt: number;
  freight_bdt_per_kg: number;
  kg_basis: number;
  product_foreign: number;
  cargo_foreign: number;
  material: ShipmentApBucketPaidTotals;
  freight: ShipmentApBucketPaidTotals;
  customs: ShipmentApBucketPaidTotals;
  handling: ShipmentApBucketPaidTotals;
  finance: ShipmentApBucketPaidTotals;
  other: ShipmentApBucketPaidTotals;
};

const num = (v: unknown, fallback = 0): number => {
  const n = Number(v);
  return Number.isFinite(n) ? n : fallback;
};

const parseBucketPaid = (raw: unknown): ShipmentApBucketPaidTotals => {
  const o = raw && typeof raw === 'object' ? (raw as Record<string, unknown>) : {};
  return {
    bdt_paid: num(o.bdt_paid),
    foreign_paid: num(o.foreign_paid),
    conversion_rate: num(o.conversion_rate, 1),
    payment_count: num(o.payment_count),
  };
};

export function parseShipmentApFxSnapshot(raw: unknown): ShipmentApFxSnapshot | null {
  if (!raw || typeof raw !== 'object') return null;
  const fx = raw as Record<string, unknown>;
  return {
    product_conversion_rate: num(fx.product_conversion_rate, 1),
    cargo_conversion_rate: num(fx.cargo_conversion_rate, 1),
    cargo_rate: num(fx.cargo_rate),
    transaction_rate: num(fx.transaction_rate ?? fx.blended_rate, 1),
    goods_bdt: num(fx.goods_bdt),
    freight_bdt: num(fx.freight_bdt),
    freight_bdt_per_kg: num(fx.freight_bdt_per_kg),
    kg_basis: num(fx.kg_basis),
    product_foreign: num(fx.product_foreign),
    cargo_foreign: num(fx.cargo_foreign),
    material: parseBucketPaid(fx.material),
    freight: parseBucketPaid(fx.freight),
    customs: parseBucketPaid(fx.customs),
    handling: parseBucketPaid(fx.handling),
    finance: parseBucketPaid(fx.finance),
    other: parseBucketPaid(fx.other),
  };
}

export type ShipmentSettingsFinanceBundle = {
  apBills: ShipmentApBillRow[];
  apFx: ShipmentApFxSnapshot | null;
  costEntries: unknown[];
  apIssueParties: ShipmentApIssueParties | null;
};

const isLockedShipmentApBill = (bill: ShipmentApBillRow): boolean =>
  bill.invoice_status !== 'draft' && bill.invoice_status !== 'voided';

export function findShipmentApBill(
  bills: ShipmentApBillRow[],
  kind: ShipmentApKind,
  opts?: { currencyCode?: string | null },
): ShipmentApBillRow | null {
  const matches = bills.filter((b) => shipmentApBillBucket(b) === kind);
  if (matches.length === 0) {
    const unbucketedIssued = bills.filter(
      (b) => !shipmentApBillBucket(b) && isLockedShipmentApBill(b),
    );
    if (unbucketedIssued.length === 1 && kind === 'material') {
      return unbucketedIssued[0];
    }
    return null;
  }
  if (matches.length === 1) return matches[0];
  const ccy = opts?.currencyCode?.trim().toUpperCase();
  if (ccy) {
    const byCurrency = matches.find((b) => shipmentApBillPlugCurrency(b) === ccy);
    if (byCurrency) return byCurrency;
  }
  return matches[0];
}

/** @deprecated Use fetchShipmentMoneyKernelBundle from shipmentMoneyKernelRepository */
export {
  fetchShipmentMoneyKernelBundle as fetchShipmentSettingsFinanceBundle,
  syncShipmentApBills,
  issueShipmentApBillForKind,
} from './shipmentMoneyKernelRepository';
