import type { Database } from 'src/types/database.types';

export type BillBrandTermKind = Database['public']['Enums']['bill_brand_term_kind'];

export const BILL_BRAND_TERM_KIND_OPTIONS: { value: BillBrandTermKind; label: string }[] = [
  { value: 'warranty', label: 'Warranty' },
  { value: 'returns', label: 'Returns' },
  { value: 'repair', label: 'Repair' },
  { value: 'payment', label: 'Payment' },
  { value: 'delivery', label: 'Delivery' },
  { value: 'other', label: 'Other' },
];

export const billBrandTermKindLabel = (kind: BillBrandTermKind): string =>
  BILL_BRAND_TERM_KIND_OPTIONS.find((o) => o.value === kind)?.label ?? kind;