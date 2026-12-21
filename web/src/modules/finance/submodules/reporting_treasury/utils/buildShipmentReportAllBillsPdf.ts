// @ts-expect-error pdfmake/interfaces type declarations are not installed
import type { Content, TDocumentDefinitions } from 'pdfmake/interfaces';
import type { BillDetailBundle } from '../../bills_pays/repositories/billsRepository';
import {
  buildBillInvoicePdfContent,
  downloadPdfDoc,
  type BillInvoicePdfInput,
  type BillPdfLine,
} from '../../bills_pays/utils/buildBillInvoicePdf';
import { kernelBillLinesToStockRows } from '../../bills_pays/utils/kernelBillLinesToStockRows';
import {
  formatBillQuantityTotal,
  sumBillLineQuantities,
} from '../../bills_pays/utils/billLineQuantityTotal';
import type {
  ShipmentReportDetailPayload,
  ShipmentReportSummaryResponse,
} from '../types/shipmentReportDetailTypes';

const mm = (n: number) => Math.round((n * 72) / 25.4);

function fmtBdtPdf(n: number | null | undefined): string {
  const val = Math.round(Number(n ?? 0));
  const abs = Math.abs(val).toLocaleString('en-IN');
  return val < 0 ? `-BDT ${abs}` : `BDT ${abs}`;
}

function fmtBdtDecPdf(n: number | null | undefined): string {
  return `BDT ${Number(n ?? 0).toFixed(2)}`;
}

function fmtInvoiceAmount(value: number | string | null | undefined, currencyCode = 'BDT'): string {
  const num = Number(value ?? 0);
  const code = (currencyCode || 'BDT').toUpperCase();
  const formatted = num.toLocaleString('en-IN', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
  return code === 'BDT' ? `${formatted}/-` : `${code} ${formatted}`;
}

function fmtDateShort(d: string | null | undefined): string {
  return d ? d.slice(0, 10) : '—';
}

function isAdjustmentKind(bundle: BillDetailBundle): boolean {
  const b = bundle.bill;
  const kind = (b.invoice_type ?? '').toLowerCase();
  const invNo = (b.invoice_no ?? '').toUpperCase();
  return (
    kind === 'credit_note'
    || kind === 'debit_note'
    || invNo.startsWith('CN-')
    || invNo.startsWith('DN-')
    || invNo.startsWith('AP-')
  );
}

export function billBundleToPdfInput(bundle: BillDetailBundle): BillInvoicePdfInput {
  const b = bundle.bill;
  const ccy = b.currency_code || 'BDT';
  const adjustment = isAdjustmentKind(bundle);
  const stockRows = bundle.stockItems.length
    ? bundle.stockItems
    : !adjustment && bundle.billLines.length
      ? kernelBillLinesToStockRows(bundle.billLines, b.id)
      : [];

  let pdfLines: BillPdfLine[] = [];
  let showDiscounts = false;
  let totalQty: string | null = null;

  if (adjustment) {
    pdfLines = bundle.billLines.map((line) => ({
      kind: 'adjustment' as const,
      name: line.name_snapshot || 'Line',
      amount: fmtInvoiceAmount(line.line_total_amount, line.currency_code || ccy),
      booksBdt: fmtInvoiceAmount(line.books_amount ?? line.line_total_amount, 'BDT'),
    }));
  } else if (stockRows.length) {
    const qtySum = sumBillLineQuantities(stockRows);
    if (qtySum > 0) totalQty = formatBillQuantityTotal(qtySum);
    showDiscounts = stockRows.some((l) => Number(l.line_discount_amount ?? 0) > 0);
    pdfLines = stockRows.map((line) => ({
      kind: 'standard' as const,
      name: line.name_snapshot || 'Item',
      refs: line.sku ? `SKU ${line.sku}` : null,
      quantity: String(line.quantity ?? ''),
      sell: fmtInvoiceAmount(line.sell_price_amount, ccy),
      discount: fmtInvoiceAmount(line.line_discount_amount ?? 0, ccy),
      total: fmtInvoiceAmount(line.line_total_amount, ccy),
    }));
  }

  const meta = (b.channel_meta as Record<string, unknown> | null) ?? null;
  const extDesc = typeof meta?.external_from_description === 'string'
    ? meta.external_from_description.trim()
    : '';
  const issuedToName =
    extDesc || b.customer_name || b.counterparty_name || b.issuer_name || 'Party';
  const issuedToPhone = b.customer_phone ?? null;

  return {
    documentTitle: b.invoice_type ? b.invoice_type.replace(/_/g, ' ').toUpperCase() : null,
    invoiceNo: b.invoice_no,
    invoiceDate: fmtDateShort(b.invoice_date),
    dueDate: b.due_date ? fmtDateShort(b.due_date) : null,
    heroTotal: fmtInvoiceAmount(b.total_amount, ccy),
    issuedToName,
    issuedToPhone,
    showDiscounts,
    lines: pdfLines,
    totalQty,
    discountAmount: b.discount_amount ? fmtInvoiceAmount(b.discount_amount, ccy) : null,
    shippingCharge: b.shipping_charge ? fmtInvoiceAmount(b.shipping_charge, ccy) : null,
    wrappingCharge: b.wrapping_charge ? fmtInvoiceAmount(b.wrapping_charge, ccy) : null,
    printCharge: b.print_charge ? fmtInvoiceAmount(b.print_charge, ccy) : null,
    billTotal: fmtInvoiceAmount(b.total_amount, ccy),
    paidAmount: b.paid_amount != null ? fmtInvoiceAmount(b.paid_amount, ccy) : null,
    dueAmount: b.due_amount != null ? fmtInvoiceAmount(b.due_amount, ccy) : null,
    showBooksTotals: adjustment,
    terms: [],
    footerContact: '',
    footerAddress: '',
  };
}

function buildSummaryTable(
  title: string,
  headers: string[],
  rows: string[][],
  widths: Array<number | string>,
): Content[] {
  if (!rows.length) return [];
  return [
    { text: title, fontSize: 11, bold: true, margin: [0, 12, 0, 4] },
    {
      table: {
        headerRows: 1,
        widths,
        body: [
          headers.map((h, idx) => ({
            text: h,
            style: 'tableHeader',
            alignment: idx >= headers.length - 2 ? ('right' as const) : ('left' as const),
          })),
          ...rows.map((r) =>
            r.map((cell, idx) => ({
              text: cell,
              style: 'tableCell',
              alignment: idx >= headers.length - 2 ? ('right' as const) : ('left' as const),
            })),
          ),
        ],
      },
      layout: 'lightHorizontalLines',
    },
  ];
}

function buildSummaryCoverContent(
  summary: ShipmentReportSummaryResponse,
  detail: ShipmentReportDetailPayload | null,
): Content[] {
  const { header, snapshot: snap } = summary;
  const arrivedDenom = Math.max(snap.arrived_qty, 1);
  const soldDenom = Math.max(snap.sold_qty, 1);
  const unitLanded = snap.net_cost_bdt / arrivedDenom;
  const avgSell = snap.sold_qty > 0 ? snap.total_sell_bdt / soldDenom : 0;
  const unitProfit = snap.sold_qty > 0 ? avgSell - unitLanded : 0;
  const projectedFinal = Math.round(snap.net_cash_profit_bdt + snap.warehouse_remaining * avgSell);

  const content: Content[] = [
    { text: 'SHIPMENT REPORT SUMMARY', fontSize: 18, bold: true, margin: [0, 0, 0, 2] },
    {
      text: `${header.shipment_name} (${header.shipment_no})`,
      fontSize: 13,
      bold: true,
      margin: [0, 0, 0, 4],
    },
    {
      text: [
        `Status: ${header.status}`,
        header.vendor_name ? `Vendor: ${header.vendor_name}` : null,
        `Flight: ${fmtDateShort(header.flight_boarded_date)} -> Received: ${fmtDateShort(header.received_date)}`,
        snap.blended_fx_rate
          ? `FX: ${snap.foreign_currency || 'FX'} 1 = ${fmtBdtDecPdf(snap.blended_fx_rate)}`
          : null,
      ]
        .filter(Boolean)
        .join('  |  '),
      fontSize: 8.5,
      color: '#555555',
      margin: [0, 0, 0, 12],
    },
    {
      table: {
        widths: ['*', '*', '*', '*'],
        body: [
          [
            {
              stack: [
                { text: 'Net Spent (Landed)', fontSize: 8, color: '#666666' },
                { text: fmtBdtPdf(snap.net_cost_bdt), fontSize: 11, bold: true, margin: [0, 2, 0, 1] },
                { text: `Gross ${fmtBdtPdf(snap.gross_cost_bdt)}`, fontSize: 7.5, color: '#666666' },
              ],
            },
            {
              stack: [
                { text: 'Total Earned (Sales)', fontSize: 8, color: '#666666' },
                { text: fmtBdtPdf(snap.total_sell_bdt), fontSize: 11, bold: true, margin: [0, 2, 0, 1] },
                { text: `Due ${fmtBdtPdf(snap.unpaid_total_bdt)}`, fontSize: 7.5, color: '#666666' },
              ],
            },
            {
              stack: [
                { text: 'Net Cash Position', fontSize: 8, color: '#666666' },
                { text: fmtBdtPdf(snap.net_cash_profit_bdt), fontSize: 11, bold: true, margin: [0, 2, 0, 1] },
                {
                  text: `Sold ${snap.sold_qty}/${snap.should_arrive} pcs`,
                  fontSize: 7.5,
                  color: '#666666',
                },
              ],
            },
            {
              stack: [
                { text: 'Projected Final Profit', fontSize: 8, color: '#666666' },
                { text: fmtBdtPdf(projectedFinal), fontSize: 11, bold: true, margin: [0, 2, 0, 1] },
                {
                  text: `${snap.warehouse_remaining} pcs in stock (${fmtBdtPdf(snap.warehouse_value_bdt)})`,
                  fontSize: 7.5,
                  color: '#666666',
                },
              ],
            },
          ],
        ],
      },
      layout: 'lightHorizontalLines',
      margin: [0, 0, 0, 10],
    },
    {
      text: `Per Piece (${snap.arrived_qty} pcs): Landed ${fmtBdtDecPdf(unitLanded)}  |  Avg Sell ${fmtBdtDecPdf(avgSell)}  |  Spread ${fmtBdtDecPdf(unitProfit)}`,
      fontSize: 8.5,
      color: '#444444',
      margin: [0, 0, 0, 6],
    },
  ];

  if (detail) {
    const unpaidById = new Map(
      (detail.unpaid_customers ?? []).map((u) => [u.bill_id, u]),
    );
    const custRows = (detail.customer_bills ?? []).map((b) => {
      const open = unpaidById.get(b.id)?.open_bdt ?? 0;
      return [
        b.invoice_no,
        b.customer_name,
        fmtDateShort(b.invoice_date),
        b.bill_status,
        String(b.attributed_qty),
        fmtBdtPdf(b.attributed_revenue_bdt),
        fmtBdtPdf(open),
      ];
    });
    content.push(
      ...buildSummaryTable(
        'Customer Bills',
        ['Bill #', 'Customer', 'Date', 'Status', 'Qty', 'Billed', 'Due'],
        custRows,
        ['auto', '*', 'auto', 'auto', 'auto', 'auto', 'auto'],
      ),
    );

    const apRows = (detail.ap_bills ?? []).map((b) => [
      b.invoice_no,
      (b.ap_kind || 'AP').toUpperCase(),
      b.payment_status || 'unpaid',
      `${Number(b.txn_total_amount ?? 0).toLocaleString('en-IN', { maximumFractionDigits: 2 })} ${b.txn_currency_code || b.currency_code || 'BDT'}`,
      fmtBdtPdf(b.bdt_amount ?? b.total_amount),
      fmtBdtPdf(b.open_books ?? b.due_amount ?? 0),
    ]);
    content.push(
      ...buildSummaryTable(
        'Vendor & Cargo Bills',
        ['Bill #', 'Kind', 'Payment', 'Foreign', 'BDT', 'Due'],
        apRows,
        ['auto', 'auto', 'auto', '*', 'auto', 'auto'],
      ),
    );

    const cnRows = (detail.vendor_credit_notes ?? []).map((cn) => [
      cn.invoice_no,
      cn.parent_invoice_no || '—',
      cn.payment_status || 'unpaid',
      fmtBdtPdf(cn.bdt_credit),
    ]);
    content.push(
      ...buildSummaryTable(
        'Vendor Credit Notes',
        ['Credit Note #', 'Against Bill', 'Status', 'BDT Credit'],
        cnRows,
        ['auto', '*', 'auto', 'auto'],
      ),
    );
  }

  return content;
}

export function buildShipmentReportAllBillsPdfDoc(params: {
  summary: ShipmentReportSummaryResponse;
  detail: ShipmentReportDetailPayload | null;
  bundles: BillDetailBundle[];
}): TDocumentDefinitions {
  const { summary, detail, bundles } = params;
  const content: Content[] = [...buildSummaryCoverContent(summary, detail)];

  for (const bundle of bundles) {
    const input = billBundleToPdfInput(bundle);
    const billContent = buildBillInvoicePdfContent(input);
    if (!billContent.length) continue;
    const [first, ...rest] = billContent;
    content.push({ ...(first as Record<string, unknown>), pageBreak: 'before' } as Content);
    content.push(...rest);
  }

  return {
    pageSize: 'A4',
    pageMargins: [mm(10), mm(12), mm(10), mm(18)],
    defaultStyle: { font: 'Roboto', fontSize: 10 },
    styles: {
      tableHeader: { bold: true, fontSize: 8.5, fillColor: '#f5f5f5', margin: [0, 3, 0, 3] },
      tableCell: { fontSize: 8.5, margin: [0, 2.5, 0, 2.5] },
    },
    footer: (currentPage: number, pageCount: number) => ({
      margin: [mm(10), 0, mm(10), mm(8)],
      columns: [
        {
          text: `${summary.header.shipment_no} · ${summary.header.shipment_name}`,
          fontSize: 8,
          color: '#777777',
          width: '*',
        },
        {
          text: `Page ${currentPage} of ${pageCount}`,
          fontSize: 8,
          color: '#777777',
          alignment: 'right',
          width: 'auto',
        },
      ],
    }),
    content,
  };
}

export function downloadShipmentReportAllBillsPdf(params: {
  summary: ShipmentReportSummaryResponse;
  detail: ShipmentReportDetailPayload | null;
  bundles: BillDetailBundle[];
}): Promise<void> {
  const doc = buildShipmentReportAllBillsPdfDoc(params);
  const safeNo = (params.summary.header.shipment_no || 'shipment')
    .replace(/[^a-zA-Z0-9_-]+/g, '-');
  return downloadPdfDoc(doc, `${safeNo}-all-bills.pdf`);
}
