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
    v_target_qty := coalesce(nullif(v_entry->>'quantity', '')::integer, 0);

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
$$;


DO $$
DECLARE
  v_pick record;
BEGIN
  FOR v_pick IN
    SELECT sp.id
    FROM public.shop_order_item_stock_picks sp
    JOIN public.shop_orders o ON o.id = sp.order_id
    LEFT JOIN public.global_stocks gs ON gs.id = sp.held_stock_id
    WHERE o.shop_type_snapshot = 'vendor_catalog'::public.shop_type_enum
      AND (gs.id IS NULL OR gs.availability = 'held'::public.stock_availability)
      AND NOT EXISTS (
        SELECT 1
        FROM money_kernel.bill_lines bl
        JOIN money_kernel.bills b ON b.id = bl.bill_id AND b.tenant_id = bl.tenant_id
        WHERE b.status = 'draft'
          AND bl.item_kind = 'stock'
          AND bl.quantity > 0
          AND coalesce(
            nullif(bl.meta->>'shop_order_item_id', '')::bigint,
            CASE
              WHEN bl.source_entity = 'public.shop_order_items' THEN nullif(bl.source_id, '')::bigint
              ELSE NULL
            END
          ) = sp.order_item_id
          AND (
            bl.global_stock_id IN (sp.held_stock_id, sp.global_stock_id)
            OR nullif(bl.meta->>'source_global_stock_id', '')::bigint = sp.global_stock_id
          )
      )
  LOOP
    PERFORM public._catalog_release_shop_order_stock_pick(v_pick.id);
  END LOOP;
END $$;
