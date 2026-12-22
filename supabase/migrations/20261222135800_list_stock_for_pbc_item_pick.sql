-- Stock pick list for product-based costing items (mirrors list_stock_for_order_item_pick).

CREATE OR REPLACE FUNCTION public.list_stock_for_pbc_item_pick(
  p_pbc_item_id bigint,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0,
  p_product_id bigint DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_item public.product_based_costing_items%ROWTYPE;
  v_file public.product_based_costing_files%ROWTYPE;
  v_product_id bigint;
  v_grade_tag_id bigint;
  v_limit integer;
  v_offset integer;
  v_total_count bigint;
  v_data jsonb;
BEGIN
  SELECT * INTO v_item FROM public.product_based_costing_items WHERE id = p_pbc_item_id;
  IF v_item.id IS NULL THEN
    RAISE EXCEPTION 'costing item not found';
  END IF;

  v_product_id := COALESCE(p_product_id, v_item.product_id);
  IF p_product_id IS NOT NULL AND v_item.product_id IS NOT NULL AND p_product_id IS DISTINCT FROM v_item.product_id THEN
    RAISE EXCEPTION 'product id does not match costing item';
  END IF;

  SELECT * INTO v_file FROM public.product_based_costing_files WHERE id = v_item.product_based_costing_file_id;
  IF v_file.id IS NULL THEN
    RAISE EXCEPTION 'costing file not found';
  END IF;

  IF NOT public.is_tenant_staff(v_file.tenant_id) THEN
    RAISE EXCEPTION 'access denied';
  END IF;

  v_grade_tag_id := public.default_stock_grade_tag_id();
  v_limit := GREATEST(1, LEAST(COALESCE(p_limit, 50), 200));
  v_offset := GREATEST(0, COALESCE(p_offset, 0));

  IF v_product_id IS NULL OR v_product_id <= 0 THEN
    RETURN jsonb_build_object(
      'data', '[]'::jsonb,
      'meta', jsonb_build_object(
        'total', 0,
        'page', 1,
        'page_size', v_limit,
        'total_pages', 1,
        'product_id', NULL
      )
    );
  END IF;

  SELECT count(DISTINCT gs.id)
  INTO v_total_count
  FROM public.global_stocks gs
  JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
  JOIN public.global_shipments gship ON gship.id = gsi.shipment_id
  LEFT JOIN public.stock_locations sl ON sl.id = gs.location_id
  LEFT JOIN public.tags tg ON tg.id = gs.grade_tag_id
  WHERE gs.tenant_id = public.resolve_books_tenant_id(v_file.tenant_id)
    AND gsi.product_id = v_product_id
    AND COALESCE(gs.grade_tag_id, v_grade_tag_id) = v_grade_tag_id
    AND public.shop_shipment_alloc_visible_to_tenant(gship.assigned_child_tenant_id, v_file.tenant_id)
    AND gship.status = 'received'
    AND gs.availability = 'sellable'::public.stock_availability
    AND (gs.location_id IS NULL OR sl.is_pickable = true)
    AND (
      p_search IS NULL OR p_search = ''
      OR gsi.name ILIKE '%' || p_search || '%'
      OR gsi.product_code ILIKE '%' || p_search || '%'
      OR gsi.barcode ILIKE '%' || p_search || '%'
      OR gship.name ILIKE '%' || p_search || '%'
      OR tg.name ILIKE '%' || p_search || '%'
      OR (p_search ~ '^\s*\d+\s*$' AND gsi.product_id = trim(p_search)::bigint)
    );

  SELECT COALESCE(jsonb_agg(row_json ORDER BY sort_id DESC), '[]'::jsonb)
  INTO v_data
  FROM (
    SELECT
      gs.id AS sort_id,
      jsonb_build_object(
        'global_stock_id', gs.id,
        'shipment_item_id', gsi.id,
        'shipment_id', gship.id,
        'shipment_name', gship.name,
        'item_name', gsi.name,
        'product_id', gsi.product_id,
        'product_code', gsi.product_code,
        'barcode', gsi.barcode,
        'available_atp', public.global_stock_atp_qty(gs.id),
        'unit_cost_amount', COALESCE(public.calculate_landed_unit_cost(gsi.id), 0.00),
        'already_picked', 0,
        'pick_id', NULL,
        'stock_grade', CASE
          WHEN tg.slug IS NOT NULL THEN jsonb_build_object('slug', tg.slug, 'label', tg.name, 'color', tg.color)
          ELSE NULL
        END
      ) AS row_json
    FROM public.global_stocks gs
    JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
    JOIN public.global_shipments gship ON gship.id = gsi.shipment_id
    LEFT JOIN public.stock_locations sl ON sl.id = gs.location_id
    LEFT JOIN public.tags tg ON tg.id = gs.grade_tag_id
    WHERE gs.tenant_id = public.resolve_books_tenant_id(v_file.tenant_id)
      AND gsi.product_id = v_product_id
      AND COALESCE(gs.grade_tag_id, v_grade_tag_id) = v_grade_tag_id
      AND public.shop_shipment_alloc_visible_to_tenant(gship.assigned_child_tenant_id, v_file.tenant_id)
      AND gship.status = 'received'
      AND gs.availability = 'sellable'::public.stock_availability
      AND (gs.location_id IS NULL OR sl.is_pickable = true)
      AND (
        p_search IS NULL OR p_search = ''
        OR gsi.name ILIKE '%' || p_search || '%'
        OR gsi.product_code ILIKE '%' || p_search || '%'
        OR gsi.barcode ILIKE '%' || p_search || '%'
        OR gship.name ILIKE '%' || p_search || '%'
        OR tg.name ILIKE '%' || p_search || '%'
        OR (p_search ~ '^\s*\d+\s*$' AND gsi.product_id = trim(p_search)::bigint)
      )
    ORDER BY gs.id DESC
    LIMIT v_limit OFFSET v_offset
  ) q;

  RETURN jsonb_build_object(
    'data', v_data,
    'meta', jsonb_build_object(
      'total', v_total_count,
      'page', (v_offset / v_limit) + 1,
      'page_size', v_limit,
      'total_pages', GREATEST(1, ceil(v_total_count::numeric / v_limit::numeric)),
      'product_id', v_product_id
    )
  );
END;
$$;

REVOKE ALL ON FUNCTION public.list_stock_for_pbc_item_pick(bigint, text, integer, integer, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.list_stock_for_pbc_item_pick(bigint, text, integer, integer, bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_stock_for_pbc_item_pick(bigint, text, integer, integer, bigint) TO service_role;
