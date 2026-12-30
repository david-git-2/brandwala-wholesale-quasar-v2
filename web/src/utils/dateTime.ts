/**
 * Canonical ISO 8601 / RFC 3339 date & timestamp helpers for TradeFlow BD.
 *
 * Conventions:
 * - Database `date` columns represent calendar dates (`YYYY-MM-DD`) and must
 *   never be shifted through local browser timezones.
 * - Database `timestamptz` columns represent UTC instants and are displayed in
 *   the business books timezone (`Asia/Dhaka`, UTC+06:00) using ISO-aligned
 *   `YYYY-MM-DD` / `YYYY-MM-DD HH:mm` formats.
 * - Machine-readable CSV / Excel / API exports emit strict ISO 8601 / RFC 3339
 *   strings (`YYYY-MM-DD` for dates, `YYYY-MM-DDTHH:mm:ss+06:00` or `...Z` for
 *   timestamps).
 */

export const APP_TIMEZONE = 'Asia/Dhaka';
export const APP_UTC_OFFSET = '+06:00';

const ISO_DATE_ONLY_RE = /^(\d{4})-(\d{2})-(\d{2})$/;

const dhakaDatePartsFormatter = new Intl.DateTimeFormat('en-CA', {
  timeZone: APP_TIMEZONE,
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

const dhakaDateTimePartsFormatter = new Intl.DateTimeFormat('en-GB', {
  timeZone: APP_TIMEZONE,
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
  hour: '2-digit',
  minute: '2-digit',
  second: '2-digit',
  hourCycle: 'h23',
});

/**
 * Returns true if `value` is a valid ISO 8601 calendar date string (`YYYY-MM-DD`).
 */
export const isIsoDateString = (value: unknown): value is string => {
  if (typeof value !== 'string') return false;
  const trimmed = value.trim();
  const match = ISO_DATE_ONLY_RE.exec(trimmed);
  if (!match) return false;

  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  if (month < 1 || month > 12 || day < 1 || day > 31) return false;

  const check = new Date(Date.UTC(year, month - 1, day));
  return (
    check.getUTCFullYear() === year &&
    check.getUTCMonth() === month - 1 &&
    check.getUTCDate() === day
  );
};

const toDate = (value: string | number | Date): Date | null => {
  const parsed = value instanceof Date ? value : new Date(value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
};

const extractDhakaParts = (instant: Date) => {
  const parts = dhakaDateTimePartsFormatter.formatToParts(instant);
  const get = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((p) => p.type === type)?.value ?? '00';
  return {
    year: get('year'),
    month: get('month'),
    day: get('day'),
    hour: get('hour'),
    minute: get('minute'),
    second: get('second'),
  };
};

/**
 * Format a calendar date (`YYYY-MM-DD`) or timestamp instant as `YYYY-MM-DD`
 * in `Asia/Dhaka` (+06:00). Date-only strings are validated and returned
 * verbatim without timezone shifting.
 */
export const formatAppDate = (value?: string | number | Date | null, fallback = 'N/A'): string => {
  if (value === undefined || value === null || value === '') {
    return fallback;
  }

  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (!trimmed) return fallback;
    if (ISO_DATE_ONLY_RE.test(trimmed)) {
      return isIsoDateString(trimmed) ? trimmed : fallback;
    }
  }

  const parsed = toDate(value);
  if (!parsed) {
    return fallback;
  }

  return dhakaDatePartsFormatter.format(parsed);
};

/**
 * Format a timestamp instant as `YYYY-MM-DD HH:mm` (24-hour, `Asia/Dhaka`).
 * If given a date-only string (`YYYY-MM-DD`), returns `YYYY-MM-DD` without
 * fabricating a time component.
 */
export const formatAppDateTime = (
  value?: string | number | Date | null,
  fallback = 'N/A',
): string => {
  if (value === undefined || value === null || value === '') {
    return fallback;
  }

  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (!trimmed) return fallback;
    if (ISO_DATE_ONLY_RE.test(trimmed)) {
      return isIsoDateString(trimmed) ? trimmed : fallback;
    }
  }

  const parsed = toDate(value);
  if (!parsed) {
    return fallback;
  }

  const p = extractDhakaParts(parsed);
  return `${p.year}-${p.month}-${p.day} ${p.hour}:${p.minute}`;
};

/**
 * Format a timestamp instant's time-of-day as `HH:mm` (24-hour, `Asia/Dhaka`).
 */
export const formatAppTime = (value?: string | number | Date | null, fallback = 'N/A'): string => {
  if (value === undefined || value === null || value === '') {
    return fallback;
  }

  if (typeof value === 'string' && ISO_DATE_ONLY_RE.test(value.trim())) {
    return fallback;
  }

  const parsed = toDate(value);
  if (!parsed) {
    return fallback;
  }

  const p = extractDhakaParts(parsed);
  return `${p.hour}:${p.minute}`;
};

/**
 * Emit a strict RFC 3339 / ISO 8601 string for CSV, Excel, and API exports.
 * - Date-only `YYYY-MM-DD` inputs are preserved as `YYYY-MM-DD`.
 * - Timestamps default to `YYYY-MM-DDTHH:mm:ss+06:00` (Asia/Dhaka offset),
 *   or `YYYY-MM-DDTHH:mm:ssZ` when `options.utc` is true.
 */
export const formatIsoTimestamp = (
  value?: string | number | Date | null,
  options: { utc?: boolean; fallback?: string } = {},
): string => {
  const { utc = false, fallback = '' } = options;
  if (value === undefined || value === null || value === '') {
    return fallback;
  }

  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (!trimmed) return fallback;
    if (ISO_DATE_ONLY_RE.test(trimmed)) {
      return isIsoDateString(trimmed) ? trimmed : fallback;
    }
  }

  const parsed = toDate(value);
  if (!parsed) {
    return fallback;
  }

  if (utc) {
    return parsed.toISOString().replace(/\.\d{3}Z$/, 'Z');
  }

  const p = extractDhakaParts(parsed);
  return `${p.year}-${p.month}-${p.day}T${p.hour}:${p.minute}:${p.second}${APP_UTC_OFFSET}`;
};

/**
 * Today's calendar date (`YYYY-MM-DD`) in `Asia/Dhaka` (+06:00), independent
 * of the browser's local timezone or UTC date rollover.
 */
export const todayAppIsoDate = (ref: Date = new Date()): string => {
  return dhakaDatePartsFormatter.format(ref);
};

/**
 * Add whole calendar days to an ISO `YYYY-MM-DD` date in `Asia/Dhaka`.
 */
export const addAppCalendarDays = (isoDate: string, days: number): string => {
  const anchor = new Date(`${isoDate}T12:00:00${APP_UTC_OFFSET}`);
  anchor.setUTCDate(anchor.getUTCDate() + days);
  return dhakaDatePartsFormatter.format(anchor);
};

/**
 * First calendar day (`YYYY-MM-01`) of the month containing `ref` in `Asia/Dhaka`.
 */
export const startOfAppMonth = (ref: Date = new Date()): string => {
  return `${todayAppIsoDate(ref).slice(0, 7)}-01`;
};

/**
 * First calendar day (`YYYY-01-01`) of the year containing `ref` in `Asia/Dhaka`.
 */
export const startOfAppYear = (ref: Date = new Date()): string => {
  return `${todayAppIsoDate(ref).slice(0, 4)}-01-01`;
};

/**
 * Start-of-day UTC RFC 3339 instant (`...Z`) for an ISO calendar date
 * (`YYYY-MM-DD`) in `Asia/Dhaka` (+06:00).
 */
export const dhakaDayStartIso = (isoDate: string): string => {
  return new Date(`${isoDate}T00:00:00${APP_UTC_OFFSET}`).toISOString();
};

/**
 * End-of-day UTC RFC 3339 instant (`...Z`, 23:59:59.999 +06:00) for an ISO
 * calendar date (`YYYY-MM-DD`) in `Asia/Dhaka`.
 */
export const dhakaDayEndIso = (isoDate: string): string => {
  return new Date(`${isoDate}T23:59:59.999${APP_UTC_OFFSET}`).toISOString();
};

/**
 * Format the current `Asia/Dhaka` date-time (`YYYY-MM-DD HH:mm`) for default
 * document/file names.
 */
export const formatCurrentDateTimeForName = (prefix?: string, ref: Date = new Date()): string => {
  const value = formatAppDateTime(ref);
  return prefix ? `${prefix} ${value}` : value;
};
