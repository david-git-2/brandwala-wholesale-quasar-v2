-- Catalog bulk FIFO: customer qty need, catalog pick cap when confirmed=0, kernel source plug on bill lines.

CREATE OR REPLACE FUNCTION public._attribute_bill_stock_line_to_order_item(
  p_order_id bigint,
  p_line_meta jsonb,
  p_global_stock_id bigint,
  p_product_id bigint,
  p_source_entity text DEFAULT NULL,
  p_source_id text DEFAULT NULL
)
RETURNS bigint
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_oi bigint;
  v_match_count int;
BEGIN
  IF p_source_entity = 'public.shop_order_items'
     AND nullif(btrim(p_source_id), '') IS NOT NULL THEN
    v_oi := nullif(p_source_id, '')::bigint;
    IF EXISTS (
      SELECT 1 FROM public.shop_order_items soi
      WHERE soi.id = v_oi AND soi.order_id = p_order_id
    ) THEN
      RETURN v_oi;
    END IF;
  END IF;

  v_oi := nullif(p_line_meta->>'shop_order_item_id', '')::bigint;
  IF v_oi IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.shop_order_items soi WHERE soi.id = v_oi AND soi.order_id = p_order_id
  ) THEN
    RETURN v_oi;
  END IF;

  IF p_global_stock_id IS NOT NULL THEN
    SELECT sp.order_item_id
    INTO v_oi
    FROM public.shop_order_item_stock_picks sp
    WHERE sp.order_id = p_order_id
      AND (sp.global_stock_id = p_global_stock_id OR sp.held_stock_id = p_global_stock_id)
    ORDER BY sp.id
    LIMIT 1;
    IF v_oi IS NOT NULL THEN
      RETURN v_oi;
    END IF;
  END IF;

  IF p_product_id IS NOT NULL THEN
    SELECT count(*)::int, min(soi.id)
    INTO v_match_count, v_oi
    FROM public.shop_order_items soi
    WHERE soi.order_id = p_order_id
      AND soi.product_id = p_product_id;
    IF v_match_count = 1 THEN
      RETURN v_oi;
    END IF;
  END IF;

  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public._shop_order_item_billed_qty(p_order_item_id bigint)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_order_id bigint;
  v_net numeric := 0;
  r record;
  v_stock_id bigint;
  v_product_id bigint;
  v_oi bigint;
  v_sign numeric;
BEGIN
  SELECT soi.order_id INTO v_order_id
  FROM public.shop_order_items soi
  WHERE soi.id = p_order_item_id;
  IF v_order_id IS NULL THEN
    RETURN 0;
  END IF;

  FOR r IN
    SELECT
      public._kernel_bill_document_kind_enum(b.kind) AS document_kind,
      bl.quantity,
      bl.meta AS line_meta,
      bl.product_id,
      bl.source_entity,
      bl.source_id,
      coalesce(
        bl.global_stock_id,
        nullif(bl.meta->>'source_global_stock_id', '')::bigint
      ) AS stock_id
    FROM money_kernel.bills b
    JOIN money_kernel.bill_lines bl
      ON bl.bill_id = b.id AND bl.tenant_id = b.tenant_id
    WHERE b.status IS DISTINCT FROM 'voided'
      AND (
        nullif(b.meta->>'shop_order_id', '')::bigint = v_order_id
        OR (b.source_type = 'shop_order' AND b.source_id = v_order_id::text)
      )
      AND bl.item_kind = 'stock'
  LOOP
    v_stock_id := r.stock_id;
    v_product_id := r.product_id;
    IF v_stock_id IS NULL AND v_product_id IS NULL
       AND r.source_entity IS DISTINCT FROM 'public.shop_order_items' THEN
      CONTINUE;
    END IF;

    v_oi := public._attribute_bill_stock_line_to_order_item(
      v_order_id,
      coalesce(r.line_meta, '{}'::jsonb),
      v_stock_id,
      v_product_id,
      r.source_entity,
      r.source_id
    );
    IF v_oi IS DISTINCT FROM p_order_item_id THEN
      CONTINUE;
    END IF;

    v_sign := CASE
      WHEN r.document_kind = 'credit_note'::public.bill_document_kind THEN -1
      ELSE 1
    END;
    v_net := v_net + v_sign * coalesce(r.quantity, 0);
  END LOOP;

  RETURN greatest(v_net, 0);
END;
$$;

CREATE OR REPLACE FUNCTION public.add_shop_order_item_stock_pick(
  p_order_item_id bigint,
  p_global_stock_id bigint,
  p_quantity integer,
  p_search text DEFAULT NULL,
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
declare
  v_item public.shop_order_items%rowtype;
  v_order public.shop_orders%rowtype;
  v_stock public.global_stocks%rowtype;
  v_held_stock_id bigint;
  v_parent_tenant_id bigint;
  v_existing_qty integer := 0;
  v_total_picked integer := 0;
  v_pick_id bigint;
  v_grade_tag_id bigint;
  v_confirmed_qty numeric;
  v_fulfillment_resolved boolean;
  v_pick_list jsonb;
  v_pick_cap integer;
begin
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'quantity must be positive';
  end if;

  select * into v_item from public.shop_order_items where id = p_order_item_id for update;
  if v_item.id is null then
    raise exception 'order item not found';
  end if;

  select * into v_order from public.shop_orders where id = v_item.order_id for update;
  if not public.is_tenant_staff(v_order.tenant_id) then
    raise exception 'access denied';
  end if;

  if not public._shop_order_allows_stock_pick(v_order) then
    raise exception 'stock pick is not allowed for this order status';
  end if;

  if coalesce(v_item.is_fulfillment_unavailable, false) then
    raise exception 'line is marked unavailable';
  end if;

  v_grade_tag_id := coalesce(v_item.grade_tag_id, public.default_stock_grade_tag_id());

  select * into v_stock
  from public.global_stocks gs
  join public.global_shipment_items gsi on gsi.id = gs.shipment_item_id
  where gs.id = p_global_stock_id
    and gsi.product_id = v_item.product_id
    and coalesce(gs.grade_tag_id, public.default_stock_grade_tag_id()) = v_grade_tag_id
  for update of gs;

  if v_stock.id is null then
    raise exception 'stock not found or does not match line product/grade';
  end if;

  if v_stock.availability <> 'sellable'::public.stock_availability then
    raise exception 'stock is not sellable';
  end if;

  if public.global_stock_atp_qty(v_stock.id) < p_quantity then
    raise exception 'insufficient ATP (requested %, available %)', p_quantity, public.global_stock_atp_qty(v_stock.id);
  end if;

  select coalesce(sum(sp.quantity), 0)
  into v_total_picked
  from public.shop_order_item_stock_picks sp
  where sp.order_item_id = p_order_item_id;

  select coalesce(sp.quantity, 0)
  into v_existing_qty
  from public.shop_order_item_stock_picks sp
  where sp.order_item_id = p_order_item_id
    and sp.global_stock_id = p_global_stock_id;

  if v_order.shop_type_snapshot = 'vendor_catalog'::public.shop_type_enum then
    v_pick_cap := greatest(
      coalesce(nullif(v_item.confirmed_quantity, 0), v_item.quantity, 0),
      0
    )::integer;
  else
    v_pick_cap := greatest(coalesce(v_item.confirmed_quantity, v_item.quantity, 0), 0)::integer;
  end if;

  if v_total_picked - v_existing_qty + p_quantity > v_pick_cap then
    raise exception 'pick quantity exceeds allowed qty (allowed %, would pick %)',
      v_pick_cap, v_total_picked - v_existing_qty + p_quantity;
  end if;

  v_parent_tenant_id := public.resolve_parent_tenant_id(v_order.tenant_id);

  perform public.create_and_post_stock_movement(
    p_tenant_id => v_parent_tenant_id,
    p_stock_id => v_stock.id,
    p_quantity => p_quantity,
    p_to_location_id => v_stock.location_id,
    p_to_availability => 'held'::public.stock_availability,
    p_to_grade_tag_id => v_stock.grade_tag_id,
    p_movement_type => 'availability_transfer'::public.stock_movement_type,
    p_notes => case
      when v_order.shop_type_snapshot = 'vendor_catalog' then 'Catalog order stock pick'
      else 'Dropship processing pick'
    end,
    p_reference_type => 'shop_order',
    p_reference_id => v_order.id::text
  );

  select gs.id into v_held_stock_id
  from public.global_stocks gs
  where gs.shipment_item_id = v_stock.shipment_item_id
    and gs.tenant_id = v_parent_tenant_id
    and gs.availability = 'held'::public.stock_availability
    and gs.location_id is not distinct from v_stock.location_id
    and coalesce(gs.grade_tag_id, public.default_stock_grade_tag_id())
      = coalesce(v_stock.grade_tag_id, public.default_stock_grade_tag_id())
  order by gs.id desc
  limit 1;

  insert into public.shop_order_item_stock_picks (
    tenant_id, order_id, order_item_id, global_stock_id,
    shipment_item_id, shipment_id, quantity, held_stock_id, created_by_email
  )
  values (
    v_order.tenant_id, v_order.id, v_item.id, v_stock.id,
    v_stock.shipment_item_id,
    (select shipment_id from public.global_shipment_items where id = v_stock.shipment_item_id),
    p_quantity, v_held_stock_id, public.current_user_email()
  )
  on conflict (order_item_id, global_stock_id) do update
  set
    quantity = public.shop_order_item_stock_picks.quantity + excluded.quantity,
    held_stock_id = excluded.held_stock_id,
    updated_at = now()
  returning id into v_pick_id;

  perform public._recompute_shop_order_item_fulfillment(p_order_item_id);
  if v_order.shop_type_snapshot = 'dropship'::public.shop_type_enum then
    perform public.recompute_dropship_cod_collect_amount(v_order.id);
  end if;

  select
    soi.confirmed_quantity,
    coalesce(soi.is_fulfillment_unavailable, false)
      or coalesce(soi.confirmed_quantity, 0) > 0
      or (
        coalesce(soi.is_gift, false)
        and soi.gift_source = 'customer_stock'
        and coalesce(soi.confirmed_quantity, 0) >= soi.quantity
      )
      or (coalesce(soi.is_gift, false) and soi.gift_source = 'stock')
  into v_confirmed_qty, v_fulfillment_resolved
  from public.shop_order_items soi
  where soi.id = p_order_item_id;

  v_pick_list := public.list_stock_for_order_item_pick(
    p_order_item_id,
    p_search,
    p_limit,
    p_offset
  );

  return jsonb_build_object(
    'success', true,
    'pick_id', v_pick_id,
    'confirmed_quantity', v_confirmed_qty,
    'cod_collect_amount', (select cod_collect_amount from public.shop_orders where id = v_order.id),
    'order_line', jsonb_build_object(
      'id', p_order_item_id,
      'confirmed_quantity', v_confirmed_qty,
      'fulfillment_resolved', v_fulfillment_resolved
    ),
    'pick_list', v_pick_list
  );
end;
$$;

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
        'quantity', bl.quantity,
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
  SELECT coalesce(sum((elem->>'quantity')::integer), 0)::integer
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

      SELECT coalesce(sp.quantity, 0)::integer, sp.id
      INTO v_existing_pick, v_pick_id
      FROM public.shop_order_item_stock_picks sp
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

REVOKE ALL ON FUNCTION public.bulk_fifo_pick_catalog_draft_bill(bigint, bigint, bigint[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.bulk_clear_catalog_draft_bill_picks(bigint, bigint, bigint[]) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.bulk_fifo_pick_catalog_draft_bill(bigint, bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.bulk_fifo_pick_catalog_draft_bill(bigint, bigint, bigint[]) TO service_role;

GRANT EXECUTE ON FUNCTION public.bulk_clear_catalog_draft_bill_picks(bigint, bigint, bigint[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.bulk_clear_catalog_draft_bill_picks(bigint, bigint, bigint[]) TO service_role;

CREATE OR REPLACE FUNCTION public.list_catalog_draft_bill_lines(p_bill_id bigint)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_tenant_id bigint;
  v_lines jsonb;
BEGIN
  IF p_bill_id IS NULL OR p_bill_id <= 0 THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill_id required');
  END IF;

  SELECT kb.tenant_id
  INTO v_books_tenant_id
  FROM money_kernel.bills kb
  WHERE kb.id = p_bill_id;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('success', false, 'error', 'bill not found');
  END IF;

  IF NOT (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    OR public.membership_has_module_action(v_books_tenant_id, 'global_invoice', 'view')
  ) THEN
    RETURN jsonb_build_object('success', false, 'error', 'access denied');
  END IF;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'global_stock_id', bl.global_stock_id,
        'name_snapshot', bl.description,
        'quantity', bl.quantity,
        'sell_price_amount', bl.unit_price,
        'line_total_amount', bl.line_total,
        'shipment_item_id', bl.shipment_item_id,
        'product_id', bl.product_id,
        'source_entity', bl.source_entity,
        'source_id', bl.source_id,
        'line_meta', coalesce(bl.meta, '{}'::jsonb)
      )
      ORDER BY bl.line_no, bl.id
    ),
    '[]'::jsonb
  )
  INTO v_lines
  FROM money_kernel.bill_lines bl
  WHERE bl.bill_id = p_bill_id
    AND bl.tenant_id = v_books_tenant_id
    AND bl.item_kind IN ('stock', 'charge');

  RETURN jsonb_build_object(
    'success', true,
    'bill_id', p_bill_id,
    'lines', v_lines
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.list_catalog_draft_bill_lines(bigint) TO authenticated;
GRANT EXECUTE ON FUNCTION public.list_catalog_draft_bill_lines(bigint) TO service_role;
