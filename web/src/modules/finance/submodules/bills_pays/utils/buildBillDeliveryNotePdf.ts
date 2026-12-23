// @ts-expect-error pdfmake/interfaces type declarations are not installed
import type { Content, TDocumentDefinitions } from 'pdfmake/interfaces';
import pdfMake from 'pdfmake/build/pdfmake';
import pdfFonts from 'pdfmake/build/vfs_fonts';

type VfsBundle = {
  pdfMake?: { vfs: Record<string, string> };
  vfs?: Record<string, string>;
};

const fontBundle = pdfFonts as VfsBundle;
pdfMake.vfs = fontBundle.pdfMake?.vfs ?? fontBundle.vfs ?? {};

export type BillDeliveryNotePdfLine = {
  name: string;
  imageDataUrl?: string | null;
  quantity: string;
  batchCodes?: string[];
};

export type BillDeliveryNotePdfInput = {
  brandName?: string | null;
  invoiceNo: string;
  invoiceDate: string;
  deliverToName: string;
  deliverToPhone?: string | null;
  deliverToAddress?: string | null;
  lines: BillDeliveryNotePdfLine[];
  totalQty?: string | null;
  footerContact: string;
  footerAddress: string;
  showImages?: boolean;
  showBatchCodes?: boolean;
};

const mm = (value: number) => value * 2.834645669;

export function billDeliveryNotePdfFilename(invoiceNo: string): string {
  const base = invoiceNo.trim() || 'invoice';
  const safe = base.replace(/[^\w.-]+/g, '-').replace(/-+/g, '-');
  return `delivery-note-${safe || 'invoice'}.pdf`;
}

const footerStack = (
  input: BillDeliveryNotePdfInput,
  currentPage: number,
  pageCount: number,
): Content[] => {
  const stack: Content[] = [];
  if (input.footerContact) {
    stack.push({ text: input.footerContact, fontSize: 8, alignment: 'center' });
  }
  if (input.footerAddress) {
    stack.push({
      text: input.footerAddress,
      fontSize: 8,
      alignment: 'center',
      margin: [0, 2, 0, 0],
    });
  }
  stack.push({
    text: `${currentPage} / ${pageCount}`,
    fontSize: 7,
    alignment: 'right',
    margin: stack.length ? [0, 4, 0, 0] : [0, 0, 0, 0],
    color: '#666666',
  });
  return stack;
};

const checkboxCell = (): Content => ({
  columns: [
    { width: '*', text: '' },
    {
      width: 18,
      canvas: [
        {
          type: 'rect',
          x: 0,
          y: 2,
          w: 16,
          h: 16,
          lineWidth: 1,
          lineColor: '#444444',
        },
      ],
    },
    { width: '*', text: '' },
  ],
  margin: [0, 2, 0, 2],
});

const deliveryLineItemCell = (name: string, batchCodes?: string[]): Content => {
  const cleaned = (batchCodes ?? []).map((b) => b.trim()).filter(Boolean);
  if (!cleaned.length) {
    return { text: name, style: 'tableCell' };
  }
  return {
    stack: [
      { text: name, style: 'tableCell' },
      {
        text: `Batch: ${cleaned.join(', ')}`,
        fontSize: 8,
        color: '#555555',
        margin: [0, 2, 0, 2],
      },
    ],
  };
};

const buildDeliveryLinesTable = (
  lines: BillDeliveryNotePdfLine[],
  options: { showImages: boolean; showBatchCodes: boolean },
): Content => {
  const headerRow: Content[] = [
    { text: 'SL', style: 'tableHeader', alignment: 'center' },
    ...(options.showImages
      ? [{ text: 'Image', style: 'tableHeader', alignment: 'center' as const }]
      : []),
    { text: 'Item', style: 'tableHeader' },
    { text: 'Qty', style: 'tableHeader', alignment: 'right' },
    { text: 'Check', style: 'tableHeader', alignment: 'center' },
  ];

  const body: Content[][] = [
    headerRow,
    ...lines.map((row, index) => {
      const imageCell: Content = row.imageDataUrl
        ? { image: row.imageDataUrl, fit: [28, 28], alignment: 'center' }
        : { text: '', style: 'tableCell' };
      return [
        { text: String(index + 1), style: 'tableCell', alignment: 'center' },
        ...(options.showImages ? [imageCell] : []),
        deliveryLineItemCell(row.name, options.showBatchCodes ? row.batchCodes : undefined),
        {
          text: row.quantity,
          style: 'tableCell',
          fontSize: 13,
          bold: true,
          alignment: 'right',
          noWrap: true,
        },
        checkboxCell(),
      ];
    }),
  ];

  return {
    table: {
      headerRows: 1,
      widths: options.showImages ? [22, 34, '*', 56, 48] : [22, '*', 56, 48],
      body,
    },
    layout: 'lightHorizontalLines',
    dontBreakRows: true,
    margin: [0, 12, 0, 0],
  };
};

export function buildBillDeliveryNotePdfDoc(input: BillDeliveryNotePdfInput): TDocumentDefinitions {
  const brand = input.brandName?.trim();
  const headerMargin = brand ? 48 : 36;
  const content: Content[] = [
    { text: 'DELIVERY NOTE', fontSize: 22, bold: true, margin: [0, 0, 0, 4] },
    {
      columns: [
        { text: `Invoice: ${input.invoiceNo}`, fontSize: 12, bold: true, width: '*' },
        { text: `Date: ${input.invoiceDate}`, fontSize: 10, alignment: 'right', width: 'auto' },
      ],
      margin: [0, 0, 0, 12],
    },
    { text: 'Deliver to', fontSize: 8, color: '#666666', margin: [0, 0, 0, 2] },
    { text: input.deliverToName, fontSize: 11, bold: true },
  ];

  if (input.deliverToPhone?.trim()) {
    content.push({ text: input.deliverToPhone.trim(), fontSize: 9, margin: [0, 2, 0, 0] });
  }
  if (input.deliverToAddress?.trim()) {
    content.push({ text: input.deliverToAddress.trim(), fontSize: 9, margin: [0, 2, 0, 0] });
  }

  if (input.lines.length) {
    content.push(
      buildDeliveryLinesTable(input.lines, {
        showImages: input.showImages ?? true,
        showBatchCodes: input.showBatchCodes ?? true,
      }),
    );
  }

  if (input.totalQty) {
    content.push({
      columns: [
        { width: '*', text: '' },
        {
          width: 180,
          columns: [
            { text: 'Total qty', width: '*', fontSize: 10, bold: true },
            { text: input.totalQty, width: 'auto', fontSize: 10, bold: true, alignment: 'right' },
          ],
        },
      ],
      margin: [0, 10, 0, 0],
    });
  }

  content.push({
    text: 'Received the above goods in good condition.',
    fontSize: 8,
    color: '#666666',
    margin: [0, 24, 0, 16],
  });

  content.push({
    columns: [
      {
        width: '*',
        stack: [
          { canvas: [{ type: 'line', x1: 0, y1: 0, x2: 180, y2: 0, lineWidth: 0.6, lineColor: '#666666' }] },
          { text: 'Prepared / Dispatched by', fontSize: 8, color: '#444444', margin: [0, 4, 0, 0] },
        ],
      },
      {
        width: '*',
        stack: [
          { canvas: [{ type: 'line', x1: 0, y1: 0, x2: 180, y2: 0, lineWidth: 0.6, lineColor: '#666666' }] },
          { text: 'Received by (Name, Phone & Signature)', fontSize: 8, color: '#444444', margin: [0, 4, 0, 0] },
        ],
      },
    ],
    columnGap: 24,
  });

  return {
    pageSize: 'A4',
    pageMargins: [mm(10), headerMargin, mm(10), mm(22)],
    defaultStyle: { font: 'Roboto', fontSize: 10 },
    styles: {
      tableHeader: { bold: true, fontSize: 9, fillColor: '#f5f5f5', margin: [0, 4, 0, 4] },
      tableCell: { fontSize: 9, margin: [0, 3, 0, 3] },
    },
    header: brand
      ? () => ({
          text: brand,
          alignment: 'center',
          fontSize: 10,
          bold: true,
          margin: [mm(10), mm(8), mm(10), 0],
        })
      : undefined,
    footer: (currentPage, pageCount) => ({
      margin: [mm(10), 0, mm(10), mm(8)],
      stack: footerStack(input, currentPage, pageCount),
    }),
    content,
  };
}

export function downloadBillDeliveryNotePdf(input: BillDeliveryNotePdfInput): Promise<void> {
  const doc = buildBillDeliveryNotePdfDoc(input);
  const filename = billDeliveryNotePdfFilename(input.invoiceNo);
  return pdfMake.createPdf(doc).download(filename);
}
