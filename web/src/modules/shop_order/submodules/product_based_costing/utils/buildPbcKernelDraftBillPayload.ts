import type { Json } from 'src/types/database.types';

export type PbcKernelDraftBillInput = {
  booksTenantId: number;
  fileId: number;
  customerProfileId: number;
  tenantMirrorProfileId: number;
  sourceKey: string;
  sellCurrencyCode: string;
};

/** `rpc_create_bill` payload for an empty wholesale draft linked to a product-based costing file. */
export function buildPbcKernelDraftBillPayload(input: PbcKernelDraftBillInput): Json {
  const currency = input.sellCurrencyCode.trim() || 'BDT';

  return {
    tenant_id: input.booksTenantId,
    kind: 'sales_invoice_wholesale',
    currency_code: currency,
    from_profile_id: input.customerProfileId,
    to_profile_id: input.tenantMirrorProfileId,
    counterparty_profile_id: input.customerProfileId,
    source_entity: 'public.product_based_costing_files',
    source_type: 'product_based_costing_file',
    source_id: String(input.fileId),
    source_key: input.sourceKey,
    auto_issue: false,
    lines: [],
    meta: {
      product_based_costing_file_id: input.fileId,
      delivery_kind: 'take',
      subtotal_amount: 0,
    },
  } as Json;
}