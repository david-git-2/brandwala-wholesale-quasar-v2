-- Store AR billable qty is local warehouse / local received, not bundle packed qty.

CREATE OR REPLACE FUNCTION "public"."_pp_order_line_ar_billable_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    GREATEST(
      COALESCE((
        SELECT sum(
          GREATEST(
            0,
            CASE
              WHEN s.status IN ('local_warehouse') THEN
                GREATEST(sl.local_received_qty, sl.cargo_received_qty, sl.qty)
                  - sl.local_lost_qty - sl.local_damaged_qty
              ELSE sl.local_received_qty - sl.local_lost_qty
            END
          )
        )
        FROM public.pp_shipment_line sl
        INNER JOIN public.pp_shipment s
          ON s.id = sl.shipment_id
          AND s.tenant_id = p_tenant_id
          AND s.deleted_at IS NULL
          AND s.status <> 'cancelled'
        WHERE sl.tenant_id = p_tenant_id
          AND sl.order_line_id = p_line_id
          AND sl.deleted_at IS NULL
      ), 0),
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
