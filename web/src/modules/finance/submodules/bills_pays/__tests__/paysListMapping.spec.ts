import { describe, expect, it } from 'vitest';
import {
  mapKernelDeskPayToListRow,
  mapKernelPayDetailToPayDetail,
} from '../utils/mapKernelPayListRow';

describe('mapKernelDeskPayToListRow', () => {
  it('maps a kernel deposit onto the payments list row without public.pays fields', () => {
    const row = mapKernelDeskPayToListRow({
      id: 88,
      source: 'kernel_deposit',
      kernel_kind: 'deposit',
      payment_date: '2026-12-13',
      amount: 250,
      direction: 'in',
      voided_at: null,
      settlement_currency_code: 'BDT',
      to_profile_name: 'Amina',
      perspective: 'tenant',
    });
    expect(row.id).toBe(88);
    expect(row.source).toBe('kernel_deposit');
    expect(row.kernel_kind).toBe('deposit');
    expect(row.direction).toBe('in');
    expect(row.amount).toBe(250);
    expect(row.voided_at).toBeNull();
    expect(row.profile_name).toBe('Amina');
  });

  // BUG-HUNT: voided kernel pays used to drop off the desk because voided_at was always null
  it('keeps a voided kernel pay visible as voided', () => {
    const row = mapKernelDeskPayToListRow({
      id: 89,
      source: 'kernel_deposit',
      kernel_kind: 'deposit',
      payment_date: '2026-12-13',
      amount: 75,
      direction: 'in',
      voided_at: '2026-12-13T12:00:00Z',
      reverted_at: null,
    });
    expect(row.voided_at).toBe('2026-12-13T12:00:00Z');
    expect(row.source).toBe('kernel_deposit');
  });
});

describe('mapKernelPayDetailToPayDetail', () => {
  it('maps kernel bill_settlements onto pay detail allocations', () => {
    const detail = mapKernelPayDetailToPayDetail(
      {
        success: true,
        id: 12,
        kind: 'payment',
        payment_date: '2026-12-13',
        books_amount: 80,
        currency_code: 'BDT',
        to_profile_name: 'Customer',
        allocations: [
          { settlement_id: 901, bill_id: 44, invoice_no: 'INV-44', amount: 80 },
        ],
      },
      7,
    );
    expect(detail.tenant_id).toBe(7);
    expect(detail.allocations).toHaveLength(1);
    expect(detail.allocations[0]?.global_invoice_id).toBe(44);
    expect(detail.allocations[0]?.invoice_no).toBe('INV-44');
    expect(detail.allocations[0]?.amount).toBe(80);
    expect(detail.unallocated_amount).toBe(0);
  });
});
