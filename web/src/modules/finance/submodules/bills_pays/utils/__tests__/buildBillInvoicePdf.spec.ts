import { describe, expect, it } from 'vitest';
import { buildBillInvoicePdfDoc } from '../buildBillInvoicePdf';

describe('buildBillInvoicePdfDoc', () => {
  it('allocates fixed widths and noWrap to numeric columns so item names wrap', () => {
    const doc = buildBillInvoicePdfDoc({
      invoiceNo: 'INV-WS-0001',
      invoiceDate: '2026-12-21',
      heroTotal: '12,500/-',
      issuedToName: 'Acme Trading',
      lines: [
        {
          kind: 'standard',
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
    });

    const content = doc.content as Array<{ table?: { widths?: unknown[]; body?: unknown[][] } }>;
    const tableNode = content.find((c) => c.table);
    expect(tableNode?.table?.widths).toEqual([22, '*', 36, 66, 56, 76]);

    const dataRow = tableNode?.table?.body?.[1] as Array<{ noWrap?: boolean }> | undefined;
    expect(dataRow?.[2]).toMatchObject({ noWrap: true });
    expect(dataRow?.[3]).toMatchObject({ noWrap: true });
    expect(dataRow?.[4]).toMatchObject({ noWrap: true });
    expect(dataRow?.[5]).toMatchObject({ noWrap: true });
  });
});
