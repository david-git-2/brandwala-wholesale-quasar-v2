import { describe, expect, it } from 'vitest';
import { gatePpApBillSelection } from '../ppApBillSelection';
import { makeOrderLine } from './fixtures';

describe('ppApBillSelection', () => {
  it('accepts valid same-supplier, same-store lines with positive billable qty', () => {
    const res = gatePpApBillSelection([
      makeOrderLine({ id: 1, pp_supplier_group_id: 2, url: 'https://zara.com/a', unit_price: 20, placed_qty: 2 }),
      makeOrderLine({ id: 2, pp_supplier_group_id: 2, url: 'https://www.zara.com/b', unit_price: 15, placed_qty: 1 }),
    ]);
    expect(res).toEqual({ ok: true });
  });

  it('rejects empty selection, mixed suppliers, mixed stores, or bill_id mismatch', () => {
    expect(gatePpApBillSelection([]).ok).toBe(false);

    expect(
      gatePpApBillSelection([
        makeOrderLine({ id: 1, pp_supplier_group_id: 2 }),
        makeOrderLine({ id: 2, pp_supplier_group_id: 3 }),
      ]),
    ).toEqual({ ok: false, reason: 'All lines must share the same supplier.' });

    expect(
      gatePpApBillSelection([
        makeOrderLine({ id: 1, url: 'https://zara.com/a' }),
        makeOrderLine({ id: 2, url: 'https://asos.com/b' }),
      ]),
    ).toEqual({ ok: false, reason: 'All lines must be from the same store.' });

    expect(
      gatePpApBillSelection([makeOrderLine({ id: 1, bill_id: 99 })], { allowBillId: 50 }),
    ).toEqual({ ok: false, reason: 'One or more lines belong to a different AP bill.' });
  });
});
