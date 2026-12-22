import { supabase } from 'src/boot/supabase';
import { moneyKernelRepository } from 'src/modules/finance/submodules/bills_pays/repositories/moneyKernelRepository';
import {
  shopOrderRepository,
  type ListStockForOrderItemPickMeta,
  type OrderItemPickStockRow,
} from 'src/modules/shop_order/repositories/shopOrderRepository';
import { isCatalogBillChargeLine } from 'src/modules/shop_order/utils/catalogBillKernelLines';

import type { ProductBasedCostingFile, ProductBasedCostingItem } from '../types';
import { buildPbcKernelDraftBillPayload } from '../utils/buildPbcKernelDraftBillPayload';
import {
  buildPbcBillKernelLineFromStock,
  catalogRowsToPbcKernelLines,
  kernelLinesToJson,
  mergePbcStockIntoKernelLines,
  pbcBillLineCostingItemId,
  removePbcKernelLineForItemStock,
  removePbcKernelLinesForItem,
  type PbcStockPickRowLike,
} from '../utils/pbcBillKernelLines';

export type CreatePbcKernelDraftBillResult = {
  success: boolean;
  error?: string;
  bill_id?: number;
  invoice_no?: string | null;
  status?: string | null;
};

type PbcDraftBillFileSource = Pick<
  ProductBasedCostingFile,
  'id' | 'profile_id' | 'sell_currency_code'
>;

const resolveBooksAndMirror = async (deskTenantId: number) => {
  const { data: booksRaw, error: booksErr } = await supabase.rpc('resolve_books_tenant_id', {
    p_tenant_id: deskTenantId,
  });
  if (booksErr) throw booksErr;
  const booksTenantId = Number(booksRaw);
  if (!Number.isFinite(booksTenantId) || booksTenantId <= 0) {
    return { error: 'books tenant could not be resolved' as const };
  }

  const { data: mirrorRaw, error: mirrorErr } = await supabase.rpc(
    '_kernel_tenant_mirror_profile_id',
    { p_books_tenant_id: booksTenantId },
  );
  if (mirrorErr) throw mirrorErr;
  const tenantMirrorProfileId = Number(mirrorRaw);
  if (!Number.isFinite(tenantMirrorProfileId) || tenantMirrorProfileId <= 0) {
    return { error: 'tenant billing profile is required' as const };
  }

  return { booksTenantId, tenantMirrorProfileId };
};

const createPbcKernelDraftBill = async (
  deskTenantId: number,
  file: PbcDraftBillFileSource,
): Promise<CreatePbcKernelDraftBillResult> => {
  if (file.profile_id == null || file.profile_id <= 0) {
    return { success: false, error: 'billing profile is required' };
  }

  const resolved = await resolveBooksAndMirror(deskTenantId);
  if ('error' in resolved) {
    return { success: false, error: resolved.error };
  }

  const sellCode = file.sell_currency_code?.trim() || 'BDT';
  const sourceKey = `pbc_wholesale:${crypto.randomUUID()}`;
  const payload = buildPbcKernelDraftBillPayload({
    booksTenantId: resolved.booksTenantId,
    fileId: file.id,
    customerProfileId: file.profile_id,
    tenantMirrorProfileId: resolved.tenantMirrorProfileId,
    sourceKey,
    sellCurrencyCode: sellCode,
  });

  const created = await moneyKernelRepository.createBill(payload);
  if (!created.bill_id) {
    return { success: false, error: created.error ?? 'rpc_create_bill failed' };
  }
  if (created.status && created.status !== 'draft') {
    return { success: false, error: 'bill was not created as draft' };
  }

  const { error: stampErr } = await supabase
    .from('product_based_costing_files')
    .update({ invoice_id: created.bill_id, updated_at: new Date().toISOString() })
    .eq('id', file.id)
    .is('invoice_id', null);
  if (stampErr) throw stampErr;

  return {
    success: true,
    bill_id: created.bill_id,
    invoice_no: created.invoice_no ?? null,
    status: created.status ?? 'draft',
  };
};

const listStockForPbcItemPick = async (
  pbcItemId: number,
  opts: { productId?: number | null; search?: string | null; limit?: number; offset?: number } = {},
): Promise<{ data: OrderItemPickStockRow[]; meta: ListStockForOrderItemPickMeta }> => {
  const { data, error } = await supabase.rpc('list_stock_for_pbc_item_pick', {
    p_pbc_item_id: pbcItemId,
    p_search: opts.search?.trim() || null,
    p_limit: opts.limit ?? 50,
    p_offset: opts.offset ?? 0,
    p_product_id: opts.productId ?? undefined,
  });
  if (error) throw error;
  const payload = (data ?? {}) as {
    data?: OrderItemPickStockRow[];
    meta?: ListStockForOrderItemPickMeta;
  };
  return { data: payload.data ?? [], meta: payload.meta ?? {} };
};

const setPbcDraftBillLineQtyFromStock = async (params: {
  booksTenantId: number;
  billId: number;
  costingItem: ProductBasedCostingItem;
  stockRow: PbcStockPickRowLike;
  quantity: number | null | undefined;
  currencyCode: string;
}): Promise<{ success: true; noop?: true }> => {
  const raw = params.quantity;
  const parsed =
    raw == null || String(raw).trim() === '' ? 0 : Math.trunc(Number(raw));
  const targetQty = Number.isFinite(parsed) && parsed > 0 ? parsed : 0;

  const existingRows = await shopOrderRepository.loadCatalogDraftBillLineRows(params.billId);
  const stockId = Number(params.stockRow.global_stock_id);
  const costingItemId = params.costingItem.id;

  const matchQty = existingRows
    .filter((row) => {
      const meta = row.line_meta ?? {};
      const itemId = Number(meta.product_based_costing_item_id ?? row.source_id ?? 0);
      const lineStock = Number(meta.source_global_stock_id ?? row.global_stock_id ?? 0);
      return itemId === costingItemId && lineStock === stockId;
    })
    .reduce((s, row) => s + Number(row.quantity ?? 0), 0);

  if (targetQty === matchQty) {
    return { success: true, noop: true };
  }

  let kernelLines = catalogRowsToPbcKernelLines(existingRows);
  kernelLines = removePbcKernelLineForItemStock(kernelLines, costingItemId, stockId);

  if (targetQty > 0) {
    const newLine = buildPbcBillKernelLineFromStock({
      costingItem: params.costingItem,
      stockRow: params.stockRow,
      quantity: targetQty,
      currencyCode: params.currencyCode,
    });
    kernelLines = mergePbcStockIntoKernelLines(kernelLines, costingItemId, stockId, newLine);
  }

  const updated = await moneyKernelRepository.updateDraftBillV2(params.booksTenantId, params.billId, {
    lines: kernelLinesToJson(kernelLines),
    currency_code: params.currencyCode,
  });
  if (!updated.bill_id) {
    throw new Error(updated.error ?? 'rpc_update_draft_bill_v2 failed');
  }

  return { success: true };
};

const getPbcFileBillItemCoverage = async (
  bills: Array<{ id: number; status?: string | null; invoice_status?: string | null }>,
): Promise<Record<number, number>> => {
  const activeBills = bills.filter((b) => {
    const status = (b.invoice_status ?? b.status ?? '').toLowerCase();
    return status !== 'void' && status !== 'cancelled';
  });
  if (activeBills.length === 0) return {};

  const lineLists = await Promise.all(
    activeBills.map((b) => shopOrderRepository.loadCatalogDraftBillLineRows(b.id)),
  );
  const totals: Record<number, number> = {};
  for (const lines of lineLists) {
    for (const row of lines) {
      if (isCatalogBillChargeLine(row)) continue;
      const itemId = pbcBillLineCostingItemId(row);
      if (itemId <= 0) continue;
      totals[itemId] = (totals[itemId] ?? 0) + Math.max(0, Number(row.quantity ?? 0));
    }
  }
  return totals;
};

const bulkFifoPickPbcDraftBill = async (params: {
  deskTenantId: number;
  booksTenantId: number;
  billId: number;
  items: Array<{ costingItem: ProductBasedCostingItem; targetQty: number }>;
  currencyCode: string;
}): Promise<{ shortfalls: Array<{ costing_item_id: number; remaining: number }> }> => {
  const existingRows = await shopOrderRepository.loadCatalogDraftBillLineRows(params.billId);
  let kernelLines = catalogRowsToPbcKernelLines(existingRows);
  const shortfalls: Array<{ costing_item_id: number; remaining: number }> = [];

  for (const { costingItem, targetQty } of params.items) {
    const needed = Math.max(0, Math.trunc(targetQty));
    if (needed <= 0) continue;

    const productId = Number(costingItem.product_id ?? 0);
    if (productId <= 0) {
      shortfalls.push({ costing_item_id: costingItem.id, remaining: needed });
      continue;
    }

    const stockRes = await listStockForPbcItemPick(costingItem.id, {
      productId,
      limit: 50,
    });

    const lots = [...(stockRes.data ?? [])]
      .filter((row) => Math.max(0, Math.trunc(Number(row.available_atp ?? 0))) > 0)
      .sort((a, b) => Number(a.global_stock_id) - Number(b.global_stock_id));

    let remainingToPick = needed;
    for (const lot of lots) {
      if (remainingToPick <= 0) break;
      const atp = Math.max(0, Math.trunc(Number(lot.available_atp ?? 0)));
      if (atp <= 0) continue;
      const addQty = Math.min(remainingToPick, atp);
      const stockId = Number(lot.global_stock_id);

      const currentOnLot = existingRows
        .filter((row) => {
          const itemId = pbcBillLineCostingItemId(row);
          const lineStock = Number(row.line_meta?.source_global_stock_id ?? row.global_stock_id ?? 0);
          return itemId === costingItem.id && lineStock === stockId;
        })
        .reduce((sum, row) => sum + Math.max(0, Math.trunc(Number(row.quantity ?? 0))), 0);

      const newLine = buildPbcBillKernelLineFromStock({
        costingItem,
        stockRow: lot,
        quantity: currentOnLot + addQty,
        currencyCode: params.currencyCode,
      });
      kernelLines = mergePbcStockIntoKernelLines(kernelLines, costingItem.id, stockId, newLine);
      remainingToPick -= addQty;
    }

    if (remainingToPick > 0) {
      shortfalls.push({ costing_item_id: costingItem.id, remaining: remainingToPick });
    }
  }

  const updated = await moneyKernelRepository.updateDraftBillV2(params.booksTenantId, params.billId, {
    lines: kernelLinesToJson(kernelLines),
    currency_code: params.currencyCode,
  });
  if (!updated.bill_id) {
    throw new Error(updated.error ?? 'rpc_update_draft_bill_v2 failed');
  }

  return { shortfalls };
};

const bulkClearPbcDraftBillPicks = async (params: {
  booksTenantId: number;
  billId: number;
  costingItemIds: number[];
  currencyCode: string;
}): Promise<void> => {
  if (params.costingItemIds.length === 0) return;
  const existingRows = await shopOrderRepository.loadCatalogDraftBillLineRows(params.billId);
  let kernelLines = catalogRowsToPbcKernelLines(existingRows);
  for (const id of params.costingItemIds) {
    kernelLines = removePbcKernelLinesForItem(kernelLines, id);
  }
  const updated = await moneyKernelRepository.updateDraftBillV2(params.booksTenantId, params.billId, {
    lines: kernelLinesToJson(kernelLines),
    currency_code: params.currencyCode,
  });
  if (!updated.bill_id) {
    throw new Error(updated.error ?? 'rpc_update_draft_bill_v2 failed');
  }
};

export const pbcBillRepository = {
  listStockForPbcItemPick,
  createPbcKernelDraftBill,
  setPbcDraftBillLineQtyFromStock,
  getPbcFileBillItemCoverage,
  bulkFifoPickPbcDraftBill,
  bulkClearPbcDraftBillPicks,
  resolveBooksAndMirror,
};