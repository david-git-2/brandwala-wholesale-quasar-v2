-- Customer & AR Bills report RPCs
-- 1. get_pp_customer_report_list: per-customer & currency summary (items, store charges, cargo, total billed, draft, paid, due, period paid)
-- 2. get_pp_customer_report_detail: AR bills for a given customer & optional currency

CREATE OR REPLACE FUNCTION "public"."get_pp_customer_report_list"(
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

  WITH ar_bills AS (
    SELECT
      b.id AS bill_id,
      b.kind,
      COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, cg.id) AS pp_customer_group_id,
      COALESCE(cg2.name, 'Unassigned Customer') AS customer_name,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      b.status,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group cg2
      ON cg2.tenant_id = b.tenant_id
      AND cg2.id = COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, cg.id)
      AND cg2.deleted_at IS NULL
    WHERE b.tenant_id = p_tenant_id
      AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo', 'proxy_purchase_ar_store_charges')
      AND b.status <> 'voided'
  ),
  bill_line_totals AS (
    SELECT
      bl.bill_id,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_total,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar_store_charges'
          OR bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS store_charges_total,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar_cargo'
      ), 0) AS cargo_total
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  ),
  period_paid_by_bill AS (
    SELECT
      bs.bill_id,
      COALESCE(SUM(bs.allocated_amount), 0) AS paid_in_period
    FROM money_kernel.bill_settlements bs
    INNER JOIN ar_bills ab ON ab.bill_id = bs.bill_id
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
      ab.pp_customer_group_id,
      ab.customer_name,
      ab.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE ab.status <> 'draft' AND ab.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE ab.status = 'draft')::int AS draft_bill_count,
      COALESCE(SUM(COALESCE(blt.items_total, 0)), 0) AS items_total,
      COALESCE(SUM(COALESCE(blt.store_charges_total, 0)), 0) AS store_charges_total,
      COALESCE(SUM(COALESCE(blt.cargo_total, 0)), 0) AS cargo_total,
      COALESCE(SUM(ab.total_amount), 0) AS total_billed,
      COALESCE(SUM(ab.total_amount) FILTER (WHERE ab.status = 'draft'), 0) AS draft_amount,
      COALESCE(SUM(ab.paid_amount), 0) AS total_paid,
      COALESCE(SUM(ab.due_amount) FILTER (WHERE ab.status <> 'draft'), 0) AS total_due,
      COALESCE(SUM(COALESCE(ppb.paid_in_period, 0)), 0) AS paid_in_period
    FROM ar_bills ab
    LEFT JOIN bill_line_totals blt ON blt.bill_id = ab.bill_id
    LEFT JOIN period_paid_by_bill ppb ON ppb.bill_id = ab.bill_id
    GROUP BY ab.pp_customer_group_id, ab.customer_name, ab.currency_code
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'row_key', COALESCE(g.pp_customer_group_id::text, 'none') || '::' || g.currency_code,
        'pp_customer_group_id', g.pp_customer_group_id,
        'customer_name', g.customer_name,
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'open_bill_count', g.open_bill_count,
        'draft_bill_count', g.draft_bill_count,
        'items_total', round(g.items_total, 2),
        'store_charges_total', round(g.store_charges_total, 2),
        'cargo_total', round(g.cargo_total, 2),
        'total_billed', round(g.total_billed, 2),
        'draft_amount', round(g.draft_amount, 2),
        'total_paid', round(g.total_paid, 2),
        'total_due', round(g.total_due, 2),
        'paid_in_period', round(g.paid_in_period, 2)
      )
      ORDER BY g.total_due DESC, g.draft_amount DESC, g.total_billed DESC, g.customer_name ASC, g.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM grouped g;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

ALTER FUNCTION "public"."get_pp_customer_report_list"(bigint, text, text, integer) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_customer_report_list"(bigint, text, text, integer) TO "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."get_pp_customer_report_detail"(
  "p_tenant_id" bigint,
  "p_pp_customer_group_id" bigint DEFAULT NULL,
  "p_currency_code" text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_currency text := upper(NULLIF(btrim(COALESCE(p_currency_code, '')), ''));
  v_bills    jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH ar_bills AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.invoice_date,
      b.kind,
      b.status,
      COALESCE(NULLIF(b.meta->>'pp_customer_group_id', '')::bigint, cg.id) AS pp_customer_group_id,
      NULLIF(lower(btrim(b.meta->>'pp_store_host')), '') AS store_host,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'customer'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo', 'proxy_purchase_ar_store_charges')
      AND b.status <> 'voided'
  ),
  bill_line_agg AS (
    SELECT
      bl.bill_id,
      COUNT(*)::int AS line_count,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar'
          AND COALESCE(bl.meta->>'kind', '') NOT IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS items_amount,
      COALESCE(SUM(bl.line_total) FILTER (
        WHERE ab.kind = 'proxy_purchase_ar_store_charges'
          OR bl.meta->>'kind' IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
      ), 0) AS extras_amount
    FROM money_kernel.bill_lines bl
    INNER JOIN ar_bills ab ON ab.bill_id = bl.bill_id
    WHERE bl.tenant_id = p_tenant_id
    GROUP BY bl.bill_id
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', ab.bill_id,
        'invoice_no', ab.invoice_no,
        'invoice_date', ab.invoice_date,
        'kind', ab.kind,
        'status', ab.status,
        'store_host', ab.store_host,
        'currency_code', ab.currency_code,
        'items_amount', round(COALESCE(bla.items_amount, 0), 2),
        'extras_amount', round(COALESCE(bla.extras_amount, 0), 2),
        'total_amount', round(ab.total_amount, 2),
        'paid_amount', round(ab.paid_amount, 2),
        'due_amount', round(ab.due_amount, 2),
        'note', ab.note,
        'line_count', COALESCE(bla.line_count, 0)
      )
      ORDER BY ab.invoice_date DESC NULLS LAST, ab.bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM ar_bills ab
  LEFT JOIN bill_line_agg bla ON bla.bill_id = ab.bill_id
  WHERE (
    (p_pp_customer_group_id IS NULL AND ab.pp_customer_group_id IS NULL)
    OR ab.pp_customer_group_id = p_pp_customer_group_id
  )
    AND (v_currency IS NULL OR ab.currency_code = v_currency);

  RETURN jsonb_build_object('bills', v_bills);
END;
$$;

ALTER FUNCTION "public"."get_pp_customer_report_detail"(bigint, bigint, text) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_customer_report_detail"(bigint, bigint, text) TO "authenticated", "service_role";
