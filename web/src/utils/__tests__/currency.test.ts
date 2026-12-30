import { afterEach, describe, expect, it } from 'vitest';
import {
  formatAmountBdt,
  formatBdtTaka,
  formatCurrencyAmount,
  formatSettlementCurrencyAmount,
  getCurrencyMinorUnits,
  isValidIso4217Code,
  normalizeCurrencyCode,
  registerCurrencyMetadata,
  resetCurrencyRegistry,
  resolveSettlementCurrencySymbol,
  roundCurrencyAmount,
  settlementCurrencyDisplayLabel,
} from '../currency';

describe('currency utils (ISO 4217)', () => {
  afterEach(() => {
    resetCurrencyRegistry();
  });

  it('formats BDT with Indian digit grouping', () => {
    expect(formatAmountBdt(1234567.5)).toBe('12,34,567.50');
    expect(formatAmountBdt(-100000)).toBe('-1,00,000.00');
    expect(formatAmountBdt(null)).toBe('0.00');
    expect(formatBdtTaka(250000)).toBe('৳2,50,000.00');
  });

  it('formats foreign currencies with standard grouping and symbols', () => {
    expect(formatCurrencyAmount(100000, 'GBP')).toBe('£100,000.00');
    expect(formatCurrencyAmount(12345.67, 'USD')).toBe('$12,345.67');
    expect(formatCurrencyAmount(5000, 'EUR')).toBe('€5,000.00');
    expect(formatCurrencyAmount(8800, 'CNY')).toBe('¥8,800.00');
    expect(formatCurrencyAmount(1500, 'AED')).toBe('1,500.00 AED');
  });

  it('keeps formatSettlementCurrencyAmount backwards-compatible while fixing foreign grouping', () => {
    expect(formatSettlementCurrencyAmount(100000, 'BDT')).toBe('৳1,00,000.00');
    expect(formatSettlementCurrencyAmount(100000, 'GBP')).toBe('£100,000.00');
    expect(formatSettlementCurrencyAmount(1000, 'USD', 'USD')).toBe('$1,000.00');
  });

  it('handles symbol-only foreign amounts without defaulting to BDT', () => {
    expect(formatCurrencyAmount(12500, null, '£')).toBe('£12,500.00');
    expect(formatCurrencyAmount(12500, '', '£')).toBe('£12,500.00');
    expect(formatCurrencyAmount(12500, '', '৳')).toBe('৳12,500.00');
  });

  it('respects custom fraction digit options', () => {
    expect(formatCurrencyAmount(1200, 'GBP', null, { minimumFractionDigits: 0, maximumFractionDigits: 0 })).toBe('£1,200');
    expect(formatAmountBdt(1200, { minimumFractionDigits: 0, maximumFractionDigits: 0 })).toBe('1,200');
  });

  it('resolves settlement symbols while ignoring ISO-code duplicates', () => {
    expect(resolveSettlementCurrencySymbol('GBP', 'GBP')).toBe('£');
    expect(resolveSettlementCurrencySymbol('CNY')).toBe('¥');
    expect(resolveSettlementCurrencySymbol('AED')).toBeNull();
    expect(settlementCurrencyDisplayLabel('GBP')).toBe('£');
    expect(settlementCurrencyDisplayLabel('AED')).toBe('AED');
  });

  it('validates and normalizes ISO 4217 3-letter currency codes', () => {
    expect(isValidIso4217Code('gbp')).toBe(true);
    expect(isValidIso4217Code(' BDT ')).toBe(true);
    expect(isValidIso4217Code('US')).toBe(false);
    expect(isValidIso4217Code('EURO')).toBe(false);
    expect(isValidIso4217Code('123')).toBe(false);
    expect(isValidIso4217Code(null)).toBe(false);

    expect(normalizeCurrencyCode(' gbp ')).toBe('GBP');
    expect(normalizeCurrencyCode('invalid')).toBe('BDT');
    expect(normalizeCurrencyCode('', 'GBP')).toBe('GBP');
  });

  it('applies ISO 4217 minor-unit exponents for 0-, 2-, and 3-decimal currencies', () => {
    expect(getCurrencyMinorUnits('BDT')).toBe(2);
    expect(getCurrencyMinorUnits('GBP')).toBe(2);
    expect(getCurrencyMinorUnits('USD')).toBe(2);
    expect(getCurrencyMinorUnits('JPY')).toBe(0);
    expect(getCurrencyMinorUnits('KRW')).toBe(0);
    expect(getCurrencyMinorUnits('VND')).toBe(0);
    expect(getCurrencyMinorUnits('KWD')).toBe(3);
    expect(getCurrencyMinorUnits('BHD')).toBe(3);
    expect(getCurrencyMinorUnits('OMR')).toBe(3);
    expect(getCurrencyMinorUnits('ZZZ')).toBe(2);

    expect(formatCurrencyAmount(1000, 'JPY')).toBe('¥1,000');
    expect(formatCurrencyAmount(50000.6, 'KRW')).toBe('₩50,001');
    expect(formatCurrencyAmount(12.345, 'KWD')).toBe('12.345 KWD');
    expect(formatCurrencyAmount(1234.5678, 'BHD')).toBe('1,234.568 BHD');
  });

  it('rounds amounts half-away-from-zero per currency minor_units without float drift or -0', () => {
    expect(roundCurrencyAmount(1.005, 'GBP')).toBe(1.01);
    expect(roundCurrencyAmount(-1.005, 'BDT')).toBe(-1.01);
    expect(roundCurrencyAmount(100.5, 'JPY')).toBe(101);
    expect(roundCurrencyAmount(100.49, 'JPY')).toBe(100);
    expect(roundCurrencyAmount(12.3455, 'KWD')).toBe(12.346);
    expect(Object.is(roundCurrencyAmount(-0.0001, 'GBP'), 0)).toBe(true);
    expect(formatCurrencyAmount(-0.0001, 'GBP')).toBe('£0.00');
  });

  it('hydrates symbols and minor_units from global_currencies via registerCurrencyMetadata', () => {
    registerCurrencyMetadata([
      { code: 'AED', symbol: 'د.إ', minor_units: 2 },
      { code: 'XCG', symbol: 'Cg', minor_units: 2 },
      { code: 'BADCODE', symbol: '!', minor_units: 2 },
      { code: 'CHF', symbol: 'CHF', minor_units: 2 },
    ]);

    expect(resolveSettlementCurrencySymbol('AED')).toBe('د.إ');
    expect(formatCurrencyAmount(1500, 'AED')).toBe('د.إ1,500.00');
    expect(formatCurrencyAmount(99.5, 'XCG')).toBe('Cg99.50');
    expect(resolveSettlementCurrencySymbol('CHF')).toBeNull();
  });
});
