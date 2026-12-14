import { sanitizeExcelCellText } from 'src/utils/excelCellText';

export interface PreorderCostingItemCsvColumnDef {
  key: string;
  header: string;
  required?: boolean;
  aliases: string[];
}

export const PREORDER_COSTING_ITEM_CSV_COLUMNS: PreorderCostingItemCsvColumnDef[] = [
  {
    key: 'name',
    header: 'Name',
    required: true,
    aliases: ['name', 'item', 'item name', 'product name'],
  },
  {
    key: 'website_url',
    header: 'Website URL',
    required: true,
    aliases: ['website url', 'website_url', 'website', 'web url', 'url', 'link'],
  },
  {
    key: 'image_url',
    header: 'Image URL',
    required: true,
    aliases: ['image url', 'image_url', 'product image url', 'product url', 'image', 'img', 'picture'],
  },
  {
    key: 'quantity',
    header: 'Quantity',
    required: true,
    aliases: ['quantity', 'qty'],
  },
  {
    key: 'price_in_web_gbp',
    header: 'Web Price (GBP)',
    required: true,
    aliases: ['web price (gbp)', 'web price gbp', 'web price', 'price in web gbp', 'price_in_web_gbp', 'price'],
  },
  {
    key: 'delivery_price_gbp',
    header: 'Delivery Charge (GBP)',
    required: true,
    aliases: [
      'delivery charge (gbp)',
      'delivery charge gbp',
      'delivery charge',
      'delivery price (gbp)',
      'delivery price gbp',
      'delivery_price_gbp',
      'delivery',
    ],
  },
  {
    key: 'product_weight',
    header: 'Product Weight (g/ml)',
    aliases: ['product weight (g/ml)', 'product weight', 'product_weight', 'product wt'],
  },
  {
    key: 'package_weight',
    header: 'Package Weight (g/ml)',
    aliases: ['package weight (g/ml)', 'package weight', 'package_weight', 'package wt'],
  },
  {
    key: 'item_type',
    header: 'Type',
    aliases: ['type', 'item type', 'item_type'],
  },
  {
    key: 'size',
    header: 'Size',
    aliases: ['size'],
  },
  {
    key: 'color',
    header: 'Color',
    aliases: ['color', 'colour'],
  },
  {
    key: 'extra_information_1',
    header: 'Extra Information 1',
    aliases: ['extra information 1', 'extra_information_1', 'extra info 1', 'notes 1'],
  },
  {
    key: 'extra_information_2',
    header: 'Extra Information 2',
    aliases: ['extra information 2', 'extra_information_2', 'extra info 2', 'notes 2'],
  },
];

export interface PreorderCostingItemCsvPayload {
  name: string;
  websiteUrl: string;
  imageUrl: string;
  quantity: number;
  priceInWebGbp: number;
  deliveryPriceGbp: number;
  productWeight: number | null;
  packageWeight: number | null;
  itemType: string | null;
  size: string | null;
  color: string | null;
  extraInformation1: string | null;
  extraInformation2: string | null;
}

export interface ParsedPreorderCostingCsvRow {
  rowNumber: number;
  name: string;
  websiteUrl: string;
  imageUrl: string;
  quantity: number | null;
  priceInWebGbp: number | null;
  deliveryPriceGbp: number | null;
  productWeight: number | null;
  packageWeight: number | null;
  itemType: string | null;
  size: string | null;
  color: string | null;
  extraInformation1: string | null;
  extraInformation2: string | null;
  errors: string[];
  payload: PreorderCostingItemCsvPayload | null;
}

export interface ParsedPreorderCostingCsvResult {
  rows: ParsedPreorderCostingCsvRow[];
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

function parseRequiredNumber(raw: string): { value: number | null; valid: boolean } {
  if (!raw) return { value: null, valid: false };
  const cleaned = raw.replace(/,/g, '').trim();
  if (!cleaned) return { value: null, valid: false };
  const num = Number(cleaned);
  if (!Number.isFinite(num)) return { value: null, valid: false };
  return { value: num, valid: true };
}

function parseOptionalNumber(raw: string): { value: number | null; valid: boolean } {
  if (!raw) return { value: null, valid: true };
  const cleaned = raw.replace(/,/g, '').trim();
  if (!cleaned) return { value: null, valid: true };
  const num = Number(cleaned);
  if (!Number.isFinite(num)) return { value: null, valid: false };
  return { value: num, valid: true };
}

function normalizeItemType(raw: string): string | null {
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const lower = trimmed.toLowerCase();
  if (lower === 'watch') return 'Watch';
  if (lower === 'perfume') return 'Perfume';
  if (lower === 'others' || lower === 'other') return 'Others';
  return trimmed;
}

function escapeCsvCell(value: string | number | null | undefined): string {
  const text = value == null ? '' : String(value);
  if (/[",\r\n]/.test(text)) {
    return `"${text.replace(/"/g, '""')}"`;
  }
  return text;
}

/** Parses RFC 4180 CSV text into rows of cell strings. */
export function parseCsvMatrix(rawText: string): string[][] {
  const text = rawText.replace(/^\uFEFF/, '');
  const rows: string[][] = [];
  let row: string[] = [];
  let cell = '';
  let inQuotes = false;

  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];

    if (inQuotes) {
      if (ch === '"') {
        if (text[i + 1] === '"') {
          cell += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else {
        cell += ch;
      }
      continue;
    }

    if (ch === '"') {
      inQuotes = true;
    } else if (ch === ',') {
      row.push(cell);
      cell = '';
    } else if (ch === '\r') {
      if (text[i + 1] === '\n') {
        i += 1;
      }
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else if (ch === '\n') {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else {
      cell += ch;
    }
  }

  if (cell.length > 0 || row.length > 0) {
    row.push(cell);
    rows.push(row);
  }

  return rows;
}

export function downloadDemoPreorderCostingItemsCsv(): void {
  const headers = PREORDER_COSTING_ITEM_CSV_COLUMNS.map((c) => escapeCsvCell(c.header)).join(',');
  const sampleRows = [
    [
      'Casio Classic Watch',
      'https://www.amazon.co.uk/dp/B0EXAMPLE1',
      'https://example.com/watch.jpg',
      5,
      24.99,
      0,
      120,
      80,
      'Watch',
      '40mm',
      'Silver',
      'Gift box included',
      '',
    ],
    [
      'Dior Sauvage EDP 100ml',
      'https://www.boots.com/example-perfume',
      'https://example.com/perfume.jpg',
      3,
      89.5,
      3.95,
      350,
      100,
      'Perfume',
      '100ml',
      '',
      '',
      '',
    ],
  ];

  const csvContent =
    '\uFEFF' +
    [headers, ...sampleRows.map((r) => r.map((v) => escapeCsvCell(v)).join(','))].join('\r\n');

  const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
  const objectUrl = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = objectUrl;
  link.download = 'preorder-costing-items-demo.csv';
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(objectUrl);
}

export function parsePreorderCostingItemsCsvText(
  csvText: string,
): ParsedPreorderCostingCsvResult {
  const requiredHeaders = PREORDER_COSTING_ITEM_CSV_COLUMNS.filter((c) => c.required).map(
    (c) => c.header,
  );

  const matrix = parseCsvMatrix(csvText);
  if (matrix.length === 0) {
    return {
      rows: [],
      validCount: 0,
      invalidCount: 0,
      missingRequiredHeaders: requiredHeaders,
    };
  }

  const headerCells = matrix[0] ?? [];
  const columnMap = new Map<string, number>();

  headerCells.forEach((rawHeader, colIndex) => {
    const text = normalizeHeader(rawHeader);
    if (!text) return;
    for (const def of PREORDER_COSTING_ITEM_CSV_COLUMNS) {
      if (!columnMap.has(def.key) && def.aliases.includes(text)) {
        columnMap.set(def.key, colIndex);
        break;
      }
    }
  });

  const missingRequiredHeaders = PREORDER_COSTING_ITEM_CSV_COLUMNS.filter(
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

  const rows: ParsedPreorderCostingCsvRow[] = [];

  for (let rowIndex = 1; rowIndex < matrix.length; rowIndex += 1) {
    const rawRow = matrix[rowIndex] ?? [];
    const cellText = (key: string): string => {
      const col = columnMap.get(key);
      if (col == null) return '';
      const raw = rawRow[col] ?? '';
      return sanitizeExcelCellText(raw) ?? '';
    };

    const rawName = cellText('name');
    const rawWebsiteUrl = cellText('website_url');
    const rawImageUrl = cellText('image_url');
    const rawQuantity = cellText('quantity');
    const rawWebPrice = cellText('price_in_web_gbp');
    const rawDeliveryPrice = cellText('delivery_price_gbp');
    const rawProductWeight = cellText('product_weight');
    const rawPackageWeight = cellText('package_weight');
    const rawItemType = cellText('item_type');
    const rawSize = cellText('size');
    const rawColor = cellText('color');
    const rawExtra1 = cellText('extra_information_1');
    const rawExtra2 = cellText('extra_information_2');

    const hasAnyValue = [
      rawName,
      rawWebsiteUrl,
      rawImageUrl,
      rawQuantity,
      rawWebPrice,
      rawDeliveryPrice,
      rawProductWeight,
      rawPackageWeight,
      rawItemType,
      rawSize,
      rawColor,
      rawExtra1,
      rawExtra2,
    ].some((v) => v.length > 0);

    if (!hasAnyValue) {
      continue;
    }

    const errors: string[] = [];

    if (!rawName) errors.push('Name is required.');
    if (!rawWebsiteUrl) errors.push('Website URL is required.');
    if (!rawImageUrl) errors.push('Image URL is required.');

    const qtyParsed = parseRequiredNumber(rawQuantity);
    let quantity: number | null = null;
    if (!qtyParsed.valid || qtyParsed.value == null || qtyParsed.value <= 0) {
      errors.push('Quantity must be > 0.');
    } else {
      quantity = Math.trunc(qtyParsed.value);
      if (quantity <= 0) {
        errors.push('Quantity must be >= 1.');
        quantity = null;
      }
    }

    const webPriceParsed = parseRequiredNumber(rawWebPrice);
    let priceInWebGbp: number | null = null;
    if (!webPriceParsed.valid || webPriceParsed.value == null || webPriceParsed.value < 0) {
      errors.push('Web Price (GBP) must be >= 0.');
    } else {
      priceInWebGbp = Math.round(webPriceParsed.value * 100) / 100;
    }

    const deliveryParsed = parseRequiredNumber(rawDeliveryPrice);
    let deliveryPriceGbp: number | null = null;
    if (!deliveryParsed.valid || deliveryParsed.value == null || deliveryParsed.value < 0) {
      errors.push('Delivery Charge (GBP) must be >= 0.');
    } else {
      deliveryPriceGbp = Math.round(deliveryParsed.value * 100) / 100;
    }

    const productWeightParsed = parseOptionalNumber(rawProductWeight);
    let productWeight: number | null = null;
    if (!productWeightParsed.valid) {
      errors.push('Product Weight must be >= 0.');
    } else if (productWeightParsed.value != null) {
      if (productWeightParsed.value < 0) {
        errors.push('Product Weight must be >= 0.');
      } else {
        productWeight = Math.round(productWeightParsed.value);
      }
    }

    const packageWeightParsed = parseOptionalNumber(rawPackageWeight);
    let packageWeight: number | null = null;
    if (!packageWeightParsed.valid) {
      errors.push('Package Weight must be >= 0.');
    } else if (packageWeightParsed.value != null) {
      if (packageWeightParsed.value < 0) {
        errors.push('Package Weight must be >= 0.');
      } else {
        packageWeight = Math.round(packageWeightParsed.value);
      }
    }

    const itemType = normalizeItemType(rawItemType);
    const size = rawSize || null;
    const color = rawColor || null;
    const extraInformation1 = rawExtra1 || null;
    const extraInformation2 = rawExtra2 || null;

    const payload: PreorderCostingItemCsvPayload | null =
      errors.length === 0 &&
      quantity != null &&
      priceInWebGbp != null &&
      deliveryPriceGbp != null
        ? {
            name: rawName,
            websiteUrl: rawWebsiteUrl,
            imageUrl: rawImageUrl,
            quantity,
            priceInWebGbp,
            deliveryPriceGbp,
            productWeight,
            packageWeight,
            itemType,
            size,
            color,
            extraInformation1,
            extraInformation2,
          }
        : null;

    rows.push({
      rowNumber: rowIndex + 1,
      name: rawName,
      websiteUrl: rawWebsiteUrl,
      imageUrl: rawImageUrl,
      quantity,
      priceInWebGbp,
      deliveryPriceGbp,
      productWeight,
      packageWeight,
      itemType,
      size,
      color,
      extraInformation1,
      extraInformation2,
      errors,
      payload,
    });
  }

  const validCount = rows.filter((r) => r.errors.length === 0).length;
  const invalidCount = rows.length - validCount;

  return {
    rows,
    validCount,
    invalidCount,
    missingRequiredHeaders,
  };
}

export async function parsePreorderCostingItemsCsvFile(
  file: File,
): Promise<ParsedPreorderCostingCsvResult> {
  const text = await file.text();
  return parsePreorderCostingItemsCsvText(text);
}
