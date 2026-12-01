import { supabase } from 'src/boot/supabase';

export type BillBundleStatus = 'open' | 'closed' | 'voided' | 'rolled_over';

export type RolloverBillBundleResult = {
  source_bundle_id: number;
  source_status: BillBundleStatus;
  target_bundle: KernelBillBundleDetail;
  rolled_over_bill_ids: number[];
};

export type KernelBillBundle = {
  id: number;
  bundle_no: string | null;
  bundle_kind: string;
  title: string | null;
  status: BillBundleStatus;
  counterparty_profile_id: number | null;
  currency_code: string;
  meta: Record<string, unknown>;
  note: string | null;
  created_at: string;
  updated_at: string;
};

export type KernelBillBundleListItem = KernelBillBundle & {
  bill_count: number;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  written_off_amount: number;
};

export type KernelBillBundleSummary = {
  bill_count: number;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  written_off_amount: number;
};

export type KernelBillBundleBillItem = {
  bundle_item_id: number;
  sort_order: number;
  bill_id: number;
  kind: string;
  status: string;
  invoice_no: string | null;
  invoice_date: string | null;
  currency_code: string;
  total_amount: number;
  paid_amount: number;
  due_amount: number;
  written_off_amount: number;
  note: string | null;
  meta: Record<string, unknown>;
};

export type KernelBillBundleDetail = {
  bundle: KernelBillBundle;
  summary: KernelBillBundleSummary;
  bills: KernelBillBundleBillItem[];
};

function parseBundle(raw: unknown): KernelBillBundle {
  const row = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>;
  return {
    id: Number(row.id),
    bundle_no: typeof row.bundle_no === 'string' ? row.bundle_no : null,
    bundle_kind: typeof row.bundle_kind === 'string' ? row.bundle_kind : 'general',
    title: typeof row.title === 'string' ? row.title : null,
    status: (typeof row.status === 'string' ? row.status : 'open') as BillBundleStatus,
    counterparty_profile_id:
      row.counterparty_profile_id == null ? null : Number(row.counterparty_profile_id),
    currency_code: typeof row.currency_code === 'string' ? row.currency_code : 'BDT',
    meta: (row.meta && typeof row.meta === 'object' ? row.meta : {}) as Record<string, unknown>,
    note: typeof row.note === 'string' ? row.note : null,
    created_at: typeof row.created_at === 'string' ? row.created_at : '',
    updated_at: typeof row.updated_at === 'string' ? row.updated_at : '',
  };
}

function parseBundleDetail(raw: unknown): KernelBillBundleDetail {
  const obj = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>;
  const sumRaw = (obj.summary && typeof obj.summary === 'object' ? obj.summary : {}) as Record<
    string,
    unknown
  >;
  const billsRaw = Array.isArray(obj.bills) ? obj.bills : [];
  return {
    bundle: parseBundle(obj.bundle),
    summary: {
      bill_count: Number(sumRaw.bill_count ?? 0),
      total_amount: Number(sumRaw.total_amount ?? 0),
      paid_amount: Number(sumRaw.paid_amount ?? 0),
      due_amount: Number(sumRaw.due_amount ?? 0),
      written_off_amount: Number(sumRaw.written_off_amount ?? 0),
    },
    bills: billsRaw.map((item) => {
      const r = (item && typeof item === 'object' ? item : {}) as Record<string, unknown>;
      return {
        bundle_item_id: Number(r.bundle_item_id ?? 0),
        sort_order: Number(r.sort_order ?? 0),
        bill_id: Number(r.bill_id ?? 0),
        kind: typeof r.kind === 'string' ? r.kind : '',
        status: typeof r.status === 'string' ? r.status : '',
        invoice_no: typeof r.invoice_no === 'string' ? r.invoice_no : null,
        invoice_date: typeof r.invoice_date === 'string' ? r.invoice_date : null,
        currency_code: typeof r.currency_code === 'string' ? r.currency_code : 'BDT',
        total_amount: Number(r.total_amount ?? 0),
        paid_amount: Number(r.paid_amount ?? 0),
        due_amount: Number(r.due_amount ?? 0),
        written_off_amount: Number(r.written_off_amount ?? 0),
        note: typeof r.note === 'string' ? r.note : null,
        meta: (r.meta && typeof r.meta === 'object' ? r.meta : {}) as Record<string, unknown>,
      };
    }),
  };
}

export const billBundleRepository = {
  async listBundles(params: {
    tenantId: number;
    bundleKind?: string | null;
    counterpartyProfileId?: number | null;
    status?: BillBundleStatus | null;
    limit?: number;
  }): Promise<KernelBillBundleListItem[]> {
    const { data, error } = await supabase.rpc('rpc_list_bill_bundles', {
      p_tenant_id: params.tenantId,
      p_bundle_kind: params.bundleKind ?? undefined,
      p_counterparty_profile_id: params.counterpartyProfileId ?? undefined,
      p_status: params.status ?? undefined,
      p_limit: params.limit ?? 100,
    });
    if (error) throw error;
    const rows = Array.isArray(data) ? data : [];
    return rows.map((raw) => {
      const r = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>;
      return {
        ...parseBundle(r),
        bill_count: Number(r.bill_count ?? 0),
        total_amount: Number(r.total_amount ?? 0),
        paid_amount: Number(r.paid_amount ?? 0),
        due_amount: Number(r.due_amount ?? 0),
        written_off_amount: Number(r.written_off_amount ?? 0),
      };
    });
  },

  async getBundle(tenantId: number, bundleId: number): Promise<KernelBillBundleDetail> {
    const { data, error } = await supabase.rpc('rpc_get_bill_bundle', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
    });
    if (error) throw error;
    return parseBundleDetail(data);
  },

  async createBundle(params: {
    tenantId: number;
    bundleKind?: string;
    title?: string | null;
    counterpartyProfileId?: number | null;
    currencyCode?: string;
    billIds?: number[];
    note?: string | null;
    meta?: Record<string, unknown>;
  }): Promise<KernelBillBundleDetail> {
    const { data, error } = await supabase.rpc('rpc_create_bill_bundle', {
      p_tenant_id: params.tenantId,
      p_bundle_kind: params.bundleKind ?? 'general',
      p_title: params.title?.trim() || undefined,
      p_counterparty_profile_id: params.counterpartyProfileId ?? undefined,
      p_currency_code: params.currencyCode ?? 'BDT',
      p_bill_ids: params.billIds?.length ? params.billIds : undefined,
      p_note: params.note?.trim() || undefined,
      p_meta: params.meta ?? {},
    });
    if (error) throw error;
    return parseBundleDetail(data);
  },

  async addBillsToBundle(
    tenantId: number,
    bundleId: number,
    billIds: number[],
  ): Promise<KernelBillBundleDetail> {
    const { data, error } = await supabase.rpc('rpc_add_bills_to_bundle', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
      p_bill_ids: billIds,
    });
    if (error) throw error;
    return parseBundleDetail(data);
  },

  async removeBillFromBundle(
    tenantId: number,
    bundleId: number,
    billId: number,
  ): Promise<KernelBillBundleDetail> {
    const { data, error } = await supabase.rpc('rpc_remove_bill_from_bundle', {
      p_tenant_id: tenantId,
      p_bundle_id: bundleId,
      p_bill_id: billId,
    });
    if (error) throw error;
    return parseBundleDetail(data);
  },

  async updateBundle(params: {
    tenantId: number;
    bundleId: number;
    title?: string | null;
    status?: BillBundleStatus;
    note?: string | null;
    meta?: Record<string, unknown>;
  }): Promise<KernelBillBundleDetail> {
    const { data, error } = await supabase.rpc('rpc_update_bill_bundle', {
      p_tenant_id: params.tenantId,
      p_bundle_id: params.bundleId,
      p_title: params.title?.trim() || undefined,
      p_status: params.status ?? undefined,
      p_note: params.note ?? undefined,
      p_meta: params.meta ?? undefined,
    });
    if (error) throw error;
    return parseBundleDetail(data);
  },

  async rolloverBundle(params: {
    tenantId: number;
    bundleId: number;
    targetBundleId?: number | null;
    title?: string | null;
    note?: string | null;
  }): Promise<RolloverBillBundleResult> {
    const { data, error } = await supabase.rpc('rpc_rollover_bill_bundle', {
      p_tenant_id: params.tenantId,
      p_bundle_id: params.bundleId,
      p_target_bundle_id: params.targetBundleId ?? undefined,
      p_title: params.title?.trim() || undefined,
      p_note: params.note?.trim() || undefined,
    });
    if (error) throw error;
    const obj = (data && typeof data === 'object' ? data : {}) as Record<string, unknown>;
    const rawIds = Array.isArray(obj.rolled_over_bill_ids) ? obj.rolled_over_bill_ids : [];
    return {
      source_bundle_id: Number(obj.source_bundle_id ?? params.bundleId),
      source_status: (typeof obj.source_status === 'string'
        ? obj.source_status
        : 'rolled_over') as BillBundleStatus,
      target_bundle: parseBundleDetail(obj.target_bundle),
      rolled_over_bill_ids: rawIds.map((id) => Number(id)).filter(Number.isFinite),
    };
  },
};
