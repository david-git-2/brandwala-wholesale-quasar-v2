import { supabase } from 'src/boot/supabase';
import { cashbookPointCodeFromName, uniqueCashbookPointCode } from '../utils/cashbookPointCode';
import type { PayListRow } from '../repositories/paysRepository';

export type CashbookEntityType = 'customer' | 'courier' | 'vendor' | 'cargo_company' | 'investor';

export type CashbookEntityRow = {
  entity_id: number;
  entity_type: string;
  name: string;
  code: string | null;
  caption: string | null;
  available_balance: number;
  pending_balance: number;
  locked_balance: number;
  total_balance: number;
  currency_code?: string | null;
  /** courier_services.id when entity_type is courier */
  source_uuid?: string | null;
};

export const cashbookEntityRowKey = (row: CashbookEntityRow): string =>
  `${row.entity_type}-${row.entity_id}-${(row.currency_code ?? 'BDT').toUpperCase()}`;

export type CashbookPartyDetail = {
  name: string;
  caption: string | null;
  code: string | null;
  available_balance: number;
  pending_balance: number;
  locked_balance: number;
  total_balance: number;
  account_class?: string | null;
};

export type CashbookPointRow = {
  id: number;
  cashbook_account_id: number;
  tenant_id: number;
  code: string;
  name: string;
  is_active: boolean;
  default_currency_code?: string | null;
};

export type CashbookPointPotRow = {
  id: number;
  cashbook_point_id: number;
  tenant_id: number;
  currency_code: string;
  amount: number;
};

export type CashbookLedgerRow = {
  id: string;
  type: string;
  amount: number;
  balance_after: number | null;
  source_type: string | null;
  source_id: string | null;
  created_at: string;
  is_reversal: boolean;
  metadata: Record<string, unknown> | null;
  cashbook_point_id: number | null;
  cashbook_point_name: string | null;
};

const parseDetail = (data: unknown): CashbookPartyDetail => {
  const payload = (data ?? {}) as {
    success?: boolean;
    error?: string;
    entity?: { name?: string; caption?: string; code?: string };
    account?: {
      available_balance?: number;
      pending_balance?: number;
      locked_balance?: number;
      total_balance?: number;
      account_class?: string;
    };
  };
  if (payload.success === false) {
    throw new Error(payload.error || 'Could not load cashbook party.');
  }
  return {
    name: payload.entity?.name ?? '—',
    caption: payload.entity?.caption ?? null,
    code: payload.entity?.code ?? null,
    available_balance: Number(payload.account?.available_balance ?? 0),
    pending_balance: Number(payload.account?.pending_balance ?? 0),
    locked_balance: Number(payload.account?.locked_balance ?? 0),
    total_balance: Number(payload.account?.total_balance ?? 0),
    account_class: payload.account?.account_class ?? null,
  };
};

const mapListEntityRow = (
  row: CashbookEntityRow & { source_uuid?: string | null },
): CashbookEntityRow => ({
  entity_id: Number(row.entity_id),
  entity_type: row.entity_type,
  name: row.name,
  code: row.code ?? null,
  caption: row.caption ?? null,
  available_balance: Number(row.available_balance ?? 0),
  pending_balance: Number(row.pending_balance ?? 0),
  locked_balance: Number(row.locked_balance ?? 0),
  total_balance: Number(row.total_balance ?? 0),
  currency_code: row.currency_code ? String(row.currency_code).toUpperCase() : 'BDT',
  source_uuid: row.source_uuid ?? null,
});

const resolveListCurrencyRpcArg = (currencyCode?: string | null): string | null => {
  if (currencyCode === undefined) return 'BDT';
  if (currencyCode === null) return null;
  const trimmed = currencyCode.trim();
  return trimmed ? trimmed.toUpperCase() : null;
};

const listEntities = async (params: {
  tenantId: number;
  entityType: CashbookEntityType;
  search?: string;
  limit?: number;
  offset?: number;
  /** Omit = BDT only; null = every currency with open lot balance */
  currencyCode?: string | null;
}): Promise<CashbookEntityRow[]> => {
  const { data, error } = await supabase.rpc('list_cashbook_entities_for_staff', {
    p_tenant_id: params.tenantId,
    p_entity_type: params.entityType,
    p_search: params.search ?? null,
    p_limit: params.limit ?? 100,
    p_offset: params.offset ?? 0,
    p_currency_code: resolveListCurrencyRpcArg(params.currencyCode),
  });
  if (error) throw error;
  return ((data as Array<CashbookEntityRow & { source_uuid?: string | null }> | null) ?? []).map(
    mapListEntityRow,
  );
};

const listTenantCashRows = async (
  tenantId: number,
  booksTenantId: number,
  currencyCode?: string | null,
): Promise<CashbookEntityRow[]> => {
  const { data, error } = await supabase.rpc('list_tenant_cashbook_currency_rows_for_staff', {
    p_tenant_id: tenantId,
    p_books_tenant_id: booksTenantId,
    p_currency_code: resolveListCurrencyRpcArg(currencyCode),
  });
  if (error) throw error;
  const payload = (data as { rows?: Array<Record<string, unknown>> | null } | null) ?? {};
  const rows = payload.rows ?? [];
  return rows.map((row) =>
    mapListEntityRow(row as CashbookEntityRow & { source_uuid?: string | null }),
  );
};

const getTenantCashRow = async (tenantId: number, booksTenantId: number): Promise<CashbookEntityRow> => {
  const rows = await listTenantCashRows(tenantId, booksTenantId, 'BDT');
  if (rows[0]) return rows[0];
  const detail = await getPartyDetail(tenantId, 'tenant', booksTenantId);
  return {
    entity_id: booksTenantId,
    entity_type: 'tenant',
    name: detail.name,
    code: detail.code,
    caption: detail.caption ?? 'Company cash pool',
    available_balance: detail.available_balance,
    pending_balance: detail.pending_balance,
    locked_balance: detail.locked_balance,
    total_balance: detail.total_balance,
    currency_code: 'BDT',
  };
};

export type CashbookPaymentProfileBundle = {
  detail: CashbookPartyDetail;
  dueTotal: number;
  ledger: CashbookLedgerRow[];
  pays: PayListRow[];
};

const mapLedgerJsonRow = (row: Record<string, unknown>): CashbookLedgerRow => ({
  id: String(row.id ?? ''),
  type: String(row.type ?? ''),
  amount: Number(row.amount ?? 0),
  balance_after: row.balance_after == null ? null : Number(row.balance_after),
  source_type: (row.source_type as string | null) ?? null,
  source_id: (row.source_id as string | null) ?? null,
  created_at: String(row.created_at ?? ''),
  is_reversal: Boolean(row.is_reversal),
  metadata: (row.metadata as Record<string, unknown> | null) ?? null,
  cashbook_point_id: row.cashbook_point_id == null ? null : Number(row.cashbook_point_id),
  cashbook_point_name: (row.cashbook_point_name as string | null) ?? null,
});

const mapPayJsonRow = (row: Record<string, unknown>): PayListRow => ({
  id: Number(row.id),
  payment_date: String(row.payment_date ?? ''),
  amount: Number(row.amount ?? 0),
  unallocated_amount: Number(row.unallocated_amount ?? 0),
  source: String(row.source ?? ''),
  direction: row.direction === 'out' ? 'out' : row.direction === 'in' ? 'in' : undefined,
  counterparty_name: (row.counterparty_name as string | null) ?? null,
  cashbook_point_id: row.cashbook_point_id == null ? null : Number(row.cashbook_point_id),
  cashbook_point_name: (row.cashbook_point_name as string | null) ?? null,
  method: (row.method as string | null) ?? null,
  reference: (row.reference as string | null) ?? null,
  note: (row.note as string | null) ?? null,
  voided_at: (row.voided_at as string | null) ?? null,
  profile_id: row.profile_id == null ? null : Number(row.profile_id),
  profile_name: (row.profile_name as string | null) ?? null,
  shop_order_id: row.shop_order_id == null ? null : Number(row.shop_order_id),
  settlement_currency_code: String(row.settlement_currency_code ?? 'BDT'),
  foreign_amount: row.foreign_amount == null ? null : Number(row.foreign_amount),
  exchange_rate: Number(row.exchange_rate ?? 1),
  related_invoice_no: (row.related_invoice_no as string | null) ?? null,
  perspective:
    row.perspective === 'tenant' || row.perspective === 'party'
      ? row.perspective
      : undefined,
});

const parsePaymentProfileBundle = (data: unknown): CashbookPaymentProfileBundle => {
  const payload = (data ?? {}) as {
    success?: boolean;
    error?: string;
    due_total?: number;
    ledger?: unknown[];
    pays?: unknown[];
  };
  if (payload.success === false) {
    throw new Error(payload.error || 'Could not load payment profile.');
  }
  const detail = parseDetail(data);
  const ledger = ((payload.ledger as Record<string, unknown>[] | null) ?? []).map(mapLedgerJsonRow);
  const pays = ((payload.pays as Record<string, unknown>[] | null) ?? []).map(mapPayJsonRow);
  return {
    detail,
    dueTotal: Number(payload.due_total ?? 0),
    ledger,
    pays,
  };
};

const getPartyDetail = async (
  tenantId: number,
  entityType: string,
  entityId: number,
): Promise<CashbookPartyDetail> => {
  const { data, error } = await supabase.rpc('get_cashbook_detail_for_staff', {
    p_tenant_id: tenantId,
    p_entity_type: entityType,
    p_entity_id: entityId,
    p_currency_code: 'BDT',
  });
  if (error) throw error;
  return parseDetail(data);
};

const getPaymentProfileForStaff = async (params: {
  tenantId: number;
  entityType: string;
  entityId: number;
  ledgerLimit?: number;
  paysLimit?: number;
}): Promise<CashbookPaymentProfileBundle> => {
  const { data, error } = await supabase.rpc('get_payment_profile_for_staff', {
    p_tenant_id: params.tenantId,
    p_entity_type: params.entityType,
    p_entity_id: params.entityId,
    p_currency_code: 'BDT',
    p_ledger_limit: params.ledgerLimit ?? 50,
    p_pays_limit: params.paysLimit ?? 50,
  });
  if (error) throw error;
  return parsePaymentProfileBundle(data);
};

const listLedger = async (params: {
  tenantId: number;
  entityType: string;
  entityId: number;
  search?: string;
  limit?: number;
  offset?: number;
}): Promise<CashbookLedgerRow[]> => {
  const { data, error } = await supabase.rpc('list_cashbook_ledger_for_staff', {
    p_tenant_id: params.tenantId,
    p_entity_type: params.entityType,
    p_entity_id: params.entityId,
    p_search: params.search ?? null,
    p_limit: params.limit ?? 50,
    p_offset: params.offset ?? 0,
  });
  if (error) throw error;
  return ((data as CashbookLedgerRow[] | null) ?? []).map((row) => ({
    id: String(row.id),
    type: row.type,
    amount: Number(row.amount),
    balance_after: row.balance_after == null ? null : Number(row.balance_after),
    source_type: row.source_type,
    source_id: row.source_id,
    created_at: row.created_at,
    is_reversal: Boolean(row.is_reversal),
    metadata: (row.metadata as Record<string, unknown> | null) ?? null,
    cashbook_point_id: row.cashbook_point_id == null ? null : Number(row.cashbook_point_id),
    cashbook_point_name: row.cashbook_point_name ?? null,
  }));
};

const findCashbookAccountId = async (params: {
  booksTenantId: number;
  entityType: string;
  entityId: number;
  currencyCode?: string;
}): Promise<number | null> => {
  const entityId = params.entityType === 'tenant' ? params.booksTenantId : params.entityId;
  const { data, error } = await supabase
    .from('cashbook_accounts')
    .select('id')
    .eq('tenant_id', params.booksTenantId)
    .eq('entity_type', params.entityType)
    .eq('entity_id', entityId)
    .eq('currency_code', params.currencyCode ?? 'BDT')
    .maybeSingle();
  if (error) throw error;
  return data?.id ?? null;
};

const findCashbookAccountIdByProfile = async (
  booksTenantId: number,
  profileId: number,
): Promise<number | null> => {
  const { data, error } = await supabase
    .from('cashbook_accounts')
    .select('id')
    .eq('tenant_id', booksTenantId)
    .eq('profile_id', profileId)
    .maybeSingle();
  if (error) throw error;
  return data?.id ?? null;
};

/** Mirrors `public._kernel_cashbook_axes_for_profile` for client account lookup. */
const cashbookAxesForProfile = (
  profile: { profile_type: string; subject_id: number },
  profileId: number,
): { entityType: string; entityId: number } => {
  switch (profile.profile_type) {
    case 'tenant':
      return { entityType: 'tenant', entityId: profile.subject_id };
    case 'vendor':
      return { entityType: 'vendor', entityId: profile.subject_id };
    case 'cargo':
      return { entityType: 'cargo_company', entityId: profile.subject_id };
    case 'courier':
      return { entityType: 'courier', entityId: profile.subject_id };
    case 'investor':
      return { entityType: 'investor', entityId: profile.subject_id };
    case 'customer':
    default:
      return { entityType: 'customer', entityId: profileId };
  }
};

/** Profile id first; fall back to legacy entity-keyed cashbook_accounts (see ensure_cashbook_account_for_profile). */
const resolveCashbookAccountIdForProfile = async (
  booksTenantId: number,
  profileId: number,
): Promise<number | null> => {
  const byProfile = await findCashbookAccountIdByProfile(booksTenantId, profileId);
  if (byProfile) return byProfile;

  const { data: profile, error } = await supabase
    .from('profiles')
    .select('profile_type, subject_id, tenant_id')
    .eq('id', profileId)
    .maybeSingle();
  if (error) throw error;
  if (!profile) return null;

  const { entityType, entityId } = cashbookAxesForProfile(profile, profileId);

  const { data: accounts, error: accError } = await supabase
    .from('cashbook_accounts')
    .select('id, currency_code')
    .eq('tenant_id', booksTenantId)
    .eq('entity_type', entityType)
    .eq('entity_id', entityId)
    .order('currency_code', { ascending: true });
  if (accError) throw accError;
  if (!accounts?.length) return null;
  const bdt = accounts.find((a) => a.currency_code === 'BDT');
  return (bdt ?? accounts[0]).id;
};

export type CashbookLegAccountPrep = {
  accountId: number;
  defaultPotId: number | null;
};

/** Ensures main point + currency pot and default pointers (DB: ensure_cashbook_account_for_profile). */
const ensureCashbookAccountForProfile = async (
  profileId: number,
  currencyCode: string,
): Promise<number> => {
  const ccy = currencyCode.trim().toUpperCase() || 'BDT';
  const { data, error } = await supabase.rpc('ensure_cashbook_account_for_profile', {
    p_profile_id: profileId,
    p_currency_code: ccy,
  });
  if (error) throw error;
  if (data == null) {
    throw new Error('ensure_cashbook_account_for_profile returned no account id');
  }
  return data;
};

const getCashbookAccountDefaultPotId = async (cashbookAccountId: number): Promise<number | null> => {
  const { data, error } = await supabase
    .from('cashbook_accounts')
    .select('default_cashbook_point_pot_id')
    .eq('id', cashbookAccountId)
    .maybeSingle();
  if (error) throw error;
  return data?.default_cashbook_point_pot_id ?? null;
};

const prepareCashbookLegForProfile = async (
  profileId: number,
  currencyCode: string,
): Promise<CashbookLegAccountPrep> => {
  const accountId = await ensureCashbookAccountForProfile(profileId, currencyCode);
  const defaultPotId = await getCashbookAccountDefaultPotId(accountId);
  return { accountId, defaultPotId };
};

const listCashbookPoints = async (cashbookAccountId: number): Promise<CashbookPointRow[]> => {
  const { data, error } = await supabase
    .from('cashbook_points')
    .select('id, cashbook_account_id, tenant_id, code, name, is_active')
    .eq('cashbook_account_id', cashbookAccountId)
    .order('name', { ascending: true });
  if (error) throw error;
  return (data ?? []).map((row) => ({
    id: row.id,
    cashbook_account_id: row.cashbook_account_id,
    tenant_id: row.tenant_id,
    code: row.code,
    name: row.name,
    is_active: row.is_active,
  }));
};

const listPointCodes = async (cashbookAccountId: number, excludePointId?: number): Promise<Set<string>> => {
  const { data, error } = await supabase
    .from('cashbook_points')
    .select('id, code')
    .eq('cashbook_account_id', cashbookAccountId);
  if (error) throw error;
  const taken = new Set<string>();
  for (const row of data ?? []) {
    if (excludePointId != null && row.id === excludePointId) continue;
    taken.add(row.code);
  }
  return taken;
};

const resolvePointCode = async (
  cashbookAccountId: number,
  name: string,
  excludePointId?: number,
): Promise<string> => {
  const taken = await listPointCodes(cashbookAccountId, excludePointId);
  const base = cashbookPointCodeFromName(name);
  return uniqueCashbookPointCode(base, taken);
};

const normalizePotCurrencyCodes = (codes: string[]): string[] => {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const raw of codes) {
    const code = raw.trim().toUpperCase();
    if (!code || seen.has(code)) continue;
    seen.add(code);
    out.push(code);
  }
  if (!out.length) {
    throw new Error('Add at least one currency pot.');
  }
  return out;
};

const mapPointPotRow = (row: {
  id: number;
  cashbook_point_id: number;
  tenant_id: number;
  currency_code: string;
  amount: number | string | null;
}): CashbookPointPotRow => ({
  id: row.id,
  cashbook_point_id: row.cashbook_point_id,
  tenant_id: row.tenant_id,
  currency_code: row.currency_code,
  amount: Number(row.amount ?? 0),
});

const parsePointPotsRpc = (data: unknown): CashbookPointPotRow[] => {
  const payload = (data ?? {}) as { pots?: Array<Record<string, unknown>> };
  return (payload.pots ?? []).map((row) =>
    mapPointPotRow({
      id: Number(row.id),
      cashbook_point_id: Number(row.cashbook_point_id),
      tenant_id: Number(row.tenant_id),
      currency_code: String(row.currency_code ?? ''),
      amount: row.amount as number | string | null,
    }),
  );
};

const listCashbookPointPots = async (
  tenantId: number,
  pointId: number,
): Promise<CashbookPointPotRow[]> => {
  return listCashbookPointPotsForPoints(tenantId, [pointId]);
};

const listCashbookPointPotsForPoints = async (
  tenantId: number,
  pointIds: number[],
): Promise<CashbookPointPotRow[]> => {
  if (!tenantId || !pointIds.length) return [];
  const { data, error } = await supabase.rpc('list_cashbook_point_pots_for_staff', {
    p_tenant_id: tenantId,
    p_point_ids: pointIds,
  });
  if (error) throw error;
  return parsePointPotsRpc(data);
};

const syncCashbookPointPots = async (
  tenantId: number,
  pointId: number,
  currencyCodes: string[],
): Promise<void> => {
  const codes = normalizePotCurrencyCodes(currencyCodes);
  const { data, error } = await supabase.rpc('sync_cashbook_point_pots_for_staff', {
    p_tenant_id: tenantId,
    p_point_id: pointId,
    p_currency_codes: codes,
  });
  if (error) throw error;
  const payload = (data ?? {}) as { success?: boolean; error?: string };
  if (payload.success === false) {
    throw new Error(payload.error || 'Could not sync currency pots.');
  }
};

const createCashbookPoint = async (input: {
  tenantId: number;
  cashbookAccountId: number;
  name: string;
  currencyCodes: string[];
}): Promise<number> => {
  const code = await resolvePointCode(input.cashbookAccountId, input.name);
  const { data, error } = await supabase
    .from('cashbook_points')
    .insert({
      tenant_id: input.tenantId,
      cashbook_account_id: input.cashbookAccountId,
      code,
      name: input.name.trim(),
      is_active: true,
    })
    .select('id')
    .single();
  if (error) throw error;
  const pointId = data?.id;
  if (!pointId) throw new Error('Could not create cash point.');
  await syncCashbookPointPots(input.tenantId, pointId, input.currencyCodes);
  return pointId;
};

const updateCashbookPoint = async (
  pointId: number,
  cashbookAccountId: number,
  patch: Partial<Pick<CashbookPointRow, 'name' | 'code' | 'is_active'>>,
): Promise<void> => {
  const payload: Record<string, unknown> = { ...patch, updated_at: new Date().toISOString() };
  if (patch.name) {
    payload.code = await resolvePointCode(cashbookAccountId, patch.name, pointId);
  }
  const { error } = await supabase.from('cashbook_points').update(payload).eq('id', pointId);
  if (error) throw error;
};

const deleteCashbookPoint = async (tenantId: number, pointId: number): Promise<void> => {
  const { data, error } = await supabase.rpc('delete_cashbook_point_for_staff', {
    p_tenant_id: tenantId,
    p_point_id: pointId,
  });
  if (error) throw error;
  const payload = (data ?? {}) as { success?: boolean; error?: string };
  if (payload.success === false) {
    throw new Error(payload.error || 'Could not delete cash point.');
  }
};

const transferCashbookPoint = async (params: {
  tenantId: number;
  fromPointId: number;
  toPointId: number;
  currencyCode: string;
  amount: number;
  note?: string | null;
}) => {
  const { data, error } = await supabase.rpc('transfer_cashbook_point', {
    p_tenant_id: params.tenantId,
    p_from_point_id: params.fromPointId,
    p_to_point_id: params.toPointId,
    p_currency_code: params.currencyCode,
    p_amount: params.amount,
    p_note: params.note ?? null,
  });
  if (error) throw error;
  const payload = (data ?? {}) as { success?: boolean; error?: string };
  if (payload.success === false) {
    throw new Error(payload.error || 'Could not transfer cash.');
  }
  return payload;
};

const listBooksExchangeRates = async (params: {
  tenantId: number;
  quoteCurrencyCode?: string | null;
  limit?: number;
}) => {
  const { data, error } = await supabase.rpc('list_books_exchange_rates', {
    p_tenant_id: params.tenantId,
    p_quote_currency_code: params.quoteCurrencyCode ?? null,
    p_limit: params.limit ?? 20,
  });
  if (error) throw error;
  return (data ?? []) as Array<{
    id: number;
    base_currency_code: string;
    quote_currency_code: string;
    rate: number;
    rate_date: string;
  }>;
};

export type ProfileActivityKind = 'payments' | 'custody' | 'bills';

export type ProfileActivityResult = {
  kind: ProfileActivityKind;
  items: unknown[];
  nextCursor: string | null;
};

export type ProfileKernelPayBundleDetail = {
  bundle_id?: number;
  location_code?: string;
  location_name?: string;
  currency_code?: string;
  amount?: number;
};

export type ProfileKernelPayAllocation = {
  bill_id: number;
  invoice_no: string | null;
  amount: number;
};

export type ProfileKernelPayPairedDeposit = {
  id: number;
  amount: number;
  currency_code: string;
  books_amount: number;
  books_rate: number;
  to_profile_id: number | null;
  to_profile_name: string | null;
  to_bundle: ProfileKernelPayBundleDetail | null;
  to_balance_after: number | null;
  method_code: string | null;
  source: string | null;
};

export type ProfileKernelPayDetail = {
  success: boolean;
  error?: string;
  id: number;
  kind: string;
  status: string;
  payment_date: string;
  created_at: string;
  amount: number;
  books_amount: number;
  currency_code: string;
  books_rate: number;
  exchange_rate: number;
  from_profile_id: number | null;
  to_profile_id: number | null;
  from_profile_name: string | null;
  to_profile_name: string | null;
  from_bundle: ProfileKernelPayBundleDetail | null;
  to_bundle: ProfileKernelPayBundleDetail | null;
  from_balance_after: number | null;
  to_balance_after: number | null;
  meta: Record<string, unknown>;
  refs: Record<string, unknown>;
  reverted_at: string | null;
  revert_reason: string | null;
  is_reversal: boolean;
  reverses_pays_id: number | null;
  bank_name: string | null;
  allocations: ProfileKernelPayAllocation[];
  paired_deposit?: ProfileKernelPayPairedDeposit | null;
};

const listProfileActivity = async (params: {
  tenantId: number;
  entityType: string;
  entityId: number;
  kind: ProfileActivityKind;
  limit?: number;
  cursor?: string | null;
}): Promise<ProfileActivityResult> => {
  const { data, error } = await supabase.rpc('list_profile_activity_for_staff', {
    p_tenant_id: params.tenantId,
    p_entity_type: params.entityType,
    p_entity_id: params.entityId,
    p_kind: params.kind,
    p_limit: params.limit ?? 50,
    p_cursor: params.cursor ?? null,
  });
  if (error) throw error;
  const payload = (data ?? {}) as {
    success?: boolean;
    error?: string;
    kind?: ProfileActivityKind;
    items?: unknown[];
    next_cursor?: string | null;
  };
  if (payload.success === false) {
    throw new Error(payload.error || 'Could not load profile activity.');
  }
  return {
    kind: (payload.kind as ProfileActivityKind) ?? params.kind,
    items: payload.items ?? [],
    nextCursor: payload.next_cursor ?? null,
  };
};

const getProfileKernelPayDetail = async (
  tenantId: number,
  paysId: number,
): Promise<ProfileKernelPayDetail> => {
  const { data, error } = await supabase.rpc('get_profile_kernel_pay_detail_for_staff', {
    p_tenant_id: tenantId,
    p_pays_id: paysId,
  });
  if (error) throw error;
  const payload = (data ?? {}) as ProfileKernelPayDetail & { success?: boolean; error?: string };
  if (payload.success === false) {
    throw new Error(payload.error || 'Could not load payment detail.');
  }
  return payload;
};

export const cashbookRepository = {
  listEntities,
  listTenantCashRows,
  getTenantCashRow,
  getPartyDetail,
  getPaymentProfileForStaff,
  listProfileActivity,
  getProfileKernelPayDetail,
  listLedger,
  findCashbookAccountId,
  findCashbookAccountIdByProfile,
  resolveCashbookAccountIdForProfile,
  ensureCashbookAccountForProfile,
  prepareCashbookLegForProfile,
  listCashbookPoints,
  listCashbookPointPots,
  listCashbookPointPotsForPoints,
  syncCashbookPointPots,
  createCashbookPoint,
  updateCashbookPoint,
  deleteCashbookPoint,
  transferCashbookPoint,
  listBooksExchangeRates,
};
