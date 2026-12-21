import { describe, expect, it } from 'vitest';
import {
  billDeliveryNotePdfFilename,
  buildBillDeliveryNotePdfDoc,
} from '../buildBillDeliveryNotePdf';

describe('buildBillDeliveryNotePdfDoc', () => {
  it('builds a delivery note with SL, Image, Item, Qty, Check columns, linked invoice, and no prices', () => {
    const doc = buildBillDeliveryNotePdfDoc({
      brandName: 'Brandwala',
      invoiceNo: 'INV-WS-0042',
      invoiceDate: '2026-12-21',
      deliverToName: 'Acme Trading',
      deliverToPhone: '01700000000',
      deliverToAddress: '123 Gulshan Ave, Dhaka',
      lines: [
        {
          name: 'Sample Wholesale Item With Long Name',
          imageDataUrl: 'data:image/png;base64,iVBORw0KGgo=',
          quantity: '15',
          batchCodes: ['B-2401', 'B-2402'],
        },
      ],
      totalQty: '15',
      footerContact: '01700000000',
      footerAddress: 'Dhaka',
    });

    const content = doc.content as Array<{
      text?: string;
      columns?: Array<{ text?: string }>;
      table?: { widths?: unknown[]; body?: unknown[][] };
    }>;

    expect(content[0]?.text).toBe('DELIVERY NOTE');
    expect(content[1]?.columns?.[0]?.text).toBe('Invoice: INV-WS-0042');

    const tableNode = content.find((c) => c.table);
    expect(tableNode?.table?.widths).toEqual([22, 34, '*', 56, 48]);

    const headerRow = tableNode?.table?.body?.[0] as Array<{ text?: string }> | undefined;
    expect(headerRow?.map((c) => c.text)).toEqual(['SL', 'Image', 'Item', 'Qty', 'Check']);

    const dataRow = tableNode?.table?.body?.[1] as
      | Array<{
          text?: string;
          stack?: Array<{ text?: string }>;
          fontSize?: number;
          bold?: boolean;
          noWrap?: boolean;
          columns?: Array<{ canvas?: unknown[] }>;
        }>
      | undefined;
    expect(dataRow?.[2]?.stack?.[0]?.text).toBe('Sample Wholesale Item With Long Name');
    expect(dataRow?.[2]?.stack?.[1]?.text).toBe('Batch: B-2401, B-2402');
    expect(dataRow?.[3]).toMatchObject({ text: '15', fontSize: 13, bold: true, noWrap: true });
    expect(dataRow?.[4]?.columns?.[1]?.canvas?.[0]).toMatchObject({ type: 'rect', w: 16, h: 16 });

    expect(billDeliveryNotePdfFilename('INV-WS-0042')).toBe('delivery-note-INV-WS-0042.pdf');
  });
});
