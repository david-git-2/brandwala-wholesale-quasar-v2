import type {
  WtsNotFoundItem,
  WtsNotOrderedItem,
  WtsNotOrderedReason,
  WtsOrderedLessItem,
  WtsOrderedMoreItem,
} from './fillWtsOrderExcel';

export interface WtsReportWorkbookInput {
  orderNo: string;
  sourceFileName: string;
  matchedRowCount: number;
  matchedItemCount: number;
  orderedMoreItems: WtsOrderedMoreItem[];
  orderedLessItems: WtsOrderedLessItem[];
  notFoundItems: WtsNotFoundItem[];
  notOrderedItems: WtsNotOrderedItem[];
}

export function formatWtsNotOrderedReason(reason: WtsNotOrderedReason): string {
  switch (reason) {
    case 'zero_or_unconfirmed_qty':
      return 'Confirmed qty is 0 / unset';
    case 'out_of_stock':
      return 'Out of stock (Available = 0)';
    case 'invalid_pack':
      return 'Invalid or missing Pack';
    case 'missing_identifier':
      return 'Missing SKU & Barcode';
  }
}

function addTableSheet(
  workbook: { addWorksheet: (name: string) => unknown },
  sheetName: string,
  columns: Array<{ header: string; width: number }>,
  rows: Array<Array<string | number>>,
) {
  const ws = workbook.addWorksheet(sheetName) as {
    columns: Array<{ header: string; width: number }>;
    getRow: (idx: number) => {
      font: Record<string, unknown>;
      fill: Record<string, unknown>;
    };
    addRow: (values: Array<string | number>) => void;
  };
  ws.columns = columns;
  const headerRow = ws.getRow(1);
  headerRow.font = { bold: true };
  headerRow.fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FFF3F4F6' },
  };
  for (const row of rows) {
    ws.addRow(row);
  }
}

export async function buildWtsReportExcelWorkbook(
  input: WtsReportWorkbookInput,
): Promise<ArrayBuffer> {
  const ExcelJS = await import('exceljs');
  const workbook = new ExcelJS.Workbook();

  addTableSheet(
    workbook,
    'Summary',
    [
      { header: 'Metric', width: 34 },
      { header: 'Value', width: 32 },
    ],
    [
      ['Order No', input.orderNo],
      ['Uploaded WTS File', input.sourceFileName],
      ['Excel Rows Updated', input.matchedRowCount],
      ['Order Items Added', input.matchedItemCount],
      ['Ordered More (Pack Rounding)', input.orderedMoreItems.length],
      ['Ordered Less (Available Cap)', input.orderedLessItems.length],
      ['Confirmed — Not Found in Sheet', input.notFoundItems.length],
      ['Not Ordered (0/Unset/Out of Stock)', input.notOrderedItems.length],
    ],
  );

  addTableSheet(
    workbook,
    'Ordered More',
    [
      { header: 'Item Name', width: 38 },
      { header: 'WTS Product Description', width: 38 },
      { header: 'ProdCode', width: 18 },
      { header: 'Barcode', width: 18 },
      { header: 'Confirmed Qty (Units)', width: 20 },
      { header: 'Pack', width: 10 },
      { header: 'Desired Packs', width: 15 },
      { header: 'Qty Req (Packs)', width: 16 },
      { header: 'Final Qty (Units)', width: 18 },
      { header: 'Extra Qty Added (Units)', width: 22 },
    ],
    input.orderedMoreItems.map((item) => [
      item.name,
      item.sheetDescription,
      item.prodCode,
      item.barcode,
      item.confirmedUnits,
      item.pack,
      item.desiredPacks,
      item.actualPacks,
      item.finalUnits,
      item.extraUnits,
    ]),
  );

  addTableSheet(
    workbook,
    'Ordered Less',
    [
      { header: 'Item Name', width: 38 },
      { header: 'WTS Product Description', width: 38 },
      { header: 'ProdCode', width: 18 },
      { header: 'Barcode', width: 18 },
      { header: 'Confirmed Qty (Units)', width: 20 },
      { header: 'Pack', width: 10 },
      { header: 'Available (Packs)', width: 18 },
      { header: 'Desired Packs', width: 15 },
      { header: 'Qty Req (Packs)', width: 16 },
      { header: 'Final Qty (Units)', width: 18 },
      { header: 'Short Qty (Units)', width: 18 },
      { header: 'Short Packs', width: 14 },
    ],
    input.orderedLessItems.map((item) => [
      item.name,
      item.sheetDescription,
      item.prodCode,
      item.barcode,
      item.confirmedUnits,
      item.pack,
      item.availablePacks,
      item.desiredPacks,
      item.actualPacks,
      item.finalUnits,
      item.shortUnits,
      item.shortPacks,
    ]),
  );

  addTableSheet(
    workbook,
    'Not Found',
    [
      { header: 'Item Name', width: 38 },
      { header: 'SKU / ProdCode', width: 20 },
      { header: 'Barcode', width: 18 },
      { header: 'Confirmed Qty (Units)', width: 20 },
    ],
    input.notFoundItems.map((item) => [
      item.name,
      item.sku ?? '',
      item.barcode ?? '',
      item.confirmed_quantity,
    ]),
  );

  addTableSheet(
    workbook,
    'Not Ordered',
    [
      { header: 'Item Name', width: 38 },
      { header: 'SKU / ProdCode', width: 20 },
      { header: 'Barcode', width: 18 },
      { header: 'Confirmed Qty (Units)', width: 20 },
      { header: 'Available (Packs)', width: 18 },
      { header: 'Reason', width: 28 },
    ],
    input.notOrderedItems.map((item) => [
      item.name,
      item.sku ?? '',
      item.barcode ?? '',
      item.confirmed_quantity ?? 0,
      item.available_packs ?? '',
      formatWtsNotOrderedReason(item.reason),
    ]),
  );

  return (await workbook.xlsx.writeBuffer()) as ArrayBuffer;
}
