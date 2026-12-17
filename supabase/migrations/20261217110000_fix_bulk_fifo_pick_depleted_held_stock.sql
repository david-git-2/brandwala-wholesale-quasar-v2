-- Fix bulk_fifo_pick_catalog_draft_bill reusing stale shop_order_item_stock_picks
-- whose held_stock_id was already consumed/reduced (e.g., by a previously issued bill).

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
