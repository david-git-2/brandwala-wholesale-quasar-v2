import { describe, expect, it } from 'vitest';
import {
  buildPpApBillQuantities,
  buildPpArBillQuantities,
  normalizePpArBillWorkingLine,
  ppArThisBillLineQty,
} from '../ppBillQuantities';
import { makeOrderLine, makeShipmentAllocation } from './fixtures';

describe('ppBillQuantities', () => {
  it('builds AP bill quantity map keyed by line id', () => {
    const lines = [
      makeOrderLine({ id: 10, placed_qty: 4, ap_billed_qty: 1 }),
      makeOrderLine({ id: 20, placed_qty: 2, ap_billed_qty: 0 }),
    ];
    expect(buildPpApBillQuantities(lines)).toEqual({ '10': 3, '20': 2 });
  });

  it('prefers billed_qty on draft AR bill lines and falls back to ppArBillableQty', () => {
    const onDraft = makeOrderLine({
      id: 1,
      billed_qty: 2,
      shipment_allocations: [
        makeShipmentAllocation({ status: 'local_warehouse', qty: 5, local_received_qty: 5 }),
      ],
    });
    const newLine = makeOrderLine({
      id: 2,
      billed_qty: null,
      ar_billed_qty: 1,
      shipment_allocations: [
        makeShipmentAllocation({ status: 'local_warehouse', qty: 5, local_received_qty: 5 }),
      ],
    });

    expect(ppArThisBillLineQty(onDraft)).toBe(2);
    expect(ppArThisBillLineQty(newLine)).toBe(4);

    const working = [normalizePpArBillWorkingLine(onDraft), normalizePpArBillWorkingLine(newLine)];
    expect(buildPpArBillQuantities(working)).toEqual({ '1': 2, '2': 4 });
  });
});
