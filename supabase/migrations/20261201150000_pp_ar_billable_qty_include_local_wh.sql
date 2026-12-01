-- Include pp_order_lines.local_warehouse_qty when computing AR billable quantity,
-- so items with local_warehouse_qty > 0 (even without shipment local_received_qty)
-- can be selected and billed on AR bills.

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    GREATEST(
      public._pp_order_line_local_received_sum(p_tenant_id, p_line_id),
      COALESCE(
        (
          SELECT l.local_warehouse_qty
          FROM public.pp_order_lines l
          WHERE l.id = p_line_id
            AND l.tenant_id = p_tenant_id
            AND l.deleted_at IS NULL
        ),
        0
      )
    ) - public._pp_order_line_billed_qty(p_tenant_id, p_line_id, 'proxy_purchase_ar'),
    0
  );
$$;
