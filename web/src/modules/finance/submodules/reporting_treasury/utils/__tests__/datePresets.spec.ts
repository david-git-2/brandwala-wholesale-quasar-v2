import { describe, expect, it } from 'vitest';
import { applyDatePreset, formatMonthLabel, monthFirstDay, shiftMonth } from '../datePresets';

describe('datePresets (Asia/Dhaka ISO 8601 boundaries)', () => {
  // 2026-12-31 20:00 UTC = 2027-01-01 02:00 Asia/Dhaka
  const newYearDhakaInstant = new Date('2026-12-31T20:00:00.000Z');

  it('uses Asia/Dhaka calendar day for today, week, month, quarter, and year presets', () => {
    expect(applyDatePreset('all', newYearDhakaInstant)).toEqual({
      startDate: null,
      endDate: null,
    });
    expect(applyDatePreset('today', newYearDhakaInstant)).toEqual({
      startDate: '2027-01-01',
      endDate: '2027-01-01',
    });
    expect(applyDatePreset('week', newYearDhakaInstant)).toEqual({
      startDate: '2026-12-25',
      endDate: '2027-01-01',
    });
    expect(applyDatePreset('month', newYearDhakaInstant)).toEqual({
      startDate: '2027-01-01',
      endDate: '2027-01-01',
    });
    expect(applyDatePreset('quarter', newYearDhakaInstant)).toEqual({
      startDate: '2026-10-03',
      endDate: '2027-01-01',
    });
    expect(applyDatePreset('year', newYearDhakaInstant)).toEqual({
      startDate: '2027-01-01',
      endDate: '2027-01-01',
    });
  });

  it('computes monthFirstDay and shifts months cleanly across year boundaries', () => {
    expect(monthFirstDay(newYearDhakaInstant)).toBe('2027-01-01');
    expect(shiftMonth('2027-01-01', -1)).toBe('2026-12-01');
    expect(shiftMonth('2026-12-01', 1)).toBe('2027-01-01');
  });

  it('formats month labels without off-by-one timezone shifts', () => {
    expect(formatMonthLabel('2026-12-01')).toBe('December 2026');
    expect(formatMonthLabel('2027-01-01')).toBe('January 2027');
  });
});
