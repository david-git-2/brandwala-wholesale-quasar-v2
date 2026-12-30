import {
  APP_TIMEZONE,
  addAppCalendarDays,
  startOfAppMonth,
  todayAppIsoDate,
} from 'src/utils/dateTime';

/** Till / books timezone for treasury reporting date pickers. */
export const BOOKS_TIMEZONE = APP_TIMEZONE;

/** Calendar YYYY-MM-DD in the books timezone (not the browser local day). */
export function formatBooksCalendarDate(date: Date = new Date()): string {
  return todayAppIsoDate(date);
}

/** Add whole calendar days in the books timezone (anchor at noon +06:00). */
export function addBooksCalendarDays(isoDate: string, days: number): string {
  return addAppCalendarDays(isoDate, days);
}

/** First day of the month containing `ref` in the books timezone. */
export function startOfBooksCalendarMonth(ref: Date = new Date()): string {
  return startOfAppMonth(ref);
}
