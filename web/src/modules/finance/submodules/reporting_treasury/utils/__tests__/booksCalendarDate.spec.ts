import { describe, expect, it } from 'vitest';
import {
  addBooksCalendarDays,
  formatBooksCalendarDate,
  startOfBooksCalendarMonth,
} from '../booksCalendarDate';

describe('booksCalendarDate', () => {
  it('uses Asia/Dhaka calendar day even when the instant is still prior UTC date', () => {
    const instant = new Date('2026-12-01T20:00:00.000Z');
    expect(formatBooksCalendarDate(instant)).toBe('2026-12-02');
  });

  it('adds calendar days in Dhaka without shifting on UTC midnight', () => {
    expect(addBooksCalendarDays('2026-12-01', 7)).toBe('2026-12-08');
  });

  it('returns month start in books timezone', () => {
    const ref = new Date('2026-12-15T18:00:00+06:00');
    expect(startOfBooksCalendarMonth(ref)).toBe('2026-12-01');
  });
});