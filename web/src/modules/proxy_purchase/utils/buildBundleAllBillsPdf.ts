// @ts-expect-error pdfmake/interfaces type declarations are not installed
import type { Content, TDocumentDefinitions } from 'pdfmake/interfaces';
import type { KernelBillBundleDetail } from 'src/modules/finance/submodules/bills_pays/repositories/billBundleRepository';
import {
  buildBillInvoicePdfContent,
  downloadPdfDoc,
  type BillInvoicePdfInput,
  type BillPdfLineStandard,
} from 'src/modules/finance/submodules/bills_pays/utils/buildBillInvoicePdf';
import { fetchImageForExcel } from 'src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport';
import type { PpArBillBundle, PpArCargoBillDetail } from '../repositories/ppBillsRepository';
import { ppArExtrasBdtTotal, ppArLineTotalBdt } from './ppArBillMath';
import { normalizePpArBillWorkingLine } from './ppBillQuantities';

export type BundlePdfBillEntry =
  | { kind: 'cargo'; detail: PpArCargoBillDetail }
  | {
      kind: 'product';
      detail: PpArBillBundle;
      storeHost?: string | null;
      orderNo?: string | null;
      imageDataUrls?: Array<string | null>;
    };

const mm = (value: number) => value * 2.834645669;

const asMetaStr = (v: unknown): string | null => (typeof v === 'string' && v.trim() ? v : null);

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

function arrayBufferToDataUrl(buffer: ArrayBuffer, extension: string): string {
  const bytes = new Uint8Array(buffer);
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  const mime =
    extension === 'png'
      ? 'image/png'
      : extension === 'gif'
        ? 'image/gif'
        : 'image/jpeg';
  return `data:${mime};base64,${btoa(binary)}`;
}

export async function fetchBundleBillLineImages(
  entries: BundlePdfBillEntry[],
): Promise<BundlePdfBillEntry[]> {
  return Promise.all(
    entries.map(async (entry) => {
      if (entry.kind !== 'product' || !entry.detail.lines.length) return entry;
      const imageDataUrls = await Promise.all(
        entry.detail.lines.map(async (line) => {
          const url = line.image_url?.trim();
          if (!url) return null;
          try {
            const img = await fetchImageForExcel(url);
            return img ? arrayBufferToDataUrl(img.buffer, img.extension) : null;
          } catch {
            return null;
          }
        }),
      );
      return { ...entry, imageDataUrls };
    }),
  );
}

function buildBundleSummarySection(
  bundleDetail: KernelBillBundleDetail,
  customerName: string | null,
  sortedBills: KernelBillBundleDetail['bills'],
): Content[] {
  const { bundle, summary } = bundleDetail;
  const ccy = bundle.currency_code || 'BDT';

  const summaryRows = [
    [
      { text: 'Invoice #', style: 'tableHeader' },
      { text: 'Type', style: 'tableHeader' },
      { text: 'Store / Order', style: 'tableHeader' },
      { text: 'Status', style: 'tableHeader' },
      { text: 'Total', style: 'tableHeader', alignment: 'right' as const },
      { text: 'Due', style: 'tableHeader', alignment: 'right' as const },
    ],
    ...sortedBills.map((item) => {
      const isCargo = item.kind === 'proxy_purchase_ar_cargo';
      const host = asMetaStr(item.meta?.pp_store_host);
      const orderNo = asMetaStr(item.meta?.pp_origin_order_number);
      const storeOrder =
        !isCargo && host
          ? `${host} · ${orderNo === 'NO_ORDER' ? 'No Order #' : orderNo ? `#${orderNo}` : '—'}`
          : '—';
      return [
        { text: item.invoice_no || `#${item.bill_id}`, style: 'tableCell' },
        { text: isCargo ? 'AR Cargo' : 'AR Product', style: 'tableCell' },
        { text: storeOrder, style: 'tableCell' },
        { text: item.status, style: 'tableCell' },
        {
          text: fmtInvoiceAmount(item.total_amount, item.currency_code || ccy),
          style: 'tableCell',
          alignment: 'right' as const,
        },
        {
          text: fmtInvoiceAmount(item.due_amount, item.currency_code || ccy),
          style: 'tableCell',
          alignment: 'right' as const,
        },
      ];
    }),
  ];

  return [
    {
      text: `${bundle.bundle_no}${bundle.title ? ` — ${bundle.title}` : ''}`,
      fontSize: 18,
      bold: true,
      margin: [0, 0, 0, 4],
    },
    {
      text: [
        customerName ? `Customer: ${customerName}   |   ` : '',
        `Status: ${bundle.status.toUpperCase()}   |   `,
        `Bills: ${sortedBills.length}`,
      ].join(''),
      fontSize: 9,
      color: '#666666',
      margin: [0, 0, 0, 10],
    },
    {
      columns: [
        { text: `Total: ${fmtInvoiceAmount(summary.total_amount, ccy)}`, bold: true, fontSize: 10 },
        { text: `Paid: ${fmtInvoiceAmount(summary.paid_amount, ccy)}`, bold: true, fontSize: 10 },
        {
          text: `Due: ${fmtInvoiceAmount(summary.due_amount, ccy)}`,
          bold: true,
          fontSize: 10,
          color: '#b45309',
        },
      ],
      margin: [0, 0, 0, 12],
    },
    {
      table: {
        headerRows: 1,
        widths: ['auto', 'auto', '*', 'auto', 'auto', 'auto'],
        body: summaryRows,
      },
      layout: 'lightHorizontalLines',
    },
  ];
}

function cargoEntryToPdfInput(
  detail: PpArCargoBillDetail,
  customerName: string | null,
): BillInvoicePdfInput {
  const b = detail.bill;
  const meta = b.meta ?? {};
  const weightKg = Number(meta.weight_kg ?? 0);
  const ratePerKg = Number(meta.cargo_rate_per_kg ?? 0);
  const txnCcy = (asMetaStr(meta.txn_currency_code) ?? b.currency_code ?? 'BDT').toUpperCase();
  const fxRate = Number(meta.books_exchange_rate ?? 1);
  const ccy = b.currency_code || 'BDT';

  const refsParts = [
    ratePerKg > 0 ? `Rate ${ratePerKg.toFixed(2)} ${txnCcy}/kg` : null,
    txnCcy !== 'BDT' ? `FX ${fxRate}` : null,
  ].filter(Boolean);

  const line: BillPdfLineStandard = {
    kind: 'standard',
    name: 'AR Cargo Weight Charge',
    refs: refsParts.length ? refsParts.join(' · ') : null,
    quantity: weightKg > 0 ? `${weightKg.toFixed(3)} kg` : '1',
    sell: fmtInvoiceAmount(ratePerKg * fxRate, ccy),
    discount: fmtInvoiceAmount(0, ccy),
    total: fmtInvoiceAmount(b.total_amount, ccy),
  };

  return {
    documentTitle: 'AR CARGO BILL',
    invoiceNo: b.invoice_no || `#${b.bill_id}`,
    invoiceDate: fmtDateShort(b.invoice_date),
    heroTotal: fmtInvoiceAmount(b.total_amount, ccy),
    issuedToName: b.customer_group_name || customerName || 'Customer',
    adjustmentReason: b.note?.trim() || null,
    showImages: false,
    showDiscounts: false,
    lines: [line],
    totalQty: weightKg > 0 ? `${weightKg.toFixed(3)} kg` : null,
    billTotal: fmtInvoiceAmount(b.total_amount, ccy),
    paidAmount: fmtInvoiceAmount(b.paid_amount, ccy),
    dueAmount: fmtInvoiceAmount(b.due_amount, ccy),
    terms: [],
    footerContact: '',
    footerAddress: '',
  };
}

function productEntryToPdfInput(
  entry: Extract<BundlePdfBillEntry, { kind: 'product' }>,
  customerName: string | null,
): BillInvoicePdfInput {
  const { detail, storeHost, orderNo, imageDataUrls } = entry;
  const b = detail.bill;
  const ccy = b.currency_code || 'BDT';
  const profitPct = Number(b.profit_pct ?? 0);
  const fxRate = Number(b.books_exchange_rate ?? 1);
  const txnCcy = (b.txn_currency_code || detail.lines[0]?.currency_code || ccy).toUpperCase();

  let qtySum = 0;
  const lines: BillPdfLineStandard[] = detail.lines.map((rawLine, i) => {
    const line = normalizePpArBillWorkingLine(rawLine);
    const qty = Number(line.ar_bill_qty ?? 0);
    qtySum += qty;
    const unit = Number(line.unit_price ?? 0);
    const afterProfit = unit * (1 + profitPct / 100);
    const unitBdt = afterProfit * fxRate;
    const lineBdt = ppArLineTotalBdt(line, profitPct, fxRate, qty);
    const refs =
      txnCcy !== 'BDT'
        ? `${unit.toFixed(2)} ${line.currency_code || txnCcy} + ${profitPct}% × ${fxRate}`
        : profitPct > 0
          ? `Base ${unit.toFixed(2)} + ${profitPct}%`
          : null;
    return {
      kind: 'standard',
      name: line.product_name || line.description || line.url || `Line #${line.id}`,
      refs,
      imageDataUrl: imageDataUrls?.[i] ?? null,
      quantity: String(qty),
      sell: fmtInvoiceAmount(unitBdt, ccy),
      discount: fmtInvoiceAmount(0, ccy),
      total: fmtInvoiceAmount(lineBdt, ccy),
    };
  });

  const shipping = Number(b.shipping_fee ?? 0);
  const tax = Number(b.tax_fee ?? 0);
  const other = Number(b.other_fee ?? 0);
  const applyProfitOnFees = Boolean(b.apply_profit_on_fees ?? false);
  const extrasBdt = ppArExtrasBdtTotal(shipping, tax, other, profitPct, applyProfitOnFees, fxRate);

  const storeLabel = storeHost
    ? `${storeHost} ${orderNo === 'NO_ORDER' ? '(No Order #)' : orderNo ? `#${orderNo}` : ''}`.trim()
    : null;

  return {
    documentTitle: storeLabel ? `AR PRODUCT BILL · ${storeLabel}` : 'AR PRODUCT BILL',
    invoiceNo: b.invoice_no || `#${b.bill_id}`,
    invoiceDate: fmtDateShort(b.invoice_date),
    dueDate: b.due_date ? fmtDateShort(b.due_date) : null,
    heroTotal: fmtInvoiceAmount(b.total_amount, ccy),
    issuedToName: customerName || 'Customer',
    adjustmentReason: b.note?.trim() || null,
    showImages: lines.some((l) => Boolean(l.imageDataUrl)),
    showDiscounts: false,
    lines,
    totalQty: qtySum > 0 ? String(qtySum) : null,
    shippingCharge: extrasBdt > 0 ? fmtInvoiceAmount(extrasBdt, ccy) : null,
    billTotal: fmtInvoiceAmount(b.total_amount, ccy),
    paidAmount: fmtInvoiceAmount(Math.max(0, Number(b.total_amount ?? 0) - Number(b.due_amount ?? 0)), ccy),
    dueAmount: fmtInvoiceAmount(b.due_amount, ccy),
    terms: [],
    footerContact: '',
    footerAddress: '',
  };
}

export function buildBundleAllBillsPdfDoc(params: {
  bundleDetail: KernelBillBundleDetail;
  customerName: string | null;
  sortedBills: KernelBillBundleDetail['bills'];
  entries: BundlePdfBillEntry[];
}): TDocumentDefinitions {
  const content: Content[] = [
    ...buildBundleSummarySection(params.bundleDetail, params.customerName, params.sortedBills),
  ];

  for (const entry of params.entries) {
    const input =
      entry.kind === 'cargo'
        ? cargoEntryToPdfInput(entry.detail, params.customerName)
        : productEntryToPdfInput(entry, params.customerName);
    content.push({ text: '', pageBreak: 'before' }, ...buildBillInvoicePdfContent(input));
  }

  return {
    pageSize: 'A4',
    pageMargins: [mm(10), 36, mm(10), mm(22)],
    defaultStyle: { font: 'Roboto', fontSize: 10 },
    styles: {
      tableHeader: { bold: true, fontSize: 9, fillColor: '#f5f5f5', margin: [0, 4, 0, 4] },
      tableCell: { fontSize: 9, margin: [0, 3, 0, 3] },
    },
    content,
  };
}

export async function downloadBundleAllBillsPdf(params: {
  bundleDetail: KernelBillBundleDetail;
  customerName: string | null;
  sortedBills: KernelBillBundleDetail['bills'];
  entries: BundlePdfBillEntry[];
}): Promise<void> {
  const rawNo = params.bundleDetail.bundle.bundle_no || `bundle-${params.bundleDetail.bundle.id}`;
  const safeNo = rawNo.replace(/[^a-zA-Z0-9._-]+/g, '_');
  const entriesWithImages = await fetchBundleBillLineImages(params.entries);
  const doc = buildBundleAllBillsPdfDoc({
    ...params,
    entries: entriesWithImages,
  });
  await downloadPdfDoc(doc, `${safeNo}-all-bills.pdf`);
}
