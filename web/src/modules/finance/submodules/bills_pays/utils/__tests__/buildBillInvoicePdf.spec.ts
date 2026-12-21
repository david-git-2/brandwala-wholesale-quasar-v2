import { describe, expect, it } from 'vitest';
import { buildBillInvoicePdfDoc } from '../buildBillInvoicePdf';

describe('buildBillInvoicePdfDoc', () => {
  const baseInput = {
    invoiceNo: 'INV-WS-0001',
    invoiceDate: '2026-12-21',
    heroTotal: '12,500/-',
    issuedToName: 'Acme Trading',
    lines: [
      {
        kind: 'standard' as const,
        name: 'Very Long Wholesale Product Name That Should Wrap Across Multiple Lines Cleanly',
        quantity: '25',
        sell: '500/-',
        discount: '0/-',
        total: '12,500/-',
      },
    ],
    billTotal: '12,500/-',
    terms: [],
    footerContact: '',
    footerAddress: '',
  };

  it('hides the Disc. column when showDiscounts is false and gives numeric columns fixed widths', () => {
    const doc = buildBillInvoicePdfDoc({
      ...baseInput,
      showDiscounts: false,
    });

    const content = doc.content as Array<{ table?: { widths?: unknown[]; body?: unknown[][] } }>;
    const tableNode = content.find((c) => c.table);
    expect(tableNode?.table?.widths).toEqual([22, '*', 38, 72, 82]);

    const headerRow = tableNode?.table?.body?.[0] as Array<{ text?: string }> | undefined;
    expect(headerRow?.map((c) => c.text)).toEqual(['SL', 'Item', 'Qty', 'Sell', 'Total']);

    const dataRow = tableNode?.table?.body?.[1] as Array<{ noWrap?: boolean }> | undefined;
    expect(dataRow?.[2]).toMatchObject({ noWrap: true });
    expect(dataRow?.[3]).toMatchObject({ noWrap: true });
    expect(dataRow?.[4]).toMatchObject({ noWrap: true });
  });

  it('shows the Disc. column when showDiscounts is true and renders amountInWords', () => {
    const doc = buildBillInvoicePdfDoc({
      ...baseInput,
      showDiscounts: true,
      amountInWords: 'Twelve thousand five hundred Taka only',
    });

    const content = doc.content as Array<{ text?: string; table?: { widths?: unknown[]; body?: unknown[][] } }>;
    const tableNode = content.find((c) => c.table);
    expect(tableNode?.table?.widths).toEqual([22, '*', 36, 66, 56, 76]);

    const headerRow = tableNode?.table?.body?.[0] as Array<{ text?: string }> | undefined;
    expect(headerRow?.map((c) => c.text)).toEqual(['SL', 'Item', 'Qty', 'Sell', 'Disc.', 'Total']);

    expect(content.some((c) => c.text === 'In words: Twelve thousand five hundred Taka only')).toBe(true);
  });
});
