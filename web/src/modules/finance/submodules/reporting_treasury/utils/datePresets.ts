import {
  APP_TIMEZONE,
  APP_UTC_OFFSET,
  addAppCalendarDays,
  startOfAppMonth,
  startOfAppYear,
  todayAppIsoDate,
} from 'src/utils/dateTime';

export type DatePreset = 'today' | 'week' | 'month' | 'quarter' | 'year' | 'all' | 'custom';

export function applyDatePreset(
  preset: DatePreset,
  ref: Date = new Date(),
): { startDate: string | null; endDate: string | null } {
  const end = todayAppIsoDate(ref);

  if (preset === 'all') return { startDate: null, endDate: null };
  if (preset === 'today') return { startDate: end, endDate: end };
  if (preset === 'week') {
    return { startDate: addAppCalendarDays(end, -7), endDate: end };
  }
  if (preset === 'month') {
    return { startDate: startOfAppMonth(ref), endDate: end };
  }
  if (preset === 'quarter') {
    return { startDate: addAppCalendarDays(end, -90), endDate: end };
  }
  return { startDate: startOfAppYear(ref), endDate: end };
}

export function monthFirstDay(d = new Date()): string {
  return startOfAppMonth(d);
}

export function shiftMonth(monthFirst: string, delta: number): string {
  const [yStr, mStr] = monthFirst.split('-');
  const d = new Date(Date.UTC(Number(yStr), Number(mStr) - 1 + delta, 1, 6, 0, 0));
  return startOfAppMonth(d);
}

export function formatMonthLabel(monthFirst: string): string {
  const d = new Date(`${monthFirst}T12:00:00${APP_UTC_OFFSET}`);
  return new Intl.DateTimeFormat('en-US', {
    month: 'long',
    year: 'numeric',
    timeZone: APP_TIMEZONE,
  }).format(d);
}
