-- Bulk FIFO pick / clear picks on catalog shop-order draft bills (create-bill page).

CREATE OR REPLACE FUNCTION public._catalog_kernel_line_source_stock_id(p_meta jsonb, p_global_stock_id bigint)
RETURNS bigint
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT coalesce(
    nullif(trim(coalesce(p_meta->>'source_global_stock_id', '')), '')::bigint,
    p_global_stock_id
  );
$$;

CREATE OR REPLACE FUNCTION public._catalog_jsonb_qty_to_int(p jsonb, p_key text DEFAULT 'quantity')
RETURNS integer
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT coalesce(trunc(nullif(p->>p_key, '')::numeric), 0)::integer;
$$;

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
$$;

CREATE OR REPLACE FUNCTION public._catalog_merge_stock_kernel_line(
  p_lines jsonb,
  p_order_item_id bigint,
  p_source_stock_id bigint,
  p_bill_stock_id bigint,
  p_product_id bigint,
  p_shipment_item_id bigint,
  p_description text,
  p_unit_price numeric,
  p_quantity integer,
  p_pick_id bigint,
  p_barcode text DEFAULT NULL,
  p_product_code text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_result jsonb := coalesce(p_lines, '[]'::jsonb);
  v_idx int;
  v_line jsonb;
  v_meta jsonb;
  v_unit numeric;
  v_qty int;
  v_new jsonb;
BEGIN
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RETURN v_result;
  END IF;

  v_unit := coalesce(p_unit_price, 0);
  v_qty := p_quantity;

  v_idx := (
    SELECT ordinality::int - 1
    FROM jsonb_array_elements(v_result) WITH ORDINALITY AS t(elem, ordinality)
    WHERE (t.elem->>'item_kind') = 'stock'
      AND coalesce(
        nullif(t.elem->>'source_id', ''),
        nullif(t.elem->'meta'->>'shop_order_item_id', ''),
        '0'
      )::bigint = p_order_item_id
      AND public._catalog_kernel_line_source_stock_id(
        coalesce(t.elem->'meta', '{}'::jsonb),
        nullif(t.elem->>'global_stock_id', '')::bigint
      ) = p_source_stock_id
    LIMIT 1
  );

  v_meta := jsonb_strip_nulls(jsonb_build_object(
    'currency_code', 'BDT',
    'barcode', p_barcode,
    'product_code', p_product_code,
    'shop_order_item_id', p_order_item_id,
    'shop_order_item_stock_pick_id', p_pick_id,
    'source_global_stock_id', p_source_stock_id
  ));

  v_new := jsonb_strip_nulls(jsonb_build_object(
    'item_kind', 'stock',
    'description', coalesce(nullif(trim(p_description), ''), 'Line'),
    'quantity', v_qty,
    'unit_price', v_unit,
    'line_total', v_unit * v_qty,
    'source_entity', 'public.shop_order_items',
    'source_id', p_order_item_id::text,
    'global_stock_id', p_bill_stock_id,
    'shipment_item_id', p_shipment_item_id,
    'meta', v_meta
  ));

  IF v_idx IS NULL THEN
    RETURN v_result || jsonb_build_array(v_new);
  END IF;

  RETURN jsonb_set(v_result, array[v_idx::text], v_new, false);
END;
$$;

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
$$;

CREATE OR REPLACE FUNCTION public._catalog_kernel_lines_drop_order_items(
  p_lines jsonb,
  p_order_item_ids bigint[]
)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT coalesce(
    jsonb_agg(elem ORDER BY ordinality),
    '[]'::jsonb
  )
  FROM jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) WITH ORDINALITY AS t(elem, ordinality)
  WHERE (elem->>'item_kind') IS DISTINCT FROM 'stock'
    OR NOT (
      coalesce(
        nullif(elem->>'source_id', ''),
        nullif(elem->'meta'->>'shop_order_item_id', ''),
        '0'
      )::bigint = ANY (p_order_item_ids)
    );
$$;

CREATE OR REPLACE FUNCTION public.bulk_fifo_pick_catalog_draft_bill(
  p_tenant_id bigint,
  p_bill_id bigint,
  p_order_item_ids bigint[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books bigint;
  v_bill money_kernel.bills;
  v_item_id bigint;
  v_item public.shop_order_items%rowtype;
  v_order public.shop_orders%rowtype;
  v_need integer;
  v_shortfalls jsonb := '[]'::jsonb;
  v_kernel_lines jsonb;
  v_stock record;
  v_atp integer;
  v_take integer;
  v_on_bill integer;
  v_target integer;
  v_existing_pick integer;
  v_pick_id bigint;
  v_add integer;
  v_reduce integer;
  v_pick_row public.shop_order_item_stock_picks%rowtype;
  v_held_stock public.global_stocks%rowtype;
  v_pick_res jsonb;
  v_sell numeric;
  v_bill_stock_id bigint;
  v_update jsonb;
  v_result jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL OR p_bill_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and bill_id required');
  END IF;

  IF p_order_item_ids IS NULL OR array_length(p_order_item_ids, 1) IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'order_item_ids required');
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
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

  FOREACH v_item_id IN ARRAY p_order_item_ids
  LOOP
    SELECT * INTO v_item FROM public.shop_order_items WHERE id = v_item_id;
    IF NOT FOUND THEN
      CONTINUE;
    END IF;

    SELECT * INTO v_order FROM public.shop_orders WHERE id = v_item.order_id;
    IF NOT FOUND OR v_order.shop_type_snapshot IS DISTINCT FROM 'vendor_catalog'::public.shop_type_enum THEN
      CONTINUE;
    END IF;

    IF NOT public.is_tenant_staff(v_order.tenant_id) THEN
      RETURN jsonb_build_object('success', false, 'error', 'access denied');
    END IF;

    IF coalesce(v_item.is_fulfillment_unavailable, false) THEN
      CONTINUE;
    END IF;

    -- Reconcile stale picks whose held_stock_id was already consumed/reduced.
    DELETE FROM public.shop_order_item_stock_picks sp
    USING public.global_stocks gs_held
    WHERE sp.order_item_id = v_item_id
      AND sp.held_stock_id IS NOT NULL
      AND gs_held.id = sp.held_stock_id
      AND coalesce(gs_held.quantity, 0) <= 0;

    UPDATE public.shop_order_item_stock_picks sp
    SET
      quantity = gs_held.quantity::integer,
      updated_at = now()
    FROM public.global_stocks gs_held
    WHERE sp.order_item_id = v_item_id
      AND sp.held_stock_id IS NOT NULL
      AND gs_held.id = sp.held_stock_id
      AND gs_held.quantity > 0
      AND gs_held.quantity < sp.quantity;

    v_need := greatest(
      coalesce(v_item.quantity, 0) - public._shop_order_item_billed_qty(v_item_id),
      0
    )::integer;

    IF v_need <= 0 THEN
      CONTINUE;
    END IF;

    v_sell := coalesce(
      v_item.final_price_amount,
      v_item.staff_offer_amount,
      v_item.unit_sell_price_amount,
      0
    );

    FOR v_stock IN
      SELECT
        gs.id AS global_stock_id,
        gsi.id AS shipment_item_id,
        gsi.name AS stock_name,
        gsi.barcode,
        gsi.product_code,
        gsi.product_id
      FROM public.global_stocks gs
      JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
      JOIN public.global_shipments gship ON gship.id = gsi.shipment_id
      LEFT JOIN public.stock_locations sl ON sl.id = gs.location_id
      WHERE gs.tenant_id = public.resolve_parent_tenant_id(v_order.tenant_id)
        AND gsi.product_id = v_item.product_id
        AND coalesce(gs.grade_tag_id, public.default_stock_grade_tag_id())
          = coalesce(v_item.grade_tag_id, public.default_stock_grade_tag_id())
        AND public.shop_shipment_alloc_visible_to_tenant(gship.assigned_child_tenant_id, v_order.tenant_id)
        AND gship.status = 'received'
        AND gs.availability = 'sellable'::public.stock_availability
        AND (gs.location_id IS NULL OR sl.is_pickable = true)
      ORDER BY gs.id ASC
      LIMIT 50
    LOOP
      EXIT WHEN v_need <= 0;

      v_atp := coalesce(public.global_stock_atp_qty(v_stock.global_stock_id), 0)::integer;
      v_take := least(v_atp, v_need);
      IF v_take <= 0 THEN
        CONTINUE;
      END IF;

      v_on_bill := public._catalog_bill_qty_on_kernel_lines(
        v_kernel_lines,
        v_item_id,
        v_stock.global_stock_id
      );
      v_target := v_on_bill + v_take;

      SELECT
        CASE
          WHEN sp.held_stock_id IS NULL THEN coalesce(sp.quantity, 0)::integer
          ELSE least(coalesce(sp.quantity, 0)::integer, greatest(coalesce(gs_held.quantity, 0)::integer, 0))
        END,
        sp.id
      INTO v_existing_pick, v_pick_id
      FROM public.shop_order_item_stock_picks sp
      LEFT JOIN public.global_stocks gs_held ON gs_held.id = sp.held_stock_id
      WHERE sp.order_item_id = v_item_id
        AND sp.global_stock_id = v_stock.global_stock_id
      LIMIT 1;

      v_add := greatest(0, v_target - coalesce(v_existing_pick, 0));

      IF v_add > 0 THEN
        v_pick_res := public.add_shop_order_item_stock_pick(
          v_item_id,
          v_stock.global_stock_id,
          v_add,
          NULL::text,
          50,
          0
        );
        IF coalesce(v_pick_res->>'success', 'false') <> 'true' THEN
          RETURN jsonb_build_object(
            'success', false,
            'error', coalesce(v_pick_res->>'error', 'pick failed')
          );
        END IF;
        v_pick_id := nullif(v_pick_res->>'pick_id', '')::bigint;
      END IF;

      SELECT coalesce(sp.held_stock_id, sp.global_stock_id)
      INTO v_bill_stock_id
      FROM public.shop_order_item_stock_picks sp
      WHERE sp.id = v_pick_id;

      IF v_bill_stock_id IS NULL THEN
        v_bill_stock_id := v_stock.global_stock_id;
      END IF;

      v_kernel_lines := public._catalog_merge_stock_kernel_line(
        v_kernel_lines,
        v_item_id,
        v_stock.global_stock_id,
        v_bill_stock_id,
        v_stock.product_id,
        v_stock.shipment_item_id,
        coalesce(v_stock.stock_name, v_item.name),
        v_sell,
        v_target,
        v_pick_id,
        v_stock.barcode,
        v_stock.product_code
      );

      v_need := v_need - v_take;
    END LOOP;

    IF v_need > 0 THEN
      v_shortfalls := v_shortfalls || jsonb_build_array(
        jsonb_build_object(
          'order_item_id', v_item_id,
          'remaining', v_need
        )
      );
    END IF;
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

  RETURN jsonb_build_object(
    'success', true,
    'bill_id', p_bill_id,
    'shortfalls', v_shortfalls
  );
EXCEPTION
  WHEN OTHERS THEN
    RETURN jsonb_build_object('success', false, 'error', SQLERRM);
END;
$$;

CREATE OR REPLACE FUNCTION public.bulk_clear_catalog_draft_bill_picks(
  p_tenant_id bigint,
  p_bill_id bigint,
  p_order_item_ids bigint[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books bigint;
  v_bill money_kernel.bills;
  v_line record;
  v_meta jsonb;
  v_pick_id bigint;
  v_source_stock_id bigint;
  v_order_item_id bigint;
  v_pick_ids bigint[] := ARRAY[]::bigint[];
  v_kernel_lines jsonb;
  v_update jsonb;
  v_result jsonb;
BEGIN
  IF p_tenant_id IS NULL OR p_bill_id IS NULL OR p_bill_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'tenant_id and bill_id required');
  END IF;

  IF p_order_item_ids IS NULL OR array_length(p_order_item_ids, 1) IS NULL THEN
    RETURN jsonb_build_object('success', false, 'error', 'order_item_ids required');
  END IF;

  IF NOT public.is_tenant_staff(p_tenant_id) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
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

  FOR v_line IN
    SELECT bl.meta, bl.global_stock_id, bl.source_entity, bl.source_id
    FROM money_kernel.bill_lines bl
    WHERE bl.bill_id = p_bill_id
      AND bl.tenant_id = v_books
      AND bl.item_kind = 'stock'
  LOOP
    v_meta := coalesce(v_line.meta, '{}'::jsonb);
    v_order_item_id := coalesce(
      CASE
        WHEN v_line.source_entity = 'public.shop_order_items' THEN nullif(v_line.source_id, '')::bigint
        ELSE NULL
      END,
      nullif(v_meta->>'shop_order_item_id', '')::bigint
    );
    IF v_order_item_id IS NULL OR NOT (v_order_item_id = ANY (p_order_item_ids)) THEN
      CONTINUE;
    END IF;

    v_pick_id := nullif(v_meta->>'shop_order_item_stock_pick_id', '')::bigint;

    IF v_pick_id IS NULL THEN
      v_source_stock_id := coalesce(
        nullif(v_meta->>'source_global_stock_id', '')::bigint,
        v_line.global_stock_id
      );

      IF v_source_stock_id IS NOT NULL THEN
        SELECT sp.id
        INTO v_pick_id
        FROM public.shop_order_item_stock_picks sp
        WHERE sp.order_item_id = v_order_item_id
          AND (
            sp.global_stock_id = v_source_stock_id
            OR (v_line.global_stock_id IS NOT NULL AND sp.held_stock_id = v_line.global_stock_id)
          )
        ORDER BY sp.id DESC
        LIMIT 1;
      END IF;
    END IF;

    IF v_pick_id IS NOT NULL AND NOT (v_pick_id = ANY (v_pick_ids)) THEN
      v_pick_ids := array_append(v_pick_ids, v_pick_id);
    END IF;
  END LOOP;

  IF array_length(v_pick_ids, 1) IS NOT NULL THEN
    FOREACH v_pick_id IN ARRAY v_pick_ids
    LOOP
      PERFORM public.remove_shop_order_item_stock_pick(v_pick_id, NULL::text, 50, 0);
    END LOOP;
  END IF;

  v_kernel_lines := public._catalog_kernel_lines_drop_order_items(
    public._catalog_kernel_lines_from_bill(p_bill_id, v_books),
    p_order_item_ids
  );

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

  RETURN jsonb_build_object(
    'success', true,
    'bill_id', p_bill_id,
    'released_pick_ids', to_jsonb(v_pick_ids)
  );
EXCEPTION
  WHEN OTHERS THEN
    RETURN jsonb_build_object('success', false, 'error', SQLERRM);
END;
$$;

CREATE OR REPLACE FUNCTION public._catalog_kernel_lines_remove_product_stock(
  p_lines jsonb,
  p_order_item_id bigint,
  p_source_stock_id bigint
)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT coalesce(
    jsonb_agg(elem ORDER BY ordinality),
    '[]'::jsonb
  )
  FROM jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) WITH ORDINALITY AS t(elem, ordinality)
  WHERE NOT (
    (elem->>'item_kind') = 'stock'
    AND coalesce(
      nullif(elem->>'source_id', ''),
      nullif(elem->'meta'->>'shop_order_item_id', ''),
      '0'
    )::bigint = p_order_item_id
    AND public._catalog_kernel_line_source_stock_id(
      coalesce(elem->'meta', '{}'::jsonb),
      nullif(elem->>'global_stock_id', '')::bigint
    ) = p_source_stock_id
  );
$$;

-- Release held catalog pick back to sellable (no auth.uid staff gate; caller must enforce access).
CREATE OR REPLACE FUNCTION public._catalog_release_shop_order_stock_pick(p_pick_id bigint)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_pick public.shop_order_item_stock_picks%rowtype;
  v_order public.shop_orders%rowtype;
  v_stock public.global_stocks%rowtype;
  v_sibling_id bigint;
BEGIN
  IF p_pick_id IS NULL OR p_pick_id <= 0 THEN
    RETURN;
  END IF;

  SELECT * INTO v_pick FROM public.shop_order_item_stock_picks WHERE id = p_pick_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_pick.order_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  IF v_order.shop_type_snapshot IS DISTINCT FROM 'vendor_catalog'::public.shop_type_enum THEN
    RETURN;
  END IF;

  IF NOT public._shop_order_allows_stock_pick(v_order) THEN
    RETURN;
  END IF;

  IF v_pick.held_stock_id IS NOT NULL THEN
    SELECT * INTO v_stock FROM public.global_stocks WHERE id = v_pick.held_stock_id FOR UPDATE;
    IF FOUND
       AND v_stock.availability = 'held'::public.stock_availability
       AND v_stock.quantity >= v_pick.quantity THEN
      SELECT gs.id
      INTO v_sibling_id
      FROM public.global_stocks gs
      WHERE gs.id <> v_stock.id
        AND gs.outcome_id IS NOT DISTINCT FROM v_stock.outcome_id
        AND gs.availability = 'sellable'::public.stock_availability
        AND gs.location_id IS NOT DISTINCT FROM v_stock.location_id
        AND gs.grade_tag_id IS NOT DISTINCT FROM v_stock.grade_tag_id
      FOR UPDATE;

      IF v_sibling_id IS NOT NULL THEN
        UPDATE public.global_stocks
        SET quantity = quantity + v_pick.quantity, updated_at = now()
        WHERE id = v_sibling_id;

        UPDATE public.global_stocks
        SET quantity = quantity - v_pick.quantity, updated_at = now()
        WHERE id = v_stock.id;
      ELSE
        UPDATE public.global_stocks
        SET availability = 'sellable'::public.stock_availability, updated_at = now()
        WHERE id = v_stock.id;
      END IF;
    END IF;
  END IF;

  DELETE FROM public.shop_order_item_stock_picks WHERE id = p_pick_id;
  PERFORM public._recompute_shop_order_item_fulfillment(v_pick.order_item_id);
END;
$$;

REVOKE ALL ON FUNCTION public._catalog_release_shop_order_stock_pick(bigint) FROM PUBLIC;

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
  v_reduce integer;
  v_pick_row public.shop_order_item_stock_picks%rowtype;
  v_held_stock public.global_stocks%rowtype;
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
    v_reduce := greatest(0, coalesce(v_existing_pick, 0) - v_target_qty);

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
    ELSIF v_reduce > 0 AND v_pick_id IS NOT NULL THEN
      SELECT *
      INTO v_pick_row
      FROM public.shop_order_item_stock_picks
      WHERE id = v_pick_id
      FOR UPDATE;

      IF FOUND THEN
        IF v_pick_row.held_stock_id IS NOT NULL THEN
          SELECT *
          INTO v_held_stock
          FROM public.global_stocks
          WHERE id = v_pick_row.held_stock_id
          FOR UPDATE;

          IF FOUND
             AND v_held_stock.availability = 'held'::public.stock_availability
             AND v_held_stock.quantity >= v_reduce THEN
            PERFORM public.create_and_post_stock_movement(
              p_tenant_id => v_books,
              p_stock_id => v_held_stock.id,
              p_quantity => v_reduce,
              p_to_location_id => v_held_stock.location_id,
              p_to_availability => 'sellable'::public.stock_availability,
              p_to_grade_tag_id => v_held_stock.grade_tag_id,
              p_movement_type => 'availability_transfer'::public.stock_movement_type,
              p_notes => 'Reduce catalog draft bill pick',
              p_reference_type => 'shop_order',
              p_reference_id => v_order.id::text
            );
          END IF;
        END IF;

        UPDATE public.shop_order_item_stock_picks
        SET quantity = v_target_qty,
            updated_at = now()
        WHERE id = v_pick_id;

        PERFORM public._recompute_shop_order_item_fulfillment(p_order_item_id);
        PERFORM public.recompute_dropship_cod_collect_amount(v_order.id);
      END IF;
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
$$;

REVOKE ALL ON FUNCTION public.bulk_fifo_pick_catalog_draft_bill(bigint, bigint, bigint[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.bulk_clear_catalog_draft_bill_picks(bigint, bigint, bigint[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.set_catalog_draft_bill_stock_qtys(bigint, bigint, bigint, jsonb) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.bulk_fifo_pick_catalog_draft_bill(bigint, bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.bulk_fifo_pick_catalog_draft_bill(bigint, bigint, bigint[]) TO service_role;

GRANT EXECUTE ON FUNCTION public.bulk_clear_catalog_draft_bill_picks(bigint, bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.bulk_clear_catalog_draft_bill_picks(bigint, bigint, bigint[]) TO service_role;

GRANT EXECUTE ON FUNCTION public.set_catalog_draft_bill_stock_qtys(bigint, bigint, bigint, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_catalog_draft_bill_stock_qtys(bigint, bigint, bigint, jsonb) TO service_role;