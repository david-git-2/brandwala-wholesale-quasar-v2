import { describe, expect, it } from 'vitest';
import {
  computePpOrderLineStageQuantities,
  ppOrderLineBdPipelineAccounted,
} from '../ppOrderLineStageQuantities';
import { makeOrderLine, makePurchaseBatch, makeShipmentAllocation } from './fixtures';

describe('ppOrderLineStageQuantities', () => {
  it('computes stage quantities across split batches, complaints, and shipment allocations', () => {
    const line = makeOrderLine({
      needed_qty: 10,
      cancelled_qty: 1,
      open_complaint_qty: 1,
      purchase_batches: [
        makePurchaseBatch({
          id: 1,
          placed_qty: 5,
          uk_good_received: 4,
          uk_refund_qty: 1,
          uk_lost_qty: 0,
        }),
        makePurchaseBatch({
          id: 2,
          placed_qty: 3,
          uk_good_received: 2,
          uk_refund_qty: 0,
          uk_lost_qty: 0,
        }),
      ],
      shipment_allocations: [
        makeShipmentAllocation({
          shipment_id: 1,
          qty: 4,
          returned_to_uk_qty: 1,
          cargo_handoff_lost_qty: 0,
          flight_lost_qty: 0,
          local_received_qty: 1,
          local_damaged_qty: 0,
          local_lost_qty: 0,
        }),
      ],
    });

    const q = computePpOrderLineStageQuantities(line);

    expect(q.needed_qty).toBe(10);
    expect(q.placed_sum).toBe(8);
    expect(q.unplaced_open).toBe(1); // 10 - 8 - 1
    expect(q.uk_good).toBe(6); // 4 + 2
    expect(q.uk_refund).toBe(1);
    expect(q.uk_pending).toBe(0); // 8 - 6 - 1(complaint) - 1(refund) - 0
    expect(q.uk_ready).toBe(3); // 6 - (4 - 1 returned)
    expect(q.in_flight).toBe(2); // 3 shipped - 1 local_received
  });

  it('falls back to line.placed_qty when purchase_batches is empty and clamps negatives to zero', () => {
    const line = makeOrderLine({
      needed_qty: 4,
      placed_qty: 2,
      purchase_batches: [],
      shipment_allocations: [],
    });

    const q = computePpOrderLineStageQuantities(line);
    expect(q.placed_sum).toBe(2);
    expect(q.unplaced_open).toBe(2);
    expect(q.uk_pending).toBe(2);
    expect(q.uk_ready).toBe(0);
    expect(q.in_flight).toBe(0);
  });

  it('computes BD pipeline accounted without double-counting delivered against local_warehouse', () => {
    const line = makeOrderLine({
      delivered_qty: 2,
      local_lost_qty: 1,
      local_damaged_qty: 0,
    });

    const bd = ppOrderLineBdPipelineAccounted(line, 1, 5);
    expect(bd.delivered).toBe(2);
    expect(bd.localTerminal).toBe(3); // 2 delivered + 1 local_lost
    expect(bd.localUndelivered).toBe(2); // 5 - 3
    expect(bd.bdAccounted).toBe(6); // 1 in_flight + 2 undelivered + 3 terminal
  });
});
