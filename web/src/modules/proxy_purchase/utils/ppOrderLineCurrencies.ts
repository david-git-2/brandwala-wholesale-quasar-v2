export const PP_ORDER_LINE_CURRENCY_OPTIONS = [
  { label: 'BDT', value: 'BDT' },
  { label: 'GBP', value: 'GBP' },
  { label: 'USD', value: 'USD' },
] as const;

export type PpOrderLineCurrencyCode = (typeof PP_ORDER_LINE_CURRENCY_OPTIONS)[number]['value'];