export interface WtsFillOrderItem {
  id: number;
  name: string;
  sku: string | null;
  barcode: string | null;
  confirmed_quantity: number | null;
  is_wts: boolean;
}

export type WtsNotOrderedReason =
  | 'zero_or_unconfirmed_qty'
  | 'missing_identifier'
  | 'out_of_stock'
  | 'invalid_pack';

export interface WtsNotFoundItem {
  id: number;
  name: string;
  sku: string | null;
  barcode: string | null;
  confirmed_quantity: number;
}

export interface WtsNotOrderedItem {
  id: number;
  name: string;
  sku: string | null;
  barcode: string | null;
  confirmed_quantity: number | null;
  available_packs: number | null;
  reason: WtsNotOrderedReason;
}

export interface WtsOrderedMoreItem {
  prodCode: string;
  barcode: string;
  name: string;
  sheetDescription: string;
  confirmedUnits: number;
  pack: number;
  desiredPacks: number;
  actualPacks: number;
  finalUnits: number;
  extraUnits: number;
}

export interface WtsOrderedLessItem {
  prodCode: string;
  barcode: string;
  name: string;
  sheetDescription: string;
  confirmedUnits: number;
  pack: number;
  availablePacks: number;
  desiredPacks: number;
  actualPacks: number;
  finalUnits: number;
  shortUnits: number;
  shortPacks: number;
}

export interface WtsExcelFillResult {
  buffer: ArrayBuffer | string;
  mimeType: string;
  extension: 'xlsx' | 'csv';
  matchedRowCount: number;
  matchedItemCount: number;
  notFoundItems: WtsNotFoundItem[];
  notOrderedItems: WtsNotOrderedItem[];
  orderedMoreItems: WtsOrderedMoreItem[];
  orderedLessItems: WtsOrderedLessItem[];
}

interface SheetRowData {
  rowIndex: number;
  prodCode: string;
  barcode: string;
  outerBarcode: string;
  description: string;
  pack: number | null;
  available: number | null;
}

interface HeaderColumns {
  headerRowIndex: number;
  prodCodeCol: number;
  barcodeCol: number;
  outerBarcodeCol: number;
  descriptionCol: number;
  qtyReqCol: number;
  packCol: number;
  availableCol: number;
}

function unwrapExcelCellValue(val: unknown): string {
  if (val == null) return '';
  if (typeof val === 'string' || typeof val === 'number' || typeof val === 'boolean') {
    return String(val);
  }
  if (typeof val === 'object') {
    const obj = val as Record<string, unknown>;
    if ('text' in obj && obj.text != null) return unwrapExcelCellValue(obj.text);
    if ('result' in obj && obj.result != null) return unwrapExcelCellValue(obj.result);
    if ('richText' in obj && Array.isArray(obj.richText)) {
      return obj.richText
        .map((part) =>
          part && typeof part === 'object' && 'text' in part ? unwrapExcelCellValue(part.text) : '',
        )
        .join('');
    }
  }
  return '';
}

function parseOptionalNumber(val: unknown): number | null {
  const raw = unwrapExcelCellValue(val).trim().replace(/,/g, '');
  if (!raw) return null;
  const num = Number(raw);
  return Number.isFinite(num) ? num : null;
}

function normalizeBarcode(val: unknown): string {
  const cleaned = unwrapExcelCellValue(val).trim().replace(/^'+/, '');
  if (!cleaned || cleaned === '-' || cleaned.toLowerCase() === 'none') {
    return '';
  }
  return cleaned;
}

function normalizeProdCode(val: unknown): string {
  return unwrapExcelCellValue(val).trim().replace(/^'+/, '').toUpperCase();
}

function normalizeHeader(val: unknown): string {
  return unwrapExcelCellValue(val).trim().toLowerCase().replace(/\s+/g, ' ');
}

function matchHeaders(cells: string[]): Omit<HeaderColumns, 'headerRowIndex'> | null {
  let prodCodeCol = -1;
  let barcodeCol = -1;
  let outerBarcodeCol = -1;
  let descriptionCol = -1;
  let qtyReqCol = -1;
  let packCol = -1;
  let availableCol = -1;

  cells.forEach((raw, idx) => {
    const h = normalizeHeader(raw);
    if (h === 'prodcode' || h === 'prod code') prodCodeCol = idx;
    else if (h === 'barcode') barcodeCol = idx;
    else if (h === 'outer barcode') outerBarcodeCol = idx;
    else if (h === 'product description' || h === 'description') descriptionCol = idx;
    else if (h === 'qty req') qtyReqCol = idx;
    else if (h === 'pack') packCol = idx;
    else if (h === 'available') availableCol = idx;
  });

  if (qtyReqCol === -1 || (prodCodeCol === -1 && barcodeCol === -1)) {
    return null;
  }

  return {
    prodCodeCol,
    barcodeCol,
    outerBarcodeCol,
    descriptionCol,
    qtyReqCol,
    packCol,
    availableCol,
  };
}

function assertRequiredColumns(headerCols: HeaderColumns | null): asserts headerCols is HeaderColumns {
  if (!headerCols) {
    throw new Error('Could not find ProdCode/Barcode and Qty Req columns in the uploaded WTS file.');
  }
  if (headerCols.packCol < 0 || headerCols.availableCol < 0) {
    throw new Error('Could not find Pack and Available columns in the uploaded WTS file.');
  }
}

function processOrderItemsAgainstSheet(
  items: WtsFillOrderItem[],
  sheetRows: SheetRowData[],
): {
  qtyByRowIndex: Map<number, number>;
  matchedItemCount: number;
  notFoundItems: WtsNotFoundItem[];
  notOrderedItems: WtsNotOrderedItem[];
  orderedMoreItems: WtsOrderedMoreItem[];
  orderedLessItems: WtsOrderedLessItem[];
} {
  const rowByIndex = new Map<number, SheetRowData>();
  const barcodeMap = new Map<string, number>();
  const outerBarcodeMap = new Map<string, number>();
  const prodCodeMap = new Map<string, number>();

  for (const row of sheetRows) {
    rowByIndex.set(row.rowIndex, row);
    if (row.barcode && !barcodeMap.has(row.barcode)) {
      barcodeMap.set(row.barcode, row.rowIndex);
    }
    if (row.outerBarcode && !outerBarcodeMap.has(row.outerBarcode)) {
      outerBarcodeMap.set(row.outerBarcode, row.rowIndex);
    }
    if (row.prodCode && !prodCodeMap.has(row.prodCode)) {
      prodCodeMap.set(row.prodCode, row.rowIndex);
    }
  }

  const notFoundItems: WtsNotFoundItem[] = [];
  const notOrderedItems: WtsNotOrderedItem[] = [];
  const groupedByRow = new Map<number, { items: WtsFillOrderItem[]; totalConfirmedQty: number }>();

  for (const item of items) {
    if (!item.is_wts) continue;

    const confirmedQty = item.confirmed_quantity;
    if (confirmedQty == null || !Number.isFinite(confirmedQty) || confirmedQty <= 0) {
      notOrderedItems.push({
        id: item.id,
        name: item.name,
        sku: item.sku,
        barcode: item.barcode,
        confirmed_quantity: item.confirmed_quantity,
        available_packs: null,
        reason: 'zero_or_unconfirmed_qty',
      });
      continue;
    }

    const barcode = normalizeBarcode(item.barcode);
    const prodCode = normalizeProdCode(item.sku);

    if (!barcode && !prodCode) {
      notOrderedItems.push({
        id: item.id,
        name: item.name,
        sku: item.sku,
        barcode: item.barcode,
        confirmed_quantity: confirmedQty,
        available_packs: null,
        reason: 'missing_identifier',
      });
      continue;
    }

    // Match by Barcode first (primary Barcode, then Outer Barcode), fallback to ProdCode (SKU)
    let matchedRowIndex: number | undefined;
    if (barcode) {
      matchedRowIndex = barcodeMap.get(barcode) ?? outerBarcodeMap.get(barcode);
    }
    if (matchedRowIndex === undefined && prodCode) {
      matchedRowIndex = prodCodeMap.get(prodCode);
    }

    if (matchedRowIndex === undefined) {
      notFoundItems.push({
        id: item.id,
        name: item.name,
        sku: item.sku,
        barcode: item.barcode,
        confirmed_quantity: confirmedQty,
      });
      continue;
    }

    const existing = groupedByRow.get(matchedRowIndex);
    if (existing) {
      existing.items.push(item);
      existing.totalConfirmedQty += confirmedQty;
    } else {
      groupedByRow.set(matchedRowIndex, { items: [item], totalConfirmedQty: confirmedQty });
    }
  }

  const qtyByRowIndex = new Map<number, number>();
  const orderedMoreItems: WtsOrderedMoreItem[] = [];
  const orderedLessItems: WtsOrderedLessItem[] = [];
  let matchedItemCount = 0;

  for (const [rowIndex, group] of groupedByRow.entries()) {
    const row = rowByIndex.get(rowIndex);
    if (!row) continue;

    if (row.pack == null || !Number.isFinite(row.pack) || row.pack <= 0) {
      for (const item of group.items) {
        notOrderedItems.push({
          id: item.id,
          name: item.name,
          sku: item.sku,
          barcode: item.barcode,
          confirmed_quantity: item.confirmed_quantity,
          available_packs: row.available,
          reason: 'invalid_pack',
        });
      }
      continue;
    }

    const pack = row.pack;
    const availablePacks = Math.max(0, Math.floor(row.available ?? 0));
    const desiredPacks = Math.ceil(group.totalConfirmedQty / pack);
    const actualPacks = Math.min(desiredPacks, availablePacks);

    if (actualPacks <= 0) {
      for (const item of group.items) {
        notOrderedItems.push({
          id: item.id,
          name: item.name,
          sku: item.sku,
          barcode: item.barcode,
          confirmed_quantity: item.confirmed_quantity,
          available_packs: availablePacks,
          reason: 'out_of_stock',
        });
      }
      continue;
    }

    qtyByRowIndex.set(rowIndex, actualPacks);
    matchedItemCount += group.items.length;

    const finalUnits = actualPacks * pack;
    const displayName = group.items.map((i) => i.name).join('; ');
    const displayProdCode = row.prodCode || group.items[0]?.sku || '';
    const displayBarcode = row.barcode || group.items[0]?.barcode || '';

    if (finalUnits > group.totalConfirmedQty) {
      orderedMoreItems.push({
        prodCode: displayProdCode,
        barcode: displayBarcode,
        name: displayName,
        sheetDescription: row.description,
        confirmedUnits: group.totalConfirmedQty,
        pack,
        desiredPacks,
        actualPacks,
        finalUnits,
        extraUnits: finalUnits - group.totalConfirmedQty,
      });
    } else if (finalUnits < group.totalConfirmedQty) {
      orderedLessItems.push({
        prodCode: displayProdCode,
        barcode: displayBarcode,
        name: displayName,
        sheetDescription: row.description,
        confirmedUnits: group.totalConfirmedQty,
        pack,
        availablePacks,
        desiredPacks,
        actualPacks,
        finalUnits,
        shortUnits: group.totalConfirmedQty - finalUnits,
        shortPacks: desiredPacks - actualPacks,
      });
    }
  }

  return {
    qtyByRowIndex,
    matchedItemCount,
    notFoundItems,
    notOrderedItems,
    orderedMoreItems,
    orderedLessItems,
  };
}

function parseCsvRows(text: string): { rows: string[][]; lineEnding: string } {
  const lineEnding = text.includes('\r\n') ? '\r\n' : '\n';
  const rows: string[][] = [];
  let currentRow: string[] = [];
  let currentField = '';
  let inQuotes = false;

  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === '"') {
        if (text[i + 1] === '"') {
          currentField += '"';
          i += 1;
        } else {
          inQuotes = false;
        }
      } else {
        currentField += ch;
      }
      continue;
    }

    if (ch === '"') {
      inQuotes = true;
    } else if (ch === ',') {
      currentRow.push(currentField);
      currentField = '';
    } else if (ch === '\r' && text[i + 1] === '\n') {
      currentRow.push(currentField);
      rows.push(currentRow);
      currentRow = [];
      currentField = '';
      i += 1;
    } else if (ch === '\n' || ch === '\r') {
      currentRow.push(currentField);
      rows.push(currentRow);
      currentRow = [];
      currentField = '';
    } else {
      currentField += ch;
    }
  }

  if (currentField.length > 0 || currentRow.length > 0) {
    currentRow.push(currentField);
    rows.push(currentRow);
  }

  return { rows, lineEnding };
}

function serializeCsvRows(rows: string[][], lineEnding: string): string {
  return rows
    .map((row) =>
      row
        .map((field) => {
          if (field.includes(',') || field.includes('"') || field.includes('\n') || field.includes('\r')) {
            return `"${field.replace(/"/g, '""')}"`;
          }
          return field;
        })
        .join(','),
    )
    .join(lineEnding);
}

function fillCsvContent(csvText: string, items: WtsFillOrderItem[]): WtsExcelFillResult {
  const { rows, lineEnding } = parseCsvRows(csvText);
  let headerCols: HeaderColumns | null = null;

  const scanLimit = Math.min(rows.length, 10);
  for (let r = 0; r < scanLimit; r += 1) {
    const matched = matchHeaders(rows[r] ?? []);
    if (matched) {
      headerCols = { headerRowIndex: r, ...matched };
      break;
    }
  }

  assertRequiredColumns(headerCols);

  const sheetRows: SheetRowData[] = [];
  for (let r = headerCols.headerRowIndex + 1; r < rows.length; r += 1) {
    const row = rows[r] ?? [];
    sheetRows.push({
      rowIndex: r,
      prodCode: headerCols.prodCodeCol >= 0 ? normalizeProdCode(row[headerCols.prodCodeCol]) : '',
      barcode: headerCols.barcodeCol >= 0 ? normalizeBarcode(row[headerCols.barcodeCol]) : '',
      outerBarcode:
        headerCols.outerBarcodeCol >= 0 ? normalizeBarcode(row[headerCols.outerBarcodeCol]) : '',
      description:
        headerCols.descriptionCol >= 0
          ? unwrapExcelCellValue(row[headerCols.descriptionCol]).trim()
          : '',
      pack: parseOptionalNumber(row[headerCols.packCol]),
      available: parseOptionalNumber(row[headerCols.availableCol]),
    });
  }

  const processed = processOrderItemsAgainstSheet(items, sheetRows);

  for (const [rowIndex, qty] of processed.qtyByRowIndex.entries()) {
    const row = rows[rowIndex];
    if (!row) continue;
    while (row.length <= headerCols.qtyReqCol) {
      row.push('');
    }
    row[headerCols.qtyReqCol] = String(qty);
  }

  return {
    buffer: serializeCsvRows(rows, lineEnding),
    mimeType: 'text/csv;charset=utf-8;',
    extension: 'csv',
    matchedRowCount: processed.qtyByRowIndex.size,
    matchedItemCount: processed.matchedItemCount,
    notFoundItems: processed.notFoundItems,
    notOrderedItems: processed.notOrderedItems,
    orderedMoreItems: processed.orderedMoreItems,
    orderedLessItems: processed.orderedLessItems,
  };
}

async function fillXlsxBuffer(
  arrayBuffer: ArrayBuffer,
  items: WtsFillOrderItem[],
): Promise<WtsExcelFillResult> {
  const ExcelJS = await import('exceljs');
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(arrayBuffer);

  let targetSheet: ReturnType<typeof workbook.getWorksheet> = undefined;
  let headerCols: HeaderColumns | null = null;

  for (const sheet of workbook.worksheets) {
    const scanLimit = Math.min(sheet.rowCount, 10);
    for (let r = 1; r <= scanLimit; r += 1) {
      const row = sheet.getRow(r);
      const cellTexts: string[] = [];
      const colCount = Math.max(row.cellCount, 20);
      for (let c = 1; c <= colCount; c += 1) {
        cellTexts[c] = unwrapExcelCellValue(row.getCell(c).value);
      }
      const matched = matchHeaders(cellTexts);
      if (matched) {
        targetSheet = sheet;
        headerCols = { headerRowIndex: r, ...matched };
        break;
      }
    }
    if (targetSheet && headerCols) break;
  }

  if (!targetSheet) {
    throw new Error('Could not find ProdCode/Barcode and Qty Req columns in the uploaded Excel file.');
  }
  assertRequiredColumns(headerCols);

  const sheetRows: SheetRowData[] = [];
  for (let r = headerCols.headerRowIndex + 1; r <= targetSheet.rowCount; r += 1) {
    const row = targetSheet.getRow(r);
    sheetRows.push({
      rowIndex: r,
      prodCode:
        headerCols.prodCodeCol >= 1
          ? normalizeProdCode(row.getCell(headerCols.prodCodeCol).value)
          : '',
      barcode:
        headerCols.barcodeCol >= 1
          ? normalizeBarcode(row.getCell(headerCols.barcodeCol).value)
          : '',
      outerBarcode:
        headerCols.outerBarcodeCol >= 1
          ? normalizeBarcode(row.getCell(headerCols.outerBarcodeCol).value)
          : '',
      description:
        headerCols.descriptionCol >= 1
          ? unwrapExcelCellValue(row.getCell(headerCols.descriptionCol).value).trim()
          : '',
      pack: parseOptionalNumber(row.getCell(headerCols.packCol).value),
      available: parseOptionalNumber(row.getCell(headerCols.availableCol).value),
    });
  }

  const processed = processOrderItemsAgainstSheet(items, sheetRows);

  for (const [rowIndex, qty] of processed.qtyByRowIndex.entries()) {
    const cell = targetSheet.getRow(rowIndex).getCell(headerCols.qtyReqCol);
    cell.value = qty;
  }

  const outBuffer = (await workbook.xlsx.writeBuffer()) as ArrayBuffer;

  return {
    buffer: outBuffer,
    mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    extension: 'xlsx',
    matchedRowCount: processed.qtyByRowIndex.size,
    matchedItemCount: processed.matchedItemCount,
    notFoundItems: processed.notFoundItems,
    notOrderedItems: processed.notOrderedItems,
    orderedMoreItems: processed.orderedMoreItems,
    orderedLessItems: processed.orderedLessItems,
  };
}

export async function fillWtsOrderExcel(
  file: { name: string; arrayBuffer: () => Promise<ArrayBuffer>; text: () => Promise<string> },
  items: WtsFillOrderItem[],
): Promise<WtsExcelFillResult> {
  const lowerName = file.name.trim().toLowerCase();

  if (lowerName.endsWith('.csv')) {
    const text = await file.text();
    return fillCsvContent(text, items);
  }

  if (lowerName.endsWith('.xlsx')) {
    const buffer = await file.arrayBuffer();
    return fillXlsxBuffer(buffer, items);
  }

  throw new Error('Unsupported file format. Please upload an .xlsx or .csv WTS order file.');
}
