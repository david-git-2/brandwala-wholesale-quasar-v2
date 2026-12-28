-- Include store_host (meta.pp_store_host) on bills_json and related_bills in get_pp_shipment_pnl_report.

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

  WITH bill_ol AS (
    SELECT DISTINCT
      (arr.elem->>'id')::bigint AS bill_id,
      arr.elem->>'kind' AS kind,
      COALESCE(
        NULLIF(bl.meta->>'pp_order_line_id', '')::bigint,
        pb.order_line_id,
        sl.order_line_id,
        CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
      ) AS order_line_id
    FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS arr(elem)
    JOIN money_kernel.bill_lines bl
      ON bl.bill_id = (arr.elem->>'id')::bigint
     AND bl.tenant_id = p_tenant_id
    LEFT JOIN public.pp_purchase_batches pb
      ON bl.source_entity = 'public.pp_purchase_batches'
     AND pb.id = NULLIF(bl.source_id, '')::bigint
     AND pb.tenant_id = p_tenant_id
     AND pb.deleted_at IS NULL
    LEFT JOIN public.pp_shipment_line sl
      ON bl.source_entity = 'public.pp_shipment_line'
     AND sl.id = NULLIF(bl.source_id, '')::bigint
     AND sl.tenant_id = p_tenant_id
     AND sl.deleted_at IS NULL
    WHERE (arr.elem->>'kind') IN ('proxy_purchase_ap', 'proxy_purchase_ar')
      AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines', 'public.pp_shipment_line')
  ),
  product_links AS (
    SELECT DISTINCT a.bill_id, b.bill_id AS related_bill_id
    FROM bill_ol a
    JOIN bill_ol b
      ON b.order_line_id = a.order_line_id
     AND a.order_line_id IS NOT NULL
     AND (
       (a.kind = 'proxy_purchase_ap' AND b.kind = 'proxy_purchase_ar')
       OR (a.kind = 'proxy_purchase_ar' AND b.kind = 'proxy_purchase_ap')
     )
  ),
  cargo_links AS (
    SELECT DISTINCT
      (a.elem->>'id')::bigint AS bill_id,
      (b.elem->>'id')::bigint AS related_bill_id
    FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS a(elem)
    JOIN jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS b(elem)
      ON (
        (a.elem->>'kind' = 'proxy_purchase_cargo' AND b.elem->>'kind' = 'proxy_purchase_ar_cargo')
        OR (a.elem->>'kind' = 'proxy_purchase_ar_cargo' AND b.elem->>'kind' = 'proxy_purchase_cargo')
      )
  ),
  all_links AS (
    SELECT bill_id, related_bill_id FROM product_links
    UNION
    SELECT bill_id, related_bill_id FROM cargo_links
  ),
  related_by_bill AS (
    SELECT
      l.bill_id,
      jsonb_agg(
        jsonb_build_object(
          'id', rb.id,
          'invoice_no', rb.invoice_no,
          'status', rb.status,
          'store_host', NULLIF(rb.meta->>'pp_store_host', ''),
          'bdt_amount', COALESCE((r_elem.elem->>'bdt_amount')::numeric, rb.total_amount)
        )
        ORDER BY rb.id ASC
      ) AS related_bills
    FROM all_links l
    JOIN money_kernel.bills rb
      ON rb.id = l.related_bill_id
     AND rb.tenant_id = p_tenant_id
     AND rb.status <> 'voided'
    LEFT JOIN jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS r_elem(elem)
      ON (r_elem.elem->>'id')::bigint = rb.id
    GROUP BY l.bill_id
  )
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
        'store_host', NULLIF(b.meta->>'pp_store_host', ''),
        'weight_kg', NULLIF(b.meta->>'weight_kg', '')::numeric,
        'cargo_rate_per_kg', NULLIF(b.meta->>'cargo_rate_per_kg', '')::numeric,
        'txn_currency_code', NULLIF(b.meta->>'txn_currency_code', ''),
        'fx_rate',
          CASE
            WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo') THEN
              ap_fx.active_rate
            ELSE
              NULLIF(b.meta->>'books_exchange_rate', '')::numeric
          END,
        'related_bills', COALESCE(rel.related_bills, '[]'::jsonb)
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
  LEFT JOIN related_by_bill rel
    ON rel.bill_id = b.id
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
