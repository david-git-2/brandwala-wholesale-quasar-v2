import {
  addCenteredWorksheetImage,
  EXCEL_IMAGE_HEIGHT_PX,
  fetchImageForExcel,
  getExcelImageWidthPx,
} from 'src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport';
import {
  formatOutcomeKind,
  formatOutcomeReason,
} from 'src/modules/procurement_stock/constants/shipmentOutcomeLabels';
import type { ShipmentReportOutcomeBreakdownItem } from '../types/shipmentReportDetailTypes';

export interface BuildShipmentOutcomeExcelInput {
  shipmentName: string;
  foreignCurrency?: string | null;
  items: ShipmentReportOutcomeBreakdownItem[];
  worksheetName?: string;
}

const FILL_BLUE_HEADER = 'FFDCE6F1';
const FILL_WHITE = 'FFFFFFFF';
const FILL_MISSING = 'FFFCE8E6';
const FILL_DAMAGED = 'FFFEF3E2';
const FILL_OTHER = 'FFF1F3F4';
const FILL_FOOTER = 'FFE5B8B7';

const FONT_SIZE = 10;
const SPACER_ROW_HEIGHT = 18;
const HEADER_ROW_HEIGHT = 36;
const DATA_ROW_HEIGHT = 100;
const FOOTER_ROW_HEIGHT = 28;
const FIRST_DATA_ROW_NUMBER = 3;
const PICTURE_COLUMN_INDEX = 1; // 0-based -> Column B

const COLUMN_WIDTHS = [
  6, // A: SL
  14, // B: PICTURE
  34, // C: PRODUCT
  18, // D: SKU / CODE
  18, // E: BARCODE
  14, // F: REASON
  18, // G: DISPOSITION
  13, // H: ORDERED QTY
  14, // I: OUTCOME QTY
  16, // J: UNIT PURCHASE
  18, // K: UNIT LANDED (BDT)
  18, // L: TOTAL COST (BDT)
  16, // M: BATCH
  30, // N: NOTES
];

const NUM_FMT_INT = '#,##0';
const NUM_FMT_FOREIGN = '#,##0.00';
const NUM_FMT_BDT = '৳#,##0.00';

const safeWorksheetName = (name: string) =>
  name.replace(/[\\/*?:[\]]/g, '_').trim().slice(0, 31) || 'Outcome Breakdown';

const safeFileName = (name: string) =>
  name.replace(/[^a-zA-Z0-9._-]+/g, '_').replace(/^_+|_+$/g, '') || 'shipment';

function applyCellStyle(cell: any, opts?: { bold?: boolean; fillArgb?: string; numFmt?: string; align?: 'left' | 'center' | 'right' }) {
  cell.font = {
    name: 'Calibri',
    size: FONT_SIZE,
    bold: opts?.bold ?? false,
  };
  cell.alignment = {
    vertical: 'middle',
    horizontal: opts?.align ?? 'left',
    wrapText: true,
  };
  cell.border = {
    top: { style: 'thin', color: { argb: 'FFD0D7DE' } },
    left: { style: 'thin', color: { argb: 'FFD0D7DE' } },
    bottom: { style: 'thin', color: { argb: 'FFD0D7DE' } },
    right: { style: 'thin', color: { argb: 'FFD0D7DE' } },
  };
  if (opts?.fillArgb) {
    cell.fill = {
      type: 'pattern',
      pattern: 'solid',
      fgColor: { argb: opts.fillArgb },
    };
  }
  if (opts?.numFmt) {
    cell.numFmt = opts.numFmt;
  }
}

export async function buildShipmentOutcomeExcelWorkbook(input: BuildShipmentOutcomeExcelInput) {
  const ExcelJS = await import('exceljs');
  const workbook = new ExcelJS.Workbook();
  workbook.creator = 'TradeFlow BD';
  workbook.created = new Date();

  const worksheet = workbook.addWorksheet(
    safeWorksheetName(input.worksheetName || `${input.shipmentName} Outcomes`),
  );

  COLUMN_WIDTHS.forEach((w, idx) => {
    worksheet.getColumn(idx + 1).width = w;
  });

  // Row 1: Title / Spacer
  const titleRow = worksheet.addRow([
    `${input.shipmentName || 'Shipment'} — Receive Outcome Breakdown (Missing, Damaged & Other)`,
  ]);
  titleRow.height = SPACER_ROW_HEIGHT;
  titleRow.getCell(1).font = { name: 'Calibri', size: 11, bold: true };

  // Row 2: Headers
  const ccyLabel = input.foreignCurrency ? ` (${input.foreignCurrency})` : '';
  const headers = [
    'SL',
    'PICTURE',
    'PRODUCT',
    'SKU / CODE',
    'BARCODE',
    'REASON',
    'DISPOSITION',
    'ORDERED QTY',
    'OUTCOME QTY',
    `UNIT PURCHASE${ccyLabel}`,
    'UNIT LANDED (BDT)',
    'TOTAL COST (BDT)',
    'BATCH',
    'NOTES',
  ];

  const headerRow = worksheet.addRow(headers);
  headerRow.height = HEADER_ROW_HEIGHT;
  headerRow.eachCell((cell, colNumber) => {
    const isNum = colNumber >= 8 && colNumber <= 12;
    applyCellStyle(cell, {
      bold: true,
      fillArgb: FILL_BLUE_HEADER,
      align: isNum ? 'right' : colNumber <= 2 ? 'center' : 'left',
    });
  });

  // Fetch images in parallel batches / sequence
  const embeddedImages: Awaited<ReturnType<typeof fetchImageForExcel>>[] = [];
  for (const item of input.items) {
    embeddedImages.push(await fetchImageForExcel(item.image_url));
  }

  for (const [index, item] of input.items.entries()) {
    const r = index + FIRST_DATA_ROW_NUMBER;
    const row = worksheet.addRow([
      index + 1,
      '',
      item.name ?? '',
      item.product_code ?? '',
      item.barcode ?? '',
      formatOutcomeReason(item.reason),
      formatOutcomeKind(item.kind),
      Number(item.ordered_quantity ?? 0),
      Number(item.quantity ?? 0),
      Number(item.purchase_price ?? 0),
      Number(item.landed_cost_bdt ?? 0),
      Number(item.total_cost_bdt ?? 0),
      item.batch_label ?? '',
      item.description ?? '',
    ]);

    row.height = DATA_ROW_HEIGHT;

    const reasonFill =
      item.reason === 'missing'
        ? FILL_MISSING
        : item.reason === 'damaged'
          ? FILL_DAMAGED
          : FILL_OTHER;

    row.eachCell((cell, colNumber) => {
      const isNum = colNumber >= 8 && colNumber <= 12;
      applyCellStyle(cell, {
        fillArgb: colNumber === 6 ? reasonFill : FILL_WHITE,
        bold: colNumber === 6 || colNumber === 9 || colNumber === 12,
        align: isNum ? 'right' : colNumber <= 2 ? 'center' : 'left',
      });
    });

    row.getCell(8).numFmt = NUM_FMT_INT;
    row.getCell(9).numFmt = NUM_FMT_INT;
    row.getCell(10).numFmt = NUM_FMT_FOREIGN;
    row.getCell(11).numFmt = NUM_FMT_BDT;
    row.getCell(12).numFmt = NUM_FMT_BDT;

    const embeddedImage = embeddedImages[index];
    if (embeddedImage) {
      const imageWidthPx = getExcelImageWidthPx(embeddedImage.width, embeddedImage.height);
      const imageId = workbook.addImage({
        buffer: embeddedImage.buffer,
        extension: embeddedImage.extension,
      });

      addCenteredWorksheetImage(worksheet, imageId, {
        col: PICTURE_COLUMN_INDEX,
        row: r - 1,
        columnWidthChars: COLUMN_WIDTHS[PICTURE_COLUMN_INDEX] ?? 14,
        rowHeightPt: DATA_ROW_HEIGHT,
        imageWidthPx,
        imageHeightPx: EXCEL_IMAGE_HEIGHT_PX,
      });
    }
  }

  if (input.items.length > 0) {
    const lastDataRow = input.items.length + FIRST_DATA_ROW_NUMBER - 1;
    const footerRow = worksheet.addRow([]);
    footerRow.height = FOOTER_ROW_HEIGHT;
    footerRow.getCell(3).value = 'TOTAL';
    footerRow.getCell(9).value = { formula: `SUM(I${FIRST_DATA_ROW_NUMBER}:I${lastDataRow})` };
    footerRow.getCell(12).value = { formula: `SUM(L${FIRST_DATA_ROW_NUMBER}:L${lastDataRow})` };

    for (let col = 1; col <= headers.length; col += 1) {
      const cell = footerRow.getCell(col);
      const isNum = col === 9 || col === 12;
      applyCellStyle(cell, {
        bold: true,
        fillArgb: FILL_FOOTER,
        align: isNum ? 'right' : 'left',
        numFmt: col === 9 ? NUM_FMT_INT : col === 12 ? NUM_FMT_BDT : undefined,
      });
    }
  }

  return workbook;
}

export async function downloadShipmentOutcomeExcel(input: BuildShipmentOutcomeExcelInput) {
  const workbook = await buildShipmentOutcomeExcelWorkbook(input);
  const buffer = await workbook.xlsx.writeBuffer();
  const blob = new Blob([buffer], {
    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  });
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = `${safeFileName(input.shipmentName || 'shipment')}_outcome_breakdown.xlsx`;
  anchor.click();
  URL.revokeObjectURL(url);
}
