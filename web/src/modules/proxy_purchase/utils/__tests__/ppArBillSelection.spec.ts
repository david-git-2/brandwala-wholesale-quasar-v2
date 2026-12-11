import { describe, expect, it } from 'vitest';
import {
  gatePpArBillSelection,
  getMissingFinanceProfileMessage,
  hasLinkedFinanceProfile,
  normalizePpOrderNumber,
} from '../ppArBillSelection';
import { makeOrderLine, makeShipmentAllocation } from './fixtures';

describe('ppArBillSelection', () => {
  const readyAlloc = [
    makeShipmentAllocation({
      status: 'local_warehouse',
      qty: 2,
      cargo_received_qty: 2,
      local_received_qty: 2,
    }),
  ];

  it('accepts valid same-customer, same-store, same-order, same-currency lines', () => {
    const res = gatePpArBillSelection([
      makeOrderLine({
        id: 1,
        pp_customer_group_id: 1,
        url: 'https://hm.com/a',
        origin_order_number: 'HM-100',
        currency_code: 'GBP',
        unit_price: 20,
        shipment_allocations: readyAlloc,
      }),
      makeOrderLine({
        id: 2,
        pp_customer_group_id: 1,
        url: 'https://www.hm.com/b',
        origin_order_number: 'HM-100',
        currency_code: 'gbp',
        unit_price: 10,
        shipment_allocations: readyAlloc,
      }),
    ]);
    expect(res).toEqual({ ok: true });
  });

  it('rejects void/other-bill locking, mixed order numbers, and missing local stock', () => {
    expect(normalizePpOrderNumber('  ')).toBe('NO_ORDER');

    expect(
      gatePpArBillSelection([
        makeOrderLine({
          id: 1,
          shipment_allocations: [],
        }),
      ]),
    ).toEqual({ ok: false, reason: 'All lines need local received quantity to bill.' });

    expect(
      gatePpArBillSelection([
        makeOrderLine({
          id: 1,
          origin_order_number: 'HM-1',
          shipment_allocations: readyAlloc,
        }),
        makeOrderLine({
          id: 2,
          origin_order_number: 'HM-2',
          shipment_allocations: readyAlloc,
        }),
      ]),
    ).toEqual({ ok: false, reason: 'All lines must belong to the same store order number.' });

    // Voided AR bill does not lock the line, while active AR bill on another ID does
    expect(
      gatePpArBillSelection([
        makeOrderLine({
          id: 1,
          shipment_allocations: readyAlloc,
          ar_bills: [{ bill_id: 99, invoice_no: 'INV-99', status: 'voided' }],
        }),
      ]),
    ).toEqual({ ok: true });

    expect(
      gatePpArBillSelection(
        [
          makeOrderLine({
            id: 1,
            shipment_allocations: readyAlloc,
            ar_bills: [{ bill_id: 99, invoice_no: 'INV-99', status: 'issued' }],
          }),
        ],
        { allowArBillId: 50 },
      ),
    ).toEqual({ ok: false, reason: 'One or more lines belong to a different AR bill.' });
  });

  it('checks linked finance profile presence and builds actionable message', () => {
    expect(hasLinkedFinanceProfile(null)).toBe(false);
    expect(hasLinkedFinanceProfile(undefined)).toBe(false);
    expect(hasLinkedFinanceProfile({ profile_id: null })).toBe(false);
    expect(hasLinkedFinanceProfile({ profile_id: 42 })).toBe(true);

    expect(getMissingFinanceProfileMessage('Acme Corp')).toContain('Customer group "Acme Corp"');
    expect(getMissingFinanceProfileMessage('Acme Corp')).toContain('People & Profiles');
    expect(getMissingFinanceProfileMessage(null)).toContain('This customer group has no linked finance profile');
  });
});
