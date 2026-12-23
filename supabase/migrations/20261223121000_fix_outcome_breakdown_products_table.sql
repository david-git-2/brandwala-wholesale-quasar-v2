-- Fix table name in get_shipment_report_outcome_breakdown (public.products instead of public.global_products)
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
