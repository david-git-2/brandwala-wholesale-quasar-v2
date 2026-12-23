-- Shipment Report v2: reason-separated outcome counts on snapshots + dedicated outcome breakdown RPC

-- 1. Add per-reason quantity columns to global_shipment_report_snapshots
ALTER TABLE public.global_shipment_report_snapshots
  ADD COLUMN IF NOT EXISTS missing_qty integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS damaged_qty integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS other_qty   integer NOT NULL DEFAULT 0;

-- Backfill existing snapshot rows from global_shipment_item_outcomes
UPDATE public.global_shipment_report_snapshots s
SET
  missing_qty = coalesce(agg.missing_qty, 0),
  damaged_qty = coalesce(agg.damaged_qty, 0),
  other_qty   = coalesce(agg.other_qty, 0)
FROM (
  SELECT
    gsi.shipment_id,
    coalesce(sum(o.quantity) FILTER (WHERE o.reason = 'missing'::public.global_shipment_outcome_reason), 0)::integer AS missing_qty,
    coalesce(sum(o.quantity) FILTER (WHERE o.reason = 'damaged'::public.global_shipment_outcome_reason), 0)::integer AS damaged_qty,
    coalesce(sum(o.quantity) FILTER (WHERE o.reason = 'other'::public.global_shipment_outcome_reason), 0)::integer   AS other_qty
  FROM public.global_shipment_items gsi
  JOIN public.global_shipment_item_outcomes o ON o.shipment_item_id = gsi.id
  WHERE o.reason IN (
    'missing'::public.global_shipment_outcome_reason,
    'damaged'::public.global_shipment_outcome_reason,
    'other'::public.global_shipment_outcome_reason
  )
  GROUP BY gsi.shipment_id
) agg
WHERE s.shipment_id = agg.shipment_id;

-- 2. Update recalculate_shipment_report_snapshot to populate missing_qty, damaged_qty, other_qty
CREATE OR REPLACE FUNCTION public.recalculate_shipment_report_snapshot(
  p_tenant_id bigint,
  p_shipment_id bigint
)
RETURNS public.global_shipment_report_snapshots
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public', 'money_kernel'
AS $$
DECLARE
  v_books_id bigint;
  v_detail jsonb;
  v_qty jsonb;
  v_pm jsonb;
  v_fx jsonb;
  v_goods_bucket jsonb;
  v_freight_bucket jsonb;
  v_sold_cogs numeric(18,4) := 0;
  v_missing_qty integer := 0;
  v_damaged_qty integer := 0;
  v_other_qty integer := 0;
  v_row public.global_shipment_report_snapshots;
BEGIN
  IF p_tenant_id IS NULL OR p_shipment_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and shipment_id are required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  v_detail := public.get_tenant_shipment_report_detail(p_tenant_id, p_shipment_id);
  v_qty := coalesce(v_detail->'qty_summary', '{}'::jsonb);
  v_pm := coalesce(v_detail->'profit_matrix', '{}'::jsonb);
  v_fx := coalesce(v_detail->'exchange_rates', '{}'::jsonb);

  SELECT elem INTO v_goods_bucket
  FROM jsonb_array_elements(coalesce(v_detail->'cost_buckets', '[]'::jsonb)) elem
  WHERE elem->>'ap_kind' = 'material'
  LIMIT 1;

  SELECT elem INTO v_freight_bucket
  FROM jsonb_array_elements(coalesce(v_detail->'cost_buckets', '[]'::jsonb)) elem
  WHERE elem->>'ap_kind' = 'freight'
  LIMIT 1;

  SELECT coalesce(sum((item->>'cogs')::numeric), 0)
  INTO v_sold_cogs
  FROM jsonb_array_elements(coalesce(v_detail->'pnl'->'items', '[]'::jsonb)) item;

  SELECT
    coalesce(sum(o.quantity) FILTER (WHERE o.reason = 'missing'::public.global_shipment_outcome_reason), 0)::integer,
    coalesce(sum(o.quantity) FILTER (WHERE o.reason = 'damaged'::public.global_shipment_outcome_reason), 0)::integer,
    coalesce(sum(o.quantity) FILTER (WHERE o.reason = 'other'::public.global_shipment_outcome_reason), 0)::integer
  INTO v_missing_qty, v_damaged_qty, v_other_qty
  FROM public.global_shipment_items gsi
  JOIN public.global_shipment_item_outcomes o ON o.shipment_item_id = gsi.id
  WHERE gsi.shipment_id = p_shipment_id
    AND o.reason IN (
      'missing'::public.global_shipment_outcome_reason,
      'damaged'::public.global_shipment_outcome_reason,
      'other'::public.global_shipment_outcome_reason
    );

  INSERT INTO public.global_shipment_report_snapshots (
    shipment_id,
    tenant_id,
    should_arrive,
    arrived_qty,
    sold_qty,
    warehouse_remaining,
    warehouse_stalled,
    lost_qty,
    missing_qty,
    damaged_qty,
    other_qty,
    warehouse_value_bdt,
    goods_cost_bdt,
    freight_cost_bdt,
    gross_cost_bdt,
    vendor_credit_bdt,
    vendor_credit_count,
    net_cost_bdt,
    total_sell_bdt,
    unpaid_total_bdt,
    sold_cogs_bdt,
    net_cash_profit_bdt,
    foreign_currency,
    goods_foreign_amount,
    freight_foreign_amount,
    product_fx_rate,
    freight_fx_rate,
    blended_fx_rate,
    cargo_foreign_per_kg,
    cost_by_currency,
    last_computed_at,
    is_stale,
    computed_by
  )
  VALUES (
    p_shipment_id,
    v_books_id,
    coalesce((v_qty->>'should_arrive')::integer, 0),
    coalesce((v_qty->>'arrived')::integer, 0),
    coalesce((v_qty->>'sold')::integer, 0),
    coalesce((v_qty->>'warehouse_remaining')::integer, 0),
    coalesce((v_qty->>'warehouse_stalled')::integer, 0),
    coalesce((v_qty->>'loss_at_shipment')::integer, 0),
    v_missing_qty,
    v_damaged_qty,
    v_other_qty,
    coalesce((v_qty->>'warehouse_value_bdt')::numeric, 0),
    coalesce((v_goods_bucket->>'bdt_amount')::numeric, 0),
    coalesce((v_freight_bucket->>'bdt_amount')::numeric, 0),
    coalesce((v_pm->>'total_cost_bdt')::numeric, 0),
    coalesce((v_pm->>'vendor_credit_bdt')::numeric, 0),
    coalesce((v_pm->>'vendor_credit_count')::integer, 0),
    coalesce((v_pm->>'net_cost_bdt')::numeric, 0),
    coalesce((v_pm->>'total_sell_bdt')::numeric, 0),
    coalesce((v_pm->>'unpaid_total_bdt')::numeric, 0),
    v_sold_cogs,
    coalesce((v_pm->>'net_profit_loss_bdt')::numeric, 0),
    coalesce(v_goods_bucket->>'foreign_currency', v_freight_bucket->>'foreign_currency'),
    coalesce((v_goods_bucket->>'foreign_amount')::numeric, 0),
    coalesce((v_freight_bucket->>'foreign_amount')::numeric, 0),
    (v_fx->>'product_rate')::numeric,
    (v_fx->>'freight_rate')::numeric,
    (v_fx->>'blended_rate')::numeric,
    (v_fx->>'cargo_foreign_per_kg')::numeric,
    coalesce(v_pm->'total_cost_by_currency', '[]'::jsonb),
    now(),
    false,
    auth.uid()
  )
  ON CONFLICT (shipment_id) DO UPDATE SET
    tenant_id = EXCLUDED.tenant_id,
    should_arrive = EXCLUDED.should_arrive,
    arrived_qty = EXCLUDED.arrived_qty,
    sold_qty = EXCLUDED.sold_qty,
    warehouse_remaining = EXCLUDED.warehouse_remaining,
    warehouse_stalled = EXCLUDED.warehouse_stalled,
    lost_qty = EXCLUDED.lost_qty,
    missing_qty = EXCLUDED.missing_qty,
    damaged_qty = EXCLUDED.damaged_qty,
    other_qty = EXCLUDED.other_qty,
    warehouse_value_bdt = EXCLUDED.warehouse_value_bdt,
    goods_cost_bdt = EXCLUDED.goods_cost_bdt,
    freight_cost_bdt = EXCLUDED.freight_cost_bdt,
    gross_cost_bdt = EXCLUDED.gross_cost_bdt,
    vendor_credit_bdt = EXCLUDED.vendor_credit_bdt,
    vendor_credit_count = EXCLUDED.vendor_credit_count,
    net_cost_bdt = EXCLUDED.net_cost_bdt,
    total_sell_bdt = EXCLUDED.total_sell_bdt,
    unpaid_total_bdt = EXCLUDED.unpaid_total_bdt,
    sold_cogs_bdt = EXCLUDED.sold_cogs_bdt,
    net_cash_profit_bdt = EXCLUDED.net_cash_profit_bdt,
    foreign_currency = EXCLUDED.foreign_currency,
    goods_foreign_amount = EXCLUDED.goods_foreign_amount,
    freight_foreign_amount = EXCLUDED.freight_foreign_amount,
    product_fx_rate = EXCLUDED.product_fx_rate,
    freight_fx_rate = EXCLUDED.freight_fx_rate,
    blended_fx_rate = EXCLUDED.blended_fx_rate,
    cargo_foreign_per_kg = EXCLUDED.cargo_foreign_per_kg,
    cost_by_currency = EXCLUDED.cost_by_currency,
    last_computed_at = EXCLUDED.last_computed_at,
    is_stale = false,
    computed_by = EXCLUDED.computed_by
  RETURNING * INTO v_row;

  RETURN v_row;
END;
$$;

-- 3. Dedicated RPC for item-level outcome breakdown (missing, damaged, other)
CREATE OR REPLACE FUNCTION public.get_shipment_report_outcome_breakdown(
  p_tenant_id bigint,
  p_shipment_id bigint
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_books_id bigint;
  v_summary jsonb;
  v_items jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_shipment_id IS NULL THEN
    RAISE EXCEPTION 'tenant_id and shipment_id are required';
  END IF;

  SELECT coalesce(t.parent_id, t.id)
  INTO v_books_id
  FROM public.tenants t
  WHERE t.id = p_tenant_id;

  IF v_books_id IS NULL THEN
    RAISE EXCEPTION 'Tenant not found';
  END IF;

  IF NOT (
    public.membership_has_module_action(p_tenant_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(v_books_id, 'reporting_treasury', 'view')
    OR public.membership_has_module_action(p_tenant_id, 'global_shipment', 'view')
    OR public.membership_has_module_action(v_books_id, 'global_shipment', 'view')
  ) THEN
    RAISE EXCEPTION 'Not authorized';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.global_shipments s
    WHERE s.id = p_shipment_id
      AND s.tenant_id = v_books_id
  ) THEN
    RAISE EXCEPTION 'shipment not found';
  END IF;

  WITH rows_raw AS (
    SELECT
      o.id AS outcome_id,
      gsi.id AS shipment_item_id,
      gsi.product_id,
      gsi.name,
      gsi.product_code,
      gsi.barcode,
      coalesce(nullif(btrim(gsi.image_url), ''), nullif(btrim(gp.image_url), '')) AS image_url,
      o.reason::text AS reason,
      o.kind::text AS kind,
      o.quantity,
      gsi.ordered_quantity,
      coalesce(nullif(o.purchase_price, 0), gsi.purchase_price, 0)::numeric(18,4) AS purchase_price,
      o.cost AS outcome_cost,
      coalesce(gsi.landed_cost_bdt, 0)::numeric(18,4) AS landed_cost_bdt,
      round(o.quantity * coalesce(gsi.landed_cost_bdt, o.cost, 0), 4)::numeric(18,4) AS total_cost_bdt,
      o.description,
      o.batch_label,
      o.created_at
    FROM public.global_shipment_item_outcomes o
    JOIN public.global_shipment_items gsi ON gsi.id = o.shipment_item_id
    LEFT JOIN public.products gp ON gp.id = gsi.product_id
    WHERE gsi.shipment_id = p_shipment_id
      AND o.reason IN (
        'missing'::public.global_shipment_outcome_reason,
        'damaged'::public.global_shipment_outcome_reason,
        'other'::public.global_shipment_outcome_reason
      )
  )
  SELECT
    jsonb_build_object(
      'missing_qty', coalesce(sum(quantity) FILTER (WHERE reason = 'missing'), 0)::integer,
      'damaged_qty', coalesce(sum(quantity) FILTER (WHERE reason = 'damaged'), 0)::integer,
      'other_qty', coalesce(sum(quantity) FILTER (WHERE reason = 'other'), 0)::integer,
      'total_qty', coalesce(sum(quantity), 0)::integer,
      'missing_cost_bdt', coalesce(sum(total_cost_bdt) FILTER (WHERE reason = 'missing'), 0)::numeric(18,4),
      'damaged_cost_bdt', coalesce(sum(total_cost_bdt) FILTER (WHERE reason = 'damaged'), 0)::numeric(18,4),
      'other_cost_bdt', coalesce(sum(total_cost_bdt) FILTER (WHERE reason = 'other'), 0)::numeric(18,4),
      'total_cost_bdt', coalesce(sum(total_cost_bdt), 0)::numeric(18,4)
    ),
    coalesce(
      jsonb_agg(
        jsonb_build_object(
          'outcome_id', outcome_id,
          'shipment_item_id', shipment_item_id,
          'product_id', product_id,
          'name', name,
          'product_code', product_code,
          'barcode', barcode,
          'image_url', image_url,
          'reason', reason,
          'kind', kind,
          'quantity', quantity,
          'ordered_quantity', ordered_quantity,
          'purchase_price', purchase_price,
          'outcome_cost', outcome_cost,
          'landed_cost_bdt', landed_cost_bdt,
          'total_cost_bdt', total_cost_bdt,
          'description', description,
          'batch_label', batch_label,
          'created_at', created_at
        )
        ORDER BY reason ASC, name ASC, outcome_id ASC
      ),
      '[]'::jsonb
    )
  INTO v_summary, v_items
  FROM rows_raw;

  RETURN jsonb_build_object(
    'summary', coalesce(v_summary, jsonb_build_object(
      'missing_qty', 0,
      'damaged_qty', 0,
      'other_qty', 0,
      'total_qty', 0,
      'missing_cost_bdt', 0,
      'damaged_cost_bdt', 0,
      'other_cost_bdt', 0,
      'total_cost_bdt', 0
    )),
    'items', coalesce(v_items, '[]'::jsonb)
  );
END;
$$;

COMMENT ON FUNCTION public.get_shipment_report_outcome_breakdown(bigint, bigint) IS 'Item-level breakdown of shipment receive outcomes (missing, damaged, other) with image, qty, and cost.';

GRANT ALL ON FUNCTION public.get_shipment_report_outcome_breakdown(bigint, bigint) TO authenticated;
GRANT ALL ON FUNCTION public.get_shipment_report_outcome_breakdown(bigint, bigint) TO service_role;
