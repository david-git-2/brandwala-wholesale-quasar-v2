-- Do not treat global_stocks.id and global_stock_allocations.id as interchangeable on add-to-cart.

CREATE OR REPLACE FUNCTION public._resolve_shop_cart_stock_pins(
  p_global_stock_allocation_id bigint,
  p_global_stock_id bigint,
  OUT o_global_stock_allocation_id bigint,
  OUT o_global_stock_id bigint
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_alloc_stock_id bigint;
BEGIN
  o_global_stock_allocation_id := p_global_stock_allocation_id;
  o_global_stock_id := p_global_stock_id;

  IF p_global_stock_allocation_id IS NOT NULL THEN
    IF EXISTS (
      SELECT 1
      FROM public.global_stocks gs
      WHERE gs.id = p_global_stock_allocation_id
    ) THEN
      RAISE EXCEPTION 'p_global_stock_allocation_id must be global_stock_allocations.id, not global_stocks.id';
    END IF;

    IF p_global_stock_id IS NULL THEN
      RAISE EXCEPTION 'global_stock_id required with global_stock_allocation_id';
    END IF;

    IF NOT EXISTS (
      SELECT 1
      FROM public.global_stocks gs
      WHERE gs.id = p_global_stock_id
    ) THEN
      RAISE EXCEPTION 'global stock not found';
    END IF;

    IF to_regclass('public.global_stock_allocations') IS NOT NULL THEN
      EXECUTE
        'SELECT stock_id FROM public.global_stock_allocations WHERE id = $1'
        INTO v_alloc_stock_id
        USING p_global_stock_allocation_id;

      IF v_alloc_stock_id IS NULL THEN
        RAISE EXCEPTION 'global stock allocation not found';
      END IF;

      IF p_global_stock_id IS DISTINCT FROM v_alloc_stock_id THEN
        RAISE EXCEPTION 'global_stock_id does not match allocation stock';
      END IF;
    END IF;
  ELSIF p_global_stock_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM public.global_stocks gs
      WHERE gs.id = p_global_stock_id
    ) THEN
      RAISE EXCEPTION 'global stock not found';
    END IF;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public._resolve_shop_cart_stock_pins(bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._resolve_shop_cart_stock_pins(bigint, bigint) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.add_to_shop_cart(
  p_shop_id bigint,
  p_product_id bigint,
  p_global_stock_allocation_id bigint DEFAULT NULL::bigint,
  p_quantity integer DEFAULT 1,
  p_customer_sell_price_amount numeric DEFAULT NULL::numeric,
  p_customer_sell_price_currency_id bigint DEFAULT NULL::bigint,
  p_global_stock_id bigint DEFAULT NULL::bigint,
  p_listing_id bigint DEFAULT NULL::bigint,
  p_grade_slug text DEFAULT NULL::text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_cart_res jsonb;
  v_cart_id bigint;
  v_tenant_id bigint;
  v_shop_type public.shop_type_enum;
  v_pricing_method text;
  v_markup_percentage numeric;
  v_quantity_display_mode text;
  v_buy_currency_id bigint;
  v_prod_name text;
  v_prod_image text;
  v_prod_price_amount numeric;
  v_prod_price_currency_id bigint;
  v_listing_id bigint;
  v_global_stock_id bigint;
  v_global_stock_allocation_id bigint;
  v_grade_tag_id bigint;
  v_sell_price_amount numeric;
  v_sell_price_currency_id bigint;
  v_min_sell_price_amount numeric;
  v_min_sell_price_currency_id bigint;
  v_display_qty_override integer;
  v_landed_cost numeric;
  v_available_to_sell integer;
  v_existing_item_id bigint;
  v_existing_item_qty integer;
  v_target_qty integer;
  v_can_add_to_cart boolean;
  v_can_set_dropship_price boolean;
  v_customer_sell_price_amount numeric;
  v_customer_sell_price_currency_id bigint;
  v_min_available_units integer;
  v_product_available_units integer;
  v_price_tier_code text;
  v_listing_sell_amount numeric;
  v_pin_stock_id bigint;
  v_pin_allocation_id bigint;
  v_lot_pinned boolean := false;
BEGIN
  v_cart_res := public.get_or_create_shop_cart(p_shop_id);
  v_cart_id := (v_cart_res->'cart'->>'id')::bigint;

  SELECT tenant_id, shop_type, pricing_method, markup_percentage, buy_currency_id, quantity_display_mode, min_available_units
  INTO v_tenant_id, v_shop_type, v_pricing_method, v_markup_percentage, v_buy_currency_id, v_quantity_display_mode, v_min_available_units
  FROM public.shops
  WHERE id = p_shop_id;

  SELECT can_add_to_cart, can_set_dropship_price
  INTO v_can_add_to_cart, v_can_set_dropship_price
  FROM public.get_shop_permissions_for_customer(p_shop_id);

  IF coalesce(v_can_add_to_cart, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'cart additions not allowed';
  END IF;

  SELECT nullif(trim(sca.price_tier_code), '')
  INTO v_price_tier_code
  FROM public.shop_customer_group_access sca
  WHERE sca.shop_id = p_shop_id
    AND sca.customer_group_id = public.current_customer_group_id(v_tenant_id)
    AND sca.status IS TRUE;

  SELECT name, image_url, list_price_amount, list_price_currency_id, available_units
  INTO v_prod_name, v_prod_image, v_prod_price_amount, v_prod_price_currency_id, v_product_available_units
  FROM public.products
  WHERE id = p_product_id;

  IF v_prod_name IS NULL THEN
    RAISE EXCEPTION 'product not found';
  END IF;

  SELECT pins.o_global_stock_allocation_id, pins.o_global_stock_id
  INTO v_global_stock_allocation_id, v_global_stock_id
  FROM public._resolve_shop_cart_stock_pins(p_global_stock_allocation_id, p_global_stock_id) AS pins;

  v_pin_stock_id := v_global_stock_id;
  v_pin_allocation_id := v_global_stock_allocation_id;

  IF v_shop_type IN ('fixed_price', 'dropship') THEN
    IF p_listing_id IS NOT NULL THEN
      SELECT
        l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
        l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
      INTO
        v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
        v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
      FROM public.shop_product_listings l
      LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
      WHERE l.id = p_listing_id
        AND l.shop_id = p_shop_id
        AND l.product_id = p_product_id
        AND l.is_active = TRUE;
    ELSIF v_global_stock_allocation_id IS NOT NULL THEN
      SELECT
        l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
        l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
      INTO
        v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
        v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
      FROM public.shop_product_listings l
      LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
      WHERE l.shop_id = p_shop_id
        AND l.product_id = p_product_id
        AND l.global_stock_allocation_id = v_global_stock_allocation_id
        AND l.is_active = TRUE;

      IF v_listing_id IS NOT NULL THEN
        v_lot_pinned := true;
      END IF;
    ELSIF v_global_stock_id IS NOT NULL THEN
      SELECT
        l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
        l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
      INTO
        v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
        v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
      FROM public.shop_product_listings l
      LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
      WHERE l.shop_id = p_shop_id
        AND l.product_id = p_product_id
        AND l.global_stock_id = v_global_stock_id
        AND l.is_active = TRUE
      ORDER BY l.id ASC
      LIMIT 1;

      IF v_listing_id IS NOT NULL THEN
        v_lot_pinned := true;
      END IF;

      IF v_listing_id IS NULL THEN
        SELECT coalesce(gs_ref.grade_tag_id, public.default_stock_grade_tag_id())
        INTO v_grade_tag_id
        FROM public.global_stocks gs_ref
        WHERE gs_ref.id = v_global_stock_id;

        SELECT
          l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
          l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
        INTO
          v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
          v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
        FROM public.shop_product_listings l
        LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
        WHERE l.shop_id = p_shop_id
          AND l.product_id = p_product_id
          AND l.is_active = TRUE
          AND coalesce(l.grade_tag_id, gs.grade_tag_id) = v_grade_tag_id
        ORDER BY l.id ASC
        LIMIT 1;
      END IF;
    ELSIF p_grade_slug IS NOT NULL AND trim(p_grade_slug) <> '' THEN
      SELECT
        l.id, coalesce(l.grade_tag_id, gs.grade_tag_id), l.sell_price_amount, l.sell_price_currency_id,
        l.minimum_sell_price_amount, l.minimum_sell_price_currency_id, l.display_quantity_override
      INTO
        v_listing_id, v_grade_tag_id, v_sell_price_amount, v_sell_price_currency_id,
        v_min_sell_price_amount, v_min_sell_price_currency_id, v_display_qty_override
      FROM public.shop_product_listings l
      LEFT JOIN public.global_stocks gs ON gs.id = l.global_stock_id
      LEFT JOIN public.tags tg ON tg.id = coalesce(l.grade_tag_id, gs.grade_tag_id)
      WHERE l.shop_id = p_shop_id
        AND l.product_id = p_product_id
        AND l.is_active = TRUE
        AND coalesce(tg.slug, 'standard') = coalesce(nullif(trim(p_grade_slug), ''), 'standard')
      ORDER BY l.id ASC
      LIMIT 1;
    ELSE
      RAISE EXCEPTION 'listing, grade, or global stock required for this shop type';
    END IF;

    IF v_listing_id IS NULL THEN
      RAISE EXCEPTION 'active product listing not found on this shop';
    END IF;

    IF v_shop_type = 'dropship' AND EXISTS (
      SELECT 1
      FROM public.shop_listing_group_hides h
      WHERE h.listing_id = v_listing_id
        AND h.customer_group_id = public.current_customer_group_id(v_tenant_id)
    ) THEN
      RAISE EXCEPTION 'product not available for this customer';
    END IF;

    v_listing_sell_amount := v_sell_price_amount;

    v_grade_tag_id := coalesce(v_grade_tag_id, public.default_stock_grade_tag_id());

    IF v_grade_tag_id IS NULL THEN
      RAISE EXCEPTION 'listing grade required';
    END IF;

    IF v_lot_pinned THEN
      SELECT coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gs.shipment_item_id))
      INTO v_landed_cost
      FROM public.global_stocks gs
      JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
      WHERE gs.id = v_pin_stock_id;
    ELSE
      SELECT public.shop_product_grade_avg_landed_cost(v_tenant_id, p_product_id, v_grade_tag_id)
      INTO v_landed_cost;
    END IF;

    IF v_shop_type = 'fixed_price' THEN
      IF v_pricing_method = 'markup' THEN
        v_sell_price_amount := v_landed_cost * (1 + v_markup_percentage / 100.0);
      ELSIF v_pricing_method = 'direct_cost' THEN
        v_sell_price_amount := v_landed_cost;
      END IF;
    END IF;

    v_sell_price_amount := public.resolve_shop_customer_tier_sell_amount(
      v_price_tier_code,
      v_listing_id,
      v_sell_price_amount,
      v_listing_sell_amount,
      v_min_sell_price_amount
    );

    IF v_lot_pinned THEN
      v_available_to_sell := greatest(0, floor(public.global_stock_atp_qty(v_pin_stock_id))::integer);
    ELSE
      v_available_to_sell := public.shop_product_grade_available_units(v_tenant_id, p_product_id, v_grade_tag_id);
      IF v_display_qty_override IS NOT NULL THEN
        v_available_to_sell := v_display_qty_override;
      END IF;
    END IF;

    IF v_lot_pinned THEN
      IF v_pin_allocation_id IS NOT NULL THEN
        SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
        FROM public.shop_cart_items
        WHERE cart_id = v_cart_id
          AND global_stock_allocation_id = v_pin_allocation_id;
      ELSE
        SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
        FROM public.shop_cart_items
        WHERE cart_id = v_cart_id
          AND global_stock_id = v_pin_stock_id;
      END IF;
    ELSE
      SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
      FROM public.shop_cart_items
      WHERE cart_id = v_cart_id
        AND listing_id = v_listing_id;
    END IF;

    v_existing_item_qty := coalesce(v_existing_item_qty, 0);
    v_target_qty := v_existing_item_qty + p_quantity;

    IF v_target_qty > v_available_to_sell THEN
      RAISE EXCEPTION 'insufficient stock: requested %, available %', v_target_qty, v_available_to_sell;
    END IF;

    IF v_shop_type = 'dropship' THEN
      IF coalesce(v_can_set_dropship_price, false) THEN
        IF p_customer_sell_price_amount IS NOT NULL THEN
          v_customer_sell_price_amount := p_customer_sell_price_amount;
          v_customer_sell_price_currency_id := p_customer_sell_price_currency_id;
        ELSE
          IF v_sell_price_currency_id = v_min_sell_price_currency_id THEN
            v_customer_sell_price_amount := greatest(v_sell_price_amount, coalesce(v_min_sell_price_amount, 0));
          ELSE
            v_customer_sell_price_amount := v_sell_price_amount;
          END IF;
          v_customer_sell_price_currency_id := v_sell_price_currency_id;
        END IF;

        IF v_customer_sell_price_currency_id = v_min_sell_price_currency_id
           AND v_customer_sell_price_amount < v_min_sell_price_amount THEN
          RAISE EXCEPTION 'price cannot be lower than the minimum sell price %', v_min_sell_price_amount;
        END IF;
      ELSE
        v_customer_sell_price_amount := v_sell_price_amount;
        v_customer_sell_price_currency_id := v_sell_price_currency_id;
      END IF;
    END IF;
  ELSE
    IF NOT public.shop_catalog_meets_min_available_units(v_min_available_units, v_product_available_units) THEN
      RAISE EXCEPTION 'product does not meet minimum available units requirement';
    END IF;

    SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
    FROM public.shop_cart_items
    WHERE cart_id = v_cart_id
      AND product_id = p_product_id;

    v_existing_item_qty := coalesce(v_existing_item_qty, 0);
    v_target_qty := v_existing_item_qty + p_quantity;
  END IF;

  IF v_existing_item_id IS NOT NULL THEN
    UPDATE public.shop_cart_items
    SET
      quantity = v_target_qty,
      unit_sell_price_amount = v_sell_price_amount,
      customer_sell_price_amount = coalesce(v_customer_sell_price_amount, customer_sell_price_amount),
      customer_sell_price_currency_id = coalesce(v_customer_sell_price_currency_id, customer_sell_price_currency_id),
      updated_at = now()
    WHERE id = v_existing_item_id;
  ELSE
    INSERT INTO public.shop_cart_items (
      cart_id, product_id, listing_id, grade_tag_id, global_stock_id, global_stock_allocation_id,
      quantity, minimum_quantity,
      unit_list_price_amount, unit_list_price_currency_id,
      unit_sell_price_amount, unit_sell_price_currency_id,
      unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id,
      customer_sell_price_amount, customer_sell_price_currency_id,
      name, image_url
    )
    VALUES (
      v_cart_id, p_product_id, v_listing_id, v_grade_tag_id,
      CASE WHEN v_lot_pinned THEN v_pin_stock_id ELSE NULL END,
      CASE WHEN v_lot_pinned THEN v_pin_allocation_id ELSE NULL END,
      p_quantity, 1,
      CASE WHEN v_shop_type = 'dropship' THEN coalesce(v_landed_cost, v_prod_price_amount) ELSE v_prod_price_amount END,
      CASE WHEN v_shop_type = 'dropship' THEN v_buy_currency_id ELSE v_prod_price_currency_id END,
      v_sell_price_amount, v_sell_price_currency_id,
      v_min_sell_price_amount, v_min_sell_price_currency_id,
      v_customer_sell_price_amount, v_customer_sell_price_currency_id,
      v_prod_name, v_prod_image
    );
  END IF;

  RETURN public.get_or_create_shop_cart(p_shop_id);
END;
$$;

DROP FUNCTION IF EXISTS public.add_to_shop_cart(
  bigint, bigint, bigint, integer, numeric, bigint, bigint
);

CREATE OR REPLACE FUNCTION public.staff_add_to_shop_cart(
  p_shop_id bigint,
  p_customer_group_id bigint,
  p_product_id bigint,
  p_global_stock_allocation_id bigint DEFAULT NULL::bigint,
  p_quantity integer DEFAULT 1,
  p_customer_sell_price_amount numeric DEFAULT NULL::numeric,
  p_customer_sell_price_currency_id bigint DEFAULT NULL::bigint,
  p_global_stock_id bigint DEFAULT NULL::bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_cart_id bigint;
  v_tenant_id bigint;
  v_shop_type public.shop_type_enum;
  v_buy_currency_id bigint;
  v_prod_name text;
  v_prod_image text;
  v_prod_price_amount numeric;
  v_prod_price_currency_id bigint;
  v_listing_id bigint;
  v_global_stock_id bigint;
  v_global_stock_allocation_id bigint;
  v_sell_price_amount numeric;
  v_sell_price_currency_id bigint;
  v_min_sell_price_amount numeric;
  v_min_sell_price_currency_id bigint;
  v_landed_cost numeric;
  v_available_to_sell integer;
  v_existing_item_id bigint;
  v_existing_item_qty integer;
  v_target_qty integer;
  v_can_set_dropship_price boolean;
  v_customer_sell_price_amount numeric;
  v_customer_sell_price_currency_id bigint;
BEGIN
  PERFORM public.assert_staff_can_place_dropship_order_on_behalf(p_shop_id, p_customer_group_id);

  v_cart_id := (public.staff_get_or_create_shop_cart(p_shop_id, p_customer_group_id)->'cart'->>'id')::bigint;

  SELECT tenant_id, shop_type, buy_currency_id
  INTO v_tenant_id, v_shop_type, v_buy_currency_id
  FROM public.shops
  WHERE id = p_shop_id;

  IF v_shop_type <> 'dropship' THEN
    RAISE EXCEPTION 'staff manual cart only supports dropship shops';
  END IF;

  SELECT can_set_dropship_price
  INTO v_can_set_dropship_price
  FROM public.get_shop_permissions_for_customer_group(p_shop_id, p_customer_group_id);

  SELECT name, image_url, list_price_amount, list_price_currency_id
  INTO v_prod_name, v_prod_image, v_prod_price_amount, v_prod_price_currency_id
  FROM public.products
  WHERE id = p_product_id;

  IF v_prod_name IS NULL THEN
    RAISE EXCEPTION 'product not found';
  END IF;

  SELECT pins.o_global_stock_allocation_id, pins.o_global_stock_id
  INTO v_global_stock_allocation_id, v_global_stock_id
  FROM public._resolve_shop_cart_stock_pins(p_global_stock_allocation_id, p_global_stock_id) AS pins;

  IF v_global_stock_id IS NULL THEN
    RAISE EXCEPTION 'global stock required for this shop type';
  END IF;

  SELECT
    l.id, l.sell_price_amount, l.sell_price_currency_id,
    l.minimum_sell_price_amount, l.minimum_sell_price_currency_id
  INTO
    v_listing_id, v_sell_price_amount, v_sell_price_currency_id,
    v_min_sell_price_amount, v_min_sell_price_currency_id
  FROM public.shop_product_listings l
  WHERE l.shop_id = p_shop_id
    AND l.global_stock_id = v_global_stock_id
    AND l.product_id = p_product_id
    AND l.is_active = TRUE;

  IF v_listing_id IS NULL THEN
    RAISE EXCEPTION 'active product listing not found on this shop';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.shop_listing_group_hides h
    WHERE h.listing_id = v_listing_id
      AND h.customer_group_id = p_customer_group_id
  ) THEN
    RAISE EXCEPTION 'product not available for this customer';
  END IF;

  SELECT coalesce(gsi.landed_cost_bdt, public.calculate_landed_unit_cost(gs.shipment_item_id))
  INTO v_landed_cost
  FROM public.global_stocks gs
  JOIN public.global_shipment_items gsi ON gsi.id = gs.shipment_item_id
  WHERE gs.id = v_global_stock_id;

  SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
  FROM public.shop_cart_items
  WHERE cart_id = v_cart_id
    AND global_stock_id = v_global_stock_id;

  v_existing_item_qty := coalesce(v_existing_item_qty, 0);
  v_target_qty := v_existing_item_qty + p_quantity;
  v_available_to_sell := greatest(0, floor(public.global_stock_atp_qty(v_global_stock_id))::integer);

  IF v_target_qty > v_available_to_sell THEN
    RAISE EXCEPTION 'insufficient stock: requested %, available %', v_target_qty, v_available_to_sell;
  END IF;

  IF coalesce(v_can_set_dropship_price, true) THEN
    IF p_customer_sell_price_amount IS NOT NULL THEN
      v_customer_sell_price_amount := p_customer_sell_price_amount;
      v_customer_sell_price_currency_id := p_customer_sell_price_currency_id;
    ELSE
      IF v_sell_price_currency_id = v_min_sell_price_currency_id THEN
        v_customer_sell_price_amount := greatest(v_sell_price_amount, coalesce(v_min_sell_price_amount, 0));
      ELSE
        v_customer_sell_price_amount := v_sell_price_amount;
      END IF;
      v_customer_sell_price_currency_id := v_sell_price_currency_id;
    END IF;

    IF v_customer_sell_price_currency_id = v_min_sell_price_currency_id
       AND v_customer_sell_price_amount < v_min_sell_price_amount THEN
      RAISE EXCEPTION 'price cannot be lower than the minimum sell price %', v_min_sell_price_amount;
    END IF;
  ELSE
    v_customer_sell_price_amount := v_sell_price_amount;
    v_customer_sell_price_currency_id := v_sell_price_currency_id;
  END IF;

  IF v_existing_item_id IS NOT NULL THEN
    UPDATE public.shop_cart_items
    SET
      quantity = v_target_qty,
      unit_sell_price_amount = v_sell_price_amount,
      customer_sell_price_amount = coalesce(v_customer_sell_price_amount, customer_sell_price_amount),
      customer_sell_price_currency_id = coalesce(v_customer_sell_price_currency_id, customer_sell_price_currency_id),
      updated_at = now()
    WHERE id = v_existing_item_id;
  ELSE
    INSERT INTO public.shop_cart_items (
      cart_id, product_id, global_stock_id, global_stock_allocation_id,
      quantity, minimum_quantity,
      unit_list_price_amount, unit_list_price_currency_id,
      unit_sell_price_amount, unit_sell_price_currency_id,
      unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id,
      customer_sell_price_amount, customer_sell_price_currency_id,
      name, image_url
    )
    VALUES (
      v_cart_id, p_product_id, v_global_stock_id, v_global_stock_allocation_id,
      p_quantity, 1,
      coalesce(v_landed_cost, v_prod_price_amount), v_buy_currency_id,
      v_sell_price_amount, v_sell_price_currency_id,
      v_min_sell_price_amount, v_min_sell_price_currency_id,
      v_customer_sell_price_amount, v_customer_sell_price_currency_id,
      v_prod_name, v_prod_image
    );
  END IF;

  RETURN public.staff_shop_cart_response_json(v_cart_id);
END;
$$;