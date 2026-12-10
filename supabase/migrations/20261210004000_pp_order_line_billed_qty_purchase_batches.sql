CREATE OR REPLACE FUNCTION "public"."_pp_order_line_billed_qty"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" text
) RETURNS numeric
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT GREATEST(
    COALESCE((
      SELECT sum(bl.quantity)
      FROM money_kernel.bill_lines bl
      INNER JOIN money_kernel.bills b
        ON b.tenant_id = bl.tenant_id
        AND b.id = bl.bill_id
      WHERE bl.tenant_id = p_tenant_id
        AND b.kind = p_kind
        AND b.status <> 'voided'
        AND (
          (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
          OR (
            p_kind = 'proxy_purchase_ap'
            AND bl.source_entity = 'public.pp_purchase_batches'
            AND EXISTS (
              SELECT 1
              FROM public.pp_purchase_batches pb
              WHERE pb.tenant_id = p_tenant_id
                AND pb.id::text = bl.source_id
                AND pb.order_line_id = p_line_id
                AND pb.deleted_at IS NULL
            )
          )
          OR (
            p_kind = 'proxy_purchase_ar'
            AND bl.source_entity = 'public.pp_shipment_line'
            AND EXISTS (
              SELECT 1
              FROM public.pp_shipment_line sl
              WHERE sl.tenant_id = p_tenant_id
                AND sl.id::text = bl.source_id
                AND sl.order_line_id = p_line_id
                AND sl.deleted_at IS NULL
            )
          )
        )
    ), 0)
    - CASE
        WHEN p_kind = 'proxy_purchase_ar' THEN
          COALESCE((
            SELECT sum(bl.quantity)
            FROM money_kernel.bill_lines bl
            INNER JOIN money_kernel.bills b
              ON b.tenant_id = bl.tenant_id
              AND b.id = bl.bill_id
            INNER JOIN money_kernel.bills pb
              ON pb.tenant_id = b.tenant_id
              AND pb.id = b.parent_bill_id
            WHERE bl.tenant_id = p_tenant_id
              AND b.kind = 'credit_note'
              AND b.status <> 'voided'
              AND pb.kind = 'proxy_purchase_ar'
              AND (
                (bl.source_entity = 'public.pp_order_lines' AND bl.source_id = p_line_id::text)
                OR (
                  bl.source_entity = 'public.pp_shipment_line'
                  AND EXISTS (
                    SELECT 1
                    FROM public.pp_shipment_line sl
                    WHERE sl.tenant_id = p_tenant_id
                      AND sl.id::text = bl.source_id
                      AND sl.order_line_id = p_line_id
                      AND sl.deleted_at IS NULL
                  )
                )
              )
          ), 0)
        ELSE 0
      END,
    0
  );
$$;

ALTER FUNCTION "public"."_pp_order_line_billed_qty"(bigint, bigint, text) OWNER TO "postgres";
