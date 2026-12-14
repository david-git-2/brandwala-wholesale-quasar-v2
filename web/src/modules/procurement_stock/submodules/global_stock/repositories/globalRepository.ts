import { supabase } from 'src/boot/supabase';

import type {
  GlobalStockListPage,
  GlobalStockListQuery,
  StockNetworkPage,
  StockNetworkQuery,
  AllocationReconciliationRow,
  ChildStockAllocationRow,
} from '../types';
import { mapStockNetworkToGlobalStockRow } from '../utils/mapStockNetworkRow';

const sanitizePage = (value: number | undefined, fallback: number) => {
  const parsed = typeof value === 'number' ? value : fallback;
  return Number.isFinite(parsed) && parsed > 0 ? Math.floor(parsed) : fallback;
};

const searchStockNetwork = async (payload: StockNetworkQuery): Promise<StockNetworkPage> => {
  const pageSize = sanitizePage(payload.page_size, 20);
  const page = sanitizePage(payload.page, 1);
  const offset = (page - 1) * pageSize;
  const search = payload.search?.trim() || null;
  const mode = payload.mode ?? 'search';
  const skipCount = payload.skip_count ?? false;

  const listPromise = supabase.rpc('search_stock_network', {
    p_context_tenant_id: payload.context_tenant_id,
    p_mode: mode,
    p_search: search,
    p_search_field: payload.search_field ?? null,
    p_product_id: payload.product_id ?? null,
    p_status: payload.status ?? 'excellent',
    p_shipment_id: payload.shipment_id ?? null,
    p_exclude_zero_qty: payload.exclude_zero_qty ?? true,
    p_limit: pageSize,
    p_offset: offset,
  });

  const countPromise = skipCount
    ? Promise.resolve({ data: 0, error: null })
    : supabase.rpc('count_search_stock_network', {
        p_context_tenant_id: payload.context_tenant_id,
        p_mode: mode,
        p_search: search,
        p_search_field: payload.search_field ?? null,
        p_product_id: payload.product_id ?? null,
        p_status: payload.status ?? 'excellent',
        p_shipment_id: payload.shipment_id ?? null,
        p_exclude_zero_qty: payload.exclude_zero_qty ?? true,
      });

  const [listResult, countResult] = await Promise.all([listPromise, countPromise]);

  if (listResult.error) throw listResult.error;
  if (countResult.error) throw countResult.error;

  const total = Number(countResult.data ?? 0);
  const rawRows = (listResult.data as StockNetworkPage['data'] | null) ?? [];

  return {
    data: rawRows,
    meta: {
      total,
      page,
      page_size: pageSize,
      total_pages: Math.max(1, Math.ceil(total / pageSize)),
    },
  };
};

const listGlobalStockPage = async (payload: GlobalStockListQuery): Promise<GlobalStockListPage> => {
  const networkQuery: StockNetworkQuery = {
    context_tenant_id: payload.tenant_id,
    mode: 'page',
    search: payload.search ?? null,
    exclude_zero_qty: payload.exclude_zero_qty ?? true,
  };
  if (payload.search_field) networkQuery.search_field = payload.search_field;
  if (payload.shipment_id != null) networkQuery.shipment_id = payload.shipment_id;
  if (payload.page) networkQuery.page = payload.page;
  if (payload.page_size) networkQuery.page_size = payload.page_size;
  if (payload.skip_count !== undefined) networkQuery.skip_count = payload.skip_count;

  const result = await searchStockNetwork(networkQuery);

  return {
    data: result.data.map(mapStockNetworkToGlobalStockRow),
    meta: result.meta,
  };
};

type AllocationListPayload = {
  data?: Array<Record<string, unknown>>;
  meta?: { total_pages?: number };
};

const mapAllocationRow = (row: Record<string, unknown>): ChildStockAllocationRow => ({
  id: Number(row.id),
  tenant_id: Number(row.tenant_id),
  child_tenant_id: Number(row.child_tenant_id),
  stock_id: Number(row.stock_id),
  status: typeof row.status === 'string' ? row.status : '',
  quantity: Number(row.quantity ?? 0),
  is_display_only: row.is_display_only === true,
  created_at: typeof row.created_at === 'string' ? row.created_at : '',
  updated_at: typeof row.updated_at === 'string' ? row.updated_at : '',
});

const listChildStockAllocations = async (
  tenantId: number,
): Promise<ChildStockAllocationRow[]> => {
  const pageSize = 200;
  const rows: ChildStockAllocationRow[] = [];
  let page = 1;
  let totalPages = 1;

  while (page <= totalPages) {
    const { data, error } = await supabase.rpc('list_global_stock_allocations_paginated', {
      p_tenant_id: tenantId,
      p_page: page,
      p_page_size: pageSize,
    });

    if (error) throw error;

    const payload = (data ?? {}) as AllocationListPayload;
    const batch = payload.data ?? [];
    rows.push(...batch.map(mapAllocationRow));
    totalPages = Number(payload.meta?.total_pages ?? 0);
    if (!batch.length) break;
    page += 1;
  }

  return rows;
};

const getAllocationReconciliation = async (
  stockId: number,
): Promise<AllocationReconciliationRow> => {
  const { data, error } = await supabase.rpc('get_allocation_reconciliation', {
    p_stock_id: stockId,
  });

  if (error) throw error;
  const rows = (data as Omit<AllocationReconciliationRow, 'status'>[] | null) ?? [];
  const row = rows[0];
  if (!row) {
    return {
      stock_id: stockId,
      status: '',
      global_qty: 0,
      allocated_qty: 0,
      unallocated_qty: 0,
      is_reconciled: true,
    };
  }
  return { ...row, status: '' };
};

const upsertChildStockAllocation = async (payload: {
  tenant_id: number;
  child_tenant_id: number;
  stock_id: number;
  quantity: number;
  status?: StockNetworkQuery['status'];
  is_display_only?: boolean;
}): Promise<ChildStockAllocationRow> => {
  const { data, error } = await supabase.rpc('upsert_global_stock_allocation', {
    p_tenant_id: payload.tenant_id,
    p_child_tenant_id: payload.child_tenant_id,
    p_stock_id: payload.stock_id,
    p_quantity: payload.quantity,
  });

  if (error) throw error;
  return data as ChildStockAllocationRow;
};

export const globalRepository = {
  searchStockNetwork,
  listGlobalStockPage,
  getAllocationReconciliation,
  listChildStockAllocations,
  upsertChildStockAllocation,
};
