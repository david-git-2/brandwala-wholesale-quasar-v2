-- Fix Group B2 bugs: Shop Order, Checkout & Dropship Fulfillment
-- 1. add_to_shop_cart: reject p_quantity <= 0 and NULL/mismatched currency price floor bypass
-- 2. update_shop_cart_item_price: enforce can_set_dropship_price permission and NULL/mismatched currency price floor
-- 3. submit_dropship_order_from_cart: lock cart FOR UPDATE, reject negative charges/discount, re-validate stock at checkout
-- 4. shop_orders(cart_id): enforce UNIQUE index to prevent duplicate orders from same cart
-- 5. RLS on shop_orders & shop_order_items: restrict customer_owner policies to SELECT only
-- 6. update_shop_order_status_for_staff: enforce valid status transitions
-- 7. advance_dropship_order_status: delete shop_order_item_stock_picks on cancel
-- 8. record_dropship_courier_remittance: authorize caller before returning already_recorded metadata
-- 9. finalize_dropship_return: reject empty p_items / zero returned quantity

-- ============================================================================
-- 1. UNIQUE(cart_id) on shop_orders
-- ============================================================================
CREATE UNIQUE INDEX IF NOT EXISTS shop_orders_cart_id_unique_idx
  ON public.shop_orders (cart_id)
  WHERE cart_id IS NOT NULL;

-- ============================================================================
-- 2. Restrict customer_owner RLS on shop_orders & shop_order_items to SELECT
-- ============================================================================
DROP POLICY IF EXISTS "shop_orders_customer_owner" ON "public"."shop_orders";
CREATE POLICY "shop_orders_customer_owner"
  ON "public"."shop_orders"
  FOR SELECT
  USING ("public"."is_cart_owner"("customer_group_id", "tenant_id"));

DROP POLICY IF EXISTS "shop_order_items_customer_owner" ON "public"."shop_order_items";
CREATE POLICY "shop_order_items_customer_owner"
  ON "public"."shop_order_items"
  FOR SELECT
  USING ((EXISTS (
    SELECT 1
    FROM "public"."shop_orders" "o"
    WHERE "o"."id" = "shop_order_items"."order_id"
      AND "public"."is_cart_owner"("o"."customer_group_id", "o"."tenant_id")
  )));

-- ============================================================================
-- 3. add_to_shop_cart (9-arg): validate p_quantity > 0 & NULL-currency floor
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."add_to_shop_cart"(
  "p_shop_id" bigint,
  "p_product_id" bigint,
  "p_global_stock_allocation_id" bigint DEFAULT NULL::bigint,
  "p_quantity" integer DEFAULT 1,
  "p_customer_sell_price_amount" numeric DEFAULT NULL::numeric,
  "p_customer_sell_price_currency_id" bigint DEFAULT NULL::bigint,
  "p_global_stock_id" bigint DEFAULT NULL::bigint,
  "p_listing_id" bigint DEFAULT NULL::bigint,
  "p_grade_slug" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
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
BEGIN
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'quantity must be positive';
  END IF;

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

  SELECT name, image_url, list_price_amount, list_price_currency_id, available_units
  INTO v_prod_name, v_prod_image, v_prod_price_amount, v_prod_price_currency_id, v_product_available_units
  FROM public.products
  WHERE id = p_product_id;

  IF v_prod_name IS NULL THEN
    RAISE EXCEPTION 'product not found';
  END IF;

  v_global_stock_id := coalesce(p_global_stock_id, p_global_stock_allocation_id);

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
    ELSIF v_global_stock_id IS NOT NULL THEN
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

    v_grade_tag_id := coalesce(v_grade_tag_id, public.default_stock_grade_tag_id());

    IF v_grade_tag_id IS NULL THEN
      RAISE EXCEPTION 'listing grade required';
    END IF;

    v_global_stock_id := NULL;

    SELECT public.shop_product_grade_avg_landed_cost(v_tenant_id, p_product_id, v_grade_tag_id)
    INTO v_landed_cost;

    IF v_shop_type = 'fixed_price' THEN
      IF v_pricing_method = 'markup' THEN
        v_sell_price_amount := v_landed_cost * (1 + v_markup_percentage / 100.0);
      ELSIF v_pricing_method = 'direct_cost' THEN
        v_sell_price_amount := v_landed_cost;
      END IF;
    END IF;

    v_available_to_sell := public.shop_product_grade_available_units(v_tenant_id, p_product_id, v_grade_tag_id);
    IF v_display_qty_override IS NOT NULL THEN
      v_available_to_sell := v_display_qty_override;
    END IF;

    SELECT id, quantity INTO v_existing_item_id, v_existing_item_qty
    FROM public.shop_cart_items
    WHERE cart_id = v_cart_id
      AND listing_id = v_listing_id;

    v_existing_item_qty := coalesce(v_existing_item_qty, 0);
    v_target_qty := v_existing_item_qty + p_quantity;

    IF v_target_qty > v_available_to_sell THEN
      RAISE EXCEPTION 'insufficient stock: requested %, available %', v_target_qty, v_available_to_sell;
    END IF;

    IF v_shop_type = 'dropship' THEN
      IF coalesce(v_can_set_dropship_price, false) THEN
        IF p_customer_sell_price_amount IS NOT NULL THEN
          IF p_customer_sell_price_amount < 0 THEN
            RAISE EXCEPTION 'price cannot be negative';
          END IF;
          v_customer_sell_price_amount := p_customer_sell_price_amount;
          v_customer_sell_price_currency_id := coalesce(
            p_customer_sell_price_currency_id,
            v_sell_price_currency_id,
            v_min_sell_price_currency_id
          );
        ELSE
          IF v_sell_price_currency_id = v_min_sell_price_currency_id THEN
            v_customer_sell_price_amount := greatest(v_sell_price_amount, coalesce(v_min_sell_price_amount, 0));
          ELSE
            v_customer_sell_price_amount := v_sell_price_amount;
          END IF;
          v_customer_sell_price_currency_id := v_sell_price_currency_id;
        END IF;

        IF coalesce(v_min_sell_price_amount, 0) > 0
           AND (
             v_customer_sell_price_currency_id IS NOT DISTINCT FROM v_min_sell_price_currency_id
             OR v_min_sell_price_currency_id IS NULL
           )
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
      v_cart_id, p_product_id, v_listing_id, v_grade_tag_id, NULL, NULL,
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

-- ============================================================================
-- 4. update_shop_cart_item_price: enforce can_set_dropship_price & floor
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."update_shop_cart_item_price"("p_cart_item_id" bigint, "p_price" numeric) RETURNS "jsonb"
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
declare
  v_cart_id bigint;
  v_shop_id bigint;
  v_tenant_id bigint;
  v_shop_type public.shop_type_enum;
  v_global_stock_allocation_id bigint;
  v_sell_price_amount numeric;
  v_sell_price_currency_id bigint;
  v_customer_sell_price_currency_id bigint;
  v_min_sell_price_amount numeric;
  v_min_sell_price_currency_id bigint;
  v_can_set_dropship_price boolean;
begin
  select ci.cart_id, ci.global_stock_allocation_id, c.shop_id, c.tenant_id, s.shop_type,
         ci.unit_sell_price_amount, ci.unit_sell_price_currency_id, ci.customer_sell_price_currency_id,
         ci.unit_minimum_sell_price_amount, ci.unit_minimum_sell_price_currency_id
  into v_cart_id, v_global_stock_allocation_id, v_shop_id, v_tenant_id, v_shop_type,
       v_sell_price_amount, v_sell_price_currency_id, v_customer_sell_price_currency_id,
       v_min_sell_price_amount, v_min_sell_price_currency_id
  from public.shop_cart_items ci
  join public.shop_carts c on c.id = ci.cart_id
  join public.shops s on s.id = c.shop_id
  where ci.id = p_cart_item_id;

  if v_cart_id is null then
    raise exception 'cart item not found';
  end if;

  if not public.is_cart_owner((select customer_group_id from public.shop_carts where id = v_cart_id), v_tenant_id) then
    raise exception 'access denied';
  end if;

  if v_shop_type <> 'dropship' then
    raise exception 'price updates only allowed for dropship shops';
  end if;

  select can_set_dropship_price into v_can_set_dropship_price
  from public.get_shop_permissions_for_customer(v_shop_id);

  if coalesce(v_can_set_dropship_price, false) is not true then
    raise exception 'permission denied: cannot set dropship price';
  end if;

  if p_price is null or p_price < 0 then
    raise exception 'price cannot be negative';
  end if;

  if coalesce(v_min_sell_price_amount, 0) > 0
     and (
       v_customer_sell_price_currency_id is not distinct from v_min_sell_price_currency_id
       or v_min_sell_price_currency_id is null
       or v_customer_sell_price_currency_id is null
     )
     and p_price < v_min_sell_price_amount then
    raise exception 'price cannot be lower than the minimum sell price %', v_min_sell_price_amount;
  end if;

  update public.shop_cart_items
  set customer_sell_price_amount = p_price, updated_at = now()
  where id = p_cart_item_id;

  return public.get_or_create_shop_cart(v_shop_id);
end;
$$;

-- ============================================================================
-- 5. submit_dropship_order_from_cart: lock cart, reject negative charges, re-check stock
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."submit_dropship_order_from_cart"(
  "p_shop_id" bigint,
  "p_recipient_name" "text",
  "p_recipient_phone" "text",
  "p_shipping_address" "text",
  "p_recipient_phone_secondary" "text" DEFAULT NULL::"text",
  "p_shipping_district" "text" DEFAULT NULL::"text",
  "p_shipping_thana" "text" DEFAULT NULL::"text",
  "p_shipping_post_code" "text" DEFAULT NULL::"text",
  "p_profile_id" bigint DEFAULT NULL::bigint,
  "p_is_prepaid" boolean DEFAULT false,
  "p_delivery_instructions" "text" DEFAULT NULL::"text",
  "p_cod_charge_amount" numeric DEFAULT 0,
  "p_delivery_charge_amount" numeric DEFAULT 0,
  "p_print_charge_amount" numeric DEFAULT 0,
  "p_packing_charge_amount" numeric DEFAULT 0,
  "p_discount_amount" numeric DEFAULT 0,
  "p_recipient_pays_delivery" boolean DEFAULT true,
  "p_recipient_pays_cod" boolean DEFAULT true
) RETURNS "jsonb"
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
declare
  v_shop public.shops%rowtype;
  v_cart public.shop_carts%rowtype;
  v_customer_group_id bigint;
  v_order_id bigint;
  v_order_no text;
  v_order_status public.shop_order_status;
  v_can_place_order boolean;
  v_item_count integer;
  v_result jsonb;
  v_profile_id bigint;
  v_profile jsonb;
  v_recipient_profile_id bigint;
  v_phone text;
  v_ci record;
  v_deduct_delivery_from_margin boolean;
  v_deduct_cod_from_margin boolean;
  v_order_item_id bigint;
  v_available_after integer;
  v_available_before integer;
  v_grade_tag_id bigint;
  v_listing_id bigint;
  v_order_tenant_id bigint;
begin
  if coalesce(p_cod_charge_amount, 0) < 0
     or coalesce(p_delivery_charge_amount, 0) < 0
     or coalesce(p_print_charge_amount, 0) < 0
     or coalesce(p_packing_charge_amount, 0) < 0
     or coalesce(p_discount_amount, 0) < 0 then
    raise exception 'charges and discount cannot be negative';
  end if;

  select * into v_shop from public.shops where id = p_shop_id and is_active = true;
  if v_shop.id is null then raise exception 'shop not found or inactive'; end if;
  if v_shop.shop_type <> 'dropship' then raise exception 'shop is not dropship'; end if;
  if not public.can_customer_access_shop(p_shop_id) then raise exception 'access denied'; end if;

  select access.customer_group_id into v_customer_group_id
  from public.shop_customer_group_access access
  join public.customer_groups cg on cg.id = access.customer_group_id
  join public.customer_group_members cgm on cgm.customer_group_id = cg.id
  where access.shop_id = p_shop_id and access.status = true and cg.is_active = true
    and cgm.is_active = true and lower(trim(cgm.email)) = public.current_user_email()
  order by access.created_at asc limit 1;

  if v_customer_group_id is null then raise exception 'no customer group access found'; end if;

  select * into v_cart from public.shop_carts c
  where c.shop_id = p_shop_id
    and c.customer_group_id = v_customer_group_id and c.status = 'active'
  order by c.id desc limit 1
  for update;

  if v_cart.id is null then raise exception 'active cart not found'; end if;
  v_order_tenant_id := public.resolve_books_tenant_id(v_cart.tenant_id);
  if not public.is_cart_owner(v_cart.customer_group_id, v_cart.tenant_id) then raise exception 'access denied'; end if;

  select can_place_order into v_can_place_order from public.get_shop_permissions_for_customer(p_shop_id);
  if coalesce(v_can_place_order, false) is not true then raise exception 'checkout not allowed for this customer group'; end if;

  select count(*) into v_item_count from public.shop_cart_items where cart_id = v_cart.id;
  if v_item_count = 0 then raise exception 'cart is empty'; end if;

  if nullif(trim(coalesce(p_recipient_name, '')), '') is null then raise exception 'recipient name is required'; end if;
  v_phone := nullif(trim(coalesce(p_recipient_phone, '')), '');
  if v_phone is null then raise exception 'recipient phone is required'; end if;
  if nullif(trim(coalesce(p_shipping_address, '')), '') is null then raise exception 'shipping address is required'; end if;

  if exists (
    select 1 from public.shop_cart_items ci
    where ci.cart_id = v_cart.id
      and coalesce(ci.unit_minimum_sell_price_amount, 0) > 0
      and coalesce(ci.customer_sell_price_amount, ci.unit_sell_price_amount, 0) < ci.unit_minimum_sell_price_amount
  ) then
    raise exception 'price floor violation: some items are priced below the minimum sell price';
  end if;

  -- Re-validate stock availability at checkout time
  for v_ci in select * from public.shop_cart_items where cart_id = v_cart.id loop
    v_grade_tag_id := coalesce(
      v_ci.grade_tag_id,
      (select l.grade_tag_id from public.shop_product_listings l where l.id = v_ci.listing_id),
      (select gs.grade_tag_id from public.global_stocks gs where gs.id = v_ci.global_stock_id),
      public.default_stock_grade_tag_id()
    );
    v_available_before := public.shop_product_grade_available_units(v_cart.tenant_id, v_ci.product_id, v_grade_tag_id);
    if v_ci.listing_id is not null then
      select coalesce(l.display_quantity_override, v_available_before)
      into v_available_before
      from public.shop_product_listings l
      where l.id = v_ci.listing_id;
    end if;
    if v_ci.quantity > coalesce(v_available_before, 0) then
      raise exception 'insufficient stock at checkout for %: requested %, available %',
        v_ci.name, v_ci.quantity, greatest(0, coalesce(v_available_before, 0));
    end if;
  end loop;

  v_profile_id := p_profile_id;
  if v_profile_id is null then
    v_profile_id := public.resolve_customer_profile_for_group(v_cart.tenant_id, v_cart.customer_group_id);
  end if;

  if v_shop.order_mode = 'checkout_fixed' then v_order_status := 'confirmed';
  else v_order_status := 'submitted'; end if;

  v_deduct_delivery_from_margin := not coalesce(p_recipient_pays_delivery, true);
  v_deduct_cod_from_margin := not coalesce(p_recipient_pays_cod, true);

  select public.generate_shop_order_number(v_order_tenant_id, v_cart.shop_id) into v_order_no;

  v_profile := public.upsert_recipient_profile_and_address(
    p_tenant_id => v_cart.tenant_id, p_name => p_recipient_name, p_phone => v_phone,
    p_phone_secondary => p_recipient_phone_secondary, p_address => p_shipping_address,
    p_district => p_shipping_district, p_thana => p_shipping_thana
  );
  v_recipient_profile_id := (v_profile->>'id')::bigint;

  insert into public.shop_orders (
    tenant_id, shop_id, customer_group_id, cart_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, is_negotiable_snapshot, status, negotiate_round,
    recipient_name, recipient_phone, recipient_phone_secondary,
    shipping_address, shipping_district, shipping_thana,
    recipient_profile_id, profile_id, created_by_email,
    cod_charge_amount, delivery_charge_amount, print_charge_amount, packing_charge_amount, discount_amount,
    is_prepaid_snapshot, delivery_instructions, deduct_charges_from_margin,
    deduct_cod_from_margin, deduct_delivery_from_margin, deduct_print_from_margin, deduct_packing_from_margin
  ) values (
    v_order_tenant_id, v_cart.shop_id, v_cart.customer_group_id, v_cart.id, v_order_no,
    'Order for ' || nullif(trim(coalesce(p_recipient_name, '')), ''),
    v_shop.shop_type, v_shop.order_mode, v_shop.is_negotiable, v_order_status, 0,
    nullif(trim(coalesce(p_recipient_name, '')), ''), v_phone,
    nullif(trim(coalesce(p_recipient_phone_secondary, '')), ''),
    nullif(trim(coalesce(p_shipping_address, '')), ''),
    nullif(trim(coalesce(p_shipping_district, '')), ''),
    nullif(trim(coalesce(p_shipping_thana, '')), ''),
    v_recipient_profile_id, v_profile_id, public.current_user_email(),
    coalesce(p_cod_charge_amount, 0), coalesce(p_delivery_charge_amount, 0),
    coalesce(p_print_charge_amount, 0), coalesce(p_packing_charge_amount, 0), coalesce(p_discount_amount, 0),
    coalesce(p_is_prepaid, false), nullif(trim(coalesce(p_delivery_instructions, '')), ''),
    v_shop.deduct_charges_from_margin, v_deduct_cod_from_margin, v_deduct_delivery_from_margin,
    v_shop.deduct_print_from_margin, v_shop.deduct_packing_from_margin
  ) returning id into v_order_id;

  insert into public.shop_order_items (
    order_id, product_id, listing_id, grade_tag_id, global_stock_id, global_stock_allocation_id,
    name, image_url, quantity,
    unit_list_price_amount, unit_list_price_currency_id,
    unit_sell_price_amount, unit_sell_price_currency_id,
    unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    customer_offer_amount, customer_offer_currency_id,
    final_price_amount, final_price_currency_id,
    cost_price_amount, cost_price_currency_id, confirmed_quantity
  )
  select
    v_order_id, ci.product_id, ci.listing_id,
    coalesce(ci.grade_tag_id, l.grade_tag_id, gs.grade_tag_id, public.default_stock_grade_tag_id()),
    null, null, ci.name, ci.image_url, ci.quantity,
    ci.unit_list_price_amount, ci.unit_list_price_currency_id,
    ci.unit_sell_price_amount, ci.unit_sell_price_currency_id,
    ci.unit_minimum_sell_price_amount, ci.unit_minimum_sell_price_currency_id,
    ci.customer_sell_price_amount, ci.customer_sell_price_currency_id,
    ci.customer_sell_price_amount, ci.customer_sell_price_currency_id,
    case when v_order_status = 'confirmed' then coalesce(ci.customer_sell_price_amount, ci.unit_sell_price_amount) else null end,
    case when v_order_status = 'confirmed' then coalesce(ci.customer_sell_price_currency_id, ci.unit_sell_price_currency_id) else null end,
    coalesce(ci.unit_list_price_amount, public.shop_product_grade_avg_landed_cost(
      v_cart.tenant_id, ci.product_id,
      coalesce(ci.grade_tag_id, l.grade_tag_id, gs.grade_tag_id, public.default_stock_grade_tag_id())
    )),
    v_shop.buy_currency_id, 0
  from public.shop_cart_items ci
  left join public.shop_product_listings l on l.id = ci.listing_id
  left join public.global_stocks gs on gs.id = ci.global_stock_id
  where ci.cart_id = v_cart.id;

  for v_ci in select * from public.shop_cart_items where cart_id = v_cart.id loop
    v_grade_tag_id := coalesce(
      v_ci.grade_tag_id,
      (select l.grade_tag_id from public.shop_product_listings l where l.id = v_ci.listing_id),
      (select gs.grade_tag_id from public.global_stocks gs where gs.id = v_ci.global_stock_id),
      public.default_stock_grade_tag_id()
    );
    v_listing_id := coalesce(
      v_ci.listing_id,
      (select l.id from public.shop_product_listings l where l.shop_id = v_shop.id and l.product_id = v_ci.product_id
        and coalesce(l.grade_tag_id, public.default_stock_grade_tag_id()) = v_grade_tag_id order by l.id asc limit 1),
      (select l.id from public.shop_product_listings l where l.shop_id = v_shop.id and l.product_id = v_ci.product_id
        and l.global_stock_id = v_ci.global_stock_id limit 1)
    );

    if v_listing_id is not null then
      update public.shop_product_listings
      set display_quantity_override = greatest(0, display_quantity_override - v_ci.quantity)
      where id = v_listing_id and display_quantity_override is not null;
    elsif v_ci.global_stock_id is not null then
      update public.shop_product_listings
      set display_quantity_override = greatest(0, display_quantity_override - v_ci.quantity)
      where shop_id = v_shop.id and product_id = v_ci.product_id and global_stock_id = v_ci.global_stock_id
        and display_quantity_override is not null;
    end if;

    select soi.id into v_order_item_id from public.shop_order_items soi
    where soi.order_id = v_order_id and soi.product_id = v_ci.product_id
      and soi.listing_id is not distinct from v_ci.listing_id order by soi.id asc limit 1;
    if v_order_item_id is null then
      select soi.id into v_order_item_id from public.shop_order_items soi
      where soi.order_id = v_order_id and soi.product_id = v_ci.product_id order by soi.id asc limit 1;
    end if;
    if v_order_item_id is not null then
      update public.shop_order_items
      set listing_id = coalesce(listing_id, v_listing_id), grade_tag_id = coalesce(grade_tag_id, v_grade_tag_id)
      where id = v_order_item_id;
    end if;

    if v_listing_id is not null then
      v_available_after := public.shop_product_grade_available_units(v_cart.tenant_id, v_ci.product_id, v_grade_tag_id);
      if coalesce((select display_quantity_override from public.shop_product_listings where id = v_listing_id), v_available_after, 0) <= 0 then
        update public.shop_product_listings set is_active = false where id = v_listing_id;
      end if;
    elsif v_ci.global_stock_id is not null then
      select coalesce(sum(gs.quantity), 0) into v_available_after from public.global_stocks gs
      where gs.shipment_item_id = (select shipment_item_id from public.global_stocks where id = v_ci.global_stock_id)
        and gs.availability = 'sellable'::public.stock_availability;
      if coalesce((select display_quantity_override from public.shop_product_listings
        where shop_id = v_shop.id and product_id = v_ci.product_id and global_stock_id = v_ci.global_stock_id),
        v_available_after, 0) <= 0 then
        update public.shop_product_listings set is_active = false
        where shop_id = v_shop.id and product_id = v_ci.product_id and global_stock_id = v_ci.global_stock_id;
      end if;
    end if;
  end loop;

  delete from public.shop_stock_reservations
  where cart_item_id in (select id from public.shop_cart_items where cart_id = v_cart.id);
  update public.shop_carts set status = 'converted', updated_at = now() where id = v_cart.id;

  perform public.recompute_dropship_cod_collect_amount(v_order_id);

  select jsonb_build_object(
    'order_id', v_order_id, 'order_no', v_order_no, 'status', v_order_status,
    'cart_id', v_cart.id, 'shop_id', v_shop.id
  ) into v_result;
  return v_result;
end;
$$;

-- ============================================================================
-- 11. _kernel_post_commission_payout: validate p_cashbook_point_pot_id belongs to point & tenant
-- ============================================================================
CREATE OR REPLACE FUNCTION public._kernel_post_commission_payout(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_paid_on date,
  p_amount numeric,
  p_note text DEFAULT NULL,
  p_reference text DEFAULT NULL,
  p_payout_method text DEFAULT 'bank_transfer',
  p_cashbook_point_id bigint DEFAULT NULL,
  p_cashbook_point_pot_id bigint DEFAULT NULL,
  p_source_id text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
) RETURNS public.pays
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
declare
  v_profile public.profiles;
  v_books_tenant_id bigint;
  v_pot_id bigint := p_cashbook_point_pot_id;
  v_pay public.pays;
  v_existing public.pays;
  v_ledger_source_id text;
  v_method text := coalesce(nullif(btrim(p_payout_method), ''), 'bank_transfer');
  v_paid_on date := coalesce(p_paid_on, current_date);
begin
  if p_tenant_id is null then
    raise exception 'Tenant ID is required';
  end if;
  if p_profile_id is null then
    raise exception 'Billing profile ID is required';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'Payout amount must be greater than 0';
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  if not (
    public.is_superadmin()
    or public.user_can_manage_books_tenant(v_books_tenant_id)
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = p_tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'manager', 'staff', 'admin')
    )
  ) then
    raise exception 'Permission denied for tenant %', p_tenant_id;
  end if;

  v_existing := public._kernel_claim_pay_idempotency(v_books_tenant_id, p_idempotency_key);
  if v_existing.id is not null then
    return v_existing;
  end if;

  select * into v_profile
  from public.profiles
  where id = p_profile_id
    and profile_type = 'customer'::public.profile_party_type;

  if v_profile.id is null or not public.profile_valid_for_issuer(p_profile_id, p_tenant_id) then
    raise exception 'Customer profile #% not found for tenant %', p_profile_id, p_tenant_id;
  end if;

  if p_cashbook_point_id is null then
    raise exception 'Choose a cash point for this pay out';
  end if;

  if not exists (
    select 1
    from public.cashbook_points cp
    join public.cashbook_accounts ca on ca.id = cp.cashbook_account_id
    where cp.id = p_cashbook_point_id
      and cp.is_active = true
      and ca.tenant_id = v_books_tenant_id
      and ca.entity_type = 'tenant'
      and ca.entity_id = v_books_tenant_id
  ) then
    raise exception 'Invalid cash point for this tenant';
  end if;

  if v_pot_id is not null then
    if not exists (
      select 1
      from public.cashbook_point_pots cpp
      where cpp.id = v_pot_id
        and cpp.cashbook_point_id = p_cashbook_point_id
        and cpp.tenant_id = v_books_tenant_id
    ) then
      raise exception 'Invalid currency pot for this cash point';
    end if;
  else
    select cpp.id
    into v_pot_id
    from public.cashbook_point_pots cpp
    where cpp.cashbook_point_id = p_cashbook_point_id
      and cpp.tenant_id = v_books_tenant_id
    order by case when upper(cpp.currency_code) = 'BDT' then 0 else 1 end, cpp.id
    limit 1;
  end if;

  if v_pot_id is null then
    raise exception 'No currency pot at this cash point';
  end if;

  perform public._kernel_lock_cashbook_point_pots(p_cashbook_point_id);

  insert into public.pays (
    tenant_id,
    profile_id,
    source,
    amount,
    unallocated_amount,
    payment_date,
    method,
    reference,
    note,
    settlement_currency_code,
    foreign_amount,
    exchange_rate,
    quote_currency_code,
    cashbook_point_id,
    cashbook_point_pot_id
  ) values (
    v_books_tenant_id,
    p_profile_id,
    'commission',
    round(p_amount, 2),
    0.00,
    v_paid_on,
    v_method,
    coalesce(nullif(btrim(p_reference), ''), nullif(btrim(p_source_id), '')),
    p_note,
    'BDT',
    null,
    1.000000,
    'BDT',
    p_cashbook_point_id,
    v_pot_id
  ) returning * into v_pay;

  v_ledger_source_id := coalesce(nullif(btrim(p_source_id), ''), v_pay.id::text);

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'tenant',
    p_entity_id => v_books_tenant_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_tenant_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'profile_id', p_profile_id,
      'profile_name', v_profile.name,
      'payout_method', v_method,
      'notes', p_note,
      'cashbook_point_pot_id', v_pot_id,
      'pay_id', v_pay.id,
      'commission_source_id', nullif(btrim(p_source_id), '')
    ),
    p_cashbook_point_id => p_cashbook_point_id
  );

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'customer',
    p_entity_id => p_profile_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'payout_method', v_method,
      'notes', p_note,
      'pay_id', v_pay.id
    )
  );

  perform public.apply_dropship_payout_settlement_fifo(
    p_tenant_id,
    p_profile_id,
    round(p_amount, 2)
  );

  return public._kernel_finalize_pay_idempotency(v_pay.id, v_books_tenant_id, p_idempotency_key);
end;
$$;

-- ============================================================================
-- 6. update_shop_order_status_for_staff: enforce valid state transitions
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."update_shop_order_status_for_staff"(
  "p_tenant_id" bigint,
  "p_order_id" bigint,
  "p_status" "text"
) RETURNS "jsonb"
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
declare
  v_order record;
  v_target public.shop_order_status;
  v_valid boolean := false;
begin
  if p_tenant_id is null or p_order_id is null or p_status is null then
    raise exception 'tenant, order, and status required';
  end if;

  if not public.is_tenant_staff(p_tenant_id) then
    raise exception 'access denied';
  end if;

  select * into v_order from public.shop_orders where id = p_order_id for update;
  if not found or (v_order.tenant_id is distinct from p_tenant_id) then
    raise exception 'order not found';
  end if;

  v_target := p_status::public.shop_order_status;

  if v_order.status = v_target then
    return public.get_shop_order_for_staff(p_tenant_id, p_order_id);
  end if;

  case v_order.status::text
    when 'draft' then
      v_valid := v_target::text in ('submitted', 'placed', 'confirmed', 'cancelled');
    when 'submitted' then
      v_valid := v_target::text in ('negotiating', 'priced', 'confirmed', 'processing', 'procuring', 'cancelled');
    when 'placed' then
      v_valid := v_target::text in ('confirmed', 'processing', 'cancelled');
    when 'negotiating' then
      v_valid := v_target::text in ('priced', 'confirmed', 'cancelled');
    when 'priced' then
      v_valid := v_target::text in ('negotiating', 'confirmed', 'procuring', 'cancelled');
    when 'confirmed' then
      v_valid := v_target::text in ('processing', 'procuring', 'ready_for_pickup', 'fulfilled', 'cancelled');
    when 'procuring' then
      v_valid := v_target::text in ('inbound', 'processing', 'ready_for_pickup', 'fulfilled', 'cancelled');
    when 'inbound' then
      v_valid := v_target::text in ('processing', 'ready_for_pickup', 'fulfilled', 'cancelled');
    when 'processing' then
      v_valid := v_target::text in ('ready_for_pickup', 'fulfilled', 'cancelled');
    when 'ready_for_pickup' then
      v_valid := v_target::text in ('shipped', 'fulfilled', 'cancelled');
    when 'shipped' then
      v_valid := v_target::text in ('delivered', 'returned');
    when 'delivered' then
      v_valid := v_target::text in ('payment_received', 'returned', 'completed');
    else
      v_valid := false;
  end case;

  if not v_valid then
    raise exception 'Invalid status transition from % to %', v_order.status, v_target;
  end if;

  update public.shop_orders o
  set
    status = v_target,
    updated_at = now()
  where o.id = p_order_id;

  return public.get_shop_order_for_staff(p_tenant_id, p_order_id);
end;
$$;

-- ============================================================================
-- 7. advance_dropship_order_status: clean up stock picks on cancellation
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."advance_dropship_order_status"(
  "p_order_id" bigint,
  "p_target_status" "public"."shop_order_status",
  "p_remittance_ref" "text" DEFAULT NULL::"text",
  "p_bank_trx_id" "text" DEFAULT NULL::"text"
) RETURNS "jsonb"
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
declare
  v_order public.shop_orders;
  v_invoice public.bills;
  v_current_status public.shop_order_status;
  v_is_valid boolean := false;
begin
  select * into v_order from public.shop_orders where id = p_order_id for update;
  if v_order.id is null then
    return jsonb_build_object('success', false, 'error', 'Order not found');
  end if;

  if v_order.shop_type_snapshot <> 'dropship' then
    return jsonb_build_object('success', false, 'error', 'Order is not a dropship order');
  end if;

  if not public.is_tenant_staff(v_order.tenant_id) then
    return jsonb_build_object('success', false, 'error', 'access denied');
  end if;

  v_current_status := v_order.status;

  if v_current_status = p_target_status then
    return jsonb_build_object('success', true, 'message', 'Status unchanged', 'new_status', p_target_status);
  end if;

  if p_target_status in ('shipped'::public.shop_order_status, 'delivered'::public.shop_order_status) then
    return jsonb_build_object(
      'success', false,
      'error', format(
        'Use ship_dropship_order_and_issue_merchant_bill or mark_dropship_order_delivered instead of advance to %s',
        p_target_status
      )
    );
  end if;

  if v_current_status in ('submitted', 'draft', 'placed', 'confirmed')
     and p_target_status in ('processing', 'cancelled') then
    v_is_valid := true;
  elsif v_current_status in ('processing', 'ready_for_pickup', 'shipped', 'returned') then
    if p_target_status in (
      'processing', 'ready_for_pickup', 'returned', 'payment_received', 'cancelled'
    ) then
      v_is_valid := true;
    end if;
  elsif v_current_status in ('delivered', 'payment_received') then
    if p_target_status in ('returned', 'payment_received') then
      v_is_valid := true;
    end if;
  end if;

  if not v_is_valid then
    return jsonb_build_object(
      'success', false,
      'error', format(
        'Invalid status transition for dropship order from %s to %s',
        v_current_status,
        p_target_status
      )
    );
  end if;

  if p_target_status = 'processing' and v_order.global_invoice_id is not null then
    select * into v_invoice from public.bills where id = v_order.global_invoice_id;
    if v_invoice.payment_status in ('paid', 'partially_paid') then
      return jsonb_build_object(
        'success', false,
        'error', 'Cannot rollback: merchant bill has payments allocated'
      );
    end if;
  end if;

  if p_target_status = 'processing'::public.shop_order_status
     and v_current_status = 'confirmed'::public.shop_order_status
     and v_order.recipient_verified_at is null then
    return jsonb_build_object(
      'success', false,
      'error', 'Recipient must confirm by phone before processing'
    );
  end if;

  update public.shop_orders
  set
    status = p_target_status,
    courier_remittance_ref = coalesce(p_remittance_ref, courier_remittance_ref),
    courier_bank_trx_id = coalesce(p_bank_trx_id, courier_bank_trx_id),
    updated_at = now()
  where id = p_order_id;

  select * into v_order from public.shop_orders where id = p_order_id;

  if p_target_status = 'cancelled' then
    perform public.release_dropship_order_stock(p_order_id, true);
    delete from public.shop_order_item_stock_picks where order_id = p_order_id;
  end if;

  if p_target_status = 'processing' and v_order.global_invoice_id is not null then
    select * into v_invoice from public.bills where id = v_order.global_invoice_id;
    if v_invoice.invoice_status = 'issued'::public.global_invoice_status then
      perform public.unpost_global_invoice(v_order.global_invoice_id);
    end if;

    delete from public.cashbook_entries
    where source_type = 'shop_order'
      and (
        source_id = p_order_id::text
        or source_id = v_order.order_no
        or source_id = v_invoice.invoice_no
      )
      and tenant_id = v_order.tenant_id;

    update public.shop_orders
    set global_invoice_id = null, updated_at = now()
    where id = p_order_id;

    delete from public.global_return_items where invoice_id = v_order.global_invoice_id;
    delete from public.global_invoice_items where invoice_id = v_order.global_invoice_id;
    delete from public.bills where id = v_order.global_invoice_id;
  end if;

  if p_target_status = 'processing'::public.shop_order_status then
    perform public.apply_shop_auto_gift_items(p_order_id);
  end if;

  return jsonb_build_object('success', true, 'new_status', p_target_status);
end;
$$;

-- ============================================================================
-- 8. record_dropship_courier_remittance: authorize BEFORE already_recorded
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."record_dropship_courier_remittance"(
  "p_order_id" bigint,
  "p_net_amount" numeric,
  "p_remittance_ref" "text",
  "p_bank_trx_id" "text" DEFAULT NULL::"text",
  "p_payment_date" "date" DEFAULT NULL::"date",
  "p_method" "text" DEFAULT 'cash'::"text",
  "p_note" "text" DEFAULT NULL::"text",
  "p_courier_charge" numeric DEFAULT 0.00,
  "p_cashbook_point_id" bigint DEFAULT NULL::bigint,
  "p_delivery_charge" numeric DEFAULT NULL::numeric,
  "p_cod_charge" numeric DEFAULT NULL::numeric
) RETURNS "jsonb"
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
declare
  v_order record;
  v_invoice public.bills;
  v_books_tenant_id bigint;
  v_payment_id bigint;
  v_pay public.pays;
  v_ref text;
  v_cod numeric(12,2);
  v_charge numeric(12,2);
  v_net numeric(12,2);
  v_invoice_due numeric(12,2);
  v_invoice_pay numeric(12,2);
  v_remainder numeric(12,2);
  v_already_remitted boolean := false;
  v_notes jsonb;
  v_ap_bill_id bigint;
  v_ap_settled numeric(12,2) := 0;
  v_ap_bal jsonb;
  v_ar_bal jsonb;
  v_ap_family_due numeric(12,2) := 0;
  v_settlement public.dropship_order_settlements;
  v_sync_charge_lines jsonb;
  v_sync_detail jsonb;
  v_sync_items_resell numeric(15,2);
  v_sync_order_discount numeric(15,2);
  v_sync_reseller_purchase numeric(15,2);
  v_sync_company_procurement numeric(15,2);
  v_sync_discount_company_pay numeric(15,2);
  v_sync_totals record;
begin
  select * into v_order from public.shop_orders where id = p_order_id for update;
  if v_order.id is null then
    raise exception 'Order not found';
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(v_order.tenant_id);

  if not (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = v_order.tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'manager', 'admin', 'staff')
    )
  ) then
    raise exception 'Permission denied: Staff or Admin role required';
  end if;

  if v_order.shop_type_snapshot <> 'dropship' then
    raise exception 'Order is not a dropship order';
  end if;

  if v_order.status not in ('delivered', 'payment_received') then
    raise exception 'Courier remittance requires order status delivered or payment_received (current: %)', v_order.status;
  end if;

  if v_order.global_invoice_id is null then
    raise exception 'Accounting invoice is required before recording courier remittance';
  end if;

  select (
    exists (
      select 1
      from public.pays py
      where py.shop_order_id = p_order_id
        and py.source = 'courier_remittance'
    )
    or nullif(trim(coalesce(v_order.courier_remittance_ref, '')), '') is not null
  ) into v_already_remitted;

  if v_already_remitted then
    select py.id into v_payment_id
    from public.pays py
    where py.shop_order_id = p_order_id
      and py.source = 'courier_remittance'
    order by py.id desc
    limit 1;

    return jsonb_build_object(
      'success', true,
      'already_recorded', true,
      'invoice_id', v_order.global_invoice_id,
      'payment_id', v_payment_id,
      'order_id', p_order_id,
      'status', v_order.status
    );
  end if;

  v_ref := nullif(trim(coalesce(p_remittance_ref, '')), '');
  if v_ref is null then
    raise exception 'Remittance reference is required';
  end if;

  v_net := coalesce(p_net_amount, 0.00);

  if p_delivery_charge is not null or p_cod_charge is not null then
    if p_delivery_charge is null or p_cod_charge is null then
      raise exception 'Both delivery and COD fees are required when overriding courier fees';
    end if;
    perform public.patch_dropship_courier_fees_for_remittance(
      p_order_id,
      p_delivery_charge,
      p_cod_charge
    );
    v_charge := round(coalesce(p_delivery_charge, 0) + coalesce(p_cod_charge, 0), 2);
  else
    v_charge := coalesce(p_courier_charge, 0.00);
  end if;

  select coalesce(s.collected_cod_amount, v_order.cod_collect_amount, 0.00)
  into v_cod
  from public.dropship_order_settlements s
  where s.shop_order_id = p_order_id;

  if not found then
    v_cod := coalesce(v_order.cod_collect_amount, 0.00);
  end if;

  if v_net <= 0.00 then
    raise exception 'Net remittance amount must be positive';
  end if;

  if v_charge < 0.00 then
    raise exception 'Courier charge cannot be negative';
  end if;

  if v_cod > 0 and (v_net + v_charge) > (v_cod + 0.01) then
    raise exception 'Remittance net (%) + charge (%) exceeds COD collect (%)', v_net, v_charge, v_cod;
  end if;

  if p_cashbook_point_id is null then
    raise exception 'Cashbook location is required for courier pay in';
  end if;

  select * into v_invoice from public.bills where id = v_order.global_invoice_id for update;
  if v_invoice.id is null then
    raise exception 'Invoice not found';
  end if;

  if v_invoice.invoice_status <> 'issued'::public.global_invoice_status then
    raise exception 'Invoice must be issued before courier remittance';
  end if;

  v_invoice_due := coalesce(v_invoice.due_amount, 0.00);
  v_invoice_pay := least(v_net, v_invoice_due);
  v_remainder := greatest(v_net - v_invoice_pay, 0.00);

  v_notes := jsonb_build_object(
    'source', 'courier_remittance',
    'order_id', p_order_id,
    'order_no', v_order.order_no,
    'remittance_ref', v_ref,
    'bank_trx_id', nullif(trim(coalesce(p_bank_trx_id, '')), ''),
    'courier_charge', v_charge,
    'delivery_charge', coalesce(p_delivery_charge, v_order.delivery_charge_amount, 0.00),
    'cod_charge', coalesce(p_cod_charge, v_order.cod_charge_amount, 0.00),
    'net_amount', v_net,
    'note', nullif(trim(coalesce(p_note, '')), '')
  );

  v_pay := public.post_customer_receipt_with_allocations(
    p_tenant_id => v_books_tenant_id,
    p_profile_id => v_order.profile_id,
    p_received_on => coalesce(p_payment_date, current_date),
    p_note => coalesce(nullif(trim(coalesce(p_note, '')), ''), 'Courier COD remittance ' || v_ref),
    p_reference => v_ref,
    p_source => 'courier_remittance',
    p_instruments => jsonb_build_array(
      jsonb_build_object(
        'method', coalesce(nullif(trim(coalesce(p_method, '')), ''), 'cash'),
        'payment_method_code', upper(coalesce(nullif(trim(coalesce(p_method, '')), ''), 'CASH')),
        'amount', v_net,
        'cashbook_point_id', p_cashbook_point_id,
        'reference', v_ref,
        'note', v_notes::text
      )
    ),
    p_allocations => case
      when v_invoice_pay > 0 then jsonb_build_array(
        jsonb_build_object('global_invoice_id', v_invoice.id, 'amount', v_invoice_pay)
      )
      else '[]'::jsonb
    end,
    p_shop_order_id => p_order_id,
    p_credit_dropship_profit => true
  );

  v_payment_id := v_pay.id;

  v_ap_bill_id := public.resolve_dropship_courier_ap_bill_id(p_order_id, v_order.tenant_id);
  if v_ap_bill_id is not null then
    v_ap_settled := public.settle_dropship_courier_ar_from_remittance(
      v_ap_bill_id,
      p_order_id,
      v_order.order_no,
      v_ref,
      v_payment_id
    );
    select coalesce(kb.due_amount, 0.00) into v_ap_family_due
    from money_kernel.bills kb
    where kb.id = v_ap_bill_id;
  end if;

  update public.shop_orders
  set
    status = 'payment_received'::public.shop_order_status,
    courier_remittance_ref = v_ref,
    courier_bank_trx_id = nullif(trim(coalesce(p_bank_trx_id, '')), ''),
    updated_at = now()
  where id = p_order_id;

  select * into v_settlement
  from public.dropship_order_settlements
  where shop_order_id = p_order_id;

  if v_settlement.id is not null then
    v_sync_charge_lines := public.build_dropship_management_charge_lines(v_order, v_settlement.id);
    v_sync_detail := public.compute_dropship_settlement_detail(
      v_order.id,
      v_settlement.delivered_qty_total,
      v_settlement.returned_qty_total,
      v_settlement.collected_cod_amount,
      v_sync_charge_lines,
      v_order.discount_amount
    );
    v_sync_items_resell := (v_sync_detail->>'delivered_items_resell_amount')::numeric(15,2);
    v_sync_order_discount := (v_sync_detail->>'order_discount_amount')::numeric(15,2);
    v_sync_reseller_purchase := (v_sync_detail->>'reseller_purchase_amount')::numeric(15,2);
    v_sync_company_procurement := (v_sync_detail->>'company_procurement_amount')::numeric(15,2);
    v_sync_discount_company_pay := (v_sync_detail->>'discount_company_pay_amount')::numeric(15,2);

    select * into v_sync_totals
    from public.compute_dropship_settlement_totals(
      v_order.id,
      v_sync_items_resell,
      v_sync_reseller_purchase,
      v_sync_company_procurement,
      coalesce(v_settlement.collected_cod_amount, v_order.cod_collect_amount, 0.00),
      v_sync_charge_lines,
      v_sync_order_discount,
      v_sync_discount_company_pay
    );

    update public.dropship_order_settlements
    set
      reseller_profit_amount = v_sync_totals.reseller_profit_amount,
      company_profit_amount = v_sync_totals.company_profit_amount,
      total_company_retained_amount = v_sync_totals.total_company_retained_amount,
      total_reseller_charges_amount = v_sync_totals.total_reseller_charges_amount,
      total_company_charges_amount = v_sync_totals.total_company_charges_amount,
      courier_remittance_received = v_net,
      courier_charges_deducted = v_charge,
      remittance_recorded_at = coalesce(remittance_recorded_at, now()),
      updated_at = now()
    where id = v_settlement.id;
  end if;

  return jsonb_build_object(
    'success', true,
    'already_recorded', false,
    'order_id', p_order_id,
    'invoice_id', v_invoice.id,
    'payment_id', v_payment_id,
    'net_amount', v_net,
    'courier_charge', v_charge,
    'invoice_paid', v_invoice_pay,
    'overpayment_credit', v_remainder,
    'courier_ap_bill_id', v_ap_bill_id,
    'courier_ap_settled', v_ap_settled,
    'courier_ap_due', v_ap_family_due,
    'ar_due', coalesce((select kb.due_amount from money_kernel.bills kb where kb.id = v_invoice.id), 0.00),
    'status', 'payment_received'
  );
end;
$$;

-- ============================================================================
-- 9. finalize_dropship_return: reject empty p_items / 0 returned quantity
-- ============================================================================
CREATE OR REPLACE FUNCTION public."finalize_dropship_return"(
  p_order_id bigint,
  "p_items" jsonb,
  "p_actual_return_charge" numeric DEFAULT 0.00,
  "p_deduct_from_middle_man" boolean DEFAULT true,
  "p_override_reason" "text" DEFAULT NULL::"text",
  "p_return_ref" "text" DEFAULT NULL::"text"
) RETURNS jsonb
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
declare
  v_order record;
  v_invoice record;
  v_books_tenant_id bigint;
  v_ref text;
  v_item_elem jsonb;
  v_order_item_id bigint;
  v_returned_qty numeric;
  v_total_returned_qty numeric := 0;
  v_condition text;
  v_order_item record;
  v_invoice_item record;
  v_stock record;
  v_target_stock_type_id bigint;
  v_target_stock_id bigint;
  v_net_delivered numeric;
  v_currency text;
  v_profile_id bigint;
  v_is_remitted boolean := false;
  v_existing_ref_order_id bigint;
  v_profit numeric(12,2) := 0;
  v_revenue numeric(12,2) := 0;
  v_billed numeric(12,2) := 0;
  v_remit_net numeric(12,2) := 0;
  v_courier_charge numeric(12,2) := 0;
  v_has_billed boolean := false;
  v_has_profit boolean := false;
  v_grade_tag_id bigint;
  v_to_availability public.stock_availability;
  v_to_availability_raw text;
  v_use_explicit_targets boolean := false;
  v_return_credit_total numeric(12,2) := 0.00;
  v_line_credit numeric(12,2);
  v_cn_lines jsonb := '[]'::jsonb;
  v_remaining_qty numeric := 0;
  v_is_partial_return boolean := false;
  v_return_ratio numeric := 1.0;
begin
  if coalesce(p_actual_return_charge, 0) < 0 then
    raise exception 'Return charge cannot be negative';
  end if;

  select * into v_order from public.shop_orders where id = p_order_id for update;
  if v_order.id is null then
    raise exception 'Shop order #% not found', p_order_id;
  end if;

  if v_order.shop_type_snapshot <> 'dropship' then
    raise exception 'Order #% is not a dropship order', p_order_id;
  end if;

  v_currency := 'BDT';
  v_books_tenant_id := public.resolve_books_tenant_id(v_order.tenant_id);

  if not (
    public.user_can_manage_books_tenant(v_books_tenant_id)
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = v_order.tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'manager', 'staff', 'admin')
    )
  ) then
    raise exception 'Permission denied: Staff or Admin role required';
  end if;

  v_ref := nullif(trim(coalesce(p_return_ref, '')), '');
  if v_ref is not null then
    select id into v_existing_ref_order_id
    from public.shop_orders
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and return_ref = v_ref;

    if v_existing_ref_order_id is not null then
      if v_existing_ref_order_id = p_order_id and v_order.return_sub_state = 'return_finalized' then
        return jsonb_build_object(
          'success', true,
          'idempotent', true,
          'message', 'Return already finalized with reference ' || v_ref,
          'order_id', p_order_id
        );
      else
        raise exception 'Duplicate return reference % already used for another return', v_ref;
      end if;
    end if;
  end if;

  if v_order.return_sub_state = 'return_finalized' then
    return jsonb_build_object(
      'success', true,
      'idempotent', true,
      'message', 'Order return is already finalized',
      'order_id', p_order_id
    );
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'At least one returned item is required';
  end if;

  if v_order.global_invoice_id is not null then
    select * into v_invoice from public.bills where id = v_order.global_invoice_id for update;
  end if;

  v_profile_id := v_order.profile_id;
  if v_profile_id is null and v_order.customer_group_id is not null then
    select id into v_profile_id
    from public.profiles
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and customer_group_id = v_order.customer_group_id
    order by is_default desc, created_at asc
    limit 1;
  end if;

  for v_item_elem in select * from jsonb_array_elements(p_items) loop
    v_order_item_id := (v_item_elem->>'order_item_id')::bigint;
    v_returned_qty := coalesce((v_item_elem->>'returned_qty')::numeric, 0);
    v_condition := coalesce(lower(trim(v_item_elem->>'condition')), 'perfect');
    v_grade_tag_id := nullif((v_item_elem->>'grade_tag_id')::bigint, 0);
    v_to_availability_raw := nullif(lower(trim(v_item_elem->>'to_availability')), '');
    v_use_explicit_targets := v_grade_tag_id is not null or v_to_availability_raw is not null;

    if v_returned_qty <= 0 then
      continue;
    end if;

    v_total_returned_qty := v_total_returned_qty + v_returned_qty;

    select * into v_order_item
    from public.shop_order_items
    where id = v_order_item_id and order_id = p_order_id for update;

    if v_order_item.id is null then
      raise exception 'Order item #% not found on order #%', v_order_item_id, p_order_id;
    end if;

    v_net_delivered := coalesce(v_order_item.confirmed_quantity, v_order_item.quantity) - coalesce(v_order_item.returned_quantity, 0);
    if v_returned_qty > v_net_delivered then
      raise exception 'Returned quantity % exceeds net delivered quantity % for item #%', v_returned_qty, v_net_delivered, v_order_item_id;
    end if;

    if v_use_explicit_targets then
      v_grade_tag_id := coalesce(
        v_grade_tag_id,
        v_order_item.grade_tag_id,
        public.default_stock_grade_tag_id()
      );
      v_to_availability := coalesce(
        v_to_availability_raw::public.stock_availability,
        'held'::public.stock_availability
      );
    else
      v_to_availability := case
        when v_condition = 'damaged' then 'unsellable'::public.stock_availability
        else 'held'::public.stock_availability
      end;
      v_grade_tag_id := public.stock_grade_tag_id_for_slug(
        case v_condition
          when 'open_box' then 'open_box'
          when 'damaged' then 'badly_damaged'
          else 'standard'
        end
      );
    end if;

    select * into v_stock from public.global_stocks where id = v_order_item.global_stock_id;

    if v_stock.id is not null then
      perform public.create_and_post_stock_movement(
        v_books_tenant_id,
        v_stock.id,
        ceil(v_returned_qty)::integer,
        public.default_returns_stock_location_id(v_books_tenant_id),
        v_to_availability,
        v_grade_tag_id,
        'return_inbound'::public.stock_movement_type,
        coalesce(p_override_reason, 'Dropship return'),
        'shop_order',
        p_order_id::text
      );
    end if;

    update public.shop_order_items
    set returned_quantity = coalesce(returned_quantity, 0) + v_returned_qty, updated_at = now()
    where id = v_order_item_id;

    if v_invoice.id is not null then
      select * into v_invoice_item
      from public.global_invoice_items
      where invoice_id = v_invoice.id
        and (global_stock_id = v_order_item.global_stock_id or product_id = v_order_item.product_id)
      limit 1;

      if v_invoice_item.id is not null then
        insert into public.global_return_items (
          tenant_id, invoice_id, invoice_item_id, global_stock_id,
          quantity, return_charge_amount, note
        )
        values (
          v_invoice.tenant_id, v_invoice.id, v_invoice_item.id, v_order_item.global_stock_id,
          v_returned_qty, 0.00, coalesce(p_override_reason, 'Dropship return finalization')
        );

        v_line_credit := round(
          v_returned_qty * coalesce(v_invoice_item.sell_price_amount, 0),
          2
        );
        if v_line_credit > 0 then
          v_return_credit_total := v_return_credit_total + v_line_credit;
          v_cn_lines := v_cn_lines || jsonb_build_array(
            jsonb_build_object(
              'parent_line_id', v_invoice_item.id,
              'name_snapshot', v_invoice_item.name_snapshot,
              'quantity', v_returned_qty,
              'sell_price_amount', v_invoice_item.sell_price_amount,
              'line_total_amount', v_line_credit,
              'books_amount', v_line_credit
            )
          );
        end if;
      end if;
    end if;
  end loop;

  if v_total_returned_qty <= 0 then
    raise exception 'Total returned quantity must be greater than 0';
  end if;

  select coalesce(sum(greatest(coalesce(confirmed_quantity, quantity) - coalesce(returned_quantity, 0), 0)), 0)
  into v_remaining_qty
  from public.shop_order_items
  where order_id = p_order_id;

  v_is_partial_return := (v_remaining_qty > 0);
  if v_is_partial_return and coalesce(v_invoice.total_amount, 0) > 0 and v_return_credit_total > 0 then
    v_return_ratio := least(greatest(v_return_credit_total / v_invoice.total_amount, 0), 1);
  end if;

  if v_invoice.id is not null and v_return_credit_total > 0 then
    perform public._kernel_dropship_return_credit_note(
      v_invoice.id,
      v_return_credit_total,
      p_actual_return_charge,
      coalesce(p_override_reason, 'Dropship return finalization'),
      v_cn_lines
    );
    perform public.recompute_global_invoice_payment_status(v_invoice.id);
    select * into v_invoice from public.bills where id = v_invoice.id;
  end if;

  select exists (
    select 1 from public.cashbook_entries
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and metadata->>'purpose' = 'tenant_remittance_received'
  ) into v_is_remitted;

  select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
  into v_billed
  from public.cashbook_entries
  where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and entity_type = 'customer'
    and entity_id = v_profile_id
    and metadata->>'transaction_type' in ('invoice_billed', 'return_reversal', 'invoice_collection');

  v_billed := greatest(-v_billed, 0);
  v_has_billed := v_billed > 0 or exists (
    select 1 from public.cashbook_entries
    where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and metadata->>'transaction_type' = 'invoice_billed'
  );

  select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
  into v_profit
  from public.cashbook_entries
  where tenant_id = public.resolve_books_tenant_id(v_order.tenant_id)
    and source_type = 'shop_order'
    and source_id = p_order_id::text
    and entity_type in ('customer', 'middleman')
    and entity_id = v_profile_id
    and metadata->>'section' = 'payout_earned';

  v_profit := greatest(v_profit, 0);
  v_has_profit := v_profit > 0;

  if v_is_partial_return then
    v_billed := round(v_billed * v_return_ratio, 2);
    v_profit := round(v_profit * v_return_ratio, 2);
  end if;

  if v_profile_id is not null and v_has_billed and v_billed > 0 then
    perform public.record_ledger_transaction(
      v_books_tenant_id,
      v_order.tenant_id,
      'customer',
      v_profile_id,
      'credit',
      v_billed,
      v_currency,
      1.000000,
      'shop_order',
      p_order_id::text,
      jsonb_build_object(
        'transaction_type', 'return_reversal',
        'label', 'Order Return Reversal (Sales Reversed)',
        'order_no', v_order.order_no,
        'order_id', p_order_id,
        'profile_id', v_profile_id,
        'partial', v_is_partial_return
      )
    );
  end if;

  if v_profile_id is not null and v_has_profit and v_profit > 0 then
    perform public.record_ledger_transaction(
      v_books_tenant_id,
      v_order.tenant_id,
      'customer',
      v_profile_id,
      'debit',
      v_profit,
      v_currency,
      1.000000,
      'shop_order',
      p_order_id::text,
      jsonb_build_object(
        'section', 'payout_earned',
        'transaction_type', 'profit_clawback',
        'label', 'Profit Reversal (Order Returned)',
        'order_no', v_order.order_no,
        'order_id', p_order_id,
        'profile_id', v_profile_id,
        'partial', v_is_partial_return
      )
    );
  end if;

  if not v_is_partial_return and v_is_remitted then
    select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
    into v_remit_net
    from public.cashbook_entries
    where tenant_id = v_books_tenant_id
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and entity_type = 'tenant'
      and metadata->>'purpose' = 'tenant_remittance_received';

    select coalesce(sum(case when type = 'credit' then base_amount else -base_amount end), 0)
    into v_courier_charge
    from public.cashbook_entries
    where tenant_id = v_books_tenant_id
      and source_type = 'shop_order'
      and source_id = p_order_id::text
      and entity_type = 'courier'
      and metadata->>'purpose' = 'courier_fee_deducted';

    v_revenue := coalesce(v_remit_net, 0) + coalesce(v_courier_charge, 0);

    if v_revenue > 0 then
      perform public.record_ledger_transaction(
        v_books_tenant_id,
        v_order.tenant_id,
        'tenant',
        v_books_tenant_id,
        'debit',
        v_revenue,
        v_currency,
        1.000000,
        'shop_order',
        p_order_id::text,
        jsonb_build_object(
          'transaction_type', 'return_reversal',
          'label', 'Tenant Revenue Reversal (Order Returned)',
          'order_no', v_order.order_no,
          'order_id', p_order_id
        )
      );
    end if;
  end if;

  if v_profile_id is not null and coalesce(p_actual_return_charge, 0) > 0 and p_deduct_from_middle_man then
    perform public.record_ledger_transaction(
      v_books_tenant_id,
      v_order.tenant_id,
      'customer',
      v_profile_id,
      'debit',
      p_actual_return_charge,
      v_currency,
      1.000000,
      'shop_order',
      p_order_id::text,
      jsonb_build_object(
        'section', 'payout_earned',
        'transaction_type', 'return_charge_deduction',
        'label', 'Return Shipping Fee Deduction',
        'order_no', v_order.order_no,
        'order_id', p_order_id,
        'profile_id', v_profile_id
      )
    );
  end if;

  update public.shop_orders
  set
    status = case when v_is_partial_return then status else 'returned'::public.shop_order_status end,
    return_sub_state = case when v_is_partial_return then return_sub_state else 'return_finalized' end,
    returned_at = case when v_is_partial_return then returned_at else coalesce(returned_at, now()) end,
    return_charge_amount = coalesce(return_charge_amount, 0) + coalesce(p_actual_return_charge, 0),
    deduct_return_charge_from_middle_man = p_deduct_from_middle_man,
    return_override_reason = coalesce(nullif(trim(coalesce(p_override_reason, '')), ''), return_override_reason),
    return_ref = coalesce(v_ref, return_ref),
    updated_at = now()
  where id = p_order_id;

  return jsonb_build_object(
    'success', true,
    'order_id', p_order_id,
    'partial_return', v_is_partial_return,
    'remaining_qty', v_remaining_qty,
    'return_credit_total', v_return_credit_total,
    'return_sub_state', case when v_is_partial_return then v_order.return_sub_state else 'return_finalized' end
  );
end;
$$;

-- ============================================================================
-- 10. submit_shop_order_from_cart: lock cart, reject negative charges/discount
-- ============================================================================
CREATE OR REPLACE FUNCTION "public"."submit_shop_order_from_cart"(
  "p_cart_id" bigint,
  "p_recipient_name" "text",
  "p_recipient_phone" "text",
  "p_shipping_address" "text",
  "p_recipient_phone_secondary" "text" DEFAULT NULL::"text",
  "p_shipping_district" "text" DEFAULT NULL::"text",
  "p_shipping_thana" "text" DEFAULT NULL::"text",
  "p_profile_id" bigint DEFAULT NULL::bigint,
  "p_is_prepaid" boolean DEFAULT false,
  "p_delivery_instructions" "text" DEFAULT NULL::"text",
  "p_cod_charge_amount" numeric DEFAULT 0,
  "p_delivery_charge_amount" numeric DEFAULT 0,
  "p_print_charge_amount" numeric DEFAULT 0,
  "p_packing_charge_amount" numeric DEFAULT 0,
  "p_discount_amount" numeric DEFAULT 0
) RETURNS "jsonb"
LANGUAGE "plpgsql" SECURITY DEFINER
SET "search_path" TO 'public'
AS $$
declare
  v_cart public.shop_carts%rowtype;
  v_shop public.shops%rowtype;
  v_order_id bigint;
  v_order_no text;
  v_order_status public.shop_order_status;
  v_can_place_order boolean;
  v_can_negotiate boolean;
  v_item_count integer;
  v_result jsonb;
  v_profile_id bigint;
  v_profile jsonb;
  v_recipient_profile_id bigint;
  v_phone text;
  v_ci record;
  v_rem_alloc_qty integer;
  v_rem_override_qty integer;
  v_order_tenant_id bigint;
begin
  if coalesce(p_cod_charge_amount, 0) < 0
     or coalesce(p_delivery_charge_amount, 0) < 0
     or coalesce(p_print_charge_amount, 0) < 0
     or coalesce(p_packing_charge_amount, 0) < 0
     or coalesce(p_discount_amount, 0) < 0 then
    raise exception 'charges and discount cannot be negative';
  end if;

  select * into v_cart from public.shop_carts where id = p_cart_id and status = 'active' for update;
  if v_cart.id is null then
    raise exception 'active cart not found';
  end if;

  if not public.is_cart_owner(v_cart.customer_group_id, v_cart.tenant_id) then
    raise exception 'access denied';
  end if;

  select * into v_shop from public.shops where id = v_cart.shop_id;
  if v_shop.id is null or not v_shop.is_active then
    raise exception 'shop not found or inactive';
  end if;
  v_order_tenant_id := public.resolve_books_tenant_id(v_cart.tenant_id);

  select can_place_order, can_negotiate
  into v_can_place_order, v_can_negotiate
  from public.get_shop_permissions_for_customer(v_shop.id);

  if coalesce(v_can_place_order, false) is not true then
    raise exception 'checkout not allowed for this customer group';
  end if;

  select count(*) into v_item_count from public.shop_cart_items where cart_id = p_cart_id;
  if v_item_count = 0 then
    raise exception 'cart is empty';
  end if;

  if v_shop.shop_type = 'dropship' then
    if exists (
      select 1 from public.shop_cart_items ci
      where ci.cart_id = p_cart_id
        and coalesce(ci.unit_minimum_sell_price_amount, 0) > 0
        and (
          ci.customer_sell_price_currency_id is not distinct from ci.unit_minimum_sell_price_currency_id
          or ci.customer_sell_price_currency_id is null
          or ci.unit_minimum_sell_price_currency_id is null
        )
        and coalesce(ci.customer_sell_price_amount, ci.unit_sell_price_amount, 0) < ci.unit_minimum_sell_price_amount
    ) then
      raise exception 'price floor violation: some items are priced below the minimum sell price';
    end if;
  end if;

  v_profile_id := p_profile_id;
  if v_profile_id is null then
    v_profile_id := public.resolve_customer_profile_for_group(v_cart.tenant_id, v_cart.customer_group_id);
  end if;

  if v_shop.shop_type = 'vendor_catalog' then
    if v_shop.order_mode <> 'procurement_intent' then
      raise exception 'invalid order mode for vendor catalog shop';
    end if;
    v_order_status := 'submitted';
  else
    if v_shop.order_mode = 'checkout_fixed' then
      v_order_status := 'confirmed';
    else
      v_order_status := 'submitted';
    end if;
  end if;

  select public.generate_shop_order_number(v_order_tenant_id, v_cart.shop_id) into v_order_no;

  v_phone := nullif(trim(coalesce(p_recipient_phone, '')), '');
  if v_phone is not null then
    v_profile := public.upsert_recipient_profile_and_address(
      p_tenant_id => v_cart.tenant_id,
      p_name => p_recipient_name,
      p_phone => v_phone,
      p_phone_secondary => p_recipient_phone_secondary,
      p_address => p_shipping_address,
      p_district => p_shipping_district,
      p_thana => p_shipping_thana
    );
    v_recipient_profile_id := (v_profile->>'id')::bigint;
  end if;

  insert into public.shop_orders (
    tenant_id, shop_id, customer_group_id, cart_id,
    order_no, name,
    shop_type_snapshot, order_mode_snapshot, is_negotiable_snapshot,
    status, negotiate_round,
    recipient_name, recipient_phone, recipient_phone_secondary,
    shipping_address, shipping_district, shipping_thana,
    recipient_profile_id, profile_id,
    created_by_email,
    cod_charge_amount, delivery_charge_amount, print_charge_amount, packing_charge_amount, discount_amount,
    is_prepaid_snapshot, delivery_instructions, deduct_charges_from_margin,
    deduct_cod_from_margin, deduct_delivery_from_margin, deduct_print_from_margin, deduct_packing_from_margin
  )
  values (
    v_order_tenant_id, v_cart.shop_id, v_cart.customer_group_id, v_cart.id,
    v_order_no, 'Order for ' || coalesce(nullif(trim(coalesce(p_recipient_name, '')), ''), 'customer'),
    v_shop.shop_type, v_shop.order_mode,
    coalesce(v_shop.is_negotiable, false) and coalesce(v_can_negotiate, false),
    v_order_status, case when v_order_status = 'negotiating' then 1 else 0 end,
    nullif(trim(coalesce(p_recipient_name, '')), ''), v_phone, nullif(trim(coalesce(p_recipient_phone_secondary, '')), ''),
    nullif(trim(coalesce(p_shipping_address, '')), ''), nullif(trim(coalesce(p_shipping_district, '')), ''), nullif(trim(coalesce(p_shipping_thana, '')), ''),
    v_recipient_profile_id, v_profile_id,
    public.current_user_email(),
    p_cod_charge_amount, p_delivery_charge_amount, p_print_charge_amount, p_packing_charge_amount, p_discount_amount,
    p_is_prepaid, p_delivery_instructions, v_shop.deduct_charges_from_margin,
    false, false, v_shop.deduct_print_from_margin, v_shop.deduct_packing_from_margin
  )
  returning id into v_order_id;

  insert into public.shop_order_items (
    order_id, product_id, global_stock_id, global_stock_allocation_id,
    name, image_url, quantity,
    unit_list_price_amount, unit_list_price_currency_id,
    unit_sell_price_amount, unit_sell_price_currency_id,
    unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    customer_offer_amount, customer_offer_currency_id,
    final_price_amount, final_price_currency_id,
    cost_price_amount, cost_price_currency_id
  )
  select
    v_order_id, ci.product_id, ci.global_stock_id, ci.global_stock_allocation_id,
    ci.name, ci.image_url, ci.quantity,
    ci.unit_list_price_amount, ci.unit_list_price_currency_id,
    ci.unit_sell_price_amount, ci.unit_sell_price_currency_id,
    ci.unit_minimum_sell_price_amount, ci.unit_minimum_sell_price_currency_id,
    ci.customer_sell_price_amount, ci.customer_sell_price_currency_id,
    case when v_shop.shop_type = 'dropship' then ci.customer_sell_price_amount else null end,
    case when v_shop.shop_type = 'dropship' then ci.customer_sell_price_currency_id else null end,
    case
      when v_order_status = 'confirmed' then coalesce(ci.customer_sell_price_amount, ci.unit_sell_price_amount, ci.unit_list_price_amount)
      else null
    end,
    case
      when v_order_status = 'confirmed' then coalesce(ci.customer_sell_price_currency_id, ci.unit_sell_price_currency_id, ci.unit_list_price_currency_id)
      else null
    end,
    case when v_shop.shop_type = 'dropship' then public.resolve_shop_order_item_landed_cost(ci.global_stock_id, null, ci.unit_list_price_amount) else null end,
    case when v_shop.shop_type = 'dropship' then v_shop.buy_currency_id else null end
  from public.shop_cart_items ci
  where ci.cart_id = p_cart_id;

  if v_shop.shop_type = 'dropship' then
    for v_ci in select * from public.shop_cart_items where cart_id = p_cart_id loop
      if v_ci.product_id is not null and v_ci.global_stock_allocation_id is not null then
        update public.shop_product_listings
        set display_quantity_override = greatest(0, display_quantity_override - v_ci.quantity)
        where shop_id = v_shop.id
          and product_id = v_ci.product_id
          and global_stock_allocation_id = v_ci.global_stock_allocation_id
          and display_quantity_override is not null;
      end if;

      if v_ci.global_stock_allocation_id is not null then
        update public.global_stock_allocations
        set quantity = greatest(0, quantity - v_ci.quantity)
        where id = v_ci.global_stock_allocation_id;
      end if;

      if v_ci.global_stock_id is not null then
        update public.global_stocks
        set quantity = greatest(0, quantity - v_ci.quantity)
        where id = v_ci.global_stock_id;
      end if;

      if v_ci.product_id is not null and v_ci.global_stock_allocation_id is not null then
        select gsa.quantity into v_rem_alloc_qty
        from public.global_stock_allocations gsa
        where gsa.id = v_ci.global_stock_allocation_id;

        select display_quantity_override into v_rem_override_qty
        from public.shop_product_listings
        where shop_id = v_shop.id
          and product_id = v_ci.product_id
          and global_stock_allocation_id = v_ci.global_stock_allocation_id;

        if coalesce(v_rem_override_qty, v_rem_alloc_qty, 0) <= 0 then
          update public.shop_product_listings
          set is_active = false
          where shop_id = v_shop.id
            and product_id = v_ci.product_id
            and global_stock_allocation_id = v_ci.global_stock_allocation_id;
        end if;
      end if;
    end loop;
  end if;

  delete from public.shop_stock_reservations
  where cart_item_id in (select id from public.shop_cart_items where cart_id = p_cart_id);

  update public.shop_carts
  set status = 'converted', updated_at = now()
  where id = p_cart_id;

  if v_shop.shop_type = 'vendor_catalog' then
    perform public.notify_catalog_shop_order(
      p_order_id := v_order_id,
      p_notify_staff := true,
      p_notify_customer := false,
      p_event_type := 'catalog.order.created',
      p_title := format('New order %s', v_order_no),
      p_body := format('%s items to price', v_item_count)
    );
  end if;

  select jsonb_build_object(
    'order_id', v_order_id,
    'order_no', v_order_no,
    'status', v_order_status,
    'cart_id', p_cart_id,
    'shop_id', v_shop.id
  ) into v_result;

  return v_result;
end;
$$;

-- ============================================================================
-- 11. _kernel_post_commission_payout: validate p_cashbook_point_pot_id belongs to point & tenant
-- ============================================================================
CREATE OR REPLACE FUNCTION public._kernel_post_commission_payout(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_paid_on date,
  p_amount numeric,
  p_note text DEFAULT NULL,
  p_reference text DEFAULT NULL,
  p_payout_method text DEFAULT 'bank_transfer',
  p_cashbook_point_id bigint DEFAULT NULL,
  p_cashbook_point_pot_id bigint DEFAULT NULL,
  p_source_id text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
) RETURNS public.pays
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
declare
  v_profile public.profiles;
  v_books_tenant_id bigint;
  v_pot_id bigint := p_cashbook_point_pot_id;
  v_pay public.pays;
  v_existing public.pays;
  v_ledger_source_id text;
  v_method text := coalesce(nullif(btrim(p_payout_method), ''), 'bank_transfer');
  v_paid_on date := coalesce(p_paid_on, current_date);
begin
  if p_tenant_id is null then
    raise exception 'Tenant ID is required';
  end if;
  if p_profile_id is null then
    raise exception 'Billing profile ID is required';
  end if;
  if coalesce(p_amount, 0) <= 0 then
    raise exception 'Payout amount must be greater than 0';
  end if;

  v_books_tenant_id := public.resolve_books_tenant_id(p_tenant_id);

  if not (
    public.is_superadmin()
    or public.user_can_manage_books_tenant(v_books_tenant_id)
    or exists (
      select 1 from public.memberships m
      where m.tenant_id = p_tenant_id
        and lower(trim(m.email)) = public.current_user_email()
        and m.is_active = true
        and m.role in ('owner', 'manager', 'staff', 'admin')
    )
  ) then
    raise exception 'Permission denied for tenant %', p_tenant_id;
  end if;

  v_existing := public._kernel_claim_pay_idempotency(v_books_tenant_id, p_idempotency_key);
  if v_existing.id is not null then
    return v_existing;
  end if;

  select * into v_profile
  from public.profiles
  where id = p_profile_id
    and profile_type = 'customer'::public.profile_party_type;

  if v_profile.id is null or not public.profile_valid_for_issuer(p_profile_id, p_tenant_id) then
    raise exception 'Customer profile #% not found for tenant %', p_profile_id, p_tenant_id;
  end if;

  if p_cashbook_point_id is null then
    raise exception 'Choose a cash point for this pay out';
  end if;

  if not exists (
    select 1
    from public.cashbook_points cp
    join public.cashbook_accounts ca on ca.id = cp.cashbook_account_id
    where cp.id = p_cashbook_point_id
      and cp.is_active = true
      and ca.tenant_id = v_books_tenant_id
      and ca.entity_type = 'tenant'
      and ca.entity_id = v_books_tenant_id
  ) then
    raise exception 'Invalid cash point for this tenant';
  end if;

  if v_pot_id is not null then
    if not exists (
      select 1
      from public.cashbook_point_pots cpp
      where cpp.id = v_pot_id
        and cpp.cashbook_point_id = p_cashbook_point_id
        and cpp.tenant_id = v_books_tenant_id
    ) then
      raise exception 'Invalid currency pot for this cash point';
    end if;
  else
    select cpp.id
    into v_pot_id
    from public.cashbook_point_pots cpp
    where cpp.cashbook_point_id = p_cashbook_point_id
      and cpp.tenant_id = v_books_tenant_id
    order by case when upper(cpp.currency_code) = 'BDT' then 0 else 1 end, cpp.id
    limit 1;
  end if;

  if v_pot_id is null then
    raise exception 'No currency pot at this cash point';
  end if;

  perform public._kernel_lock_cashbook_point_pots(p_cashbook_point_id);

  insert into public.pays (
    tenant_id,
    profile_id,
    source,
    amount,
    unallocated_amount,
    payment_date,
    method,
    reference,
    note,
    settlement_currency_code,
    foreign_amount,
    exchange_rate,
    quote_currency_code,
    cashbook_point_id,
    cashbook_point_pot_id
  ) values (
    v_books_tenant_id,
    p_profile_id,
    'commission',
    round(p_amount, 2),
    0.00,
    v_paid_on,
    v_method,
    coalesce(nullif(btrim(p_reference), ''), nullif(btrim(p_source_id), '')),
    p_note,
    'BDT',
    null,
    1.000000,
    'BDT',
    p_cashbook_point_id,
    v_pot_id
  ) returning * into v_pay;

  v_ledger_source_id := coalesce(nullif(btrim(p_source_id), ''), v_pay.id::text);

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'tenant',
    p_entity_id => v_books_tenant_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_tenant_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'profile_id', p_profile_id,
      'profile_name', v_profile.name,
      'payout_method', v_method,
      'notes', p_note,
      'cashbook_point_pot_id', v_pot_id,
      'pay_id', v_pay.id,
      'commission_source_id', nullif(btrim(p_source_id), '')
    ),
    p_cashbook_point_id => p_cashbook_point_id
  );

  perform public.record_ledger_transaction(
    p_tenant_id => v_books_tenant_id,
    p_operating_tenant_id => p_tenant_id,
    p_entity_type => 'customer',
    p_entity_id => p_profile_id,
    p_type => 'debit',
    p_amount => round(p_amount, 2),
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'payout',
    p_source_id => v_ledger_source_id,
    p_metadata => jsonb_build_object(
      'section', 'payout_earned',
      'purpose', 'middleman_payout_debit',
      'transaction_type', 'profit_paid_out',
      'label', 'Profit Paid Out',
      'payout_method', v_method,
      'notes', p_note,
      'pay_id', v_pay.id
    )
  );

  perform public.apply_dropship_payout_settlement_fifo(
    p_tenant_id,
    p_profile_id,
    round(p_amount, 2)
  );

  return public._kernel_finalize_pay_idempotency(v_pay.id, v_books_tenant_id, p_idempotency_key);
end;
$$;
