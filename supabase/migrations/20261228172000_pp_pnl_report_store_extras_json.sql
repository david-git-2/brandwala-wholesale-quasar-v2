-- Add store_extras_json to get_pp_shipment_pnl_report so the UI can show
-- which AP and AR bills/stores contribute to Store Extras Net.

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
  v_store_extras jsonb;
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_snap := public._refresh_pp_shipment_snapshot_core(p_tenant_id, p_shipment_id, NOT COALESCE(p_force_refresh, false));

  SELECT COALESCE(
    jsonb_agg(
      (
        CASE
          WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo')
            AND COALESCE(b.currency_code, 'BDT') <> 'BDT'
          THEN elem || jsonb_build_object(
            'bdt_amount',
            round(
              b.total_amount * COALESCE(ap_fx.active_rate, v_snap.settlement_fx_rate),
              2
            )
          )
          ELSE elem
        END
      ) || jsonb_build_object(
        'weight_kg', NULLIF(b.meta->>'weight_kg', '')::numeric,
        'cargo_rate_per_kg', NULLIF(b.meta->>'cargo_rate_per_kg', '')::numeric,
        'txn_currency_code', NULLIF(b.meta->>'txn_currency_code', ''),
        'fx_rate',
          CASE
            WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo') THEN
              ap_fx.active_rate
            ELSE
              NULLIF(b.meta->>'books_exchange_rate', '')::numeric
          END
      )
      ORDER BY ord
    ),
    '[]'::jsonb
  )
  INTO v_enriched_bills
  FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) WITH ORDINALITY AS arr(elem, ord)
  LEFT JOIN money_kernel.bills b
    ON b.id = (elem->>'id')::bigint
   AND b.tenant_id = p_tenant_id
  LEFT JOIN LATERAL (
    SELECT
      CASE
        WHEN SUM(bs.allocated_amount) > 0 THEN
          round(SUM(bs.allocated_amount * py.books_rate) / SUM(bs.allocated_amount), 6)
        ELSE NULL
      END AS active_rate
    FROM money_kernel.bill_settlements bs
    JOIN money_kernel.pays py
      ON py.id = bs.pays_id
     AND py.tenant_id = bs.tenant_id
    WHERE bs.bill_id = b.id
      AND bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND py.status = 'posted'
  ) ap_fx ON TRUE;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bill_id', b.id,
        'kind', b.kind,
        'invoice_no', b.invoice_no,
        'store_host', COALESCE(NULLIF(b.meta->>'pp_store_host', ''), arr.elem->>'counterparty', 'Store'),
        'description', COALESCE(NULLIF(bl.description, ''), NULLIF(bl.meta->>'kind', ''), 'Store extra'),
        'currency_code', b.currency_code,
        'source_amount', bl.line_total,
        'fx_rate',
          CASE
            WHEN b.kind = 'proxy_purchase_ap' AND COALESCE(b.currency_code, 'BDT') <> 'BDT' THEN
              COALESCE(public._pp_bill_active_fx_rate(p_tenant_id, b.id), v_snap.settlement_fx_rate)
            ELSE 1
          END,
        'bdt_amount',
          round(
            bl.line_total * CASE
              WHEN b.kind = 'proxy_purchase_ap' AND COALESCE(b.currency_code, 'BDT') <> 'BDT' THEN
                COALESCE(public._pp_bill_active_fx_rate(p_tenant_id, b.id), v_snap.settlement_fx_rate)
              ELSE 1
            END,
            2
          )
      )
      ORDER BY b.kind ASC, b.id ASC, bl.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_store_extras
  FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS arr(elem)
  JOIN money_kernel.bills b
    ON b.id = (arr.elem->>'id')::bigint
   AND b.tenant_id = p_tenant_id
   AND b.kind IN ('proxy_purchase_ap', 'proxy_purchase_ar')
   AND b.status <> 'voided'
  JOIN money_kernel.bill_lines bl
    ON bl.bill_id = b.id
   AND bl.tenant_id = p_tenant_id
   AND (
     bl.source_entity IS NULL
     OR COALESCE(bl.meta->>'kind', '') IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
   );

  RETURN to_jsonb(v_snap)
    || jsonb_build_object('bills_json', v_enriched_bills, 'store_extras_json', v_store_extras);
END;
$$;
