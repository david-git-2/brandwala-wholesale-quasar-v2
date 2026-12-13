/** Till / books timezone for treasury reporting date pickers. */
export const BOOKS_TIMEZONE = 'Asia/Dhaka';

/** Calendar YYYY-MM-DD in the books timezone (not the browser local day). */
export function formatBooksCalendarDate(date: Date = new Date()): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: BOOKS_TIMEZONE }).format(date);
}

/** Add whole calendar days in the books timezone (anchor at noon +06:00). */
export function addBooksCalendarDays(isoDate: string, days: number): string {
  const anchor = new Date(`${isoDate}T12:00:00+06:00`);
  anchor.setUTCDate(anchor.getUTCDate() + days);
  return formatBooksCalendarDate(anchor);
}

/** First day of the month containing `ref` in the books timezone. */
export function startOfBooksCalendarMonth(ref: Date = new Date()): string {
  const today = formatBooksCalendarDate(ref);
  return `${today.slice(0, 7)}-01`;
}