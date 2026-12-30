import { describe, expect, it } from 'vitest';
import {
  APP_TIMEZONE,
  APP_UTC_OFFSET,
  addAppCalendarDays,
  dhakaDayEndIso,
  dhakaDayStartIso,
  formatAppDate,
  formatAppDateTime,
  formatAppTime,
  formatCurrentDateTimeForName,
  formatIsoTimestamp,
  isIsoDateString,
  startOfAppMonth,
  startOfAppYear,
  todayAppIsoDate,
} from '../dateTime';

describe('ISO 8601 / RFC 3339 dateTime utilities', () => {
  it('exposes Asia/Dhaka (+06:00) constants', () => {
    expect(APP_TIMEZONE).toBe('Asia/Dhaka');
    expect(APP_UTC_OFFSET).toBe('+06:00');
  });

  describe('isIsoDateString', () => {
    it('accepts valid YYYY-MM-DD calendar dates including leap days', () => {
      expect(isIsoDateString('2026-12-30')).toBe(true);
      expect(isIsoDateString('2024-02-29')).toBe(true);
      expect(isIsoDateString(' 2026-01-01 ')).toBe(true);
    });

    it('rejects non-ISO formats and impossible calendar dates', () => {
      expect(isIsoDateString('30/12/2026')).toBe(false);
      expect(isIsoDateString('2026-02-29')).toBe(false);
      expect(isIsoDateString('2026-02-30')).toBe(false);
      expect(isIsoDateString('2026-13-01')).toBe(false);
      expect(isIsoDateString('2026-12-30T10:00:00Z')).toBe(false);
      expect(isIsoDateString('')).toBe(false);
      expect(isIsoDateString(null)).toBe(false);
    });
  });

  describe('formatAppDate', () => {
    it('preserves date-only YYYY-MM-DD strings verbatim without timezone shift', () => {
      expect(formatAppDate('2026-12-30')).toBe('2026-12-30');
      expect(formatAppDate('2026-01-01')).toBe('2026-01-01');
    });

    it('formats UTC timestamptz instants in Asia/Dhaka (+06:00)', () => {
      // 2026-12-30 20:00 UTC is 2026-12-31 02:00 in Asia/Dhaka
      expect(formatAppDate('2026-12-30T20:00:00Z')).toBe('2026-12-31');
      // 2026-12-30 17:59 UTC is 2026-12-30 23:59 in Asia/Dhaka
      expect(formatAppDate('2026-12-30T17:59:59Z')).toBe('2026-12-30');
    });

    it('returns fallback for null, empty, or invalid inputs', () => {
      expect(formatAppDate(null)).toBe('N/A');
      expect(formatAppDate(undefined, '—')).toBe('—');
      expect(formatAppDate('', '—')).toBe('—');
      expect(formatAppDate('2026-02-30', '—')).toBe('—');
      expect(formatAppDate('not-a-date', '—')).toBe('—');
    });
  });

  describe('formatAppDateTime', () => {
    it('formats timestamptz instants as YYYY-MM-DD HH:mm (24h Asia/Dhaka)', () => {
      expect(formatAppDateTime('2026-12-30T20:15:00Z')).toBe('2026-12-31 02:15');
      expect(formatAppDateTime('2026-12-30T06:43:40+00:00')).toBe('2026-12-30 12:43');
      expect(formatAppDateTime('2026-12-30T18:00:00Z')).toBe('2026-12-31 00:00');
    });

    it('does not invent a time for date-only YYYY-MM-DD strings', () => {
      expect(formatAppDateTime('2026-12-30')).toBe('2026-12-30');
    });

    it('returns fallback for invalid values', () => {
      expect(formatAppDateTime(null, '—')).toBe('—');
      expect(formatAppDateTime('bad-date', '—')).toBe('—');
    });
  });

  describe('formatAppTime', () => {
    it('formats time-of-day as 24h HH:mm in Asia/Dhaka', () => {
      expect(formatAppTime('2026-12-30T06:43:40Z')).toBe('12:43');
      expect(formatAppTime('2026-12-30T18:05:00Z')).toBe('00:05');
    });

    it('returns fallback for date-only strings', () => {
      expect(formatAppTime('2026-12-30', '—')).toBe('—');
    });
  });

  describe('formatIsoTimestamp (RFC 3339 export)', () => {
    it('emits explicit +06:00 offset by default and Z when utc=true', () => {
      expect(formatIsoTimestamp('2026-12-30T20:15:30Z')).toBe('2026-12-31T02:15:30+06:00');
      expect(formatIsoTimestamp('2026-12-30T20:15:30.456Z', { utc: true })).toBe(
        '2026-12-30T20:15:30Z',
      );
    });

    it('preserves date-only YYYY-MM-DD strings verbatim', () => {
      expect(formatIsoTimestamp('2026-12-30')).toBe('2026-12-30');
    });

    it('returns fallback on empty or invalid input', () => {
      expect(formatIsoTimestamp(null)).toBe('');
      expect(formatIsoTimestamp('invalid', { fallback: '-' })).toBe('-');
    });
  });

  describe('Asia/Dhaka calendar boundaries & helpers', () => {
    it('computes today, month start, and year start in Asia/Dhaka across UTC midnight rollover', () => {
      // 2026-12-31 20:00 UTC is already 2027-01-01 02:00 in Asia/Dhaka
      const instant = new Date('2026-12-31T20:00:00.000Z');
      expect(todayAppIsoDate(instant)).toBe('2027-01-01');
      expect(startOfAppMonth(instant)).toBe('2027-01-01');
      expect(startOfAppYear(instant)).toBe('2027-01-01');
    });

    it('adds and subtracts whole calendar days safely across month/year edges', () => {
      expect(addAppCalendarDays('2026-12-31', 1)).toBe('2027-01-01');
      expect(addAppCalendarDays('2026-03-01', -1)).toBe('2026-02-28');
      expect(addAppCalendarDays('2024-03-01', -1)).toBe('2024-02-29');
    });

    it('computes exact Asia/Dhaka day start/end UTC RFC 3339 boundaries', () => {
      expect(dhakaDayStartIso('2026-12-30')).toBe('2026-12-29T18:00:00.000Z');
      expect(dhakaDayEndIso('2026-12-30')).toBe('2026-12-30T17:59:59.999Z');
    });

    it('formats current date-time for document names using ISO-aligned format', () => {
      const ref = new Date('2026-12-30T06:43:00.000Z');
      expect(formatCurrentDateTimeForName('Order', ref)).toBe('Order 2026-12-30 12:43');
      expect(formatCurrentDateTimeForName(undefined, ref)).toBe('2026-12-30 12:43');
    });
  });
});
