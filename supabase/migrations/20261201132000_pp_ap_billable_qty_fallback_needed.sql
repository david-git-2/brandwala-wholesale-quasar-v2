-- Fallback to needed_qty when placed_qty is 0 or NULL in _pp_order_line_ap_billable_qty.

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ap_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE(NULLIF(l.placed_qty, 0), l.needed_qty, 0)
      - COALESCE(l.uk_refund_qty, 0)
      - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ap'),
    0
  )
  FROM public.pp_order_lines l
  WHERE l.tenant_id = p_tenant_id
    AND l.id = p_line_id
    AND l.deleted_at IS NULL;
$$;
