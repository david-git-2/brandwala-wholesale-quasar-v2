-- Cargo Due & Paid report RPCs
-- 1. get_pp_cargo_report_list: per-cargo-partner & currency summary (total billed, paid, due, period paid, weights, claims, BDT margin)
-- 2. get_pp_cargo_report_detail: Cargo AP bills for a given cargo partner & optional currency

CREATE OR REPLACE FUNCTION "public"."get_pp_cargo_report_list"(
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

  WITH cargo_bills AS (
    SELECT
      b.id AS bill_id,
      COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, sh.pp_cargo_group_id) AS pp_cargo_group_id,
      COALESCE(cg2.name, 'Unassigned Cargo') AS cargo_partner_name,
      COALESCE(b.currency_code, 'GBP') AS currency_code,
      b.status,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount,
      COALESCE(ss.actual_weight_kg, sh.total_weight_kg, 0) AS shipped_weight_kg,
      COALESCE(ss.billed_weight_kg, 0) AS billed_weight_kg,
      COALESCE(ss.ap_cargo_bdt, b.total_amount * NULLIF(b.meta->>'books_exchange_rate', '')::numeric, 0) AS ap_cargo_bdt,
      COALESCE(ss.ar_cargo_bdt, 0) AS ar_cargo_bdt
    FROM money_kernel.bills b
    LEFT JOIN LATERAL (
      SELECT s.id, s.total_weight_kg, s.pp_cargo_group_id
      FROM public.pp_shipment s
      WHERE s.tenant_id = b.tenant_id
        AND s.deleted_at IS NULL
        AND (s.cargo_bill_id = b.id OR s.id = NULLIF(b.meta->>'pp_shipment_id', '')::bigint)
      ORDER BY (s.cargo_bill_id = b.id) DESC, s.id DESC
      LIMIT 1
    ) sh ON true
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'cargo'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_people_group cg2
      ON cg2.tenant_id = b.tenant_id
      AND cg2.id = COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, sh.pp_cargo_group_id)
      AND cg2.deleted_at IS NULL
    LEFT JOIN public.pp_report_shipment_snapshot ss
      ON ss.tenant_id = b.tenant_id
      AND ss.shipment_id = sh.id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_cargo'
      AND b.status <> 'voided'
  ),
  period_paid_by_bill AS (
    SELECT
      bs.bill_id,
      COALESCE(SUM(bs.allocated_amount), 0) AS paid_in_period
    FROM money_kernel.bill_settlements bs
    INNER JOIN cargo_bills cb ON cb.bill_id = bs.bill_id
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
  claims_by_group AS (
    SELECT
      c.pp_cargo_group_id,
      COALESCE(SUM(c.excess_debit_amount), 0) AS claim_debit_balance
    FROM public.pp_cargo_claims c
    WHERE c.tenant_id = p_tenant_id
      AND c.status IN ('open', 'partially_applied')
      AND c.deleted_at IS NULL
    GROUP BY c.pp_cargo_group_id
  ),
  grouped AS (
    SELECT
      cb.pp_cargo_group_id,
      cb.cargo_partner_name,
      cb.currency_code,
      COUNT(*)::int AS bill_count,
      COUNT(*) FILTER (WHERE cb.status <> 'draft' AND cb.due_amount > 0)::int AS open_bill_count,
      COUNT(*) FILTER (WHERE cb.status = 'draft')::int AS draft_bill_count,
      COALESCE(SUM(cb.shipped_weight_kg), 0) AS shipped_weight_kg,
      COALESCE(SUM(cb.billed_weight_kg), 0) AS billed_weight_kg,
      COALESCE(SUM(cb.total_amount), 0) AS total_billed,
      COALESCE(SUM(cb.paid_amount), 0) AS total_paid,
      COALESCE(SUM(cb.due_amount), 0) AS total_due,
      COALESCE(SUM(COALESCE(ppb.paid_in_period, 0)), 0) AS paid_in_period,
      COALESCE(MAX(cl.claim_debit_balance), 0) AS claim_debit_balance,
      COALESCE(SUM(cb.ap_cargo_bdt), 0) AS ap_cargo_bdt,
      COALESCE(SUM(cb.ar_cargo_bdt), 0) AS ar_cargo_bdt
    FROM cargo_bills cb
    LEFT JOIN period_paid_by_bill ppb ON ppb.bill_id = cb.bill_id
    LEFT JOIN claims_by_group cl ON cl.pp_cargo_group_id = cb.pp_cargo_group_id
    GROUP BY cb.pp_cargo_group_id, cb.cargo_partner_name, cb.currency_code
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'row_key', COALESCE(g.pp_cargo_group_id::text, 'none') || '::' || g.currency_code,
        'pp_cargo_group_id', g.pp_cargo_group_id,
        'cargo_partner_name', g.cargo_partner_name,
        'currency_code', g.currency_code,
        'bill_count', g.bill_count,
        'open_bill_count', g.open_bill_count,
        'draft_bill_count', g.draft_bill_count,
        'shipped_weight_kg', round(g.shipped_weight_kg, 3),
        'billed_weight_kg', round(g.billed_weight_kg, 3),
        'total_billed', round(g.total_billed, 2),
        'total_paid', round(g.total_paid, 2),
        'total_due', round(g.total_due, 2),
        'paid_in_period', round(g.paid_in_period, 2),
        'claim_debit_balance', round(g.claim_debit_balance, 2),
        'ap_cargo_bdt', round(g.ap_cargo_bdt, 2),
        'ar_cargo_bdt', round(g.ar_cargo_bdt, 2),
        'cargo_margin_bdt', round(g.ar_cargo_bdt - g.ap_cargo_bdt, 2)
      )
      ORDER BY g.total_due DESC, g.total_billed DESC, g.cargo_partner_name ASC, g.currency_code ASC
    ),
    '[]'::jsonb
  )
  INTO v_rows
  FROM grouped g;

  RETURN jsonb_build_object('rows', v_rows);
END;
$$;

ALTER FUNCTION "public"."get_pp_cargo_report_list"(bigint, text, text, integer) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_cargo_report_list"(bigint, text, text, integer) TO "authenticated", "service_role";


CREATE OR REPLACE FUNCTION "public"."get_pp_cargo_report_detail"(
  "p_tenant_id" bigint,
  "p_pp_cargo_group_id" bigint DEFAULT NULL,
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

  WITH cargo_bills AS (
    SELECT
      b.id AS ap_bill_id,
      b.invoice_no,
      NULLIF(b.meta->>'cargo_invoice_no', '') AS cargo_invoice_no,
      b.invoice_date,
      b.status,
      COALESCE(NULLIF(b.meta->>'pp_cargo_group_id', '')::bigint, cg.id, sh.pp_cargo_group_id) AS pp_cargo_group_id,
      COALESCE(NULLIF(b.meta->>'pp_shipment_id', '')::bigint, sh.id) AS shipment_id,
      COALESCE(sh.shipment_code, NULLIF(b.meta->>'shipment_code', '')) AS shipment_code,
      sh.name AS shipment_name,
      COALESCE(ss.actual_weight_kg, sh.total_weight_kg, 0) AS weight_kg,
      COALESCE(ss.billed_weight_kg, 0) AS billed_weight_kg,
      COALESCE(b.currency_code, 'GBP') AS currency_code,
      COALESCE(b.total_amount, 0) AS total_amount,
      COALESCE(b.paid_amount, 0) AS paid_amount,
      COALESCE(b.due_amount, 0) AS due_amount,
      COALESCE(ss.ap_cargo_bdt, b.total_amount * NULLIF(b.meta->>'books_exchange_rate', '')::numeric, 0) AS ap_cargo_bdt,
      COALESCE(ss.ar_cargo_bdt, 0) AS ar_cargo_bdt,
      b.note
    FROM money_kernel.bills b
    LEFT JOIN LATERAL (
      SELECT s.id, s.shipment_code, s.name, s.total_weight_kg, s.pp_cargo_group_id
      FROM public.pp_shipment s
      WHERE s.tenant_id = b.tenant_id
        AND s.deleted_at IS NULL
        AND (s.cargo_bill_id = b.id OR s.id = NULLIF(b.meta->>'pp_shipment_id', '')::bigint)
      ORDER BY (s.cargo_bill_id = b.id) DESC, s.id DESC
      LIMIT 1
    ) sh ON true
    LEFT JOIN public.pp_people_group cg
      ON cg.tenant_id = b.tenant_id
      AND cg.type = 'cargo'
      AND cg.deleted_at IS NULL
      AND cg.profile_id = b.counterparty_profile_id
    LEFT JOIN public.pp_report_shipment_snapshot ss
      ON ss.tenant_id = b.tenant_id
      AND ss.shipment_id = sh.id
    WHERE b.tenant_id = p_tenant_id
      AND b.kind = 'proxy_purchase_cargo'
      AND b.status <> 'voided'
  )
  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'ap_bill_id', cb.ap_bill_id,
        'invoice_no', cb.invoice_no,
        'cargo_invoice_no', cb.cargo_invoice_no,
        'invoice_date', cb.invoice_date,
        'status', cb.status,
        'shipment_id', cb.shipment_id,
        'shipment_code', cb.shipment_code,
        'shipment_name', cb.shipment_name,
        'weight_kg', round(cb.weight_kg, 3),
        'billed_weight_kg', round(cb.billed_weight_kg, 3),
        'currency_code', cb.currency_code,
        'total_amount', round(cb.total_amount, 2),
        'paid_amount', round(cb.paid_amount, 2),
        'due_amount', round(cb.due_amount, 2),
        'ap_cargo_bdt', round(cb.ap_cargo_bdt, 2),
        'ar_cargo_bdt', round(cb.ar_cargo_bdt, 2),
        'note', cb.note
      )
      ORDER BY cb.invoice_date DESC NULLS LAST, cb.ap_bill_id DESC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM cargo_bills cb
  WHERE (
    (p_pp_cargo_group_id IS NULL AND cb.pp_cargo_group_id IS NULL)
    OR cb.pp_cargo_group_id = p_pp_cargo_group_id
  )
    AND (v_currency IS NULL OR cb.currency_code = v_currency);

  RETURN jsonb_build_object('bills', v_bills);
END;
$$;

ALTER FUNCTION "public"."get_pp_cargo_report_detail"(bigint, bigint, text) OWNER TO "postgres";
GRANT EXECUTE ON FUNCTION "public"."get_pp_cargo_report_detail"(bigint, bigint, text) TO "authenticated", "service_role";
