import type { AdminReviewRow } from 'src/modules/preorder_costing_file/composables/useCostingFileDetailRows';
import {
  addCenteredWorksheetImage,
  EXCEL_IMAGE_HEIGHT_PX,
  fetchImageForExcel,
  getExcelImageWidthPx,
} from 'src/modules/shop_order/submodules/product_based_costing/utils/excelImageExport';

export type PreorderExcelColumnKey =
  | 'sl'
  | 'picture'
  | 'name'
  | 'itemType'
  | 'size'
  | 'color'
  | 'quantity'
  | 'receivedQty'
  | 'productWeight'
  | 'packageWeight'
  | 'totalWeight'
  | 'priceInWebGbp'
  | 'totalWebPriceGbp'
  | 'deliveryPriceGbp'
  | 'auxiliaryPriceGbp'
  | 'purchasePriceGbp'
  | 'totalPurchasePriceGbp'
  | 'cargoRate'
  | 'costingPriceGbp'
  | 'totalCostGbp'
  | 'costingPriceBdt'
  | 'totalCostBdt'
  | 'offerPriceBdt'
  | 'totalOfferPriceBdt'
  | 'profitRate'
  | 'profitAmount'
  | 'totalProfitBdt'
  | 'averageProfitRate'
  | 'websiteUrl';

export interface PreorderExcelColumnDef {
  key: PreorderExcelColumnKey;
  label: string;
  fixed?: boolean;
  width: number;
  fillArgb?: string;
  footerFillArgb?: string;
  numFmt?: string;
  fontColorArgb?: string;
  fontSize?: number;
  bold?: boolean;
  summable?: boolean;
}

export type BuildPreorderCostingExcelInput = {
  sheetName?: string;
  rows: AdminReviewRow[];
  conversionRate?: number | null;
  adminProfitRate?: number | null;
  includeImages?: boolean;
  selectedColumns?: PreorderExcelColumnKey[];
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
const FONT_FAMILY = 'Arial';

const NUM_FMT_INT = '0';
const NUM_FMT_GBP = '0.00';
const NUM_FMT_BDT = '0';
const NUM_FMT_PERCENT = '0.00';

export const PREORDER_EXCEL_COLUMNS: PreorderExcelColumnDef[] = [
  { key: 'sl', label: 'SL', fixed: true, width: 4.5 },
  { key: 'picture', label: 'PICTURE', fixed: true, width: 13.2 },
  { key: 'name', label: 'Item', fixed: true, width: 20 },
  { key: 'websiteUrl', label: 'Web URL', width: 22 },
  { key: 'itemType', label: 'Type', width: 11 },
  { key: 'size', label: 'Size', width: 9 },
  { key: 'color', label: 'Color', width: 9 },
  { key: 'quantity', label: 'Qty', width: 7.5, numFmt: NUM_FMT_INT, summable: true },
  { key: 'receivedQty', label: 'Received qty', width: 9.5, numFmt: NUM_FMT_INT, summable: true },
  { key: 'productWeight', label: 'Product wt', width: 8.5, numFmt: NUM_FMT_INT },
  {
    key: 'packageWeight',
    label: 'Package wt',
    width: 8.5,
    fillArgb: FILL_PURPLE,
    numFmt: NUM_FMT_INT,
  },
  {
    key: 'totalWeight',
    label: 'Total wt',
    width: 8.5,
    numFmt: NUM_FMT_INT,
    footerFillArgb: FILL_FOOTER_TOTAL_WEIGHT,
    summable: true,
  },
  {
    key: 'priceInWebGbp',
    label: 'Web price (GBP)',
    width: 10,
    fillArgb: FILL_GREEN,
    numFmt: NUM_FMT_GBP,
  },
  {
    key: 'totalWebPriceGbp',
    label: 'Web price line total (GBP)',
    width: 11.5,
    numFmt: NUM_FMT_GBP,
    footerFillArgb: FILL_FOOTER_TOTAL_GOODS_COST,
    summable: true,
  },
  { key: 'deliveryPriceGbp', label: 'Delivery price (GBP)', width: 10, numFmt: NUM_FMT_GBP },
  { key: 'auxiliaryPriceGbp', label: 'Auxiliary price (GBP)', width: 10, numFmt: NUM_FMT_GBP },
  {
    key: 'purchasePriceGbp',
    label: 'Purchase price (GBP)',
    width: 10.5,
    fillArgb: FILL_GREEN,
    numFmt: NUM_FMT_GBP,
  },
  {
    key: 'totalPurchasePriceGbp',
    label: 'Purchase price line total (GBP)',
    width: 11.5,
    numFmt: NUM_FMT_GBP,
    footerFillArgb: FILL_FOOTER_TOTAL_GOODS_COST,
    summable: true,
  },
  {
    key: 'cargoRate',
    label: 'Cargo per KG (GBP)',
    width: 10.5,
    numFmt: NUM_FMT_GBP,
    fontColorArgb: FONT_COURIER_GREEN,
    fontSize: COURIER_COLUMN_FONT_SIZE,
    bold: true,
  },
  { key: 'costingPriceGbp', label: 'Cost (GBP) per unit', width: 10.5, numFmt: NUM_FMT_GBP },
  {
    key: 'totalCostGbp',
    label: 'Total cost (GBP)',
    width: 10.5,
    numFmt: NUM_FMT_GBP,
    footerFillArgb: FILL_FOOTER_TOTAL_GOODS_COST,
    summable: true,
  },
  {
    key: 'costingPriceBdt',
    label: 'Cost (BDT) per unit',
    width: 10.5,
    fillArgb: FILL_ORANGE,
    numFmt: NUM_FMT_BDT,
  },
  {
    key: 'totalCostBdt',
    label: 'Total cost (BDT)',
    width: 10.5,
    numFmt: NUM_FMT_BDT,
    footerFillArgb: FILL_FOOTER_TOTAL_COST_BDT,
    summable: true,
  },
  {
    key: 'offerPriceBdt',
    label: 'Offer price (BDT) per unit',
    width: 10.5,
    fillArgb: FILL_GREEN,
    numFmt: NUM_FMT_BDT,
  },
  {
    key: 'totalOfferPriceBdt',
    label: 'Total offer (BDT)',
    width: 10.5,
    numFmt: NUM_FMT_BDT,
    footerFillArgb: FILL_FOOTER_TOTAL_SELL,
    summable: true,
  },
  { key: 'profitRate', label: 'Profit rate (%)', width: 9.5, numFmt: NUM_FMT_PERCENT },
  { key: 'profitAmount', label: 'Profit amount (BDT) per unit', width: 11, numFmt: NUM_FMT_BDT },
  {
    key: 'totalProfitBdt',
    label: 'Total profit (BDT)',
    width: 10.5,
    numFmt: NUM_FMT_BDT,
    summable: true,
  },
  { key: 'averageProfitRate', label: 'Avg profit rate (%)', width: 9.5, numFmt: NUM_FMT_PERCENT },
];

export const FIXED_PREORDER_EXCEL_COLUMN_KEYS: PreorderExcelColumnKey[] = PREORDER_EXCEL_COLUMNS
  .filter((c) => c.fixed)
  .map((c) => c.key);

export const resolveSelectedPreorderExcelColumns = (
  selectedColumns?: PreorderExcelColumnKey[],
): PreorderExcelColumnDef[] => {
  if (!selectedColumns || selectedColumns.length === 0) {
    return PREORDER_EXCEL_COLUMNS;
  }
  const selectedSet = new Set<PreorderExcelColumnKey>([
    ...FIXED_PREORDER_EXCEL_COLUMN_KEYS,
    ...selectedColumns,
  ]);
  return PREORDER_EXCEL_COLUMNS.filter((col) => selectedSet.has(col.key));
};

const toExcelColLetter = (oneBasedIndex: number): string => {
  let n = oneBasedIndex;
  let result = '';
  while (n > 0) {
    const rem = (n - 1) % 26;
    result = String.fromCharCode(65 + rem) + result;
    n = Math.floor((n - 1) / 26);
  }
  return result;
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
  const activeColumns = resolveSelectedPreorderExcelColumns(input.selectedColumns);

  const colLetterByKey = new Map<PreorderExcelColumnKey, string>();
  const colIndexByKey = new Map<PreorderExcelColumnKey, number>();

  activeColumns.forEach((col, idx) => {
    const oneBased = idx + 1;
    worksheet.getColumn(oneBased).width = col.width;
    colLetterByKey.set(col.key, toExcelColLetter(oneBased));
    colIndexByKey.set(col.key, idx);
  });

  const spacerRow = worksheet.addRow([]);
  spacerRow.height = SPACER_ROW_HEIGHT;
  activeColumns.forEach((_, idx) => {
    spacerRow.getCell(idx + 1).border = CELL_BORDER;
  });

  const headerRow = worksheet.addRow(activeColumns.map((col) => col.label));
  headerRow.height = HEADER_ROW_HEIGHT;
  activeColumns.forEach((col, idx) => {
    applyCellStyle(headerRow.getCell(idx + 1), {
      bold: true,
      fillArgb: col.fillArgb ?? FILL_WHITE,
    });
  });

  const embeddedImages = includeImages
    ? await mapWithConcurrency(items, 3, (item) => fetchImageForExcel(item.imageUrl))
    : items.map(() => null);

  const L = (key: PreorderExcelColumnKey) => colLetterByKey.get(key);

  const resolveCellValue = (
    key: PreorderExcelColumnKey,
    item: AdminReviewRow,
    r: number,
  ): string | number | null | { formula: string } => {
    const numLit = (v: number | null | undefined) => String(toNum(v));
    const strLit = (v: string | null | undefined) => `"${(v ?? '').replace(/"/g, '""')}"`;

    const qtyExpr = (): string => {
      const c = L('quantity');
      return c ? `${c}${r}` : numLit(item.quantity);
    };
    const prodWtExpr = (): string => {
      const c = L('productWeight');
      return c ? `${c}${r}` : numLit(item.productWeightValue);
    };
    const pkgWtExpr = (): string => {
      const c = L('packageWeight');
      return c ? `${c}${r}` : numLit(item.packageWeightValue);
    };
    const totWtExpr = (): string => {
      const c = L('totalWeight');
      if (c) return `${c}${r}`;
      return `(${prodWtExpr()}+${pkgWtExpr()})`;
    };
    const typeExpr = (): string => {
      const c = L('itemType');
      return c ? `${c}${r}` : strLit(item.itemType);
    };
    const webExpr = (): string => {
      const c = L('priceInWebGbp');
      return c ? `${c}${r}` : numLit(item.priceInWebGbpValue);
    };
    const delExpr = (): string => {
      const c = L('deliveryPriceGbp');
      return c ? `${c}${r}` : numLit(item.deliveryPriceGbpValue);
    };
    const auxExpr = (): string => {
      const c = L('auxiliaryPriceGbp');
      if (c) return `${c}${r}`;
      return `ROUND(IF(ROUND(${webExpr()}+${delExpr()},2)<=10,0,IF(ROUND(${webExpr()}+${delExpr()},2)<=100,2,2+CEILING((ROUND(${webExpr()}+${delExpr()},2)-100)/50,1)))+IF(OR(LOWER(TRIM(${typeExpr()}))="watch",LOWER(TRIM(${typeExpr()}))="perfume"),3,0),2)`;
    };
    const purExpr = (): string => {
      const c = L('purchasePriceGbp');
      if (c) return `${c}${r}`;
      return `ROUND(${webExpr()}+${delExpr()}+${auxExpr()},2)`;
    };
    const cargoExpr = (): string => {
      const c = L('cargoRate');
      return c ? `${c}${r}` : numLit(item.cargoRateValue);
    };
    const costGbpExpr = (): string => {
      const c = L('costingPriceGbp');
      if (c) return `${c}${r}`;
      return `ROUND(${purExpr()}+(${totWtExpr()}/1000)*${cargoExpr()},2)`;
    };
    const costBdtExpr = (): string => {
      const c = L('costingPriceBdt');
      if (c) return `${c}${r}`;
      return `CEILING(${costGbpExpr()}*${conversionRate},5)`;
    };
    const totCostBdtExpr = (): string => {
      const c = L('totalCostBdt');
      if (c) return `${c}${r}`;
      return `(${qtyExpr()}*${costBdtExpr()})`;
    };
    const offerBdtExpr = (): string => {
      const c = L('offerPriceBdt');
      if (c) return `${c}${r}`;
      if (item.offerPriceOverrideBdt != null) return numLit(item.offerPriceBdtValue);
      return `CEILING(${costBdtExpr()}+(${costBdtExpr()}*${adminProfitRate})/100,5)`;
    };
    const totOfferBdtExpr = (): string => {
      const c = L('totalOfferPriceBdt');
      if (c) return `${c}${r}`;
      return `(${qtyExpr()}*${offerBdtExpr()})`;
    };
    const totProfitBdtExpr = (): string => {
      const c = L('totalProfitBdt');
      if (c) return `${c}${r}`;
      return `(${totOfferBdtExpr()}-${totCostBdtExpr()})`;
    };

    switch (key) {
      case 'sl':
        return item.sl;
      case 'picture':
        return '';
      case 'name':
        return item.name;
      case 'itemType':
        return item.itemType;
      case 'size':
        return item.size;
      case 'color':
        return item.color;
      case 'quantity':
        return item.quantity;
      case 'receivedQty':
        return null;
      case 'productWeight':
        return toNum(item.productWeightValue);
      case 'packageWeight':
        return toNum(item.packageWeightValue);
      case 'totalWeight':
        return { formula: `${prodWtExpr()}+${pkgWtExpr()}` };
      case 'priceInWebGbp':
        return item.priceInWebGbpValue == null ? null : Number(item.priceInWebGbpValue);
      case 'totalWebPriceGbp': {
        const cWeb = L('priceInWebGbp');
        if (cWeb) {
          return { formula: `IF(ISNUMBER(${cWeb}${r}),${qtyExpr()}*${cWeb}${r},"")` };
        }
        return item.priceInWebGbpValue == null
          ? null
          : { formula: `${qtyExpr()}*${Number(item.priceInWebGbpValue)}` };
      }
      case 'deliveryPriceGbp':
        return item.deliveryPriceGbpValue == null ? null : Number(item.deliveryPriceGbpValue);
      case 'auxiliaryPriceGbp':
        return {
          formula: `ROUND(IF(ROUND(${webExpr()}+${delExpr()},2)<=10,0,IF(ROUND(${webExpr()}+${delExpr()},2)<=100,2,2+CEILING((ROUND(${webExpr()}+${delExpr()},2)-100)/50,1)))+IF(OR(LOWER(TRIM(${typeExpr()}))="watch",LOWER(TRIM(${typeExpr()}))="perfume"),3,0),2)`,
        };
      case 'purchasePriceGbp':
        return { formula: `ROUND(${webExpr()}+${delExpr()}+${auxExpr()},2)` };
      case 'totalPurchasePriceGbp':
        return { formula: `${qtyExpr()}*${purExpr()}` };
      case 'cargoRate':
        return toNum(item.cargoRateValue);
      case 'costingPriceGbp':
        return { formula: `ROUND(${purExpr()}+(${totWtExpr()}/1000)*${cargoExpr()},2)` };
      case 'totalCostGbp':
        return { formula: `${qtyExpr()}*${costGbpExpr()}` };
      case 'costingPriceBdt':
        return { formula: `CEILING(${costGbpExpr()}*${conversionRate},5)` };
      case 'totalCostBdt':
        return { formula: `${qtyExpr()}*${costBdtExpr()}` };
      case 'offerPriceBdt':
        if (item.offerPriceOverrideBdt != null) {
          return item.offerPriceBdtValue;
        }
        return { formula: `CEILING(${costBdtExpr()}+(${costBdtExpr()}*${adminProfitRate})/100,5)` };
      case 'totalOfferPriceBdt':
        return { formula: `${qtyExpr()}*${offerBdtExpr()}` };
      case 'profitRate':
        return {
          formula: `IF(${costBdtExpr()}>0,((${offerBdtExpr()}-${costBdtExpr()})*100)/${costBdtExpr()},0)`,
        };
      case 'profitAmount':
        return { formula: `${offerBdtExpr()}-${costBdtExpr()}` };
      case 'totalProfitBdt':
        return { formula: `${totOfferBdtExpr()}-${totCostBdtExpr()}` };
      case 'averageProfitRate':
        return {
          formula: `IF(${totCostBdtExpr()}>0,(${totProfitBdtExpr()}*100)/${totCostBdtExpr()},0)`,
        };
      case 'websiteUrl':
        return item.websiteUrl ?? '';
    }
  };

  for (const [index, item] of items.entries()) {
    const r = index + FIRST_DATA_ROW_NUMBER;
    const rowValues = activeColumns.map((col) => resolveCellValue(col.key, item, r));
    const row = worksheet.addRow(rowValues);

    activeColumns.forEach((col, idx) => {
      const cell = row.getCell(idx + 1);
      applyCellStyle(cell, {
        fillArgb: col.fillArgb,
        numFmt: col.numFmt,
        fontColorArgb: col.fontColorArgb,
        fontSize: col.fontSize,
        bold: col.bold,
      });
      if (col.key === 'picture') {
        cell.alignment = { vertical: 'middle', horizontal: 'center', wrapText: false };
      }
    });

    row.height = dataRowHeight;

    const embeddedImage = embeddedImages[index];
    const pictureColIdx = colIndexByKey.get('picture');
    if (includeImages && embeddedImage && pictureColIdx !== undefined) {
      const imageWidthPx = getExcelImageWidthPx(embeddedImage.width, embeddedImage.height);
      const imageId = workbook.addImage({
        buffer: embeddedImage.buffer,
        extension: embeddedImage.extension,
      });

      addCenteredWorksheetImage(worksheet, imageId, {
        col: pictureColIdx,
        row: r - 1,
        columnWidthChars: activeColumns[pictureColIdx]?.width ?? 13.2,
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

    const cTotCostBdt = L('totalCostBdt');
    const cTotProfitBdt = L('totalProfitBdt');

    activeColumns.forEach((col, idx) => {
      const cell = footerRow.getCell(idx + 1);
      const letter = toExcelColLetter(idx + 1);

      if (col.key === 'name') {
        cell.value = 'TOTAL';
      } else if (col.summable) {
        cell.value = { formula: `SUM(${letter}${FIRST_DATA_ROW_NUMBER}:${letter}${lastDataRow})` };
      } else if (col.key === 'averageProfitRate') {
        if (cTotCostBdt && cTotProfitBdt) {
          cell.value = {
            formula: `IF(${cTotCostBdt}${totalRow}>0,(${cTotProfitBdt}${totalRow}*100)/${cTotCostBdt}${totalRow},0)`,
          };
        } else {
          const sumCost = items.reduce((acc, it) => acc + toNum(it.totalCostBdtValue), 0);
          const sumProfit = items.reduce((acc, it) => acc + toNum(it.totalProfitBdtValue), 0);
          cell.value = sumCost > 0 ? (sumProfit * 100) / sumCost : 0;
        }
      }

      const isBold = col.key === 'name' || col.summable || col.key === 'averageProfitRate';
      applyCellStyle(cell, {
        fillArgb: col.footerFillArgb ?? col.fillArgb ?? FILL_WHITE,
        bold: isBold,
        numFmt: isBold ? col.numFmt : undefined,
      });
    });

    footerRow.height = FOOTER_ROW_HEIGHT;
  }

  return workbook;
}
