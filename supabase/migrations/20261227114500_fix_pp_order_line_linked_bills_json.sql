CREATE OR REPLACE FUNCTION "public"."_pp_order_line_linked_bills_json"(
    "p_tenant_id" bigint,
    "p_line_id" bigint,
    "p_kind" "text"
) RETURNS "jsonb"
    LANGUAGE "sql"
    STABLE
    AS $$
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', x.bill_id,
        'invoice_no', x.invoice_no,
        'status', x.status
      )
      ORDER BY x.created_at DESC, x.bill_id DESC
    ),
    '[]'::jsonb
  )
  FROM (
    SELECT DISTINCT ON (b.id)
      b.id AS bill_id,
      b.invoice_no,
      b.status,
      b.created_at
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
    ORDER BY b.id, b.created_at DESC
  ) x;
$$;
