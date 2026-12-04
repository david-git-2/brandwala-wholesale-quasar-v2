-- Checkout web price is batch truth (case study). Do not copy it onto pp_order_lines.

CREATE OR REPLACE FUNCTION "public"."_pp_sync_web_price_to_line_and_draft_ap_bill"(
    "p_tenant_id" bigint,
    "p_order_line_id" bigint,
    "p_batch_id" bigint,
    "p_web_purchase_price" numeric
) RETURNS void
    LANGUAGE "plpgsql"
    SECURITY DEFINER
    SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
    AS $$
DECLARE
  v_bill_ids bigint[];
BEGIN
  IF p_web_purchase_price IS NULL OR p_web_purchase_price < 0 THEN
    RETURN;
  END IF;

  WITH updated_lines AS (
    UPDATE money_kernel.bill_lines bl
    SET unit_price = p_web_purchase_price,
        line_total = round(bl.quantity * p_web_purchase_price, 2)
    FROM money_kernel.bills mb
    WHERE mb.id = bl.bill_id
      AND mb.tenant_id = p_tenant_id
      AND mb.kind = 'proxy_purchase_ap'
      AND mb.status = 'draft'
      AND (
        (
          bl.source_entity IN ('public.pp_purchase_batches', 'pp_purchase_batches')
          AND bl.source_id = p_batch_id::text
        )
        OR (
          bl.source_entity IN ('public.pp_order_lines', 'pp_order_lines')
          AND bl.source_id = p_order_line_id::text
        )
        OR (bl.meta->>'pp_purchase_batch_id') = p_batch_id::text
      )
      AND (
        bl.unit_price IS DISTINCT FROM p_web_purchase_price
        OR bl.line_total IS DISTINCT FROM round(bl.quantity * p_web_purchase_price, 2)
      )
    RETURNING bl.bill_id
  )
  SELECT COALESCE(array_agg(DISTINCT bill_id), ARRAY[]::bigint[])
  INTO v_bill_ids
  FROM updated_lines;

  IF v_bill_ids IS NULL OR cardinality(v_bill_ids) = 0 THEN
    RETURN;
  END IF;

  UPDATE money_kernel.bills mb
  SET total_amount = s.total,
      due_amount = s.total - mb.paid_amount - mb.written_off_amount,
      updated_at = now()
  FROM (
    SELECT bl.bill_id, COALESCE(SUM(bl.line_total), 0) AS total
    FROM money_kernel.bill_lines bl
    WHERE bl.bill_id = ANY(v_bill_ids)
    GROUP BY bl.bill_id
  ) s
  WHERE mb.id = s.bill_id
    AND mb.status = 'draft'
    AND mb.tenant_id = p_tenant_id;
END;
$$;
