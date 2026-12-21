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

export type BillPdfLineStandard = {
  kind: 'standard';
  name: string;
  refs?: string | null;
  imageDataUrl?: string | null;
  quantity: string;
  sell: string;
  discount: string;
  total: string;
};

export type BillPdfLineAdjustment = {
  kind: 'adjustment';
  name: string;
  amount: string;
  booksBdt: string;
};

export type BillPdfLine = BillPdfLineStandard | BillPdfLineAdjustment;

export type BillInvoicePdfTerm = {
  title: string;
  bodyHtml: string;
};

export type BillInvoicePdfInput = {
  brandName?: string | null;
  documentTitle?: string | null;
  invoiceNo: string;
  invoiceDate: string;
  dueDate?: string | null;
  parentInvoiceNo?: string | null;
  heroTotal: string;
  issuedToName: string;
  issuedToPhone?: string | null;
  adjustmentReason?: string | null;
  showImages?: boolean;
  showDiscounts?: boolean;
  lines: BillPdfLine[];
  totalQty?: string | null;
  discountAmount?: string | null;
  shippingCharge?: string | null;
  wrappingCharge?: string | null;
  printCharge?: string | null;
  billTotal: string;
  amountInWords?: string | null;
  paidAmount?: string | null;
  dueAmount?: string | null;
  showBooksTotals?: boolean;
  terms: BillInvoicePdfTerm[];
  footerContact: string;
  footerAddress: string;
};

export function htmlToPlainText(html: string): string {
  if (!html?.trim()) return '';
  let text = html
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/p>/gi, '\n')
    .replace(/<\/li>/gi, '\n')
    .replace(/<li[^>]*>/gi, '• ')
    .replace(/<[^>]+>/g, '');
  text = text
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'");
  return text.replace(/\n{3,}/g, '\n\n').trim();
}

export function billPdfFilename(invoiceNo: string): string {
  const base = invoiceNo.trim() || 'invoice';
  const safe = base.replace(/[^\w.-]+/g, '-').replace(/-+/g, '-');
  return `${safe || 'invoice'}.pdf`;
}

const mm = (value: number) => value * 2.834645669;

const footerStack = (input: BillInvoicePdfInput, currentPage: number, pageCount: number): Content[] => {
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
  if (stack.length) {
    stack.push({
      text: `${currentPage} / ${pageCount}`,
      fontSize: 7,
      alignment: 'right',
      margin: [0, 4, 0, 0],
      color: '#666666',
    });
  } else {
    stack.push({
      text: `${currentPage} / ${pageCount}`,
      fontSize: 7,
      alignment: 'right',
      color: '#666666',
    });
  }
  return stack;
};

const pdfLineItemCell = (name: string, refs?: string | null): Content =>
  refs?.trim()
    ? {
        stack: [
          { text: name, style: 'tableCell' },
          {
            text: refs.trim(),
            fontSize: 7,
            color: '#666666',
            margin: [0, 2, 0, 0],
          },
        ],
      }
    : { text: name, style: 'tableCell' };

const buildLinesTable = (
  lines: BillPdfLine[],
  showImages = false,
  showDiscounts = false,
): Content | null => {
  if (!lines.length) return null;

  if (lines[0]?.kind === 'adjustment') {
    const body: Content[][] = [
      [
        { text: 'SL', style: 'tableHeader', alignment: 'center' },
        { text: 'Description', style: 'tableHeader' },
        { text: 'Amount', style: 'tableHeader', alignment: 'right' },
        { text: 'Books (BDT)', style: 'tableHeader', alignment: 'right' },
      ],
      ...lines.map((line, index) => {
        const row = line as BillPdfLineAdjustment;
        return [
          { text: String(index + 1), style: 'tableCell', alignment: 'center' },
          { text: row.name, style: 'tableCell' },
          { text: row.amount, style: 'tableCell', alignment: 'right', noWrap: true },
          { text: row.booksBdt, style: 'tableCell', alignment: 'right', noWrap: true },
        ];
      }),
    ];
    return {
      table: {
        headerRows: 1,
        widths: [22, '*', 80, 80],
        body,
      },
      layout: 'lightHorizontalLines',
      dontBreakRows: true,
      margin: [0, 12, 0, 0],
    };
  }

  const body: Content[][] = [
    [
      { text: 'SL', style: 'tableHeader', alignment: 'center' },
      ...(showImages ? [{ text: 'Image', style: 'tableHeader', alignment: 'center' as const }] : []),
      { text: 'Item', style: 'tableHeader' },
      { text: 'Qty', style: 'tableHeader', alignment: 'right' },
      { text: 'Sell', style: 'tableHeader', alignment: 'right' },
      ...(showDiscounts ? [{ text: 'Disc.', style: 'tableHeader', alignment: 'right' as const }] : []),
      { text: 'Total', style: 'tableHeader', alignment: 'right' },
    ],
    ...lines.map((line, index) => {
      const row = line as BillPdfLineStandard;
      const imageCell: Content = row.imageDataUrl
        ? { image: row.imageDataUrl, fit: [28, 28], alignment: 'center' }
        : { text: '', style: 'tableCell' };
      return [
        { text: String(index + 1), style: 'tableCell', alignment: 'center' },
        ...(showImages ? [imageCell] : []),
        pdfLineItemCell(row.name, row.refs),
        { text: row.quantity, style: 'tableCell', alignment: 'right', noWrap: true },
        { text: row.sell, style: 'tableCell', alignment: 'right', noWrap: true },
        ...(showDiscounts
          ? [{ text: row.discount, style: 'tableCell', alignment: 'right' as const, noWrap: true }]
          : []),
        { text: row.total, style: 'tableCell', alignment: 'right', noWrap: true },
      ];
    }),
  ];

  let widths: Array<number | string>;
  if (showImages && showDiscounts) {
    widths = [22, 34, '*', 34, 62, 54, 72];
  } else if (showImages) {
    widths = [22, 34, '*', 36, 68, 78];
  } else if (showDiscounts) {
    widths = [22, '*', 36, 66, 56, 76];
  } else {
    widths = [22, '*', 38, 72, 82];
  }

  return {
    table: {
      headerRows: 1,
      widths,
      body,
    },
    layout: 'lightHorizontalLines',
    dontBreakRows: true,
    margin: [0, 12, 0, 0],
  };
};

const totalRow = (label: string, value: string, bold = false): Content => ({
  columns: [
    { text: label, width: '*', fontSize: 9, bold },
    { text: value, width: 'auto', fontSize: 9, bold, alignment: 'right' },
  ],
  margin: [0, 2, 0, 0],
});

const buildTotalsBlock = (input: BillInvoicePdfInput): Content => {
  const rows: Content[] = [];
  if (input.totalQty) rows.push(totalRow('Total qty', input.totalQty));
  if (input.discountAmount) rows.push(totalRow('Discount', input.discountAmount));
  if (input.shippingCharge) rows.push(totalRow('Shipping', input.shippingCharge));
  if (input.wrappingCharge) rows.push(totalRow('Wrapping', input.wrappingCharge));
  if (input.printCharge) rows.push(totalRow('Print', input.printCharge));

  if (input.showBooksTotals) {
    rows.push(totalRow('Total (books)', input.billTotal, true));
    if (input.paidAmount) rows.push(totalRow('Paid', input.paidAmount));
    if (input.dueAmount) rows.push(totalRow('Due', input.dueAmount, true));
  } else {
    rows.push(totalRow('Total', input.billTotal, true));
  }

  return {
    stack: rows,
    margin: [0, 10, 0, 0],
    width: 200,
  };
};

export function buildBillInvoicePdfContent(input: BillInvoicePdfInput): Content[] {
  const content: Content[] = [
    { text: 'INVOICE', fontSize: 22, bold: true, margin: [0, 0, 0, 4] },
  ];

  if (input.documentTitle?.trim()) {
    content.push({ text: input.documentTitle.trim(), fontSize: 12, margin: [0, 0, 0, 4] });
  }

  content.push({ text: input.invoiceNo, fontSize: 14, bold: true, margin: [0, 0, 0, 2] });

  if (input.parentInvoiceNo?.trim()) {
    content.push({
      text: `Against ${input.parentInvoiceNo.trim()}`,
      fontSize: 8,
      color: '#666666',
      margin: [0, 0, 0, 6],
    });
  }

  content.push({
    columns: [
      { text: input.invoiceDate, fontSize: 10, width: '*' },
      input.dueDate?.trim()
        ? { text: `Due ${input.dueDate.trim()}`, fontSize: 9, color: '#666666', width: 'auto' }
        : { text: '', width: 'auto' },
      { text: input.heroTotal, fontSize: 18, bold: true, alignment: 'right', width: 'auto' },
    ],
    margin: [0, 0, 0, 12],
  });

  content.push({ text: 'Issued to', fontSize: 8, color: '#666666', margin: [0, 0, 0, 2] });
  content.push({ text: input.issuedToName, fontSize: 11, bold: true });
  if (input.issuedToPhone?.trim()) {
    content.push({ text: input.issuedToPhone.trim(), fontSize: 9, margin: [0, 2, 0, 0] });
  }

  if (input.adjustmentReason?.trim()) {
    content.push({ text: 'Reason', fontSize: 8, color: '#666666', margin: [0, 10, 0, 2] });
    content.push({ text: input.adjustmentReason.trim(), fontSize: 9 });
  }

  const linesTable = buildLinesTable(
    input.lines,
    Boolean(input.showImages),
    Boolean(input.showDiscounts),
  );
  if (linesTable) content.push(linesTable);

  content.push({
    columns: [{ width: '*', text: '' }, buildTotalsBlock(input)],
    columnGap: 12,
    margin: [0, 4, 0, 0],
  });

  if (input.amountInWords?.trim()) {
    content.push({
      text: `In words: ${input.amountInWords.trim()}`,
      fontSize: 9,
      italics: true,
      color: '#444444',
      margin: [0, 8, 0, 0],
    });
  }

  if (input.terms.length) {
    content.push({
      text: 'Terms and conditions',
      fontSize: 8,
      color: '#666666',
      margin: [0, 16, 0, 4],
    });
    for (const term of input.terms) {
      content.push({ text: term.title, fontSize: 10, bold: true, margin: [0, 6, 0, 2] });
      const body = htmlToPlainText(term.bodyHtml);
      if (body) {
        content.push({ text: body, fontSize: 9, lineHeight: 1.25 });
      }
    }
  }

  return content;
}

export function buildBillInvoicePdfDoc(input: BillInvoicePdfInput): TDocumentDefinitions {
  const brand = input.brandName?.trim();
  const headerMargin = brand ? 48 : 36;
  const content = buildBillInvoicePdfContent(input);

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

export function downloadPdfDoc(doc: TDocumentDefinitions, filename: string): Promise<void> {
  return pdfMake.createPdf(doc).download(filename);
}

export function downloadBillInvoicePdf(input: BillInvoicePdfInput): Promise<void> {
  const doc = buildBillInvoicePdfDoc(input);
  const filename = billPdfFilename(input.invoiceNo);
  return downloadPdfDoc(doc, filename);
}