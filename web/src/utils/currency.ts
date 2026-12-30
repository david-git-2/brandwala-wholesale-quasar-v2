export type BdtFormatOptions = {
  minimumFractionDigits?: number;
  maximumFractionDigits?: number;
};

export type CurrencyFormatOptions = BdtFormatOptions;

export type CurrencyGrouping = 'indian' | 'standard';

export type CurrencyMetadata = {
  code: string;
  minorUnits: number;
  symbol: string | null;
  grouping: CurrencyGrouping;
};

export type CurrencyRegistrationInput = {
  code: string;
  minor_units?: number | null;
  minorUnits?: number | null;
  symbol?: string | null;
};

const ISO_4217_CODE_RE = /^[A-Z]{3}$/;

const DEFAULT_CURRENCY_ENTRIES: readonly CurrencyMetadata[] = [
  // Primary operating currencies
  { code: 'BDT', minorUnits: 2, symbol: '৳', grouping: 'indian' },
  { code: 'GBP', minorUnits: 2, symbol: '£', grouping: 'standard' },
  { code: 'USD', minorUnits: 2, symbol: '$', grouping: 'standard' },
  { code: 'EUR', minorUnits: 2, symbol: '€', grouping: 'standard' },
  { code: 'CNY', minorUnits: 2, symbol: '¥', grouping: 'standard' },
  // 0-minor-unit ISO 4217 currencies
  { code: 'JPY', minorUnits: 0, symbol: '¥', grouping: 'standard' },
  { code: 'KRW', minorUnits: 0, symbol: '₩', grouping: 'standard' },
  { code: 'VND', minorUnits: 0, symbol: '₫', grouping: 'standard' },
  { code: 'CLP', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'ISK', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'UGX', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'RWF', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'PYG', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'GNF', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'BIF', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'DJF', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'KMF', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'MGA', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'XAF', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'XOF', minorUnits: 0, symbol: null, grouping: 'standard' },
  { code: 'XPF', minorUnits: 0, symbol: null, grouping: 'standard' },
  // 3-minor-unit ISO 4217 currencies
  { code: 'KWD', minorUnits: 3, symbol: null, grouping: 'standard' },
  { code: 'BHD', minorUnits: 3, symbol: null, grouping: 'standard' },
  { code: 'OMR', minorUnits: 3, symbol: null, grouping: 'standard' },
  { code: 'JOD', minorUnits: 3, symbol: null, grouping: 'standard' },
  { code: 'IQD', minorUnits: 3, symbol: null, grouping: 'standard' },
  { code: 'LYD', minorUnits: 3, symbol: null, grouping: 'standard' },
  { code: 'TND', minorUnits: 3, symbol: null, grouping: 'standard' },
  // Other common 2-minor-unit ISO 4217 currencies
  { code: 'INR', minorUnits: 2, symbol: '₹', grouping: 'standard' },
  { code: 'AUD', minorUnits: 2, symbol: 'A$', grouping: 'standard' },
  { code: 'CAD', minorUnits: 2, symbol: 'C$', grouping: 'standard' },
  { code: 'HKD', minorUnits: 2, symbol: 'HK$', grouping: 'standard' },
  { code: 'SGD', minorUnits: 2, symbol: 'S$', grouping: 'standard' },
  { code: 'NZD', minorUnits: 2, symbol: 'NZ$', grouping: 'standard' },
  { code: 'THB', minorUnits: 2, symbol: '฿', grouping: 'standard' },
  { code: 'PHP', minorUnits: 2, symbol: '₱', grouping: 'standard' },
  { code: 'TRY', minorUnits: 2, symbol: '₺', grouping: 'standard' },
  { code: 'ILS', minorUnits: 2, symbol: '₪', grouping: 'standard' },
  { code: 'RUB', minorUnits: 2, symbol: '₽', grouping: 'standard' },
  { code: 'NGN', minorUnits: 2, symbol: '₦', grouping: 'standard' },
  { code: 'UAH', minorUnits: 2, symbol: '₴', grouping: 'standard' },
  { code: 'AED', minorUnits: 2, symbol: null, grouping: 'standard' },
  { code: 'SAR', minorUnits: 2, symbol: null, grouping: 'standard' },
  { code: 'QAR', minorUnits: 2, symbol: null, grouping: 'standard' },
  { code: 'CHF', minorUnits: 2, symbol: null, grouping: 'standard' },
];

const buildDefaultRegistry = (): Map<string, CurrencyMetadata> => {
  const map = new Map<string, CurrencyMetadata>();
  for (const entry of DEFAULT_CURRENCY_ENTRIES) {
    map.set(entry.code, { ...entry });
  }
  return map;
};

const currencyRegistry = buildDefaultRegistry();

/** Backwards-compatible static symbol map derived from the single currency registry. */
export const SETTLEMENT_CURRENCY_SYMBOL: Record<string, string> = Object.fromEntries(
  DEFAULT_CURRENCY_ENTRIES.filter((entry) => entry.symbol !== null).map((entry) => [
    entry.code,
    entry.symbol as string,
  ]),
);

const clampMinorUnits = (value: number | null | undefined, fallback = 2): number => {
  if (typeof value !== 'number' || !Number.isInteger(value)) return fallback;
  if (value < 0 || value > 4) return fallback;
  return value;
};

export const isValidIso4217Code = (value: string | null | undefined): boolean =>
  ISO_4217_CODE_RE.test((value ?? '').trim().toUpperCase());

export const normalizeCurrencyCode = (
  value: string | null | undefined,
  fallback = 'BDT',
): string => {
  const normalized = (value ?? '').trim().toUpperCase();
  return ISO_4217_CODE_RE.test(normalized) ? normalized : fallback;
};

/**
 * Hydrate or update the single currency registry from `public.list_global_currencies()`.
 */
export const registerCurrencyMetadata = (
  entries: readonly CurrencyRegistrationInput[],
): void => {
  for (const entry of entries) {
    const code = (entry.code ?? '').trim().toUpperCase();
    if (!ISO_4217_CODE_RE.test(code)) continue;
    const existing = currencyRegistry.get(code);
    const rawMinorUnits = entry.minor_units ?? entry.minorUnits;
    const minorUnits = clampMinorUnits(rawMinorUnits, existing?.minorUnits ?? 2);
    const rawSym = entry.symbol?.trim();
    const symbol =
      rawSym && rawSym.toUpperCase() !== code ? rawSym : (existing?.symbol ?? null);
    currencyRegistry.set(code, {
      code,
      minorUnits,
      symbol,
      grouping: code === 'BDT' ? 'indian' : (existing?.grouping ?? 'standard'),
    });
  }
};

/** Reset runtime registry back to built-in ISO 4217 defaults (primarily for tests). */
export const resetCurrencyRegistry = (): void => {
  currencyRegistry.clear();
  for (const entry of DEFAULT_CURRENCY_ENTRIES) {
    currencyRegistry.set(entry.code, { ...entry });
  }
};

export const getCurrencyMetadata = (currencyCode?: string | null): CurrencyMetadata => {
  const code = (currencyCode ?? 'BDT').trim().toUpperCase() || 'BDT';
  const existing = currencyRegistry.get(code);
  if (existing) return existing;
  return {
    code,
    minorUnits: 2,
    symbol: null,
    grouping: code === 'BDT' ? 'indian' : 'standard',
  };
};

export const getCurrencyMinorUnits = (currencyCode?: string | null): number =>
  getCurrencyMetadata(currencyCode).minorUnits;

const toSafeAmount = (value: number | string | null | undefined): number => {
  const amount = Number(value ?? 0);
  return Number.isFinite(amount) ? amount : 0;
};

/**
 * Half-away-from-zero rounding to the currency's ISO 4217 minor_units,
 * matching PostgreSQL `round(numeric, minor_units)` without binary-float drift.
 */
export const roundCurrencyAmount = (
  value: number | string | null | undefined,
  currencyCode?: string | null,
): number => {
  const amount = toSafeAmount(value);
  const minorUnits = getCurrencyMinorUnits(currencyCode);
  const sign = amount < 0 ? -1 : 1;
  const abs = Math.abs(amount);
  const shifted = Number(`${abs}e${minorUnits}`);
  const rounded = Number(`${Math.round(shifted)}e-${minorUnits}`);
  const result = sign * rounded;
  return Object.is(result, -0) ? 0 : result;
};

const normalizeFractionOptions = (
  options: BdtFormatOptions = {},
  defaultDigits = 2,
): Required<BdtFormatOptions> => {
  const minimumFractionDigits = options.minimumFractionDigits ?? defaultDigits;
  const maximumFractionDigits =
    options.maximumFractionDigits ?? Math.max(defaultDigits, minimumFractionDigits);
  return {
    minimumFractionDigits,
    maximumFractionDigits,
  };
};

const formatIndianGrouping = (value: number): string => {
  const rounded = roundCurrencyAmount(value, 'BDT');
  const parts = Math.abs(rounded).toFixed(2).split('.');
  const integerPart = parts[0] || '0';
  const fractionPart = parts[1] || '00';
  const lastThree = integerPart.slice(-3);
  const leading = integerPart.slice(0, -3);
  const groupedLeading = leading.replace(/\B(?=(\d{2})+(?!\d))/g, ',');
  const grouped = leading ? `${groupedLeading},${lastThree}` : lastThree;
  return `${rounded < 0 ? '-' : ''}${grouped}.${fractionPart}`;
};

export const formatAmountBdt = (
  value: number | string | null | undefined,
  options: BdtFormatOptions = {},
): string => {
  const safeAmount = toSafeAmount(value);
  const normalizedOptions = normalizeFractionOptions(options, getCurrencyMinorUnits('BDT'));

  if (
    normalizedOptions.minimumFractionDigits === 2 &&
    normalizedOptions.maximumFractionDigits === 2
  ) {
    return formatIndianGrouping(safeAmount);
  }

  return new Intl.NumberFormat('en-IN', {
    minimumFractionDigits: normalizedOptions.minimumFractionDigits,
    maximumFractionDigits: normalizedOptions.maximumFractionDigits,
  }).format(safeAmount);
};

/** Grouped BDT with ৳ prefix (cashbook / bill paid & due). */
export const formatBdtTaka = (value: number | string | null | undefined): string =>
  `৳${formatAmountBdt(value)}`;

/** Symbol for UI labels — ignores `currency_symbol` when it is the ISO code. */
export const resolveSettlementCurrencySymbol = (
  currencyCode: string,
  currencySymbol?: string | null,
): string | null => {
  const code = (currencyCode || 'BDT').trim().toUpperCase();
  const sym = currencySymbol?.trim();
  if (sym && sym.toUpperCase() !== code) return sym;
  return currencyRegistry.get(code)?.symbol ?? null;
};

export const settlementCurrencyDisplayLabel = (
  currencyCode: string,
  currencySymbol?: string | null,
): string =>
  resolveSettlementCurrencySymbol(currencyCode, currencySymbol) ??
  (currencyCode || 'BDT').trim().toUpperCase();

/**
 * Format an amount in any currency using the single ISO 4217 registry.
 * Uses Indian digit grouping for BDT and standard grouping for foreign currencies,
 * respects per-currency ISO 4217 minor_units by default, and never uses ৳ unless
 * the resolved currency is BDT.
 */
export const formatCurrencyAmount = (
  value: number | string | null | undefined,
  currencyCode?: string | null,
  currencySymbol?: string | null,
  options: CurrencyFormatOptions = {},
): string => {
  const rawCode = currencyCode?.trim().toUpperCase() || '';
  const symOverride = currencySymbol?.trim() || null;
  const isSymbolOnlyForeign =
    !rawCode && symOverride !== null && symOverride !== '৳' && symOverride.toUpperCase() !== 'BDT';

  if (isSymbolOnlyForeign) {
    const normalizedOptions = normalizeFractionOptions(options, 2);
    const formatted = new Intl.NumberFormat('en-US', normalizedOptions).format(toSafeAmount(value));
    return `${symOverride}${formatted}`;
  }

  const code = rawCode || 'BDT';
  const defaultDigits = getCurrencyMinorUnits(code);
  const hasCustomDigits =
    options.minimumFractionDigits !== undefined || options.maximumFractionDigits !== undefined;
  const normalizedOptions = normalizeFractionOptions(options, defaultDigits);
  const numericValue = hasCustomDigits ? toSafeAmount(value) : roundCurrencyAmount(value, code);

  const formatted =
    code === 'BDT'
      ? formatAmountBdt(numericValue, normalizedOptions)
      : new Intl.NumberFormat('en-US', normalizedOptions).format(numericValue);

  const sym = resolveSettlementCurrencySymbol(code, symOverride);
  if (sym) return `${sym}${formatted}`;
  return `${formatted} ${code}`;
};

/** Foreign or BDT settlement leg — never uses ৳ unless currency is BDT. */
export const formatSettlementCurrencyAmount = (
  value: number | string | null | undefined,
  currencyCode: string,
  currencySymbol?: string | null,
  options?: CurrencyFormatOptions,
): string => formatCurrencyAmount(value, currencyCode, currencySymbol, options);
