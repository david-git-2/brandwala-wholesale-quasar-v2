-- Proxy Purchase Store Report RPCs:
-- 1. get_pp_store_report_list: per-store summary (total order value, paid, due, bill counts, period paid)
-- 2. get_pp_store_report_detail: single-store summary by currency + full list of AP bills

CREATE OR REPLACE FUNCTION "public"."get_pp_store_report_list"(
  "p_tenant_id" bigint,
  "p_period_mode" text DEFAULT NULL,
  "p_period_month" text DEFAULT NULL,
  "p_period_year" integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_mode  text := lower(NULLIF(btrim(COALESCE(p_period_mode, '')), ''));
  v_month text := NULLIF(btrim(COALESCE(p_period_month, '')), '');
  v_rows  jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH ap_bills AS (
    SELECT
      b.id,
      COALESCE(NULLIF(lower(btrim(b.meta->>'pp_store_host')), ''), 'unknown') AS store_host,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      b.status,
      b.total_amount,
      b.paid_amount,
      b.due_amount
    FROM money_kernel.bills b
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
  ),
  bill_line_totals AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_total,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS extras_total
    FROM money_kernel.bill_lines bl
    INNER JOIN ap_bills ab ON ab.id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  period_paid_by_bill AS (
    SELECT
      bs.bill_id,
      COALESCE(SUM(bs.allocated_amount), 0) AS paid_in_period
    FROM money_kernel.bill_settlements bs
    INNER JOIN ap_bills ab ON ab.id = bs.bill_id
    INNER JOIN money_kernel.pays py
      ON py.id = bs.pays_id
     AND py.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND py.status = 'posted'
      AND (
        v_mode IS NULL
        OR (v_mode = 'month' AND (v_month IS NULL OR to_char(py.payment_date, 'YYYY-MM') = v_month))
        OR (v_mode = 'year' AND (p_period_year IS NULL OR EXTRACT(YEAR FROM py.payment_date)::int = p_period_year))
      )
    GROUP BY bs.bill_id
  ),
  grouped AS (
    SELECT
      ab.store_host,
      ab.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE ab.status <> 'draft' AND ab.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE ab.status = 'draft')::int AS draft_bill_count,
      COALESCE(SUM(ab.total_amount), 0) AS total_order_value,
      COALESCE(SUM(COALESCE(blt.items_total, 0)), 0) AS items_total,
      COALESCE(SUM(COALESCE(blt.extras_total, 0)), 0) AS extras_total,
      COALESCE(SUM(ab.paid_amount), 0) AS total_paid,
      COALESCE(SUM(ab.due_amount), 0) AS total_due,
      COALESCE(SUM(COALESCE(ppb.paid_in_period, 0)), 0) AS paid_in_period
    FROM ap_bills ab
    LEFT JOIN bill_line_totals blt ON blt.bill_id = ab.id
    LEFT JOIN period_paid_by_bill ppb ON ppb.bill_id = ab.id
    GROUP BY ab.store_host, ab.currency_code
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'row_key', g.store_host || '::' || g.currency_code,
        'store_host', g.store_host,
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'open_bill_count', g.open_bill_count,
        'draft_bill_count', g.draft_bill_count,
        'total_order_value', round(g.total_order_value, 2),
        'items_total', round(g.items_total, 2),
        'extras_total', round(g.extras_total, 2),
        'total_paid', round(g.total_paid, 2),
        'total_due', round(g.total_due, 2),
        'paid_in_period', round(g.paid_in_period, 2)
      )
      ORDER BY g.total_due DESC, g.total_order_value DESC, g.store_host ASC, g.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM grouped g;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

ALTER FUNCTION "public"."get_pp_store_report_list"(bigint, text, text, integer) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_store_report_list"(bigint, text, text, integer) TO "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."get_pp_store_report_detail"(
  "p_tenant_id" bigint,
  "p_store_host" text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_store_host          text := COALESCE(NULLIF(lower(btrim(COALESCE(p_store_host, ''))), ''), 'unknown');
  v_currency_summaries  jsonb;
  v_bills               jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH store_bills AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.created_at,
      b.status,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      sg2.name AS supplier_name,
      b.total_amount,
      b.paid_amount,
      b.due_amount,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
     AND sg.type = 'supplier'
     AND sg.deleted_at IS NULL
     AND sg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group sg2
      ON sg2.tenant_id = b.tenant_id
     AND sg2.id = COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id)
     AND sg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND COALESCE(NULLIF(lower(btrim(b.meta->>'pp_store_host')), ''), 'unknown') = v_store_host
  ),
  bill_line_agg AS (
    SELECT
      bl.bill_id,
      COUNT(*)::int AS line_count,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_amount
    FROM money_kernel.bill_lines bl
    INNER JOIN store_bills sb ON sb.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', c.currency_code,
        'bill_count', c.bill_count,
        'open_bill_count', c.open_bill_count,
        'draft_bill_count', c.draft_bill_count,
        'paid_bill_count', c.paid_bill_count,
        'total_order_value', round(c.total_order_value, 2),
        'items_total', round(c.items_total, 2),
        'extras_total', round(c.extras_total, 2),
        'total_paid', round(c.total_paid, 2),
        'total_due', round(c.total_due, 2)
      )
      ORDER BY c.total_order_value DESC, c.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_currency_summaries
  FROM (
    SELECT
      sb.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE sb.status <> 'draft' AND sb.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE sb.status = 'draft')::int AS draft_bill_count,
      COUNT(*) FILTER (WHERE sb.status = 'paid' OR (sb.status <> 'draft' AND sb.due_amount <= 0))::int AS paid_bill_count,
      COALESCE(SUM(sb.total_amount), 0) AS total_order_value,
      COALESCE(SUM(COALESCE(bla.items_amount, 0)), 0) AS items_total,
      COALESCE(SUM(COALESCE(bla.shipping_amount, 0) + COALESCE(bla.tax_amount, 0) + COALESCE(bla.other_amount, 0)), 0) AS extras_total,
      COALESCE(SUM(sb.paid_amount), 0) AS total_paid,
      COALESCE(SUM(sb.due_amount), 0) AS total_due
    FROM store_bills sb
    LEFT JOIN bill_line_agg bla ON bla.bill_id = sb.bill_id
    GROUP BY sb.currency_code
  ) c;

  WITH store_bills AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.created_at,
      b.status,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id) AS pp_supplier_group_id,
      sg2.name AS supplier_name,
      b.total_amount,
      b.paid_amount,
      b.due_amount,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group sg
      ON sg.tenant_id = b.tenant_id
     AND sg.type = 'supplier'
     AND sg.deleted_at IS NULL
     AND sg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group sg2
      ON sg2.tenant_id = b.tenant_id
     AND sg2.id = COALESCE(NULLIF(b.meta->>'pp_supplier_group_id', '')::bigint, sg.id)
     AND sg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND COALESCE(NULLIF(lower(btrim(b.meta->>'pp_store_host')), ''), 'unknown') = v_store_host
  ),
  bill_line_agg AS (
    SELECT
      bl.bill_id,
      COUNT(*)::int AS line_count,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_shipping_fee'), 0) AS shipping_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_tax_fee'), 0) AS tax_amount,
      COALESCE(SUM(bl.line_total) FILTER (WHERE bl.meta->>'kind' = 'store_other_fee'), 0) AS other_amount
    FROM money_kernel.bill_lines bl
    INNER JOIN store_bills sb ON sb.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', sb.bill_id,
        'invoice_no', sb.invoice_no,
        'invoice_date', sb.invoice_date,
        'created_at', sb.created_at,
        'status', sb.status,
        'currency_code', sb.currency_code,
        'pp_supplier_group_id', sb.pp_supplier_group_id,
        'supplier_name', sb.supplier_name,
        'items_amount', round(COALESCE(bla.items_amount, 0), 2),
        'shipping_amount', round(COALESCE(bla.shipping_amount, 0), 2),
        'tax_amount', round(COALESCE(bla.tax_amount, 0), 2),
        'other_amount', round(COALESCE(bla.other_amount, 0), 2),
        'extras_amount', round(COALESCE(bla.shipping_amount, 0) + COALESCE(bla.tax_amount, 0) + COALESCE(bla.other_amount, 0), 2),
        'total_amount', round(sb.total_amount, 2),
        'paid_amount', round(sb.paid_amount, 2),
        'due_amount', round(sb.due_amount, 2),
        'note', sb.note,
        'line_count', COALESCE(bla.line_count, 0)
      )
      ORDER BY sb.invoice_date DESC NULLS LAST, sb.bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM store_bills sb
  LEFT JOIN bill_line_agg bla ON bla.bill_id = sb.bill_id;

  RETURN jsonb_build_object(
    'store_host', v_store_host,
    'currency_summaries', v_currency_summaries,
    'bills', v_bills
  );
END;
$$;

ALTER FUNCTION "public"."get_pp_store_report_detail"(bigint, text) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_store_report_detail"(bigint, text) TO "authenticated", "service_role";
