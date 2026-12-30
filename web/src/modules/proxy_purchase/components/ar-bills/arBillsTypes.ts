import type { PpOrderLine } from '../../types/ppPurchaseRequest';
import type { PpArBillListRow, PpArBillableLine } from '../../repositories/ppBillsRepository';
import { ppArBillableQty, ppArLocalWarehouseCap } from '../../utils/ppArBillMath';
import { derivePpLineQuantityStatus } from '../../utils/ppOrderLineQuantityStatus';
import type { PpArBillWorkingLine } from '../../utils/ppBillQuantities';

export type ArBillsStoreOrderGroup = {
  key: string;
  storeHost: string;
  orderNo: string;
  orderLines: PpOrderLine[];
  billableLines: PpArBillableLine[];
  bills: PpArBillListRow[];
  hasChargesBill: boolean;
};

export type ArBillsStoreNode = {
  storeHost: string;
  orders: ArBillsStoreOrderGroup[];
};

export type ArBillsOrderContext = {
  key: string;
  storeHost: string;
  orderNo: string;
};

export type ArBillsBundleOption = {
  label: string;
  value: number;
};

export const uniqueBillStatuses = (bills: PpArBillListRow[]): string[] =>
  [...new Set(bills.map((b) => b.status).filter((s) => s.length > 0))];

export const lineLocalWarehouseQty = (line: PpOrderLine): number => ppArLocalWarehouseCap(line);

export const selectableLinesForGroup = (grp: ArBillsStoreOrderGroup): PpOrderLine[] => {
  const byId = new Map<number, PpOrderLine>();
  for (const l of grp.orderLines) byId.set(l.id, l);
  for (const l of grp.billableLines) {
    const prev = byId.get(l.id);
    byId.set(l.id, prev ? { ...prev, ...l } : l);
  }
  return [...byId.values()].filter((l) => ppArBillableQty(l) > 0);
};

export const lineQtyStatusForBill = (line: PpArBillWorkingLine) =>
  derivePpLineQuantityStatus({
    ...line,
    billed_qty: line.billed_qty ?? line.ar_bill_qty,
    ar_billed_qty:
      line.ar_billed_qty ?? (line.ar_bill_qty > 0 ? line.ar_bill_qty : null),
  });

export const lineQtyStatusForCreate = (line: PpOrderLine) => {
  const billed = line.ar_billed_qty ?? 0;
  if (billed > 0 && ppArBillableQty(line) <= 0) {
    return derivePpLineQuantityStatus({
      ...line,
      ar_billed_qty: billed,
    });
  }
  return derivePpLineQuantityStatus(line);
};
