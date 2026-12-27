import { supabase } from 'src/boot/supabase';
import type { Json } from 'src/types/database.types';
import type { MoneyKernelCurrency } from '../types/moneyKernelCurrency';
import { MONEY_KERNEL_WRITE_RPC } from './moneyKernelTargets';

const db = supabase as any;

export type RpcCreateBillResponse = {
  bill_id?: number;
  invoice_no?: string;
  status?: string;
  kind?: string;
  total_amount?: number;
  due_amount?: number;
  idempotent?: boolean;
  error?: string;
};

/** Money spine v2 — create bill (optional `auto_issue` on payload). */
const createBill = async (payload: Json): Promise<RpcCreateBillResponse> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.createBill, {
    p_payload: payload,
  });
  if (error) throw error;
  return (data as RpcCreateBillResponse | null) ?? {};
};

const issueBill = async (
  tenantId: number,
  billId: number,
): Promise<RpcCreateBillResponse> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.issueBill, {
    p_tenant_id: tenantId,
    p_bill_id: billId,
  });
  if (error) throw error;
  return (data as RpcCreateBillResponse | null) ?? {};
};

const listCurrencies = async (): Promise<MoneyKernelCurrency[]> => {
  const { data, error } = await db.rpc('list_global_currencies');
  if (error) throw error;
  return Array.isArray(data) ? (data as MoneyKernelCurrency[]) : [];
};

type PotBalancesRpc = {
  rows?: Array<{
    pot_id?: number;
    currency_code?: string;
    amount?: number;
  }>;
};

type PotBalanceRpc = {
  pot_id?: number;
  cashbook_point_id?: number;
  currency_code?: string;
  amount?: number;
  entity_id?: number;
};

const provisionCashbookCurrency = async (
  tenantId: number,
  profileId: number,
  currencyCode: string,
  pointCode = 'main',
  booksRate?: number | null,
): Promise<{ cashbook_account_id?: number; pot_id?: number; cashbook_point_id?: number }> => {
  const { data, error } = await db.rpc('rpc_provision_cashbook_currency', {
    p_tenant_id: tenantId,
    p_profile_id: profileId,
    p_currency_code: currencyCode,
    p_point_code: pointCode,
    p_books_rate: booksRate != null && booksRate > 0 ? booksRate : undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const getPotBalances = async (
  tenantId: number,
  profileIds: number[],
  currencies: string[] | null,
): Promise<PotBalancesRpc> => {
  const { data, error } = await db.rpc('rpc_get_pot_balances', {
    p_tenant_id: tenantId,
    p_entity_type: 'profile',
    p_entity_ids: profileIds,
    p_currencies: currencies ?? undefined,
  });
  if (error) throw error;
  const payload = data as PotBalancesRpc | null;
  return payload ?? { rows: [] };
};

export type ProfileCashbookBundleRpc = {
  bundle_id?: number;
  cash_location_id?: number;
  location_code?: string;
  location_name?: string;
  desk_point_id?: number | null;
  currency_code?: string;
  amount?: number;
  books_rate?: number;
};

const listProfileCashbookBundles = async (
  tenantId: number,
  profileId: number,
): Promise<{ profile_id?: number; bundles?: ProfileCashbookBundleRpc[] }> => {
  const { data, error } = await db.rpc('rpc_list_profile_cashbook_bundles', {
    p_tenant_id: tenantId,
    p_profile_id: profileId,
  });
  if (error) throw error;
  return (data as { profile_id?: number; bundles?: ProfileCashbookBundleRpc[] } | null) ?? {};
};

const closeCashBundle = async (input: {
  tenantId: number;
  profileId: number;
  bundleId: number;
  meta?: Record<string, unknown>;
  idempotencyKey?: string | null;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc('rpc_close_cash_bundle', {
    p_tenant_id: input.tenantId,
    p_profile_id: input.profileId,
    p_bundle_id: input.bundleId,
    p_meta: input.meta ?? {},
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const getPotBalanceById = async (
  tenantId: number,
  potId: number,
): Promise<PotBalanceRpc> => {
  const { data, error } = await db.rpc('rpc_get_pot_balance', {
    p_tenant_id: tenantId,
    p_pot_id: potId,
  });
  if (error) throw error;
  return (data as PotBalanceRpc | null) ?? {};
};

export type PayBillsAllocation = { bill_id: number; amount: number };

export type PayBillsInput = {
  tenantId: number;
  payerProfileId: number;
  fromPotId: number;
  amount: number;
  allocations: PayBillsAllocation[];
  toPotId?: number | null;
  bundleDebits?: Json | null;
  meta?: Record<string, unknown>;
  idempotencyKey?: string | null;
};

const payBills = async (input: PayBillsInput): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.payBills, {
    p_tenant_id: input.tenantId,
    p_payer_profile_id: input.payerProfileId,
    p_from_pot_id: input.fromPotId,
    p_amount: input.amount,
    p_allocations: input.allocations,
    p_to_pot_id: input.toPotId ?? undefined,
    p_bundle_debits: input.bundleDebits ?? null,
    p_meta: input.meta ?? {},
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

export type CollectAndPayBillsInput = Omit<PayBillsInput, 'fromPotId'> & {
  fromPotId?: number | null;
  currencyCode: string;
  collectMeta?: Record<string, unknown>;
  depositAmount?: number | null;
  locationCode?: string | null;
  booksRate?: number | null;
};

const collectAndPayBills = async (
  input: CollectAndPayBillsInput,
): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.collectAndPayBills, {
    p_tenant_id: input.tenantId,
    p_payer_profile_id: input.payerProfileId,
    p_amount: input.amount,
    p_allocations: input.allocations,
    p_currency_code: input.currencyCode,
    p_from_pot_id: input.fromPotId ?? undefined,
    p_to_pot_id: input.toPotId ?? undefined,
    p_bundle_debits: input.bundleDebits ?? null,
    p_meta: input.meta ?? {},
    p_collect_meta: input.collectMeta ?? {},
    p_idempotency_key: input.idempotencyKey ?? undefined,
    p_deposit_amount: input.depositAmount ?? undefined,
    p_location_code: input.locationCode ?? undefined,
    p_books_rate: input.booksRate ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

export type DepositRpcResult = {
  pays_id?: number;
  kind?: string;
  pot_id: number;
  cash_bundle_id: number;
  amount: number;
  currency_code: string;
  books_amount?: number;
  balance_after: number;
  payment_date?: string;
  status?: string;
  idempotent?: boolean;
};

export function parseDepositRpcResult(data: Record<string, unknown>): DepositRpcResult {
  const potId = Number(data.pot_id ?? data.cash_bundle_id);
  if (!Number.isFinite(potId) || potId <= 0) {
    throw new Error('Deposit response missing bundle id.');
  }
  const balanceAfter = Number(data.balance_after);
  if (!Number.isFinite(balanceAfter)) {
    throw new Error('Deposit response missing balance.');
  }
  const amount = Number(data.amount);
  const currencyCode = String(data.currency_code ?? 'BDT').trim().toUpperCase() || 'BDT';
  return {
    pays_id: data.pays_id != null ? Number(data.pays_id) : undefined,
    kind: data.kind != null ? String(data.kind) : undefined,
    pot_id: potId,
    cash_bundle_id: potId,
    amount: Number.isFinite(amount) ? amount : 0,
    currency_code: currencyCode,
    books_amount:
      data.books_amount != null && Number.isFinite(Number(data.books_amount))
        ? Number(data.books_amount)
        : undefined,
    balance_after: balanceAfter,
    payment_date: data.payment_date != null ? String(data.payment_date) : undefined,
    status: data.status != null ? String(data.status) : undefined,
    idempotent: data.idempotent === true,
  };
}

export type DepositBatchRpcResult = {
  deposits: DepositRpcResult[];
  postedCount: number;
  lastDeposit: DepositRpcResult;
  idempotent?: boolean;
};

export function parseDepositBatchRpcResult(data: Record<string, unknown>): DepositBatchRpcResult {
  const rawDeposits = data.deposits;
  const deposits: DepositRpcResult[] = [];
  if (Array.isArray(rawDeposits)) {
    for (const row of rawDeposits) {
      if (row && typeof row === 'object') {
        deposits.push(parseDepositRpcResult(row as Record<string, unknown>));
      }
    }
  }
  const lastRaw = (data.last_deposit ?? deposits[deposits.length - 1]) as
    | Record<string, unknown>
    | undefined;
  const lastDeposit = lastRaw ? parseDepositRpcResult(lastRaw) : deposits[deposits.length - 1];
  if (!lastDeposit) {
    throw new Error('Deposit batch response missing lines.');
  }
  return {
    deposits,
    postedCount: Number(data.posted_count ?? deposits.length),
    lastDeposit,
    idempotent: data.idempotent === true,
  };
}

const depositBatch = async (input: {
  tenantId: number;
  profileId: number;
  currencyCode: string;
  potId?: number | null;
  locationCode?: string | null;
  booksRate?: number | null;
  lines: Array<{ amount: number; meta?: Record<string, unknown> }>;
  batchIdempotencyKey: string;
}): Promise<DepositBatchRpcResult> => {
  const loc =
    input.potId == null && input.locationCode?.trim()
      ? input.locationCode.trim()
      : undefined;
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.depositBatch, {
    p_tenant_id: input.tenantId,
    p_profile_id: input.profileId,
    p_lines: input.lines.map((line) => ({
      amount: line.amount,
      meta: line.meta ?? {},
    })),
    p_batch_idempotency_key: input.batchIdempotencyKey,
    p_currency_code: input.currencyCode,
    p_pot_id: input.potId ?? undefined,
    p_location_code: loc,
    p_books_rate:
      input.booksRate != null && input.booksRate > 0 ? input.booksRate : undefined,
  });
  if (error) throw error;
  return parseDepositBatchRpcResult((data as Record<string, unknown> | null) ?? {});
};

const deposit = async (input: {
  tenantId: number;
  profileId: number;
  amount: number;
  currencyCode: string;
  potId?: number | null;
  locationCode?: string | null;
  booksRate?: number | null;
  meta?: Record<string, unknown>;
  idempotencyKey?: string | null;
}): Promise<DepositRpcResult> => {
  const loc =
    input.potId == null && input.locationCode?.trim()
      ? input.locationCode.trim()
      : undefined;
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.deposit, {
    p_tenant_id: input.tenantId,
    p_profile_id: input.profileId,
    p_amount: input.amount,
    p_currency_code: input.currencyCode,
    p_pot_id: input.potId ?? undefined,
    p_location_code: loc,
    p_books_rate:
      input.booksRate != null && input.booksRate > 0 ? input.booksRate : undefined,
    p_meta: input.meta ?? {},
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return parseDepositRpcResult((data as Record<string, unknown> | null) ?? {});
};

const withdraw = async (input: {
  tenantId: number;
  profileId: number;
  amount: number;
  currencyCode: string;
  potId?: number | null;
  meta?: Record<string, unknown>;
  idempotencyKey?: string | null;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.withdraw, {
    p_tenant_id: input.tenantId,
    p_profile_id: input.profileId,
    p_amount: input.amount,
    p_currency_code: input.currencyCode,
    p_pot_id: input.potId ?? undefined,
    p_meta: input.meta ?? {},
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const voidPays = async (input: {
  tenantId: number;
  paysId: number;
  reason?: string | null;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.voidPays, {
    p_tenant_id: input.tenantId,
    p_pays_id: input.paysId,
    p_reason: input.reason ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const revertPays = async (input: {
  tenantId: number;
  paysId: number;
  reason: string;
  idempotencyKey?: string | null;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.revertPays, {
    p_tenant_id: input.tenantId,
    p_pays_id: input.paysId,
    p_reason: input.reason,
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const transferP2p = async (input: {
  tenantId: number;
  fromPotId: number;
  toPotId: number;
  amount: number;
  meta?: Record<string, unknown>;
  idempotencyKey?: string | null;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.transferP2p, {
    p_tenant_id: input.tenantId,
    p_from_pot_id: input.fromPotId,
    p_to_pot_id: input.toPotId,
    p_amount: input.amount,
    p_meta: input.meta ?? {},
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const transferSameProfile = async (input: {
  tenantId: number;
  fromPotId: number;
  toPotId: number;
  amount: number;
  meta?: Record<string, unknown>;
  idempotencyKey?: string | null;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.transferSameProfile, {
    p_tenant_id: input.tenantId,
    p_from_pot_id: input.fromPotId,
    p_to_pot_id: input.toPotId,
    p_amount: input.amount,
    p_meta: input.meta ?? {},
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const applyDocumentSettlement = async (input: {
  tenantId: number;
  sourceBillId: number;
  targetBillId: number;
  amount: number;
  idempotencyKey?: string | null;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.applyDocumentSettlement, {
    p_tenant_id: input.tenantId,
    p_source_bill_id: input.sourceBillId,
    p_target_bill_id: input.targetBillId,
    p_amount: input.amount,
    p_idempotency_key: input.idempotencyKey ?? undefined,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const writeOffBill = async (input: {
  tenantId: number;
  billId: number;
  amount: number;
  reason: string;
}): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.writeOffBill, {
    p_tenant_id: input.tenantId,
    p_bill_id: input.billId,
    p_amount: input.amount,
    p_reason: input.reason,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const voidKernelBill = async (
  tenantId: number,
  billId: number,
  reason?: string | null,
  reversePayments = true,
): Promise<Record<string, unknown>> => {
  const { data, error } = await db.rpc(MONEY_KERNEL_WRITE_RPC.voidBill, {
    p_tenant_id: tenantId,
    p_bill_id: billId,
    p_reason: reason ?? undefined,
    p_reverse_payments: reversePayments,
  });
  if (error) throw error;
  return (data as Record<string, unknown> | null) ?? {};
};

const updateDraftBillV2 = async (
  tenantId: number,
  billId: number,
  payload: Json,
): Promise<RpcCreateBillResponse> => {
  const { data, error } = await db.rpc('rpc_update_draft_bill_v2', {
    p_tenant_id: tenantId,
    p_bill_id: billId,
    p_payload: payload,
  });
  if (error) throw error;
  return (data as RpcCreateBillResponse | null) ?? {};
};

export type UpdateDraftBillDiscountsResult = {
  bill_id?: number;
  subtotal_amount?: number;
  discount_amount?: number;
  total_amount?: number;
  due_amount?: number;
};

const updateDraftBillDiscounts = async (
  tenantId: number,
  billId: number,
  params: {
    billDiscountAmount?: number | null;
    lineDiscounts?: Array<{ line_id: number; line_discount_amount: number }> | null;
  },
): Promise<UpdateDraftBillDiscountsResult> => {
  const { data, error } = await db.rpc('rpc_update_draft_bill_discounts', {
    p_tenant_id: tenantId,
    p_bill_id: billId,
    ...(params.billDiscountAmount !== undefined
      ? { p_bill_discount_amount: params.billDiscountAmount }
      : {}),
    ...(params.lineDiscounts !== undefined
      ? { p_line_discounts: params.lineDiscounts as unknown as Json }
      : {}),
  });
  if (error) throw error;
  return (data as UpdateDraftBillDiscountsResult | null) ?? {};
};

const createCashLocation = async (input: {
  tenantId: number;
  profileId: number;
  name: string;
  code?: string | null;
  defaultCurrencyCode?: string | null;
}): Promise<{
  id: number;
  cashbook_id: number;
  code: string;
  name: string;
  is_active: boolean;
  default_currency_code?: string | null;
}> => {
  const { data, error } = await db.rpc('rpc_create_cash_location', {
    p_tenant_id: input.tenantId,
    p_profile_id: input.profileId,
    p_name: input.name,
    ...(input.code != null ? { p_code: input.code } : {}),
    ...(input.defaultCurrencyCode != null && input.defaultCurrencyCode.trim()
      ? { p_default_currency_code: input.defaultCurrencyCode.trim().toUpperCase() }
      : {}),
  });
  if (error) throw error;
  return data as {
    id: number;
    cashbook_id: number;
    code: string;
    name: string;
    is_active: boolean;
    default_currency_code?: string | null;
  };
};

const updateCashLocation = async (input: {
  tenantId: number;
  locationId: number;
  name: string;
  defaultCurrencyCode?: string | null;
}): Promise<{
  id: number;
  cashbook_id: number;
  code: string;
  name: string;
  is_active: boolean;
  default_currency_code?: string | null;
}> => {
  const { data, error } = await db.rpc('rpc_update_cash_location', {
    p_tenant_id: input.tenantId,
    p_location_id: input.locationId,
    p_name: input.name,
    p_default_currency_code:
      input.defaultCurrencyCode != null && input.defaultCurrencyCode.trim()
        ? input.defaultCurrencyCode.trim().toUpperCase()
        : undefined,
  });
  if (error) throw error;
  return data as {
    id: number;
    cashbook_id: number;
    code: string;
    name: string;
    is_active: boolean;
    default_currency_code?: string | null;
  };
};

const deleteCashLocation = async (input: {
  tenantId: number;
  locationId: number;
}): Promise<void> => {
  const { error } = await db.rpc('rpc_delete_cash_location', {
    p_tenant_id: input.tenantId,
    p_location_id: input.locationId,
  });
  if (error) throw error;
};

export const moneyKernelRepository = {
  createBill,
  issueBill,
  updateDraftBillV2,
  updateDraftBillDiscounts,
  listCurrencies,
  provisionCashbookCurrency,
  createCashLocation,
  updateCashLocation,
  deleteCashLocation,
  getPotBalances,
  getPotBalanceById,
  payBills,
  collectAndPayBills,
  deposit,
  depositBatch,
  withdraw,
  voidPays,
  revertPays,
  listProfileCashbookBundles,
  closeCashBundle,
  transferP2p,
  transferSameProfile,
  applyDocumentSettlement,
  writeOffBill,
  voidKernelBill,
};
