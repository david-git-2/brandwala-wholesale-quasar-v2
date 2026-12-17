-- Parse bill line qty 72.0000 as integer for catalog stock RPCs.

CREATE OR REPLACE FUNCTION public._catalog_jsonb_qty_to_int(p jsonb, p_key text DEFAULT 'quantity')
RETURNS integer
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT coalesce(trunc(nullif(p->>p_key, '')::numeric), 0)::integer;
$$;;

CREATE OR REPLACE FUNCTION public._catalog_kernel_lines_from_bill(p_bill_id bigint, p_books_tenant_id bigint)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'item_kind', bl.item_kind::text,
        'description', bl.description,
        'quantity', trunc(bl.quantity)::integer,
        'unit_price', bl.unit_price,
        'line_total', bl.line_total,
        'product_id', bl.product_id,
        'source_entity', bl.source_entity,
        'source_id', bl.source_id,
        'global_stock_id', bl.global_stock_id,
        'shipment_item_id', bl.shipment_item_id,
        'meta', coalesce(bl.meta, '{}'::jsonb)
      )
      ORDER BY bl.line_no, bl.id
    ),
    '[]'::jsonb
  )
  FROM money_kernel.bill_lines bl
  WHERE bl.bill_id = p_bill_id
    AND bl.tenant_id = p_books_tenant_id
    AND bl.item_kind IN ('stock', 'charge');
$$;;

CREATE OR REPLACE FUNCTION public._catalog_bill_qty_on_kernel_lines(
  p_lines jsonb,
  p_order_item_id bigint,
  p_source_stock_id bigint
)
RETURNS integer
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT coalesce(sum(public._catalog_jsonb_qty_to_int(elem)), 0)::integer
  FROM jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) AS elem
  WHERE (elem->>'item_kind') = 'stock'
    AND coalesce(
      nullif(elem->>'source_id', ''),
      nullif(elem->'meta'->>'shop_order_item_id', ''),
      '0'
    )::bigint = p_order_item_id
    AND public._catalog_kernel_line_source_stock_id(
      coalesce(elem->'meta', '{}'::jsonb),
      nullif(elem->>'global_stock_id', '')::bigint
    ) = p_source_stock_id;
$$;;

CREATE OR REPLACE FUNCTION public.set_catalog_draft_bill_stock_qtys(
  p_tenant_id bigint,
  p_bill_id bigint,
  p_order_item_id bigint,
  p_lines jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books bigint;
  v_bill money_kernel.bills;
  v_item public.shop_order_items%rowtype;
  v_order public.shop_orders%rowtype;
  v_kernel_lines jsonb;
  v_entry jsonb;
  v_source_stock_id bigint;
  v_target_qty integer;
  v_current_qty integer;
  v_existing_pick integer;
  v_pick_id bigint;
  v_add integer;
  v_pick_res jsonb;
  v_bill_stock_id bigint;
  v_sell numeric;
  v_stock record;
  v_update jsonb;
  v_result jsonb;
  v_lines_payload jsonb;
  v_coverage jsonb;
  v_pick_list jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL OR p_bill_id <= 0 OR p_order_item_id IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id, bill_id, and order_item_id required');
  END IF;

  IF p_lines IS NULL OR jsonb_typeof(p_lines) <> 'array' THEN
    RETURN jsonb_build_object('success', false, 'error', 'lines must be a json array');
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT * INTO v_item FROM public.shop_order_items WHERE id = p_order_item_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'order item not found');
  END IF;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_item.order_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'order not found');
  END IF;

  IF v_order.tenant_id IS DISTINCT FROM p_tenant_id THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant mismatch');
  END IF;

  v_books := public.resolve_books_tenant_id(p_tenant_id);
  PERFORM public.assert_kernel_money_access(v_books, 'bills');

  SELECT * INTO v_bill
  FROM money_kernel.bills
  WHERE id = p_bill_id AND tenant_id = v_books
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill not found');
  END IF;

  IF v_bill.status IS DISTINCT FROM 'draft' THEN
    RETURN jsonb_build_object('success', false, 'error', 'only draft bills can be updated');
  END IF;

  v_kernel_lines := public._catalog_kernel_lines_from_bill(p_bill_id, v_books);

  v_sell := coalesce(
    v_item.final_price_amount,
    v_item.staff_offer_amount,
    v_item.unit_sell_price_amount,
    0
  );

  FOR v_entry IN SELECT value FROM jsonb_array_elements(p_lines)
  LOOP
    v_source_stock_id := nullif(v_entry->>'global_stock_id', '')::bigint;
    v_target_qty := public._catalog_jsonb_qty_to_int(v_entry);

    IF v_source_stock_id IS NULL OR v_source_stock_id <= 0 THEN
      CONTINUE;
    END IF;

    v_current_qty := public._catalog_bill_qty_on_kernel_lines(
      v_kernel_lines,
      p_order_item_id,
      v_source_stock_id
    );

    IF v_target_qty = v_current_qty THEN
      CONTINUE;
    END IF;

    IF v_target_qty <= 0 THEN
      v_pick_id := NULL;
      SELECT nullif(elem->'meta'->>'shop_order_item_stock_pick_id', '')::bigint
      INTO v_pick_id
      FROM jsonb_array_elements(v_kernel_lines) AS elem
      WHERE (elem->>'item_kind') = 'stock'
        AND coalesce(
          nullif(elem->>'source_id', ''),
          nullif(elem->'meta'->>'shop_order_item_id', ''),
          '0'
        )::bigint = p_order_item_id
        AND public._catalog_kernel_line_source_stock_id(
          coalesce(elem->'meta', '{}'::jsonb),
          nullif(elem->>'global_stock_id', '')::bigint
        ) = v_source_stock_id
      LIMIT 1;

      v_kernel_lines := public._catalog_kernel_lines_remove_product_stock(
        v_kernel_lines,
        p_order_item_id,
        v_source_stock_id
      );

      IF v_pick_id IS NULL THEN
        SELECT sp.id
        INTO v_pick_id
        FROM public.shop_order_item_stock_picks sp
        WHERE sp.order_item_id = p_order_item_id
          AND (
            sp.global_stock_id = v_source_stock_id
            OR sp.held_stock_id = v_source_stock_id
          )
        ORDER BY sp.id DESC
        LIMIT 1;
      END IF;

      IF v_pick_id IS NOT NULL THEN
        BEGIN
          PERFORM public.remove_shop_order_item_stock_pick(v_pick_id, NULL::text, 50, 0);
        EXCEPTION
          WHEN OTHERS THEN
            PERFORM public._catalog_release_shop_order_stock_pick(v_pick_id);
        END;
      END IF;

      CONTINUE;
    END IF;

    SELECT
      gs.id AS global_stock_id,
      gsi.id AS shipment_item_id,
      gsi.name AS stock_name,
      gsi.barcode,
      gsi.product_code,
      gsi.product_id
    INTO v_stock
    FROM public.global_stocks gs
    JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
    WHERE gs.id = v_source_stock_id
      AND gsi.product_id = v_item.product_id
    LIMIT 1;

    IF NOT FOUND THEN
      RETURN jsonb_build_object(
        'success', false,
        'error', format('stock %s not found for order line', v_source_stock_id)
      );
    END IF;

    SELECT
      CASE
        WHEN sp.held_stock_id IS NULL THEN coalesce(sp.quantity, 0)::integer
        ELSE least(
          coalesce(sp.quantity, 0)::integer,
          greatest(coalesce(gs_held.quantity, 0)::integer, 0)
        )
      END,
      sp.id
    INTO v_existing_pick, v_pick_id
    FROM public.shop_order_item_stock_picks sp
    LEFT JOIN public.global_stocks gs_held ON gs_held.id = sp.held_stock_id
    WHERE sp.order_item_id = p_order_item_id
      AND sp.global_stock_id = v_source_stock_id
    LIMIT 1;

    v_add := greatest(0, v_target_qty - coalesce(v_existing_pick, 0));

    IF v_add > 0 THEN
      v_pick_res := public.add_shop_order_item_stock_pick(
        p_order_item_id,
        v_source_stock_id,
        v_add,
        NULL::text,
        50,
        0
      );
      IF coalesce(v_pick_res->>'success', 'false') <> 'true' THEN
        RETURN jsonb_build_object(
          'success', false,
          'error', coalesce(v_pick_res->>'error', v_pick_res->>'message', 'pick failed')
        );
      END IF;
      v_pick_id := nullif(v_pick_res->>'pick_id', '')::bigint;
    END IF;

    IF v_pick_id IS NULL THEN
      SELECT sp.id
      INTO v_pick_id
      FROM public.shop_order_item_stock_picks sp
      WHERE sp.order_item_id = p_order_item_id
        AND sp.global_stock_id = v_source_stock_id
      ORDER BY sp.id DESC
      LIMIT 1;
    END IF;

    SELECT coalesce(sp.held_stock_id, sp.global_stock_id)
    INTO v_bill_stock_id
    FROM public.shop_order_item_stock_picks sp
    WHERE sp.id = v_pick_id;

    IF v_bill_stock_id IS NULL THEN
      v_bill_stock_id := v_source_stock_id;
    END IF;

    v_kernel_lines := public._catalog_merge_stock_kernel_line(
      v_kernel_lines,
      p_order_item_id,
      v_source_stock_id,
      v_bill_stock_id,
      v_stock.product_id,
      v_stock.shipment_item_id,
      coalesce(v_stock.stock_name, v_item.name),
      v_sell,
      v_target_qty,
      v_pick_id,
      v_stock.barcode,
      v_stock.product_code
    );
  END LOOP;

  v_update := jsonb_build_object(
    'lines', v_kernel_lines,
    'currency_code', 'BDT'
  );

  v_result := public.rpc_update_draft_bill_v2(v_books, p_bill_id, v_update);
  IF v_result->>'bill_id' IS NULL THEN
    RETURN jsonb_build_object(
      'success', false,
      'error', coalesce(v_result->>'error', 'rpc_update_draft_bill_v2 failed')
    );
  END IF;

  v_lines_payload := public.list_catalog_draft_bill_lines(p_bill_id);
  v_pick_list := public.list_stock_for_order_item_pick(p_order_item_id, NULL::text, 50, 0);
  v_coverage := public.get_shop_order_bill_item_coverage_for_staff(v_order.tenant_id, v_order.id);

  RETURN jsonb_build_object(
    'success', true,
    'bill_id', p_bill_id,
    'catalog_bill_lines', v_lines_payload,
    'pick_list', v_pick_list,
    'coverage', v_coverage
  );
EXCEPTION
  WHEN OTHERS THEN
    RETURN jsonb_build_object('success', false, 'error', SQLERRM);
END;
$$;;
