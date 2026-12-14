import { describe, expect, it } from 'vitest';
import {
  parseCsvMatrix,
  parsePreorderCostingItemsCsvText,
} from '../preorderCostingItemCsv';

describe('parseCsvMatrix', () => {
  it('handles BOM, CRLF, quoted commas, and escaped quotes', () => {
    const csv = '\uFEFFName,Notes\r\n"Watch, ""Classic""","Line 1\nLine 2"\r\n';
    expect(parseCsvMatrix(csv)).toEqual([
      ['Name', 'Notes'],
      ['Watch, "Classic"', 'Line 1\nLine 2'],
    ]);
  });
});

describe('parsePreorderCostingItemsCsvText', () => {
  it('parses valid required and optional fields', () => {
    const csv = [
      'Name,Website URL,Image URL,Quantity,Web Price (GBP),Delivery Charge (GBP),Product Weight (g/ml),Package Weight (g/ml),Type,Size,Color,Extra Information 1,Extra Information 2',
      '"Casio, Watch",https://example.com/watch,https://example.com/watch.jpg,4,25.5,2.5,120,80,watch,40mm,Silver,Boxed,Note 2',
    ].join('\n');

    const result = parsePreorderCostingItemsCsvText(csv);

    expect(result.missingRequiredHeaders).toEqual([]);
    expect(result.validCount).toBe(1);
    expect(result.invalidCount).toBe(0);
    expect(result.rows[0]?.payload).toEqual({
      name: 'Casio, Watch',
      websiteUrl: 'https://example.com/watch',
      imageUrl: 'https://example.com/watch.jpg',
      quantity: 4,
      priceInWebGbp: 25.5,
      deliveryPriceGbp: 2.5,
      productWeight: 120,
      packageWeight: 80,
      itemType: 'Watch',
      size: '40mm',
      color: 'Silver',
      extraInformation1: 'Boxed',
      extraInformation2: 'Note 2',
    });
  });

  it('reports missing required headers', () => {
    const csv = ['Name,Website URL,Quantity', 'Test,https://example.com,1'].join('\n');
    const result = parsePreorderCostingItemsCsvText(csv);

    expect(result.missingRequiredHeaders).toEqual([
      'Image URL',
      'Web Price (GBP)',
      'Delivery Charge (GBP)',
    ]);
    expect(result.rows).toEqual([]);
  });

  it('allows omitted or blank weights', () => {
    const csv = [
      'Name,Website URL,Image URL,Quantity,Web Price (GBP),Delivery Charge (GBP)',
      'No Weight Item,https://example.com/1,https://example.com/1.jpg,2,10,0',
    ].join('\n');

    const result = parsePreorderCostingItemsCsvText(csv);

    expect(result.missingRequiredHeaders).toEqual([]);
    expect(result.validCount).toBe(1);
    expect(result.rows[0]?.payload?.productWeight).toBeNull();
    expect(result.rows[0]?.payload?.packageWeight).toBeNull();
  });

  it('flags invalid row values while keeping valid rows ready', () => {
    const csv = [
      'Name,Website URL,Product URL,Qty,Web Price,Delivery Charge,Product Weight,Package Weight',
      'Valid Item,https://example.com/1,https://example.com/1.jpg,2,10,0,100,50',
      ',https://example.com/2,https://example.com/2.jpg,0,-5,0,100,50',
    ].join('\n');

    const result = parsePreorderCostingItemsCsvText(csv);

    expect(result.missingRequiredHeaders).toEqual([]);
    expect(result.validCount).toBe(1);
    expect(result.invalidCount).toBe(1);
    expect(result.rows[0]?.payload).not.toBeNull();
    expect(result.rows[1]?.payload).toBeNull();
    expect(result.rows[1]?.errors).toContain('Name is required.');
    expect(result.rows[1]?.errors).toContain('Quantity must be > 0.');
    expect(result.rows[1]?.errors).toContain('Web Price (GBP) must be >= 0.');
  });
});
