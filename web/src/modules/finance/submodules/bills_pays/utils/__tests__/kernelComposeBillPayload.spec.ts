import { describe, expect, it } from 'vitest';
import {
  buildKernelCreateBillPayload,
  buildKernelUpdateDraftPayload,
  composePayloadHasStock,
} from '../kernelComposeBillPayload';

describe('kernelComposeBillPayload', () => {
  it('builds manual_warehouse_sale payload with stock line and external buyer description', () => {
    const payload = {
      invoice: {
        invoice_type: 'manual_warehouse_sale',
        profile_id: 99,
        from_profile_id: 99,
        to_profile_id: 10,
        invoice_date: '2026-12-18',
        due_date: null,
        discount_amount: 50,
        note: 'Counter sale',
        channel_meta: {
          compose_mode: 'warehouse',
          from_is_external: true,
          external_from_description: 'Walk-in Buyer John',
        },
      },
      items: [
        {
          line_kind: 'stock' as const,
          name_snapshot: 'Widget A',
          quantity: 2,
          sell_price_amount: 500,
          line_discount_amount: 20,
          global_stock_id: 123,
          shipment_item_id: 456,
          shipment_id: 789,
          product_id: 11,
        },
      ],
      issue: true,
    };

    expect(composePayloadHasStock(payload)).toBe(true);

    const built = buildKernelCreateBillPayload(1, payload, { autoIssue: true }) as Record<
      string,
      unknown
    >;
    expect(built.kind).toBe('manual_warehouse_sale');
    expect(built.from_profile_id).toBe(99);
    expect(built.to_profile_id).toBe(10);
    expect(built.discount_amount).toBe(50);
    expect(built.auto_issue).toBe(true);

    const meta = built.meta as Record<string, unknown>;
    expect(meta.from_is_external).toBe(true);
    expect(meta.external_from_description).toBe('Walk-in Buyer John');

    const lines = built.lines as Array<Record<string, unknown>>;
    expect(lines).toHaveLength(1);
    expect(lines[0]?.item_kind).toBe('stock');
    expect(lines[0]?.global_stock_id).toBe(123);
    expect(lines[0]?.shipment_item_id).toBe(456);
    expect(lines[0]?.shipment_id).toBe(789);
    expect(lines[0]?.line_total).toBe(980);
  });

  it('builds manual_ar and manual_ap descriptive payloads without product_id', () => {
    const ar = buildKernelCreateBillPayload(1, {
      invoice: {
        invoice_type: 'manual_ar',
        profile_id: 22,
        from_profile_id: 22,
        to_profile_id: 10,
        invoice_date: '2026-12-18',
      },
      items: [
        {
          line_kind: 'description',
          name_snapshot: 'Consulting service',
          quantity: 3,
          sell_price_amount: 1000,
        },
      ],
    }) as Record<string, unknown>;

    expect(ar.kind).toBe('manual_ar');
    expect((ar.lines as Array<Record<string, unknown>>)[0]?.item_kind).toBe('description');
    expect((ar.lines as Array<Record<string, unknown>>)[0]?.product_id).toBeUndefined();

    const ap = buildKernelUpdateDraftPayload({
      invoice: {
        invoice_type: 'manual_ap',
        profile_id: 33,
        from_profile_id: 10,
        to_profile_id: 33,
        invoice_date: '2026-12-18',
        channel_meta: {
          to_is_external: true,
          external_to_description: 'Local Electrician',
        },
      },
      items: [
        {
          line_kind: 'charge',
          name_snapshot: 'Wiring repair',
          quantity: 1,
          sell_price_amount: 1500,
        },
      ],
    }) as Record<string, unknown>;

    expect((ap.meta as Record<string, unknown>).to_is_external).toBe(true);
    expect((ap.meta as Record<string, unknown>).external_to_description).toBe('Local Electrician');
    expect((ap.lines as Array<Record<string, unknown>>)[0]?.item_kind).toBe('charge');
  });

  it('coerces empty-string numeric fields (e.g. cleared v-model.number inputs) to numbers', () => {
    const built = buildKernelCreateBillPayload(1, {
      invoice: {
        invoice_type: 'manual_warehouse_sale',
        profile_id: 20,
        from_profile_id: 20,
        to_profile_id: 73,
        invoice_date: '2026-12-21',
        discount_amount: '' as unknown as number,
      },
      items: [
        {
          line_kind: 'stock',
          name_snapshot: 'Olay Beauty Day Fluid',
          quantity: 1,
          sell_price_amount: 100,
          line_discount_amount: '' as unknown as number,
          line_total_amount: 100,
          product_id: 3580,
          global_stock_id: 427,
          shipment_item_id: 1057,
          shipment_id: 46,
        },
      ],
    }) as Record<string, unknown>;

    expect(built.discount_amount).toBe(0);
    const lines = built.lines as Array<Record<string, unknown>>;
    expect(lines[0]?.line_discount_amount).toBe(0);
    expect(lines[0]?.line_total).toBe(100);
  });
});
