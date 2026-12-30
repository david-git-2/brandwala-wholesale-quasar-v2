import {
  addCenteredWorksheetImage,
  EXCEL_IMAGE_HEIGHT_PX,
  EXCEL_IMAGE_ROW_HEIGHT_PT,
  fetchImageForExcel,
  getExcelImageWidthPx,
  type ExcelEmbeddedImage,
} from 'src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport';
import { sanitizeExcelCellText } from 'src/utils/excelCellText';
import { todayAppIsoDate } from 'src/utils/dateTime';
import type { PpOrderLine } from '../types/ppPurchaseRequest';
import { ppArLocalWarehouseCap } from './ppArBillMath';
import { ppOrderLineHostLabel } from './ppOrderLineUrl';
import { ppOrderLineCheckoutWebPrice } from './ppOrderLineWebPrice';

export type PpOrderExcelStatus = 'ordered' | 'local_warehouse';

export const PP_ORDER_EXCEL_STATUS_OPTIONS: Array<{
  value: PpOrderExcelStatus;
  label: string;
}> = [
  { value: 'ordered', label: 'Ordered' },
  { value: 'local_warehouse', label: 'Local warehouse' },
];

function isPpLineDeliveredForExcel(line: PpOrderLine): boolean {
  return (
    line.placement_status === 'delivered' ||
    line.status === 'done' ||
    Number(line.delivered_qty ?? 0) > 0
  );
}

/** Includes any non-cancelled line with placed quantity (all fulfillment stages). */
export function ppLineEligibleForExcelExport(line: PpOrderLine): boolean {
  if (line.status === 'cancelled' || line.placement_status === 'cancelled') return false;

  return (
    (line.purchase_batches ?? []).some((b) => Number(b.placed_qty ?? 0) > 0) ||
    Number(line.placed_qty ?? 0) > 0
  );
}

/** @deprecated Excel export no longer filters by item status; use {@link ppLineEligibleForExcelExport}. */
export function ppLineMatchesExcelExportStatus(
  line: PpOrderLine,
  status: PpOrderExcelStatus,
): boolean {
  if (line.status === 'cancelled' || line.placement_status === 'cancelled') return false;

  const localCap = ppArLocalWarehouseCap(line);
  const arBilled = Number(line.ar_billed_qty ?? 0);

  if (status === 'local_warehouse') {
    return localCap > 0;
  }

  const placed =
    (line.purchase_batches ?? []).some((b) => Number(b.placed_qty ?? 0) > 0) ||
    Number(line.placed_qty ?? 0) > 0;
  if (!placed) return false;
  if (isPpLineDeliveredForExcel(line)) return false;
  if (localCap > 0) return false;
  if (arBilled > 0) return false;
  return true;
}

export type PpOrderBillCharges = {
  billId: number;
  invoiceNo: string | null;
  billStatus: string;
  currencyCode: string;
  shippingFee: number;
  taxFee: number;
  otherFee: number;
};

export type PpExcelOrderItem = {
  lineId: number;
  productName: string;
  imageUrl: string | null;
  quantity: number;
  webPrice: number;
  lineTotal: number;
  currencyCode: string;
};

export type PpExcelOrderGroup = {
  storeHost: string;
  orderNumber: string;
  orderUrl: string | null;
  currencyCode: string;
  items: PpExcelOrderItem[];
  lineIds: number[];
  totalQty: number;
  subtotal: number;
  billId: number | null;
  invoiceNo: string | null;
  billStatus: string | null;
  shippingFee: number;
  taxFee: number;
  otherFee: number;
  grandTotal: number;
  /** Latest contributing line/batch timestamp for this Order ID (ISO). */
  createdAt: string | null;
};

export type PpExcelStoreGroup = {
  storeHost: string;
  orders: PpExcelOrderGroup[];
  totalItems: number;
  totalQty: number;
  totalAmount: number;
};

const round2 = (n: number): number => Math.round(n * 100) / 100;

function isoToMs(iso: string | null | undefined): number | null {
  if (!iso) return null;
  const ms = Date.parse(iso);
  return Number.isFinite(ms) ? ms : null;
}

function laterIso(a: string | null, b: string | null | undefined): string | null {
  const aMs = isoToMs(a);
  const bMs = isoToMs(b);
  if (aMs == null) return b ?? null;
  if (bMs == null) return a;
  return bMs >= aMs ? (b as string) : a;
}

export function sanitizeExcelFilePart(value: string): string {
  return value
    .trim()
    .replace(/[\\/:*?"<>|]+/g, '_')
    .replace(/\s+/g, '_')
    .replace(/_+/g, '_')
    .replace(/^_+|_+$/g, '');
}

export function sanitizeExcelSheetName(raw: string, usedNames: Set<string>): string {
  const cleaned =
    raw
      .trim()
      .replace(/[\\/?*[\]:]/g, '-')
      .replace(/\s+/g, ' ') || 'Order';

  let candidate = cleaned.slice(0, 31);
  if (!usedNames.has(candidate.toLowerCase())) {
    usedNames.add(candidate.toLowerCase());
    return candidate;
  }

  let suffixIdx = 2;
  while (true) {
    const suffix = `_${suffixIdx}`;
    candidate = `${cleaned.slice(0, Math.max(1, 31 - suffix.length))}${suffix}`;
    if (!usedNames.has(candidate.toLowerCase())) {
      usedNames.add(candidate.toLowerCase());
      return candidate;
    }
    suffixIdx += 1;
  }
}

export function groupPpCustomerLinesByStoreAndOrder(
  lines: PpOrderLine[],
  chargesByOrder: Map<string, PpOrderBillCharges>,
): PpExcelStoreGroup[] {
  type MutableOrder = {
    storeHost: string;
    orderNumber: string;
    orderUrl: string | null;
    items: PpExcelOrderItem[];
    lineIdSet: Set<number>;
    currencyCode: string;
    createdAt: string | null;
  };

  const storeMap = new Map<string, Map<string, MutableOrder>>();

  const addItem = (
    storeHost: string,
    orderNumber: string,
    orderUrl: string | null,
    lineId: number,
    productName: string,
    imageUrl: string | null,
    quantity: number,
    webPrice: number,
    currencyCode: string,
    createdAt: string | null,
  ) => {
    let ordersMap = storeMap.get(storeHost);
    if (!ordersMap) {
      ordersMap = new Map();
      storeMap.set(storeHost, ordersMap);
    }
    let order = ordersMap.get(orderNumber);
    if (!order) {
      order = {
        storeHost,
        orderNumber,
        orderUrl,
        items: [],
        lineIdSet: new Set<number>(),
        currencyCode,
        createdAt: null,
      };
      ordersMap.set(orderNumber, order);
    } else if (!order.orderUrl && orderUrl) {
      order.orderUrl = orderUrl;
    }
    order.createdAt = laterIso(order.createdAt, createdAt);
    order.lineIdSet.add(lineId);
    order.items.push({
      lineId,
      productName,
      imageUrl,
      quantity,
      webPrice,
      lineTotal: round2(quantity * webPrice),
      currencyCode,
    });
  };

  for (const line of lines) {
    if (!ppLineEligibleForExcelExport(line)) continue;

    const storeHost = ppOrderLineHostLabel(line.url) || 'unknown-store';
    const productName =
      line.product_name?.trim() || line.description?.trim() || line.url || `Line #${line.id}`;
    const imageUrl = line.image_url?.trim() || null;
    const batches = line.purchase_batches ?? [];

    if (batches.length > 0) {
      for (const batch of batches) {
        const orderNo = batch.origin_order_number?.trim();
        const qty = Number(batch.placed_qty ?? 0);
        if (!orderNo || !Number.isFinite(qty) || qty <= 0) continue;

        const webPrice = Number(batch.web_purchase_price ?? 0);
        const ccy = batch.currency_code || line.currency_code || 'GBP';
        const createdAt = batch.created_at ?? line.created_at ?? null;
        addItem(
          storeHost,
          orderNo,
          batch.order_url?.trim() || null,
          line.id,
          productName,
          imageUrl,
          qty,
          Number.isFinite(webPrice) ? webPrice : 0,
          ccy,
          createdAt,
        );
      }
      continue;
    }

    const fallbackOrderNo = line.origin_order_number?.trim();
    const fallbackQty = Number(line.placed_qty ?? 0);
    if (fallbackOrderNo && Number.isFinite(fallbackQty) && fallbackQty > 0) {
      const webPrice = Number(ppOrderLineCheckoutWebPrice(line) ?? 0);
      const ccy = line.currency_code || 'GBP';
      addItem(
        storeHost,
        fallbackOrderNo,
        null,
        line.id,
        productName,
        imageUrl,
        fallbackQty,
        Number.isFinite(webPrice) ? webPrice : 0,
        ccy,
        line.created_at ?? null,
      );
    }
  }

  const stores: PpExcelStoreGroup[] = [];
  const sortedStoreHosts = [...storeMap.keys()].sort((a, b) => a.localeCompare(b));

  for (const storeHost of sortedStoreHosts) {
    const ordersMap = storeMap.get(storeHost)!;
    const orders: PpExcelOrderGroup[] = [];

    for (const orderNo of ordersMap.keys()) {
      const raw = ordersMap.get(orderNo)!;
      const charges = chargesByOrder.get(orderNo);
      const totalQty = raw.items.reduce((s, item) => s + item.quantity, 0);
      const subtotal = round2(raw.items.reduce((s, item) => s + item.lineTotal, 0));
      const shippingFee = round2(charges?.shippingFee ?? 0);
      const taxFee = round2(charges?.taxFee ?? 0);
      const otherFee = round2(charges?.otherFee ?? 0);
      const grandTotal = round2(subtotal + shippingFee + taxFee + otherFee);

      orders.push({
        storeHost,
        orderNumber: orderNo,
        orderUrl: raw.orderUrl,
        currencyCode: charges?.currencyCode || raw.currencyCode,
        items: raw.items,
        lineIds: [...raw.lineIdSet],
        totalQty,
        subtotal,
        billId: charges?.billId ?? null,
        invoiceNo: charges?.invoiceNo ?? null,
        billStatus: charges?.billStatus ?? null,
        shippingFee,
        taxFee,
        otherFee,
        grandTotal,
        createdAt: raw.createdAt,
      });
    }

    orders.sort((a, b) => {
      const aMs = isoToMs(a.createdAt) ?? 0;
      const bMs = isoToMs(b.createdAt) ?? 0;
      if (bMs !== aMs) return bMs - aMs;
      return b.orderNumber.localeCompare(a.orderNumber);
    });

    stores.push({
      storeHost,
      orders,
      totalItems: orders.reduce((s, o) => s + o.items.length, 0),
      totalQty: orders.reduce((s, o) => s + o.totalQty, 0),
      totalAmount: round2(orders.reduce((s, o) => s + o.grandTotal, 0)),
    });
  }

  return stores;
}

export type BuildPpStoreExcelInput = {
  customerName: string;
  statusLabel: string;
  store: PpExcelStoreGroup;
  profitRatePct?: number;
  cargoRatePerKg?: number;
  cargoWeightKg?: number;
  bdtConversionRate?: number;
  fetchImages?: boolean;
};

export type BuildPpStoreExcelResult = {
  buffer: ArrayBuffer;
  filename: string;
};

const IMAGE_COL_WIDTH_CHARS = 16;
const PBC_FONT_FAMILY = 'Arial';
const PBC_FONT_SIZE = 10;
const PBC_FILL_WHITE = 'FFFFFFFF';
const PBC_FILL_PURPLE = 'FFE5DFEC';
const PBC_FILL_GREEN = 'FFC4E5AF';
const PBC_FILL_ORANGE = 'FFFFCC99';
const PBC_FILL_TOTAL_COST = 'FFE5B8B7';
const PBC_FILL_TOTAL_BILL = 'FF92CDDC';
const PBC_FILL_TOTAL_BDT = 'FF92D050';
const PBC_THIN_BORDER = {
  top: { style: 'thin' as const },
  bottom: { style: 'thin' as const },
  left: { style: 'thin' as const },
  right: { style: 'thin' as const },
};

const HEADER_COLUMN_FILLS: Record<number, string> = {
  1: PBC_FILL_WHITE,
  2: PBC_FILL_WHITE,
  3: PBC_FILL_WHITE,
  4: PBC_FILL_PURPLE,
  5: PBC_FILL_GREEN,
  6: PBC_FILL_ORANGE,
};

export async function buildPpStoreExcelWorkbook(
  input: BuildPpStoreExcelInput,
): Promise<BuildPpStoreExcelResult> {
  const ExcelJS = await import('exceljs');
  const workbook = new ExcelJS.Workbook();
  workbook.creator = 'Brandwala Wholesale';
  workbook.created = new Date();

  const shouldFetchImages = input.fetchImages !== false;
  const imageCache = new Map<string, ExcelEmbeddedImage | null>();

  if (shouldFetchImages) {
    const uniqueUrls = [
      ...new Set(
        input.store.orders
          .flatMap((o) => o.items.map((i) => i.imageUrl))
          .filter((u): u is string => Boolean(u)),
      ),
    ];
    await Promise.all(
      uniqueUrls.map(async (url) => {
        const img = await fetchImageForExcel(url);
        imageCache.set(url, img);
      }),
    );
  }

  const usedSheetNames = new Set<string>();
  const exportDateStr = todayAppIsoDate();

  for (const order of input.store.orders) {
    const sheetName = sanitizeExcelSheetName(order.orderNumber, usedSheetNames);
    const ws = workbook.addWorksheet(sheetName);

    ws.columns = [
      { key: 'sl', width: 7 },
      { key: 'image', width: IMAGE_COL_WIDTH_CHARS },
      { key: 'name', width: 44 },
      { key: 'qty', width: 12 },
      { key: 'webPrice', width: 15 },
      { key: 'totalLine', width: 16 },
    ];

    const headerRow = ws.addRow([
      'SL',
      'Image',
      'Name',
      'Quantity',
      `Price in ${order.currencyCode}`,
      `Total in ${order.currencyCode}`,
    ]);
    headerRow.height = 32;
    headerRow.eachCell((cell, colNumber) => {
      cell.font = {
        name: PBC_FONT_FAMILY,
        size: PBC_FONT_SIZE,
        bold: true,
        color: { argb: 'FF0F172A' },
      };
      cell.fill = {
        type: 'pattern',
        pattern: 'solid',
        fgColor: { argb: HEADER_COLUMN_FILLS[colNumber] ?? PBC_FILL_WHITE },
      };
      cell.alignment = {
        vertical: 'middle',
        horizontal: 'center',
        wrapText: true,
      };
      cell.border = PBC_THIN_BORDER;
    });

    const firstDataRowNum = headerRow.number + 1;

    order.items.forEach((item, idx) => {
      const row = ws.addRow([
        idx + 1,
        '',
        sanitizeExcelCellText(item.productName) ?? 'Item',
        item.quantity,
        item.webPrice,
        null,
      ]);
      const rowNum = row.number;
      row.getCell(6).value = {
        formula: `D${rowNum}*E${rowNum}`,
        result: item.lineTotal,
      };

      row.getCell(1).alignment = { vertical: 'middle', horizontal: 'center' };
      row.getCell(2).alignment = { vertical: 'middle', horizontal: 'center' };
      row.getCell(3).alignment = { vertical: 'middle', horizontal: 'center', wrapText: true };
      row.getCell(4).alignment = { vertical: 'middle', horizontal: 'center' };
      row.getCell(5).alignment = { vertical: 'middle', horizontal: 'center' };
      row.getCell(6).alignment = { vertical: 'middle', horizontal: 'center' };

      row.getCell(4).numFmt = '#,##0.##';
      row.getCell(5).numFmt = '#,##0.00';
      row.getCell(6).numFmt = '#,##0.00';

      row.eachCell((cell, colNumber) => {
        cell.font = { name: PBC_FONT_FAMILY, size: PBC_FONT_SIZE };
        cell.fill = {
          type: 'pattern',
          pattern: 'solid',
          fgColor: { argb: HEADER_COLUMN_FILLS[colNumber] ?? PBC_FILL_WHITE },
        };
        cell.border = PBC_THIN_BORDER;
      });

      const embedded = item.imageUrl ? imageCache.get(item.imageUrl) : null;
      if (embedded) {
        const imageId = workbook.addImage({
          buffer: embedded.buffer,
          extension: embedded.extension,
        });
        addCenteredWorksheetImage(ws, imageId, {
          col: 1,
          row: rowNum - 1,
          columnWidthChars: IMAGE_COL_WIDTH_CHARS,
          rowHeightPt: EXCEL_IMAGE_ROW_HEIGHT_PT,
          imageWidthPx: getExcelImageWidthPx(embedded.width, embedded.height),
          imageHeightPx: EXCEL_IMAGE_HEIGHT_PX,
        });
      } else {
        row.height = 28;
      }
    });

    const lastDataRowNum = firstDataRowNum + order.items.length - 1;
    ws.addRow([]);

    const summaryStartRowNum = lastDataRowNum + 2;

    const addSummaryRow = (
      label: string,
      valueOrFormula: number | { formula: string; result: number },
      opts: { fillArgb?: string; numFmt?: string; bold?: boolean } = {},
    ) => {
      const r = ws.addRow([label, '', valueOrFormula]);
      ws.mergeCells(r.number, 1, r.number, 2);
      r.height = opts.fillArgb ? 24 : 20;
      const labelCell = r.getCell(1);
      const valCell = r.getCell(3);
      labelCell.font = { name: PBC_FONT_FAMILY, size: PBC_FONT_SIZE, bold: true };
      labelCell.alignment = { vertical: 'middle', horizontal: 'left' };
      labelCell.border = PBC_THIN_BORDER;
      r.getCell(2).border = PBC_THIN_BORDER;

      valCell.font = {
        name: PBC_FONT_FAMILY,
        size: PBC_FONT_SIZE,
        bold: opts.bold ?? Boolean(opts.fillArgb),
      };
      valCell.alignment = { vertical: 'middle', horizontal: 'right' };
      valCell.numFmt = opts.numFmt ?? '#,##0.00';
      valCell.border = PBC_THIN_BORDER;

      if (opts.fillArgb) {
        labelCell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: opts.fillArgb } };
        r.getCell(2).fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: opts.fillArgb } };
        valCell.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: opts.fillArgb } };
      }
      return r.number;
    };

    const profitRatePct = Number.isFinite(input.profitRatePct) ? Number(input.profitRatePct) : 8;
    const cargoRatePerKg = Number.isFinite(input.cargoRatePerKg) ? Number(input.cargoRatePerKg) : 7.2;
    const cargoWeightKg = Number.isFinite(input.cargoWeightKg) ? Number(input.cargoWeightKg) : 0;
    const bdtConversionRate = Number.isFinite(input.bdtConversionRate)
      ? Number(input.bdtConversionRate)
      : 0;

    const totalCostVal = order.grandTotal;
    const profitVal = round2(totalCostVal * (profitRatePct / 100));
    const totalCargoCostVal = round2(cargoRatePerKg * cargoWeightKg);
    const totalBillVal = round2(totalCostVal + profitVal + totalCargoCostVal);
    const totalBillBdtVal = round2(totalBillVal * bdtConversionRate);

    const subtotalRowNum = addSummaryRow('Subtotal', {
      formula: `SUM(F${firstDataRowNum}:F${lastDataRowNum})`,
      result: order.subtotal,
    });
    const shippingRowNum = addSummaryRow('Shipping', order.shippingFee);
    const costRowNums = [subtotalRowNum, shippingRowNum];
    if (order.taxFee > 0) {
      costRowNums.push(addSummaryRow('Tax', order.taxFee));
    }
    const otherRowNum = addSummaryRow('Other Charges', order.otherFee);
    costRowNums.push(otherRowNum);

    const totalCostRowNum = addSummaryRow(
      'Total Cost',
      {
        formula: costRowNums.map((n) => `C${n}`).join('+'),
        result: totalCostVal,
      },
      { fillArgb: PBC_FILL_TOTAL_COST, bold: true },
    );

    const profitRateRowNum = addSummaryRow('Profit Rate (%)', profitRatePct, {
      numFmt: '0.00"%"',
    });
    const profitRowNum = addSummaryRow('Profit', {
      formula: `C${totalCostRowNum}*(C${profitRateRowNum}/100)`,
      result: profitVal,
    });

    const cargoRateRowNum = addSummaryRow('Cargo Rate / kg', cargoRatePerKg);
    const cargoWeightRowNum = addSummaryRow('Cargo Weight (kg)', cargoWeightKg, {
      numFmt: '#,##0.##',
    });
    const totalCargoRowNum = addSummaryRow('Total Cargo Cost', {
      formula: `C${cargoRateRowNum}*C${cargoWeightRowNum}`,
      result: totalCargoCostVal,
    });

    const totalBillRowNum = addSummaryRow(
      'Total Bill',
      {
        formula: `C${totalCostRowNum}+C${profitRowNum}+C${totalCargoRowNum}`,
        result: totalBillVal,
      },
      { fillArgb: PBC_FILL_TOTAL_BILL, bold: true },
    );

    const bdtRateRowNum = addSummaryRow('BDT Conversion Rate', bdtConversionRate, {
      numFmt: '#,##0.####',
    });
    addSummaryRow(
      'Total Bill in BDT',
      {
        formula: `C${totalBillRowNum}*C${bdtRateRowNum}`,
        result: totalBillBdtVal,
      },
      { fillArgb: PBC_FILL_TOTAL_BDT, bold: true },
    );

    // Metadata block on the right (Columns E & F), aligned alongside the left summary block
    const metaRows: Array<{ label: string; value: string; hyperlink?: string }> = [
      { label: 'Customer', value: sanitizeExcelCellText(input.customerName) ?? input.customerName },
      { label: 'Store', value: input.store.storeHost },
      { label: 'Order ID', value: order.orderNumber },
      {
        label: 'Order Link',
        value: order.orderUrl || '—',
        ...(order.orderUrl ? { hyperlink: order.orderUrl } : {}),
      },
      { label: 'Status', value: input.statusLabel },
      { label: 'Currency', value: order.currencyCode },
      { label: 'Export Date', value: exportDateStr },
    ];

    metaRows.forEach((meta, idx) => {
      const r = ws.getRow(summaryStartRowNum + idx);
      const labelCell = r.getCell(5);
      const valCell = r.getCell(6);

      labelCell.value = meta.label;
      labelCell.font = {
        name: PBC_FONT_FAMILY,
        size: PBC_FONT_SIZE,
        bold: true,
        color: { argb: 'FF475569' },
      };
      labelCell.alignment = { vertical: 'middle', horizontal: 'left' };
      labelCell.border = PBC_THIN_BORDER;

      if (meta.hyperlink) {
        valCell.value = { text: meta.value, hyperlink: meta.hyperlink };
        valCell.font = {
          name: PBC_FONT_FAMILY,
          size: PBC_FONT_SIZE,
          bold: true,
          underline: true,
          color: { argb: 'FF2563EB' },
        };
      } else {
        valCell.value = meta.value;
        valCell.font = {
          name: PBC_FONT_FAMILY,
          size: PBC_FONT_SIZE,
          bold: true,
          color: { argb: 'FF0F172A' },
        };
      }
      valCell.alignment = { vertical: 'middle', horizontal: 'left' };
      valCell.border = PBC_THIN_BORDER;
    });
  }

  const buffer = (await workbook.xlsx.writeBuffer()) as ArrayBuffer;
  const safeCustomer = sanitizeExcelFilePart(input.customerName) || 'Customer';
  const safeStore = sanitizeExcelFilePart(input.store.storeHost) || 'Store';

  return {
    buffer,
    filename: `${safeCustomer}_${safeStore}.xlsx`,
  };
}
