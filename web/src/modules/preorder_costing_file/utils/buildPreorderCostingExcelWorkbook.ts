import type { AdminReviewRow } from 'src/modules/preorder_costing_file/composables/useCostingFileDetailRows';
import {
  addCenteredWorksheetImage,
  EXCEL_IMAGE_HEIGHT_PX,
  fetchImageForExcel,
  getExcelImageWidthPx,
} from 'src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport';

export type BuildPreorderCostingExcelInput = {
  sheetName?: string;
  rows: AdminReviewRow[];
  conversionRate?: number | null;
  adminProfitRate?: number | null;
  includeImages?: boolean;
};

const FILL_WHITE = 'FFFFFFFF';
const FILL_PURPLE = 'FFE5DFEC';
const FILL_GREEN = 'FFC4E5AF';
const FILL_ORANGE = 'FFFFCC99';
const FONT_COURIER_GREEN = 'FF008080';
const FILL_FOOTER_TOTAL_WEIGHT = 'FF748C42';
const FILL_FOOTER_TOTAL_GOODS_COST = 'FFE5B8B7';
const FILL_FOOTER_TOTAL_COST_BDT = 'FF92CDDC';
const FILL_FOOTER_TOTAL_SELL = 'FF92D050';

const FONT_SIZE = 10;
const COURIER_COLUMN_FONT_SIZE = 12;
const SPACER_ROW_HEIGHT = 28.5;
const HEADER_ROW_HEIGHT = 86.25;
const DATA_ROW_HEIGHT = 100;
const DATA_ROW_HEIGHT_NO_IMAGES = 30;
const FOOTER_ROW_HEIGHT = 30;
const FIRST_DATA_ROW_NUMBER = 3;
const PICTURE_COLUMN_INDEX = 1;
const FONT_FAMILY = 'Arial';

const NUM_FMT_INT = '0';
const NUM_FMT_GBP = '0.00';
const NUM_FMT_BDT = '0';
const NUM_FMT_PERCENT = '0.00';

const HEADERS = [
  'SL',
  'PICTURE',
  'Item',
  'Type',
  'Size',
  'Color',
  'Qty',
  'Product wt',
  'Package wt',
  'Total wt',
  'Web price (GBP)',
  'Web price line total (GBP)',
  'Delivery price (GBP)',
  'Auxiliary price (GBP)',
  'Purchase price (GBP)',
  'Purchase price line total (GBP)',
  'Cargo per KG (GBP)',
  'Cost (GBP) per unit',
  'Total cost (GBP)',
  'Cost (BDT) per unit',
  'Total cost (BDT)',
  'Offer price (BDT) per unit',
  'Total offer (BDT)',
  'Profit rate (%)',
  'Profit amount (BDT) per unit',
  'Total profit (BDT)',
  'Avg profit rate (%)',
  'Web URL',
] as const;

const COLUMN_LETTERS = [
  'A',
  'B',
  'C',
  'D',
  'E',
  'F',
  'G',
  'H',
  'I',
  'J',
  'K',
  'L',
  'M',
  'N',
  'O',
  'P',
  'Q',
  'R',
  'S',
  'T',
  'U',
  'V',
  'W',
  'X',
  'Y',
  'Z',
  'AA',
  'AB',
] as const;

const COLUMN_WIDTHS = [
  4.5, 13.2, 20, 11, 9, 9, 7.5, 8.5, 8.5, 8.5, 10, 11.5, 10, 10, 10.5, 11.5, 10.5, 10.5, 10.5,
  10.5, 10.5, 10.5, 10.5, 9.5, 11, 10.5, 9.5, 22,
];

const COLORED_COLUMNS: Record<string, string> = {
  I: FILL_PURPLE,
  K: FILL_GREEN,
  O: FILL_GREEN,
  T: FILL_ORANGE,
  V: FILL_GREEN,
};

const THIN_BORDER = { style: 'thin' as const };
const CELL_BORDER = {
  top: THIN_BORDER,
  left: THIN_BORDER,
  bottom: THIN_BORDER,
  right: THIN_BORDER,
};

type ExcelCell = {
  fill?: { type: 'pattern'; pattern: 'solid'; fgColor: { argb: string } };
  font?: { bold?: boolean; color?: { argb: string }; size?: number; name?: string };
  alignment?: { vertical: 'middle'; horizontal: 'center'; wrapText?: boolean };
  border?: {
    top?: { style: 'thin' };
    left?: { style: 'thin' };
    bottom?: { style: 'thin' };
    right?: { style: 'thin' };
  };
  numFmt?: string;
  value?: string | number | null | { formula: string };
};

const solidFill = (argb: string) => ({
  type: 'pattern' as const,
  pattern: 'solid' as const,
  fgColor: { argb },
});

const applyCellStyle = (
  cell: ExcelCell,
  opts: {
    fillArgb?: string | undefined;
    bold?: boolean | undefined;
    numFmt?: string | undefined;
    fontColorArgb?: string | undefined;
    fontSize?: number | undefined;
  } = {},
) => {
  if (opts.fillArgb) {
    cell.fill = solidFill(opts.fillArgb);
  }
  cell.alignment = {
    vertical: 'middle',
    horizontal: 'center',
    wrapText: true,
  };
  cell.font = {
    name: FONT_FAMILY,
    size: opts.fontSize ?? FONT_SIZE,
    ...(opts.bold ? { bold: true } : {}),
    ...(opts.fontColorArgb ? { color: { argb: opts.fontColorArgb } } : {}),
  };
  if (opts.numFmt) {
    cell.numFmt = opts.numFmt;
  }
  cell.border = CELL_BORDER;
};

const applyColoredColumnStyle = (
  row: { getCell: (col: string) => ExcelCell },
  cols: string[],
  bold = false,
) => {
  for (const col of cols) {
    const fillArgb = COLORED_COLUMNS[col];
    if (!fillArgb) continue;

    applyCellStyle(row.getCell(col), { fillArgb, bold });
  }
};

const applyRowGridBorders = (row: { getCell: (col: string) => ExcelCell }) => {
  for (const col of COLUMN_LETTERS) {
    row.getCell(col).border = CELL_BORDER;
  }
};

const applyFooterRowStyle = (row: { getCell: (col: string) => ExcelCell }) => {
  for (const col of COLUMN_LETTERS) {
    applyCellStyle(row.getCell(col), { fillArgb: FILL_WHITE });
  }

  applyColoredColumnStyle(row, Object.keys(COLORED_COLUMNS), false);
  applyCellStyle(row.getCell('C'), { bold: true });
  applyCellStyle(row.getCell('G'), { fillArgb: FILL_WHITE, bold: true, numFmt: NUM_FMT_INT });
  applyCellStyle(row.getCell('J'), {
    fillArgb: FILL_FOOTER_TOTAL_WEIGHT,
    bold: true,
    numFmt: NUM_FMT_INT,
  });
  applyCellStyle(row.getCell('L'), {
    fillArgb: FILL_FOOTER_TOTAL_GOODS_COST,
    bold: true,
    numFmt: NUM_FMT_GBP,
  });
  applyCellStyle(row.getCell('P'), {
    fillArgb: FILL_FOOTER_TOTAL_GOODS_COST,
    bold: true,
    numFmt: NUM_FMT_GBP,
  });
  applyCellStyle(row.getCell('S'), {
    fillArgb: FILL_FOOTER_TOTAL_GOODS_COST,
    bold: true,
    numFmt: NUM_FMT_GBP,
  });
  applyCellStyle(row.getCell('U'), {
    fillArgb: FILL_FOOTER_TOTAL_COST_BDT,
    bold: true,
    numFmt: NUM_FMT_BDT,
  });
  applyCellStyle(row.getCell('W'), {
    fillArgb: FILL_FOOTER_TOTAL_SELL,
    bold: true,
    numFmt: NUM_FMT_BDT,
  });
  applyCellStyle(row.getCell('Z'), { fillArgb: FILL_WHITE, bold: true, numFmt: NUM_FMT_BDT });
  applyCellStyle(row.getCell('AA'), { fillArgb: FILL_WHITE, bold: true, numFmt: NUM_FMT_PERCENT });
};

const toNum = (value: number | null | undefined) =>
  value === null || value === undefined || Number.isNaN(Number(value)) ? 0 : Number(value);

async function mapWithConcurrency<T, R>(
  items: T[],
  limit: number,
  mapper: (item: T, index: number) => Promise<R>,
): Promise<R[]> {
  const results = new Array<R>(items.length);
  let nextIndex = 0;

  const worker = async () => {
    while (nextIndex < items.length) {
      const current = nextIndex++;
      const item = items[current];
      if (item !== undefined) {
        results[current] = await mapper(item, current);
      }
    }
  };

  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, () => worker()));
  return results;
}

/** Builds an Excel workbook for preorder costing admin items matching the standard SL + Picture design. */
export async function buildPreorderCostingExcelWorkbook(input: BuildPreorderCostingExcelInput) {
  const ExcelJS = await import('exceljs');
  const workbook = new ExcelJS.Workbook();
  const worksheet = workbook.addWorksheet(input.sheetName || 'Costing Items');

  const items = input.rows;
  const conversionRate = toNum(input.conversionRate);
  const adminProfitRate = toNum(input.adminProfitRate);
  const includeImages = input.includeImages !== false;
  const dataRowHeight = includeImages ? DATA_ROW_HEIGHT : DATA_ROW_HEIGHT_NO_IMAGES;
  const coloredCols = Object.keys(COLORED_COLUMNS);

  COLUMN_WIDTHS.forEach((width, index) => {
    worksheet.getColumn(index + 1).width = width;
  });

  const spacerRow = worksheet.addRow([]);
  spacerRow.height = SPACER_ROW_HEIGHT;
  applyRowGridBorders(spacerRow);

  const headerRow = worksheet.addRow([...HEADERS]);
  headerRow.height = HEADER_ROW_HEIGHT;
  headerRow.eachCell((cell: ExcelCell) => {
    applyCellStyle(cell, { bold: true, fillArgb: FILL_WHITE });
  });
  applyColoredColumnStyle(headerRow, coloredCols, true);

  const embeddedImages = includeImages
    ? await mapWithConcurrency(items, 3, (item) => fetchImageForExcel(item.imageUrl))
    : items.map(() => null);

  for (const [index, item] of items.entries()) {
    const r = index + FIRST_DATA_ROW_NUMBER;
    const row = worksheet.addRow([
      item.sl,
      '',
      item.name,
      item.itemType,
      item.size,
      item.color,
      item.quantity,
      toNum(item.productWeightValue),
      toNum(item.packageWeightValue),
      null,
      item.priceInWebGbpValue == null ? null : Number(item.priceInWebGbpValue),
      null,
      item.deliveryPriceGbpValue == null ? null : Number(item.deliveryPriceGbpValue),
      null,
      null,
      null,
      toNum(item.cargoRateValue),
      null,
      null,
      null,
      null,
      item.offerPriceOverrideBdt == null ? null : item.offerPriceBdtValue,
      null,
      null,
      null,
      null,
      null,
      item.websiteUrl ?? '',
    ]);

    row.getCell('J').value = { formula: `H${r}+I${r}` };
    row.getCell('L').value = { formula: `IF(ISNUMBER(K${r}),G${r}*K${r},"")` };
    row.getCell('N').value = {
      formula: `ROUND(IF(ROUND(K${r}+M${r},2)<=10,0,IF(ROUND(K${r}+M${r},2)<=100,2,2+CEILING((ROUND(K${r}+M${r},2)-100)/50,1)))+IF(OR(LOWER(TRIM(D${r}))="watch",LOWER(TRIM(D${r}))="perfume"),3,0),2)`,
    };
    row.getCell('O').value = { formula: `ROUND(K${r}+M${r}+N${r},2)` };
    row.getCell('P').value = { formula: `G${r}*O${r}` };
    row.getCell('R').value = { formula: `ROUND(O${r}+(J${r}/1000)*Q${r},2)` };
    row.getCell('S').value = { formula: `G${r}*R${r}` };
    row.getCell('T').value = { formula: `CEILING(R${r}*${conversionRate},5)` };
    row.getCell('U').value = { formula: `G${r}*T${r}` };
    if (item.offerPriceOverrideBdt == null) {
      row.getCell('V').value = { formula: `CEILING(T${r}+(T${r}*${adminProfitRate})/100,5)` };
    }
    row.getCell('W').value = { formula: `G${r}*V${r}` };
    row.getCell('X').value = { formula: `IF(T${r}>0,((V${r}-T${r})*100)/T${r},0)` };
    row.getCell('Y').value = { formula: `V${r}-T${r}` };
    row.getCell('Z').value = { formula: `W${r}-U${r}` };
    row.getCell('AA').value = { formula: `IF(U${r}>0,(Z${r}*100)/U${r},0)` };

    row.eachCell((cell: ExcelCell) => {
      applyCellStyle(cell);
    });
    ['G', 'H', 'I', 'J'].forEach((col) => {
      applyCellStyle(row.getCell(col), { numFmt: NUM_FMT_INT });
    });
    ['K', 'L', 'M', 'N', 'O', 'P', 'R', 'S'].forEach((col) => {
      applyCellStyle(row.getCell(col), { numFmt: NUM_FMT_GBP });
    });
    applyCellStyle(row.getCell('Q'), {
      numFmt: NUM_FMT_GBP,
      fontColorArgb: FONT_COURIER_GREEN,
      fontSize: COURIER_COLUMN_FONT_SIZE,
      bold: true,
    });
    ['T', 'U', 'V', 'W', 'Y', 'Z'].forEach((col) => {
      applyCellStyle(row.getCell(col), { numFmt: NUM_FMT_BDT });
    });
    ['X', 'AA'].forEach((col) => {
      applyCellStyle(row.getCell(col), { numFmt: NUM_FMT_PERCENT });
    });
    applyColoredColumnStyle(row, coloredCols);
    row.getCell('B').alignment = { vertical: 'middle', horizontal: 'center', wrapText: false };
    row.height = dataRowHeight;

    const embeddedImage = embeddedImages[index];
    if (includeImages && embeddedImage) {
      const imageWidthPx = getExcelImageWidthPx(embeddedImage.width, embeddedImage.height);
      const imageId = workbook.addImage({
        buffer: embeddedImage.buffer,
        extension: embeddedImage.extension,
      });

      addCenteredWorksheetImage(worksheet, imageId, {
        col: PICTURE_COLUMN_INDEX,
        row: r - 1,
        columnWidthChars: COLUMN_WIDTHS[PICTURE_COLUMN_INDEX] ?? 13.2,
        rowHeightPt: dataRowHeight,
        imageWidthPx,
        imageHeightPx: EXCEL_IMAGE_HEIGHT_PX,
      });
    }
  }

  if (items.length > 0) {
    const lastDataRow = items.length + FIRST_DATA_ROW_NUMBER - 1;
    const totalRow = lastDataRow + 1;
    const footerRow = worksheet.addRow([]);

    footerRow.getCell('C').value = 'TOTAL';
    footerRow.getCell('G').value = { formula: `SUM(G${FIRST_DATA_ROW_NUMBER}:G${lastDataRow})` };
    footerRow.getCell('J').value = { formula: `SUM(J${FIRST_DATA_ROW_NUMBER}:J${lastDataRow})` };
    footerRow.getCell('L').value = { formula: `SUM(L${FIRST_DATA_ROW_NUMBER}:L${lastDataRow})` };
    footerRow.getCell('P').value = { formula: `SUM(P${FIRST_DATA_ROW_NUMBER}:P${lastDataRow})` };
    footerRow.getCell('S').value = { formula: `SUM(S${FIRST_DATA_ROW_NUMBER}:S${lastDataRow})` };
    footerRow.getCell('U').value = { formula: `SUM(U${FIRST_DATA_ROW_NUMBER}:U${lastDataRow})` };
    footerRow.getCell('W').value = { formula: `SUM(W${FIRST_DATA_ROW_NUMBER}:W${lastDataRow})` };
    footerRow.getCell('Z').value = { formula: `SUM(Z${FIRST_DATA_ROW_NUMBER}:Z${lastDataRow})` };
    footerRow.getCell('AA').value = {
      formula: `IF(U${totalRow}>0,(Z${totalRow}*100)/U${totalRow},0)`,
    };

    footerRow.height = FOOTER_ROW_HEIGHT;
    applyFooterRowStyle(footerRow);
  }

  return workbook;
}
