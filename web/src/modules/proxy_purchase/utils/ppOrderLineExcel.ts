import { buildPpStaffOrderLineWrite, type PpStaffOrderLineFormInput } from './ppStaffOrderLineUpdate';
import { normalizePpTrackingUrls } from './ppOrderLineUrl';
import { sanitizeExcelCellText } from 'src/utils/excelCellText';

export interface PpOrderLineExcelBatchImport {
  originOrderNumber: string;
  placedQty: number;
  parcels: Array<{ trackingNumber: string; trackingUrl: string | null }>;
}

export interface PpOrderLineExcelImportItem {
  payload: ReturnType<typeof buildPpStaffOrderLineWrite>;
  batchImport: PpOrderLineExcelBatchImport | null;
}

export interface PpOrderLineExcelColumnDef {
  key: string;
  header: string;
  required?: boolean;
  width: number;
  aliases: string[];
}

export const PP_ORDER_LINE_EXCEL_COLUMNS: PpOrderLineExcelColumnDef[] = [
  {
    key: 'url',
    header: 'Product URL',
    required: true,
    width: 42,
    aliases: ['product url', 'url', 'product link', 'link'],
  },
  {
    key: 'needed_qty',
    header: 'Quantity',
    required: true,
    width: 12,
    aliases: ['quantity', 'qty', 'needed_qty', 'needed qty', 'quantity needed'],
  },
  {
    key: 'product_name',
    header: 'Product Name',
    width: 28,
    aliases: ['product name', 'product_name', 'name', 'product', 'title'],
  },
  {
    key: 'description',
    header: 'Description',
    width: 30,
    aliases: ['description', 'desc', 'customer description', 'note', 'notes'],
  },
  {
    key: 'unit_price',
    header: 'Unit Price',
    width: 14,
    aliases: ['unit price', 'unit_price', 'price', 'customer order unit price'],
  },
  {
    key: 'image_url',
    header: 'Image URL',
    width: 34,
    aliases: ['image url', 'image_url', 'image', 'img', 'image link'],
  },
  {
    key: 'supplier_id',
    header: 'Supplier ID',
    width: 14,
    aliases: ['supplier id', 'supplier_id', 'pp_supplier_group_id', 'supplier group id'],
  },
  {
    key: 'origin_order_number',
    header: 'Order Number',
    width: 18,
    aliases: ['order number', 'origin_order_number', 'order #', 'order no', 'website order #'],
  },
  {
    key: 'tracking_url',
    header: 'Tracking URL',
    width: 36,
    aliases: ['tracking url', 'tracking_url', 'tracking_urls', 'tracking', 'tracking link'],
  },
  {
    key: 'tracking_id',
    header: 'Tracking ID',
    width: 24,
    aliases: ['tracking id', 'tracking_id', 'tracking_ids', 'tracking number', 'tracking_number', 'tracking no'],
  },
  {
    key: 'placed_qty',
    header: 'Placed Qty',
    width: 13,
    aliases: ['placed qty', 'placed_qty', 'ordered qty', 'ordered_qty'],
  },
];

export interface PpParsedOrderLineExcelRow {
  rowNumber: number;
  url: string;
  neededQty: number | null;
  productName: string | null;
  description: string | null;
  unitPrice: number | null;
  imageUrl: string | null;
  supplierGroupId: number | null;
  originOrderNumber: string | null;
  trackingUrls: string[];
  trackingIds: string[];
  placedQty: number | null;
  errors: string[];
  importItem: PpOrderLineExcelImportItem | null;
}

export interface PpParsedOrderLineExcelResult {
  rows: PpParsedOrderLineExcelRow[];
  validCount: number;
  invalidCount: number;
  missingRequiredHeaders: string[];
}

const normalizeHeader = (raw: string): string =>
  raw
    .trim()
    .toLowerCase()
    .replace(/[_-]+/g, ' ')
    .replace(/\s+/g, ' ');

function readExcelCellText(value: unknown): string {
  if (value == null) return '';
  if (typeof value === 'string') return value.trim();
  if (typeof value === 'number' || typeof value === 'boolean') return String(value).trim();
  if (value instanceof Date) return value.toISOString();
  if (typeof value === 'object') {
    const obj = value as Record<string, unknown>;
    if (typeof obj.hyperlink === 'string' && obj.hyperlink.trim()) {
      return obj.hyperlink.trim();
    }
    if (typeof obj.text === 'string') {
      return obj.text.trim();
    }
    if (Array.isArray(obj.richText)) {
      return obj.richText
        .map((part) =>
          part && typeof part === 'object' && typeof (part as { text?: unknown }).text === 'string'
            ? (part as { text: string }).text
            : '',
        )
        .join('')
        .trim();
    }
    if ('result' in obj && obj.result !== undefined) {
      return readExcelCellText(obj.result);
    }
  }
  return '';
}

function parseOptionalNumber(raw: string): { value: number | null; valid: boolean } {
  if (!raw) return { value: null, valid: true };
  const cleaned = raw.replace(/,/g, '').trim();
  if (!cleaned) return { value: null, valid: true };
  const num = Number(cleaned);
  if (!Number.isFinite(num)) return { value: null, valid: false };
  return { value: num, valid: true };
}

function parseTrackingList(raw: string): string[] {
  return normalizePpTrackingUrls(
    raw
      ? raw
          .split(/[\n,]+/)
          .map((s) => s.trim())
          .filter(Boolean)
      : [],
  );
}

export async function downloadDemoOrderLinesExcel(): Promise<void> {
  const ExcelJS = await import('exceljs');
  const workbook = new ExcelJS.Workbook();
  const sheet = workbook.addWorksheet('Order Lines');

  sheet.columns = PP_ORDER_LINE_EXCEL_COLUMNS.map((col) => ({
    header: col.header,
    key: col.key,
    width: col.width,
  }));

  const headerRow = sheet.getRow(1);
  headerRow.font = { bold: true };
  headerRow.eachCell((cell) => {
    cell.fill = {
      type: 'pattern',
      pattern: 'solid',
      fgColor: { argb: 'FFEFF4FA' },
    };
  });
  sheet.views = [{ state: 'frozen', ySplit: 1 }];

  sheet.addRow({
    url: 'https://www.amazon.co.uk/dp/B0EXAMPLE1',
    needed_qty: 2,
    product_name: 'Wireless Mouse',
    description: 'Black, USB-C',
    unit_price: 24.99,
    image_url: 'https://example.com/mouse.jpg',
    supplier_id: '',
    origin_order_number: '',
    tracking_url: '',
    tracking_id: '',
    placed_qty: '',
  });

  sheet.addRow({
    url: 'https://www.zara.com/uk/en/example-p12345.html',
    needed_qty: 1,
    product_name: 'Linen Shirt',
    description: 'Size M, Navy',
    unit_price: 39.5,
    image_url: '',
    supplier_id: 1,
    origin_order_number: 'ORD-1001',
    tracking_url: 'https://track.example.com/123',
    tracking_id: 'TRK-1001',
    placed_qty: 1,
  });

  const buffer = await workbook.xlsx.writeBuffer();
  const blob = new Blob([buffer], {
    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  });
  const objectUrl = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = objectUrl;
  link.download = 'proxy-order-lines-demo.xlsx';
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(objectUrl);
}

export async function parseOrderLinesExcelFile(
  file: File,
): Promise<PpParsedOrderLineExcelResult> {
  const ExcelJS = await import('exceljs');
  const workbook = new ExcelJS.Workbook();
  const buffer = await file.arrayBuffer();
  await workbook.xlsx.load(buffer);

  const sheet = workbook.worksheets[0];
  if (!sheet || sheet.rowCount < 1) {
    return {
      rows: [],
      validCount: 0,
      invalidCount: 0,
      missingRequiredHeaders: ['Product URL', 'Quantity'],
    };
  }

  const headerRow = sheet.getRow(1);
  const columnMap = new Map<string, number>();

  headerRow.eachCell({ includeEmpty: false }, (cell, colNumber) => {
    const text = normalizeHeader(readExcelCellText(cell.value));
    if (!text) return;
    for (const def of PP_ORDER_LINE_EXCEL_COLUMNS) {
      if (!columnMap.has(def.key) && def.aliases.includes(text)) {
        columnMap.set(def.key, colNumber);
        break;
      }
    }
  });

  const missingRequiredHeaders = PP_ORDER_LINE_EXCEL_COLUMNS.filter(
    (col) => col.required && !columnMap.has(col.key),
  ).map((col) => col.header);

  if (missingRequiredHeaders.length > 0) {
    return {
      rows: [],
      validCount: 0,
      invalidCount: 0,
      missingRequiredHeaders,
    };
  }

  const rows: PpParsedOrderLineExcelRow[] = [];

  for (let rowIndex = 2; rowIndex <= sheet.rowCount; rowIndex += 1) {
    const row = sheet.getRow(rowIndex);
    const cellText = (key: string): string => {
      const col = columnMap.get(key);
      if (!col) return '';
      const raw = readExcelCellText(row.getCell(col).value);
      return sanitizeExcelCellText(raw) ?? '';
    };

    const rawUrl = cellText('url');
    const rawQty = cellText('needed_qty');
    const rawName = cellText('product_name');
    const rawDesc = cellText('description');
    const rawPrice = cellText('unit_price');
    const rawImage = cellText('image_url');
    const rawSupplierId = cellText('supplier_id');
    const rawOrderNo = cellText('origin_order_number');
    const rawTracking = cellText('tracking_url');
    const rawTrackingId = cellText('tracking_id');
    const rawPlacedQty = cellText('placed_qty');

    const hasAnyValue = [
      rawUrl,
      rawQty,
      rawName,
      rawDesc,
      rawPrice,
      rawImage,
      rawSupplierId,
      rawOrderNo,
      rawTracking,
      rawTrackingId,
      rawPlacedQty,
    ].some((v) => v.length > 0);

    if (!hasAnyValue) continue;

    const errors: string[] = [];
    if (!rawUrl) {
      errors.push('Product URL is required.');
    }

    const parsedQty = parseOptionalNumber(rawQty);
    const neededQty = parsedQty.valid ? parsedQty.value : null;
    if (!parsedQty.valid || neededQty == null || neededQty <= 0 || !Number.isInteger(neededQty)) {
      errors.push('Quantity must be a positive whole number.');
    }

    const parsedPrice = parseOptionalNumber(rawPrice);
    if (!parsedPrice.valid || (parsedPrice.value != null && parsedPrice.value < 0)) {
      errors.push('Unit Price must be a non-negative number.');
    }

    const parsedPlacedQty = parseOptionalNumber(rawPlacedQty);
    if (
      !parsedPlacedQty.valid
      || (parsedPlacedQty.value != null
        && (parsedPlacedQty.value < 0 || !Number.isInteger(parsedPlacedQty.value)))
    ) {
      errors.push('Placed Qty must be a non-negative whole number.');
    }

    const parsedSupplierId = parseOptionalNumber(rawSupplierId);
    const supplierGroupId = parsedSupplierId.valid ? parsedSupplierId.value : null;
    if (
      !parsedSupplierId.valid
      || (supplierGroupId != null && (supplierGroupId <= 0 || !Number.isInteger(supplierGroupId)))
    ) {
      errors.push('Supplier ID must be a positive whole number.');
    }

    const trackingUrls = parseTrackingList(rawTracking);
    const trackingIds = parseTrackingList(rawTrackingId);

    if (rawOrderNo && supplierGroupId == null) {
      errors.push('Supplier ID is required when Order Number is provided.');
    }
    if ((trackingIds.length > 0 || trackingUrls.length > 0) && !rawOrderNo) {
      errors.push('Order Number is required when Tracking ID is provided.');
    }

    let importItem: PpOrderLineExcelImportItem | null = null;
    if (errors.length === 0 && neededQty != null) {
      const formInput: PpStaffOrderLineFormInput = {
        url: rawUrl,
        needed_qty: neededQty,
        product_name: rawName || null,
        description: rawDesc || null,
        unit_price: parsedPrice.value,
        image_url: rawImage || null,
        pp_supplier_group_id: supplierGroupId,
        placement_status: 'requested',
      };
      const batchImport: PpOrderLineExcelBatchImport | null = rawOrderNo
        ? {
            originOrderNumber: rawOrderNo,
            placedQty:
              parsedPlacedQty.value != null && parsedPlacedQty.value > 0
                ? parsedPlacedQty.value
                : neededQty,
            parcels: trackingIds.map((tn, idx) => ({
              trackingNumber: tn,
              trackingUrl: trackingUrls[idx] ?? null,
            })),
          }
        : null;
      importItem = {
        payload: buildPpStaffOrderLineWrite(formInput),
        batchImport,
      };
    }

    rows.push({
      rowNumber: rowIndex,
      url: rawUrl,
      neededQty,
      productName: rawName || null,
      description: rawDesc || null,
      unitPrice: parsedPrice.value,
      imageUrl: rawImage || null,
      supplierGroupId,
      originOrderNumber: rawOrderNo || null,
      trackingUrls,
      trackingIds,
      placedQty: parsedPlacedQty.value,
      errors,
      importItem,
    });
  }

  const validCount = rows.filter((r) => r.errors.length === 0).length;
  const invalidCount = rows.length - validCount;

  return {
    rows,
    validCount,
    invalidCount,
    missingRequiredHeaders: [],
  };
}
