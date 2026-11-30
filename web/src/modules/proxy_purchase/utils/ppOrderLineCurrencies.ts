export const PP_ORDER_LINE_DEFAULT_CURRENCY = 'GBP' as const;

export const PP_ORDER_LINE_CURRENCY_OPTIONS = [
  { label: 'GBP', value: 'GBP' },
  { label: 'USD', value: 'USD' },
  { label: 'BDT', value: 'BDT' },
] as const;

export type PpOrderLineCurrencyCode = (typeof PP_ORDER_LINE_CURRENCY_OPTIONS)[number]['value'];

export const PP_ORDER_LINE_CURRENCY_COLORS: Record<string, { bg: string; text: string }> = {
  BDT: { bg: '#dcfce7', text: '#166534' },
  GBP: { bg: '#e0e7ff', text: '#3730a3' },
  USD: { bg: '#fef3c7', text: '#92400e' },
};

export function ppOrderLineCurrencyStyle(code: string | null | undefined): Record<string, string> {
  const key = code?.trim().toUpperCase() ?? '';
  const c = PP_ORDER_LINE_CURRENCY_COLORS[key];
  if (!c) return {};
  return { backgroundColor: c.bg, color: c.text };
}