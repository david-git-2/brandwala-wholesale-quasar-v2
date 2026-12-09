import { describe, expect, it } from 'vitest';
import {
  ppArBillableQty,
  ppArBilledUnitSource,
  ppArExtrasBdtTotal,
  ppArFeeTotalBdt,
  ppArLineTotalBdt,
  ppArLocalWarehouseCap,
} from '../ppArBillMath';
import { makeOrderLine, makeShipmentAllocation } from './fixtures';

describe('ppArBillMath', () => {
  it('computes local warehouse cap and AR billable qty from shipment allocations', () => {
    const line = makeOrderLine({
      ar_billed_qty: 1,
      shipment_allocations: [
        makeShipmentAllocation({
          status: 'local_warehouse',
          qty: 4,
          cargo_received_qty: 4,
          local_received_qty: 4,
          local_damaged_qty: 1,
          local_lost_qty: 0,
        }),
        makeShipmentAllocation({
          shipment_id: 2,
          status: 'cancelled',
          qty: 5,
          local_received_qty: 5,
        }),
      ],
    });

    expect(ppArLocalWarehouseCap(line)).toBe(3); // 4 - 1 damaged (cancelled ignored)
    expect(ppArBillableQty(line)).toBe(2); // 3 - 1 ar_billed_qty
  });

  it('matches SQL AR line total calculation (profit % + FX rate rounded to integer BDT)', () => {
    const line = makeOrderLine({ unit_price: 20 });
    expect(ppArBilledUnitSource(20, 10)).toBe(22);
    expect(ppArLineTotalBdt(line, 10, 150, 4)).toBe(13200);
  });

  it('applies profit on store fees only when applyProfitOnFees is true', () => {
    expect(ppArFeeTotalBdt(10, 10, false, 150)).toBe(1500);
    expect(ppArFeeTotalBdt(10, 10, true, 150)).toBe(1650);
    expect(ppArExtrasBdtTotal(2, 1, 1, 10, true, 150)).toBe(660);
  });
});
