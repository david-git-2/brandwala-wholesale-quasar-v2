export type BillPrintMeta = {
  invoice_brand_id?: number | null;
  term_ids?: number[] | null;
};

export const parseBillPrintMeta = (
  channelMeta: Record<string, unknown> | null | undefined,
): BillPrintMeta => {
  const raw = channelMeta?.print;
  if (!raw || typeof raw !== 'object') return {};
  const print = raw as Record<string, unknown>;
  const brandRaw = print.invoice_brand_id;
  const brandId =
    typeof brandRaw === 'number' && Number.isFinite(brandRaw) ? brandRaw : null;
  const termRaw = print.term_ids;
  const termIds = Array.isArray(termRaw)
    ? termRaw
        .map((id) => Number(id))
        .filter((id) => Number.isFinite(id) && id > 0)
    : [];
  return { invoice_brand_id: brandId, term_ids: termIds };
};