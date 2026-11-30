import { describe, expect, it } from 'vitest';
import ExcelJS from 'exceljs';
import { buildWtsReportExcelWorkbook } from '../buildWtsReportExcelWorkbook';
import { fillWtsOrderExcel, type WtsFillOrderItem } from '../fillWtsOrderExcel';

function makeCsvFile(name: string, content: string) {
  return {
    name,
    arrayBuffer: () => Promise.resolve(new TextEncoder().encode(content).buffer as ArrayBuffer),
    text: () => Promise.resolve(content),
  };
}

function makeXlsxFile(name: string, buffer: ArrayBuffer) {
  return {
    name,
    arrayBuffer: () => Promise.resolve(buffer),
    text: () => Promise.resolve(''),
  };
}

describe('fillWtsOrderExcel', () => {
  it('divides by Pack, rounds up, caps by Available, skips 0/null/out-of-stock, and classifies report buckets', async () => {
    const csv = [
      'ProdCode,Available,Pack,Product Description,Qty Req,Price,Each,Barcode,Outer Barcode,Pallet Qty,Layer Qty,Ord Value,0,0 line(s),v202611191628',
      // Exact division: 24 / 12 = 2 packs, Available 537 -> Qty Req = 2
      'ADDISSTB,537,12,addis smokers toothbrush,,7.5,0.625,5028763004429,05028763004436,896,112,,,,',
      // Fraction ceiling: 15 / 12 = 1.25 -> 2 packs (24 units), Available 50 -> Qty Req = 2, extra = 9
      'AQU50LT,50,12,aquafresh kids little teeth 50ml,,10.4,0.866,5000347090943 ,05000469090944,490,70,,,,',
      // Available cap: 30 / 12 = 2.5 -> 3 packs (36 units), Available 2 -> Qty Req = 2 (24 units), short = 6
      "PALMCBWC250,2,12,palmers coconut body cream,,81.6,6.8,'0010181032874,10010181032872,112,16,,,,",
      // Out of stock: Available = 0 -> Qty Req untouched, goes to notOrderedItems
      'OUTOFSTOCK,0,6,out of stock item,,5,0.8,9990001112223,none,,,,,,',
    ].join('\n');

    const items: WtsFillOrderItem[] = [
      // Exact division via ProdCode fallback
      {
        id: 1,
        name: 'Addis Toothbrush',
        sku: 'addisstb',
        barcode: '0000000000000',
        confirmed_quantity: 24,
        is_wts: true,
      },
      // Fraction ceiling via Barcode (with trailing space in sheet)
      {
        id: 2,
        name: 'Aquafresh Kids',
        sku: 'WRONG_SKU',
        barcode: '5000347090943',
        confirmed_quantity: 15,
        is_wts: true,
      },
      // Available cap via Barcode (with leading apostrophe in sheet)
      {
        id: 3,
        name: 'Palmers Cream',
        sku: 'PALMCBWC250',
        barcode: '0010181032874',
        confirmed_quantity: 30,
        is_wts: true,
      },
      // Out of stock
      {
        id: 4,
        name: 'Out of Stock Item',
        sku: 'OUTOFSTOCK',
        barcode: '9990001112223',
        confirmed_quantity: 12,
        is_wts: true,
      },
      // Zero / null confirmed
      {
        id: 5,
        name: 'Zero Qty Item',
        sku: 'ADDISSTB',
        barcode: '5028763004429',
        confirmed_quantity: 0,
        is_wts: true,
      },
      {
        id: 6,
        name: 'Unconfirmed Item',
        sku: 'ADDISSTB',
        barcode: '5028763004429',
        confirmed_quantity: null,
        is_wts: true,
      },
      // Not found in sheet
      {
        id: 7,
        name: 'Missing Item',
        sku: 'DOES_NOT_EXIST',
        barcode: '1111111111111',
        confirmed_quantity: 10,
        is_wts: true,
      },
    ];

    const result = await fillWtsOrderExcel(makeCsvFile('wts.csv', csv), items);
    expect(result.extension).toBe('csv');
    expect(result.matchedRowCount).toBe(3);
    expect(result.matchedItemCount).toBe(3);

    const outLines = (result.buffer as string).split('\n');
    expect(outLines[1]?.split(',')[4]).toBe('2'); // ADDISSTB: 24/12 = 2
    expect(outLines[2]?.split(',')[4]).toBe('2'); // AQU50LT: ceil(15/12) = 2
    expect(outLines[3]?.split(',')[4]).toBe('2'); // PALMCBWC250: min(ceil(30/12)=3, avail=2) = 2
    expect(outLines[4]?.split(',')[4]).toBe(''); // OUTOFSTOCK: untouched

    expect(result.orderedMoreItems).toEqual([
      expect.objectContaining({
        prodCode: 'AQU50LT',
        name: 'Aquafresh Kids',
        sheetDescription: 'aquafresh kids little teeth 50ml',
        confirmedUnits: 15,
        pack: 12,
        actualPacks: 2,
        finalUnits: 24,
        extraUnits: 9,
      }),
    ]);

    expect(result.orderedLessItems).toEqual([
      expect.objectContaining({
        prodCode: 'PALMCBWC250',
        name: 'Palmers Cream',
        sheetDescription: 'palmers coconut body cream',
        confirmedUnits: 30,
        pack: 12,
        availablePacks: 2,
        desiredPacks: 3,
        actualPacks: 2,
        finalUnits: 24,
        shortUnits: 6,
        shortPacks: 1,
      }),
    ]);

    expect(result.notFoundItems).toEqual([
      expect.objectContaining({ id: 7, confirmed_quantity: 10 }),
    ]);

    expect(result.notOrderedItems.map((i) => ({ id: i.id, reason: i.reason }))).toEqual([
      { id: 5, reason: 'zero_or_unconfirmed_qty' },
      { id: 6, reason: 'zero_or_unconfirmed_qty' },
      { id: 4, reason: 'out_of_stock' },
    ]);
  });

  it('preserves existing formulas in .xlsx files while updating Qty Req with Pack/Available logic', async () => {
    const wb = new ExcelJS.Workbook();
    const ws = wb.addWorksheet('Order');
    ws.addRow([
      'ProdCode',
      'Available',
      'Pack',
      'Product Description',
      'Qty Req',
      'Price',
      'Ord Value',
      'Barcode',
    ]);
    ws.addRow([
      'ADDISSTB',
      5,
      12,
      'addis smokers toothbrush',
      null,
      7.5,
      { formula: 'E2*F2', result: 0 },
      '5028763004429',
    ]);

    const inputBuf = (await wb.xlsx.writeBuffer()) as ArrayBuffer;

    const result = await fillWtsOrderExcel(makeXlsxFile('wts.xlsx', inputBuf), [
      {
        id: 10,
        name: 'Addis Smokers',
        sku: 'ADDISSTB',
        barcode: '5028763004429',
        confirmed_quantity: 14,
        is_wts: true,
      },
    ]);

    expect(result.extension).toBe('xlsx');
    expect(result.matchedRowCount).toBe(1);
    expect(result.orderedMoreItems[0]?.extraUnits).toBe(10);

    const outWb = new ExcelJS.Workbook();
    await outWb.xlsx.load(result.buffer as ArrayBuffer);
    const outWs = outWb.getWorksheet('Order')!;
    expect(outWs.getRow(2).getCell(5).value).toBe(2); // ceil(14/12) = 2
    expect(outWs.getRow(2).getCell(7).value).toMatchObject({ formula: 'E2*F2' });
  });

  it('builds a separate 5-sheet report Excel workbook', async () => {
    const buf = await buildWtsReportExcelWorkbook({
      orderNo: 'ORD-100',
      sourceFileName: 'wts.csv',
      matchedRowCount: 2,
      matchedItemCount: 2,
      orderedMoreItems: [
        {
          prodCode: 'AQU50LT',
          barcode: '5000347090943',
          name: 'Aquafresh Kids',
          sheetDescription: 'aquafresh kids little teeth 50ml',
          confirmedUnits: 15,
          pack: 12,
          desiredPacks: 2,
          actualPacks: 2,
          finalUnits: 24,
          extraUnits: 9,
        },
      ],
      orderedLessItems: [
        {
          prodCode: 'PALMCBWC250',
          barcode: '0010181032874',
          name: 'Palmers Cream',
          sheetDescription: 'palmers coconut body cream',
          confirmedUnits: 30,
          pack: 12,
          availablePacks: 2,
          desiredPacks: 3,
          actualPacks: 2,
          finalUnits: 24,
          shortUnits: 6,
          shortPacks: 1,
        },
      ],
      notFoundItems: [
        {
          id: 7,
          name: 'Missing Item',
          sku: 'MISS1',
          barcode: '111111',
          confirmed_quantity: 10,
        },
      ],
      notOrderedItems: [
        {
          id: 4,
          name: 'Out of Stock Item',
          sku: 'OUT1',
          barcode: '222222',
          confirmed_quantity: 12,
          available_packs: 0,
          reason: 'out_of_stock',
        },
      ],
    });

    const reportWb = new ExcelJS.Workbook();
    await reportWb.xlsx.load(buf);
    expect(reportWb.worksheets.map((s) => s.name)).toEqual([
      'Summary',
      'Ordered More',
      'Ordered Less',
      'Not Found',
      'Not Ordered',
    ]);
    expect(reportWb.getWorksheet('Ordered More')!.getRow(2).getCell(1).value).toBe('Aquafresh Kids');
    expect(reportWb.getWorksheet('Ordered More')!.getRow(2).getCell(2).value).toBe(
      'aquafresh kids little teeth 50ml',
    );
    expect(reportWb.getWorksheet('Ordered More')!.getRow(2).getCell(10).value).toBe(9);
    expect(reportWb.getWorksheet('Ordered Less')!.getRow(2).getCell(1).value).toBe('Palmers Cream');
    expect(reportWb.getWorksheet('Ordered Less')!.getRow(2).getCell(11).value).toBe(6);
    expect(reportWb.getWorksheet('Not Found')!.getRow(2).getCell(2).value).toBe('MISS1');
    expect(reportWb.getWorksheet('Not Ordered')!.getRow(2).getCell(6).value).toBe(
      'Out of stock (Available = 0)',
    );
  });
});
