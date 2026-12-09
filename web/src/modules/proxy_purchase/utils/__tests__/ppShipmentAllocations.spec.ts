import { describe, expect, it } from 'vitest';
import {
  ppOrderLineAllocatableCap,
  ppOrderLineCargoReceivedSum,
  ppOrderLineLocalDamagedSum,
  ppOrderLineLocalLostSum,
  ppOrderLineLocalReceivedSum,
  ppOrderLineQtyOnShipment,
  ppOrderLineRemainingUkReadyQty,
  ppOrderLineShippedQty,
  ppShipmentAllocationDerivedLoss,
  ppShipmentAllocationLabel,
} from '../ppShipmentAllocations';
import { makeOrderLine, makePurchaseBatch, makeShipmentAllocation } from './fixtures';

describe('ppShipmentAllocations', () => {
  it('computes allocatable cap by subtracting UK refund and lost from needed_qty', () => {
    const line = makeOrderLine({
      needed_qty: 10,
      purchase_batches: [
        makePurchaseBatch({ id: 1, uk_refund_qty: 2, uk_lost_qty: 1 }),
        makePurchaseBatch({ id: 2, uk_refund_qty: 1, uk_lost_qty: 0 }),
      ],
    });
    expect(ppOrderLineAllocatableCap(line)).toBe(6);

    const clamped = makeOrderLine({
      needed_qty: 2,
      purchase_batches: [makePurchaseBatch({ uk_refund_qty: 5 })],
    });
    expect(ppOrderLineAllocatableCap(clamped)).toBe(0);
  });

  it('sums shipped and receiving quantities across shipment allocations', () => {
    const line = makeOrderLine({
      shipped_qty: null,
      shipment_allocations: [
        makeShipmentAllocation({
          shipment_id: 10,
          qty: 3,
          cargo_received_qty: 3,
          local_received_qty: 2,
          local_damaged_qty: 1,
          local_lost_qty: 0,
        }),
        makeShipmentAllocation({
          shipment_id: 11,
          qty: 2,
          cargo_received_qty: 2,
          local_received_qty: 1,
          local_damaged_qty: 0,
          local_lost_qty: 1,
        }),
      ],
    });

    expect(ppOrderLineShippedQty(line)).toBe(5);
    expect(ppOrderLineCargoReceivedSum(line)).toBe(5);
    expect(ppOrderLineLocalReceivedSum(line)).toBe(3);
    expect(ppOrderLineLocalDamagedSum(line)).toBe(1);
    expect(ppOrderLineLocalLostSum(line)).toBe(1);
    expect(ppOrderLineQtyOnShipment(line, 10)).toBe(3);
    expect(ppOrderLineQtyOnShipment(line, 999)).toBe(0);
  });

  it('prefers explicit uk_ready_qty when provided and otherwise computes from batches/allocations', () => {
    const withRpc = makeOrderLine({ uk_ready_qty: 4 });
    expect(ppOrderLineRemainingUkReadyQty(withRpc)).toBe(4);

    const withoutRpc = makeOrderLine({
      uk_ready_qty: undefined,
      purchase_batches: [makePurchaseBatch({ placed_qty: 5, uk_good_received: 5 })],
      shipment_allocations: [makeShipmentAllocation({ qty: 2, returned_to_uk_qty: 0 })],
    });
    expect(ppOrderLineRemainingUkReadyQty(withoutRpc)).toBe(3);
  });

  it('derives allocation loss and formats allocation label', () => {
    const row = makeShipmentAllocation({
      shipment_id: 7,
      shipment_code: 'PPS-261209-0007',
      status: 'local_warehouse',
      qty: 5,
      cargo_received_qty: 5,
      local_received_qty: 3,
      local_damaged_qty: 1,
    });

    expect(ppShipmentAllocationDerivedLoss(row)).toBe(1);
    expect(ppShipmentAllocationLabel(row)).toContain('PPS-261209-0007×5');
    expect(ppShipmentAllocationLabel(row)).toContain('cr5·lo3·dm1');
  });
});
