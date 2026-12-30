-- Include image_url from pp_order_lines on split AP bill allocation_items in get_pp_shipment_pnl_report.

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
  v_snap            public.pp_report_shipment_snapshot%ROWTYPE;
  v_enriched_bills  jsonb;
  v_store_extras    jsonb;
  v_fx_breakdown    jsonb;
  v_weighted_ap_fx  numeric(18,4);
BEGIN
  IF NOT public.has_active_tenant_membership(p_tenant_id) THEN
    RAISE EXCEPTION 'Not allowed for tenant %', p_tenant_id USING ERRCODE = '42501';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_snap := public._refresh_pp_shipment_snapshot_core(p_tenant_id, p_shipment_id, NOT COALESCE(p_force_refresh, false));

  WITH ship_ol AS (
    SELECT
      sl.order_line_id,
      SUM(sl.qty) AS ship_qty
    FROM public.pp_shipment_line sl
    WHERE sl.tenant_id = p_tenant_id
      AND sl.shipment_id = p_shipment_id
      AND sl.deleted_at IS NULL
    GROUP BY sl.order_line_id
  ),
  bill_ol AS (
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
  ap_bill_alloc AS (
    SELECT
      x.bill_id,
      round(
        x.ship_items_source
        + x.extras_source * (x.ship_item_qty / GREATEST(x.total_item_qty, 1)),
        4
      ) AS allocated_source_amount
    FROM (
      SELECT
        b.id AS bill_id,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
              AND so.order_line_id IS NOT NULL
            THEN bl.line_total * (LEAST(bl.quantity, so.ship_qty) / GREATEST(bl.quantity, 1))
            ELSE 0
          END
        ), 0) AS ship_items_source,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
              AND so.order_line_id IS NOT NULL
            THEN LEAST(bl.quantity, so.ship_qty)
            ELSE 0
          END
        ), 0) AS ship_item_qty,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
            THEN bl.quantity
            ELSE 0
          END
        ), 0) AS total_item_qty,
        COALESCE(SUM(
          CASE
            WHEN bl.source_entity IS NULL
              OR COALESCE(bl.meta->>'kind', '') IN ('store_shipping_fee', 'store_tax_fee', 'store_other_fee')
            THEN bl.line_total
            ELSE 0
          END
        ), 0) AS extras_source
      FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) AS arr(elem)
      JOIN money_kernel.bills b
        ON b.id = (arr.elem->>'id')::bigint
       AND b.tenant_id = p_tenant_id
       AND b.kind = 'proxy_purchase_ap'
       AND b.status <> 'voided'
      JOIN money_kernel.bill_lines bl
        ON bl.bill_id = b.id
       AND bl.tenant_id = p_tenant_id
      LEFT JOIN public.pp_purchase_batches pb
        ON bl.source_entity = 'public.pp_purchase_batches'
       AND pb.id = NULLIF(bl.source_id, '')::bigint
       AND pb.tenant_id = p_tenant_id
       AND pb.deleted_at IS NULL
      LEFT JOIN ship_ol so
        ON so.order_line_id = COALESCE(
          pb.order_line_id,
          CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
        )
      GROUP BY b.id
    ) x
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
  ),
  enriched_rows AS (
    SELECT
      arr.ord,
      arr.elem,
      b.id,
      b.kind,
      COALESCE(b.currency_code, 'BDT') AS currency_code,
      b.total_amount,
      b.meta,
      rel.related_bills,
      CASE
        WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo') THEN
          COALESCE(ap_fx.active_rate, NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_snap.settlement_fx_rate)
        ELSE
          NULLIF(b.meta->>'books_exchange_rate', '')::numeric
      END AS effective_fx,
      CASE
        WHEN b.kind = 'proxy_purchase_ap' AND alloc.allocated_source_amount IS NOT NULL
          THEN alloc.allocated_source_amount
        ELSE b.total_amount
      END AS allocated_source_amount,
      CASE
        WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo')
          AND COALESCE(b.currency_code, 'BDT') <> 'BDT'
        THEN round(
          b.total_amount * COALESCE(ap_fx.active_rate, NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_snap.settlement_fx_rate),
          2
        )
        ELSE COALESCE((arr.elem->>'bdt_amount')::numeric, b.total_amount)
      END AS full_bdt_amount,
      CASE
        WHEN b.kind IN ('proxy_purchase_ap', 'proxy_purchase_cargo')
          AND COALESCE(b.currency_code, 'BDT') <> 'BDT'
        THEN round(
          (CASE
            WHEN b.kind = 'proxy_purchase_ap' AND alloc.allocated_source_amount IS NOT NULL
              THEN alloc.allocated_source_amount
            ELSE b.total_amount
          END) * COALESCE(ap_fx.active_rate, NULLIF(b.meta->>'books_exchange_rate', '')::numeric, v_snap.settlement_fx_rate),
          2
        )
        ELSE COALESCE((arr.elem->>'bdt_amount')::numeric, b.total_amount)
      END AS allocated_bdt_amount
    FROM jsonb_array_elements(COALESCE(v_snap.bills_json, '[]'::jsonb)) WITH ORDINALITY AS arr(elem, ord)
    LEFT JOIN money_kernel.bills b
      ON b.id = (arr.elem->>'id')::bigint
     AND b.tenant_id = p_tenant_id
    LEFT JOIN ap_bill_alloc alloc
      ON alloc.bill_id = b.id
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
    ) ap_fx ON TRUE
  )
  SELECT COALESCE(
    jsonb_agg(
      er.elem || jsonb_build_object(
        'bdt_amount', er.full_bdt_amount,
        'allocated_source_amount', round(COALESCE(er.allocated_source_amount, 0), 4),
        'allocated_bdt_amount', round(COALESCE(er.allocated_bdt_amount, 0), 2),
        'is_partial_shipment', (
          er.kind = 'proxy_purchase_ap'
          AND (
            abs(COALESCE(er.allocated_source_amount, 0) - COALESCE(er.total_amount, 0)) > 0.005
            OR abs(COALESCE(er.allocated_bdt_amount, 0) - COALESCE(er.full_bdt_amount, 0)) > 0.05
          )
        ),
        'allocation_items', CASE
          WHEN er.kind = 'proxy_purchase_ap'
            AND (
              abs(COALESCE(er.allocated_source_amount, 0) - COALESCE(er.total_amount, 0)) > 0.005
              OR abs(COALESCE(er.allocated_bdt_amount, 0) - COALESCE(er.full_bdt_amount, 0)) > 0.05
            )
          THEN COALESCE((
            SELECT jsonb_agg(item_obj ORDER BY (item_obj->>'in_shipment')::boolean DESC, (item_obj->>'line_no')::int ASC)
            FROM (
              SELECT
                bl.line_no,
                jsonb_build_object(
                  'line_no', bl.line_no,
                  'order_line_id', ol.id,
                  'sku', CASE WHEN ol.id IS NOT NULL THEN 'PP-' || ol.id::text ELSE NULL END,
                  'image_url', NULLIF(trim(ol.image_url), ''),
                  'description', COALESCE(NULLIF(trim(bl.description), ''), NULLIF(trim(ol.product_name), ''), 'Item'),
                  'in_shipment', true,
                  'qty', LEAST(bl.quantity, so.ship_qty),
                  'bill_qty', bl.quantity,
                  'source_amount', round(bl.line_total * (LEAST(bl.quantity, so.ship_qty) / GREATEST(bl.quantity, 1)), 2),
                  'bdt_amount', round(
                    bl.line_total * (LEAST(bl.quantity, so.ship_qty) / GREATEST(bl.quantity, 1))
                    * COALESCE(er.effective_fx, v_snap.settlement_fx_rate),
                    2
                  ),
                  'status', COALESCE(ol.placement_status, 'shipped')
                ) AS item_obj
              FROM money_kernel.bill_lines bl
              LEFT JOIN public.pp_purchase_batches pb
                ON bl.source_entity = 'public.pp_purchase_batches'
               AND pb.id = NULLIF(bl.source_id, '')::bigint
               AND pb.tenant_id = p_tenant_id
               AND pb.deleted_at IS NULL
              LEFT JOIN public.pp_order_lines ol
                ON ol.tenant_id = p_tenant_id
               AND ol.id = COALESCE(
                 pb.order_line_id,
                 CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
               )
              JOIN ship_ol so ON so.order_line_id = ol.id
              WHERE bl.bill_id = er.id
                AND bl.tenant_id = p_tenant_id
                AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
                AND LEAST(bl.quantity, so.ship_qty) > 0

              UNION ALL

              SELECT
                bl.line_no,
                jsonb_build_object(
                  'line_no', bl.line_no,
                  'order_line_id', ol.id,
                  'sku', CASE WHEN ol.id IS NOT NULL THEN 'PP-' || ol.id::text ELSE NULL END,
                  'image_url', NULLIF(trim(ol.image_url), ''),
                  'description', COALESCE(NULLIF(trim(bl.description), ''), NULLIF(trim(ol.product_name), ''), 'Item'),
                  'in_shipment', false,
                  'qty', GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0),
                  'bill_qty', bl.quantity,
                  'source_amount', round(bl.line_total * (GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0) / GREATEST(bl.quantity, 1)), 2),
                  'bdt_amount', round(
                    bl.line_total * (GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0) / GREATEST(bl.quantity, 1))
                    * COALESCE(er.effective_fx, v_snap.settlement_fx_rate),
                    2
                  ),
                  'status', COALESCE(ol.placement_status, 'unshipped')
                ) AS item_obj
              FROM money_kernel.bill_lines bl
              LEFT JOIN public.pp_purchase_batches pb
                ON bl.source_entity = 'public.pp_purchase_batches'
               AND pb.id = NULLIF(bl.source_id, '')::bigint
               AND pb.tenant_id = p_tenant_id
               AND pb.deleted_at IS NULL
              LEFT JOIN public.pp_order_lines ol
                ON ol.tenant_id = p_tenant_id
               AND ol.id = COALESCE(
                 pb.order_line_id,
                 CASE WHEN bl.source_entity = 'public.pp_order_lines' THEN NULLIF(bl.source_id, '')::bigint END
               )
              LEFT JOIN ship_ol so ON so.order_line_id = ol.id
              WHERE bl.bill_id = er.id
                AND bl.tenant_id = p_tenant_id
                AND bl.source_entity IN ('public.pp_purchase_batches', 'public.pp_order_lines')
                AND GREATEST(bl.quantity - COALESCE(so.ship_qty, 0), 0) > 0
            ) split_items
          ), '[]'::jsonb)
          ELSE '[]'::jsonb
        END,
        'store_host', NULLIF(er.meta->>'pp_store_host', ''),
        'weight_kg', NULLIF(er.meta->>'weight_kg', '')::numeric,
        'cargo_rate_per_kg', NULLIF(er.meta->>'cargo_rate_per_kg', '')::numeric,
        'txn_currency_code', NULLIF(er.meta->>'txn_currency_code', ''),
        'fx_rate', er.effective_fx,
        'related_bills', COALESCE(er.related_bills, '[]'::jsonb)
      )
      ORDER BY er.ord
    ),
    '[]'::jsonb
  )
  INTO v_enriched_bills
  FROM enriched_rows er;

  WITH b_agg AS (
    SELECT
      COALESCE(SUM((e->>'allocated_source_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_ap' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS store_ap_source,
      COALESCE(SUM((e->>'allocated_bdt_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_ap' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS store_ap_bdt,
      COALESCE(SUM((e->>'allocated_source_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_cargo' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS cargo_ap_source,
      COALESCE(SUM((e->>'allocated_bdt_amount')::numeric) FILTER (
        WHERE e->>'kind' = 'proxy_purchase_cargo' AND COALESCE(e->>'currency_code', 'BDT') <> 'BDT'
      ), 0) AS cargo_ap_bdt,
      CASE
        WHEN COALESCE(SUM((e->>'bdt_amount')::numeric) FILTER (
          WHERE e->>'kind' IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
            AND NULLIF(e->>'fx_rate', '')::numeric > 0
        ), 0) > 0
        THEN round(
          SUM((e->>'bdt_amount')::numeric * NULLIF(e->>'fx_rate', '')::numeric) FILTER (
            WHERE e->>'kind' IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
              AND NULLIF(e->>'fx_rate', '')::numeric > 0
          )
          / SUM((e->>'bdt_amount')::numeric) FILTER (
            WHERE e->>'kind' IN ('proxy_purchase_ar', 'proxy_purchase_ar_cargo')
              AND NULLIF(e->>'fx_rate', '')::numeric > 0
          ),
          4
        )
        ELSE NULL
      END AS ar_fx
    FROM jsonb_array_elements(COALESCE(v_enriched_bills, '[]'::jsonb)) AS arr(e)
  )
  SELECT
    CASE
      WHEN (store_ap_source + cargo_ap_source) > 0
        THEN round((store_ap_bdt + cargo_ap_bdt) / (store_ap_source + cargo_ap_source), 4)
      ELSE v_snap.settlement_fx_rate
    END,
    jsonb_build_object(
      'weighted_ap_fx', CASE
        WHEN (store_ap_source + cargo_ap_source) > 0
          THEN round((store_ap_bdt + cargo_ap_bdt) / (store_ap_source + cargo_ap_source), 4)
        ELSE v_snap.settlement_fx_rate
      END,
      'store_ap_fx', CASE WHEN store_ap_source > 0 THEN round(store_ap_bdt / store_ap_source, 4) ELSE NULL END,
      'store_ap_source', round(store_ap_source, 2),
      'store_ap_bdt', round(store_ap_bdt, 2),
      'cargo_ap_fx', CASE WHEN cargo_ap_source > 0 THEN round(cargo_ap_bdt / cargo_ap_source, 4) ELSE NULL END,
      'cargo_ap_source', round(cargo_ap_source, 2),
      'cargo_ap_bdt', round(cargo_ap_bdt, 2),
      'total_ap_source', round(store_ap_source + cargo_ap_source, 2),
      'total_ap_bdt', round(store_ap_bdt + cargo_ap_bdt, 2),
      'ar_fx', ar_fx
    )
  INTO v_weighted_ap_fx, v_fx_breakdown
  FROM b_agg;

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
    || jsonb_build_object(
      'settlement_fx_rate', COALESCE(v_weighted_ap_fx, v_snap.settlement_fx_rate),
      'fx_breakdown', COALESCE(v_fx_breakdown, '{}'::jsonb),
      'bills_json', v_enriched_bills,
      'store_extras_json', v_store_extras
    );
END;
$$;
