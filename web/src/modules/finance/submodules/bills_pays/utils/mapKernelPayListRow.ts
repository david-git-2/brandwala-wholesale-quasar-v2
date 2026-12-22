import type { PayAllocationRow, PayDetail, PayListRow } from '../repositories/paysRepository';

function asNum(v: unknown): number | null {
  if (v == null || v === '') return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
}

export function mapKernelDeskPayToListRow(raw: Record<string, unknown>): PayListRow {
  const source = String(raw.source ?? (raw.kernel_kind ? `kernel_${raw.kernel_kind}` : 'kernel_deposit'));
  const kind = String(raw.kernel_kind ?? source.replace(/^kernel_/, ''));
  return {
    id: Number(raw.id),
    payment_date: String(raw.payment_date ?? ''),
    amount: Number(raw.amount ?? 0),
    unallocated_amount: Number(raw.unallocated_amount ?? 0),
    source,
    direction: raw.direction === 'out' ? 'out' : 'in',
    method: (raw.method as string | null) ?? null,
    reference: (raw.reference as string | null) ?? null,
    note: (raw.note as string | null) ?? null,
    voided_at: (raw.voided_at as string | null) ?? null,
    profile_id: asNum(raw.profile_id) ?? asNum(raw.from_profile_id) ?? asNum(raw.to_profile_id),
    profile_name: (raw.profile_name as string | null) ?? (raw.to_profile_name as string | null) ?? null,
    shop_order_id: asNum(raw.shop_order_id),
    settlement_currency_code: String(raw.settlement_currency_code ?? 'BDT'),
    foreign_amount: asNum(raw.foreign_amount),
    exchange_rate: Number(raw.exchange_rate ?? 1),
    counterparty_name: (raw.counterparty_name as string | null) ?? (raw.to_profile_name as string | null) ?? null,
    related_invoice_no: (raw.related_invoice_no as string | null) ?? null,
    from_profile_id: asNum(raw.from_profile_id),
    to_profile_id: asNum(raw.to_profile_id),
    from_profile_name: (raw.from_profile_name as string | null) ?? null,
    to_profile_name: (raw.to_profile_name as string | null) ?? null,
    description: (raw.description as string | null) ?? null,
    perspective: raw.perspective === 'tenant' ? 'tenant' : 'party',
    kernel_kind: kind,
    reverted_at: (raw.reverted_at as string | null) ?? null,
    revert_reason: (raw.revert_reason as string | null) ?? null,
    is_reversal: raw.is_reversal === true,
    reverses_pays_id: asNum(raw.reverses_pays_id),
  };
}

export function mapKernelPayDetailToPayDetail(
  raw: Record<string, unknown>,
  tenantId: number,
): PayDetail {
  const meta =
    raw.meta && typeof raw.meta === 'object' ? (raw.meta as Record<string, unknown>) : {};
  const metaMethod =
    (meta.method_code as string | null) ??
    (meta.collection_method as string | null) ??
    (meta.instrument_type as string | null) ??
    null;
  const metaNote = (meta.note as string | null) ?? (meta.notes as string | null) ?? null;
  const metaRef =
    (meta.reference as string | null) ?? (meta.instrument_reference as string | null) ?? null;

  const list = mapKernelDeskPayToListRow({
    ...raw,
    source: `kernel_${String(raw.kind ?? raw.kernel_kind ?? 'deposit')}`,
    kernel_kind: raw.kind ?? raw.kernel_kind,
    settlement_currency_code: raw.currency_code ?? raw.settlement_currency_code,
    voided_at: raw.status === 'voided' ? (raw.voided_at ?? raw.created_at) : raw.voided_at,
    amount: raw.books_amount ?? raw.amount,
    method: raw.method ?? metaMethod,
    note: raw.note ?? metaNote,
    reference: raw.reference ?? metaRef,
  });
  const allocations = Array.isArray(raw.allocations)
    ? (raw.allocations as Array<Record<string, unknown>>).map(
        (a, index): PayAllocationRow => ({
          id: asNum(a.settlement_id) ?? Number(a.bill_id) ?? index + 1,
          amount: Number(a.amount ?? a.allocated_amount ?? 0),
          global_invoice_id: Number(a.bill_id),
          invoice_no: (a.invoice_no as string | null) ?? null,
        }),
      )
    : [];
  const allocTotal = allocations.reduce((sum, row) => sum + row.amount, 0);
  const payAmount = Number(list.amount ?? 0);
  const unallocated =
    raw.unallocated_amount != null
      ? Number(raw.unallocated_amount)
      : Math.max(0, Math.round((payAmount - allocTotal) * 100) / 100);

  const bankName =
    (raw.bank_name as string | null) ?? (meta.bank_name as string | null) ?? null;
  const chequeNumber = (meta.cheque_number as string | null) ?? null;
  const chequeDate =
    (meta.cheque_date as string | null) ?? (meta.instrument_date as string | null) ?? null;
  const instruments: PayDetail['instruments'] = metaMethod
    ? [
        {
          id: 0,
          payment_method_code: String(metaMethod).toUpperCase(),
          amount: payAmount,
          reference: metaRef,
          cheque_number: chequeNumber,
          cheque_date: chequeDate,
          bounced_at: null,
          bd_bank_id: asNum(meta.bd_bank_id),
          bd_bank_name: bankName,
        },
      ]
    : [];

  return {
    ...list,
    unallocated_amount: unallocated,
    tenant_id: tenantId,
    customer_group_id: null,
    cashbook_point_id: null,
    cashbook_point_pot_id: asNum((raw.to_bundle as Record<string, unknown> | null)?.bundle_id),
    transaction_rate: asNum(raw.exchange_rate),
    source_currency_code: (raw.currency_code as string | null) ?? null,
    instruments,
    allocations,
  };
}
