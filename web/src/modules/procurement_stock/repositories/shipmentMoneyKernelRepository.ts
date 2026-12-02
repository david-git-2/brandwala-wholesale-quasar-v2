import { supabase } from 'src/boot/supabase';
import type { BillDetailBundle } from 'src/modules/finance/submodules/bills_pays/repositories/billsRepository';
import { parseBillDetailBundleFromRpc } from 'src/modules/finance/submodules/bills_pays/repositories/billsRepository';
import type { BillNetBalances } from 'src/modules/finance/submodules/bills_pays/types/billBalances';
import {
  LEGACY_SHIPMENT_AP_KINDS,
  SHIPMENT_AP_COST_BUCKETS,
  type ShipmentApKind,
} from '../constants/shipmentApBuckets';
import {
  parseShipmentApFxSnapshot,
  type ShipmentApBillCostLine,
  type ShipmentApBillRow,
  type ShipmentApFxSnapshot,
  type ShipmentSettingsFinanceBundle,
} from './shipmentApBillsRepository';
import { parseShipmentApIssueParties } from '../types/shipmentApIssueParties';

export type ShipmentMoneyKernelBundle = ShipmentSettingsFinanceBundle;

const shipmentApBucketFromKey = (key: string | null | undefined): ShipmentApKind | null => {
  if (!key?.trim()) return null;
  const bucket = key.includes(':') ? key.split(':')[0] : key;
  if (
    (SHIPMENT_AP_COST_BUCKETS as readonly string[]).includes(bucket)
    || (LEGACY_SHIPMENT_AP_KINDS as readonly string[]).includes(bucket)
  ) {
    return bucket as ShipmentApKind;
  }
  return null;
};

export const parseShipmentApBillRow = (raw: unknown): ShipmentApBillRow => {
  const o = raw && typeof raw === 'object' ? (raw as Record<string, unknown>) : {};
  const nb = o.net_balances;
  const sourceKey = (o.source_key as string | null) ?? null;
  const apKindRaw = (o.ap_kind as string | null) ?? null;
  const apKind =
    (apKindRaw as ShipmentApKind | null) ?? shipmentApBucketFromKey(sourceKey);
  return {
    id: Number(o.id),
    invoice_no: String(o.invoice_no ?? ''),
    invoice_date:
      typeof o.invoice_date === 'string' && o.invoice_date.trim() !== ''
        ? o.invoice_date.slice(0, 10)
        : null,
    ap_kind: apKind,
    ap_shipment_id:
      o.ap_shipment_id != null && Number.isFinite(Number(o.ap_shipment_id))
        ? Number(o.ap_shipment_id)
        : null,
    source_type: (o.source_type as string | null) ?? null,
    source_id: (o.source_id as string | null) ?? null,
    source_key: sourceKey,
    invoice_status: String(o.invoice_status ?? ''),
    payment_status: (o.payment_status as string | null) ?? null,
    total_amount: Number(o.total_amount) || 0,
    due_amount: Number(o.due_amount) || 0,
    net_balances:
      nb && typeof nb === 'object' ? (nb as BillNetBalances) : undefined,
    section_id:
      o.section_id != null && Number.isFinite(Number(o.section_id))
        ? Number(o.section_id)
        : null,
    section_title:
      typeof o.section_title === 'string' && o.section_title.trim() !== ''
        ? o.section_title.trim()
        : null,
    cost_lines: parseShipmentApBillCostLines(o.cost_lines),
  };
};

const parseShipmentApBillCostLines = (raw: unknown): ShipmentApBillCostLine[] | undefined => {
  if (!Array.isArray(raw) || raw.length === 0) return undefined;
  const lines = raw
    .map((item): ShipmentApBillCostLine | null => {
      if (!item || typeof item !== 'object') return null;
      const row = item as Record<string, unknown>;
      const amount = Number(row.amount);
      const cost_component = String(row.cost_component ?? 'misc');
      if (!Number.isFinite(amount) || amount <= 0) return null;
      return {
        cost_component,
        amount,
        description: (row.description as string | null) ?? null,
      } satisfies ShipmentApBillCostLine;
    })
    .filter((line): line is ShipmentApBillCostLine => line != null);
  return lines.length > 0 ? lines : undefined;
};

export const parseShipmentApBillRows = (raw: unknown): ShipmentApBillRow[] => {
  if (!Array.isArray(raw)) return [];
  return raw
    .map(parseShipmentApBillRow)
    .filter((row) => Number.isFinite(row.id) && row.id > 0);
};

export function parseShipmentMoneyKernelBundlePayload(
  data: unknown,
): ShipmentMoneyKernelBundle {
  const payload = data && typeof data === 'object' ? (data as Record<string, unknown>) : {};
  const apBills = Array.isArray(payload.ap_bills)
    ? payload.ap_bills.map(parseShipmentApBillRow)
    : [];
  const costEntries = Array.isArray(payload.cost_entries) ? payload.cost_entries : [];
  return {
    apBills,
    apFx: parseShipmentApFxSnapshot(payload.ap_fx),
    costEntries,
    apIssueParties: parseShipmentApIssueParties(payload.ap_issue_parties),
  };
}

export async function fetchShipmentMoneyKernelBundle(
  shipmentId: number,
  _contextTenantId?: number | null,
): Promise<ShipmentMoneyKernelBundle> {
  const { data, error } = await supabase.rpc('get_shipment_money_kernel_bundle', {
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
  return parseShipmentMoneyKernelBundlePayload(data);
}

export async function issueShipmentApBillV2(
  shipmentId: number,
  billId: number,
): Promise<ShipmentMoneyKernelBundle> {
  const { data, error } = await supabase.rpc('issue_shipment_ap_bill_v2', {
    p_shipment_id: shipmentId,
    p_bill_id: billId,
  });
  if (error) throw error;
  const root = data && typeof data === 'object' ? (data as Record<string, unknown>) : {};
  const finance = root.finance_bundle ?? root;
  return parseShipmentMoneyKernelBundlePayload(finance);
}

export async function syncShipmentApBills(shipmentId: number): Promise<void> {
  const { error } = await supabase.rpc('sync_shipment_ap_bills', {
    p_shipment_id: shipmentId,
  });
  if (error) throw error;
}

export async function issueShipmentApBillForKind(
  shipmentId: number,
  apKind: ShipmentApKind,
): Promise<BillDetailBundle> {
  const { data, error } = await supabase.rpc('issue_shipment_ap_bill_for_kind', {
    p_shipment_id: shipmentId,
    p_ap_kind: apKind,
  });
  if (error) throw error;
  return parseBillDetailBundleFromRpc(data);
}

export type { ShipmentApFxSnapshot };
