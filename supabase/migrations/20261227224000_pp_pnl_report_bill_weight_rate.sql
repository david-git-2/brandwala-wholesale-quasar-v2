-- Enrich get_pp_shipment_pnl_report bills_json with weight_kg, cargo_rate_per_kg,
-- txn_currency_code, and fx_rate from money_kernel.bills.meta.

CREATE OR REPLACE FUNCTION "public"."get_pp_shipment_pnl_report"(
  "p_tenant_id" bigint,
  "p_shipment_id" bigint,
  "p_force_refresh" boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET "search_path" TO 'public', 'money_kernel', 'pg_temp'
AS $$
DECLARE
  v_snap public.pp_report_shipment_snapshot%ROWTYPE;
  v_enriched_bills jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_snap := public._refresh_pp_shipment_snapshot_core(p_tenant_id, p_shipment_id, NOT COALESCE(p_force_refresh, false));

  SELECT COALESCE(
    jsonb_agg(
      elem || jsonb_build_object(
        'weight_kg', NULLIF(b.meta->>'weight_kg', '')::numeric,
        'cargo_rate_per_kg', NULLIF(b.meta->>'cargo_rate_per_kg', '')::numeric,
        'txn_currency_code', NULLIF(b.meta->>'txn_currency_code', ''),
        'fx_rate', NULLIF(b.meta->>'books_exchange_rate', '')::numeric
      )
      ORDER BY ord
    ),
    '[]'::jsonb
  )
  INTO v_enriched_bills
  FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) WITH ORDINALITY AS arr(elem, ord)
  LEFT JOIN money_kernel.bills b
    ON b.id = (elem->>'id')::bigint
   AND b.tenant_id = p_tenant_id;

  RETURN to_jsonb(v_snap) || jsonb_build_object('bills_json', v_enriched_bills);
END;
$$;
