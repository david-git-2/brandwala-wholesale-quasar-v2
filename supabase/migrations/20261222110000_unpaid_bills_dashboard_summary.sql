-- Migration: Unpaid AR & AP Bills Dashboard Summary RPC + Partial Covering Index on money_kernel.bills

CREATE INDEX IF NOT EXISTS idx_mk_bills_tenant_unpaid_summary
  ON money_kernel.bills (tenant_id, due_amount DESC, id DESC)
  INCLUDE (kind, status, counterparty_profile_id, to_profile_id, from_profile_id, invoice_no)
  WHERE status IN ('issued', 'partial') AND due_amount > 0;

CREATE OR REPLACE FUNCTION public.rpc_unpaid_bills_dashboard_summary(
  p_tenant_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_id     bigint;
  v_ar_count     integer := 0;
  v_ar_total_due numeric := 0;
  v_ap_count     integer := 0;
  v_ap_total_due numeric := 0;
  v_ar_rows      jsonb := '[]'::jsonb;
  v_ap_rows      jsonb := '[]'::jsonb;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  v_books_id := public.resolve_books_tenant_id(p_tenant_id);

  IF NOT (
    public.is_superadmin()
    OR public.membership_has_module_action(p_tenant_id, 'global_invoice', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_invoice', 'view')
    OR public.user_can_manage_books_tenant(v_books_id)
  ) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  WITH unpaid AS MATERIALIZED (
    SELECT
      b.id,
      b.invoice_no,
      b.status,
      b.due_amount,
      COALESCE(b.counterparty_profile_id, b.to_profile_id, b.from_profile_id) AS profile_id,
      CASE
        WHEN b.kind IN (
          'shipment_cost_ap',
          'dropship_courier_ap',
          'proxy_purchase_ap',
          'proxy_purchase_cargo',
          'manual_ap'
        ) THEN 'ap'
        WHEN b.kind IN (
          'sales_invoice_wholesale',
          'sales_invoice_retail',
          'sales_invoice_dropship',
          'dropship_courier_ar',
          'proxy_purchase_ar',
          'proxy_purchase_ar_cargo',
          'manual_warehouse_sale',
          'manual_ar',
          'debit_note'
        ) OR b.kind LIKE 'sales_invoice_%' THEN 'ar'
        ELSE NULL
      END AS bill_side
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_books_id
      AND b.status IN ('issued', 'partial')
      AND b.due_amount > 0
  ),
  classified AS (
    SELECT * FROM unpaid WHERE bill_side IS NOT NULL
  ),
  totals AS (
    SELECT
      count(*) FILTER (WHERE bill_side = 'ar')::integer AS ar_count,
      COALESCE(sum(due_amount) FILTER (WHERE bill_side = 'ar'), 0) AS ar_total_due,
      count(*) FILTER (WHERE bill_side = 'ap')::integer AS ap_count,
      COALESCE(sum(due_amount) FILTER (WHERE bill_side = 'ap'), 0) AS ap_total_due
    FROM classified
  ),
  top_ar AS (
    SELECT id, invoice_no, status, due_amount, profile_id
    FROM classified
    WHERE bill_side = 'ar'
    ORDER BY due_amount DESC, id DESC
    LIMIT 4
  ),
  top_ap AS (
    SELECT id, invoice_no, status, due_amount, profile_id
    FROM classified
    WHERE bill_side = 'ap'
    ORDER BY due_amount DESC, id DESC
    LIMIT 4
  ),
  ar_json AS (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', t.id,
          'invoice_no', t.invoice_no,
          'profile_id', t.profile_id,
          'person', COALESCE(pr.name, t.invoice_no, 'Unknown'),
          'status', t.status,
          'due_amount', t.due_amount
        )
        ORDER BY t.due_amount DESC, t.id DESC
      ),
      '[]'::jsonb
    ) AS rows_json
    FROM top_ar t
    LEFT JOIN public.profiles pr
      ON pr.id = t.profile_id AND pr.tenant_id = v_books_id
  ),
  ap_json AS (
    SELECT COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'id', t.id,
          'invoice_no', t.invoice_no,
          'profile_id', t.profile_id,
          'person', COALESCE(pr.name, t.invoice_no, 'Unknown'),
          'status', t.status,
          'due_amount', t.due_amount
        )
        ORDER BY t.due_amount DESC, t.id DESC
      ),
      '[]'::jsonb
    ) AS rows_json
    FROM top_ap t
    LEFT JOIN public.profiles pr
      ON pr.id = t.profile_id AND pr.tenant_id = v_books_id
  )
  SELECT
    totals.ar_count,
    totals.ar_total_due,
    totals.ap_count,
    totals.ap_total_due,
    ar_json.rows_json,
    ap_json.rows_json
  INTO
    v_ar_count,
    v_ar_total_due,
    v_ap_count,
    v_ap_total_due,
    v_ar_rows,
    v_ap_rows
  FROM totals, ar_json, ap_json;

  RETURN jsonb_build_object(
    'ar', jsonb_build_object(
      'total_count', COALESCE(v_ar_count, 0),
      'total_due',   COALESCE(v_ar_total_due, 0),
      'rows',        COALESCE(v_ar_rows, '[]'::jsonb)
    ),
    'ap', jsonb_build_object(
      'total_count', COALESCE(v_ap_count, 0),
      'total_due',   COALESCE(v_ap_total_due, 0),
      'rows',        COALESCE(v_ap_rows, '[]'::jsonb)
    )
  );
END;
$$;

ALTER FUNCTION public.rpc_unpaid_bills_dashboard_summary(bigint) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.rpc_unpaid_bills_dashboard_summary(bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_unpaid_bills_dashboard_summary(bigint) TO authenticated, service_role;
