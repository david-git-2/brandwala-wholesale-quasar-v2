-- Cart & Checkout pgTAP invariants (TC-STK-01..06, TC-QTY-04, TC-PRC-01/07, TC-IDM-03/04, TC-CNV-01/02/05)

BEGIN;

SELECT plan(17);

CREATE TEMP TABLE _cart_test_ctx (
  tenant_id bigint,
  bdt_id bigint,
  usd_id bigint,
  cg_id bigint,
  product_id bigint,
  grade_tag_id bigint,
  dropship_shop_id bigint,
  catalog_shop_id bigint,
  fixed_shop_id bigint,
  fixed_submitted_shop_id bigint,
  listing_id bigint,
  ungraded_listing_id bigint,
  gs_id bigint,
  gsa_id bigint
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_bdt bigint;
  v_usd bigint;
  v_cg_id bigint;
  v_product_id bigint;
  v_grade_tag_id bigint;
  v_dropship_shop bigint;
  v_catalog_shop bigint;
  v_fixed_shop bigint;
  v_fixed_sub_shop bigint;
  v_listing_id bigint;
  v_ungraded_listing_id bigint;
  v_gs_id bigint;
  v_gsa_id bigint;
  v_shipment_id bigint;
  v_si_id bigint;
  v_email text := 'pgtap+money@kernel.test';
  v_suffix text := substr(md5(random()::text), 1, 8);
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  v_usd := public._test_ensure_global_currency('USD', 'US Dollar', '$');
  v_grade_tag_id := public.default_stock_grade_tag_id();

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant, 'pgTAP CG ' || v_suffix, true)
  RETURNING id INTO v_cg_id;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_id, 'pgTAP Member', v_email, 'staff', true);

  INSERT INTO public.products (tenant_id, name, product_code)
  VALUES (v_tenant, 'pgTAP Product ' || v_suffix, 'PGTAP-' || v_suffix)
  RETURNING id INTO v_product_id;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Dropship', 'pgtap-ds-' || v_suffix,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_dropship_shop;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, vendor_code, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Catalog', 'pgtap-cat-' || v_suffix,
    'vendor_catalog'::public.shop_type_enum, 'PC', 'procurement_intent'::public.shop_order_mode_enum, true,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_catalog_shop;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Fixed', 'pgtap-fix-' || v_suffix,
    'fixed_price'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_fixed_shop;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Fixed Sub', 'pgtap-fixs-' || v_suffix,
    'fixed_price'::public.shop_type_enum, 'procurement_intent'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_fixed_sub_shop;

  INSERT INTO public.shop_customer_group_access (
    shop_id, customer_group_id, status, can_browse, can_add_to_cart, can_place_order, can_negotiate
  ) VALUES
    (v_dropship_shop, v_cg_id, true, true, true, true, false),
    (v_catalog_shop, v_cg_id, true, true, true, true, true),
    (v_fixed_shop, v_cg_id, true, true, true, true, false),
    (v_fixed_sub_shop, v_cg_id, true, true, true, true, false);

  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant, 'pgTAP Ship ' || v_suffix, 'received')
  RETURNING id INTO v_shipment_id;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, ordered_quantity, name)
  VALUES (v_shipment_id, v_product_id, 20, 'pgTAP Ship Item ' || v_suffix)
  RETURNING id INTO v_si_id;

  INSERT INTO public.global_stocks (
    tenant_id, shipment_item_id, product_id, stock_type_id, grade_tag_id, quantity, availability
  ) VALUES (
    v_tenant, v_si_id, v_product_id, NULL, v_grade_tag_id, 20, 'sellable'::public.stock_availability
  ) RETURNING id INTO v_gs_id;

  v_gsa_id := NULL;

  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, product_id, grade_tag_id, global_stock_id,
    sell_price_amount, sell_price_currency_id, display_quantity_override, is_active
  ) VALUES (
    v_tenant, v_dropship_shop, v_product_id, v_grade_tag_id, v_gs_id,
    600, v_bdt, 3, true
  ) RETURNING id INTO v_listing_id;

  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, product_id, grade_tag_id,
    sell_price_amount, sell_price_currency_id, display_quantity_override, is_active
  ) VALUES (
    v_tenant, v_dropship_shop, v_product_id, NULL,
    600, v_bdt, 4, true
  ) RETURNING id INTO v_ungraded_listing_id;

  INSERT INTO _cart_test_ctx VALUES (
    v_tenant, v_bdt, v_usd, v_cg_id, v_product_id, v_grade_tag_id,
    v_dropship_shop, v_catalog_shop, v_fixed_shop, v_fixed_sub_shop,
    v_listing_id, v_ungraded_listing_id, v_gs_id, v_gsa_id
  );
END $$;

-- 1. TC-IDM-04a
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'submit_dropship_order_from_cart'
      AND lower(p.prosrc) LIKE '%for update%'
  ),
  'TC-IDM-04a: submit_dropship_order_from_cart locks shop_carts row with FOR UPDATE'
);

-- 2. TC-IDM-04b
SELECT ok(
  EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname = 'submit_shop_order_from_cart'
      AND lower(p.prosrc) LIKE '%for update%'
  ),
  'TC-IDM-04b: submit_shop_order_from_cart locks shop_carts row with FOR UPDATE'
);

-- 3. TC-STK-02: display_quantity_override (3) takes precedence over warehouse units (20)
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_cart_id bigint;
    v_ci_id bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;
    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.dropship_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
    INSERT INTO public.shop_cart_items (cart_id, product_id, listing_id, grade_tag_id, name, quantity)
    VALUES (v_cart_id, c.product_id, c.listing_id, c.grade_tag_id, 'Test Item', 1) RETURNING id INTO v_ci_id;
    PERFORM public.update_shop_cart_item_qty(v_ci_id, 4);
  END $b$;
  $t$,
  NULL,
  'insufficient stock: requested 4, available 3',
  'TC-STK-02: display_quantity_override overrides warehouse stock in update_shop_cart_item_qty'
);

-- 4. TC-STK-05: fixed_price / dropship enforces stock check even when grade_tag_id IS NULL
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_cart_id bigint;
    v_ci_id bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;
    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.dropship_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
    INSERT INTO public.shop_cart_items (cart_id, product_id, listing_id, grade_tag_id, name, quantity)
    VALUES (v_cart_id, c.product_id, c.ungraded_listing_id, NULL, 'Test Item', 1) RETURNING id INTO v_ci_id;
    PERFORM public.update_shop_cart_item_qty(v_ci_id, 5);
  END $b$;
  $t$,
  NULL,
  'insufficient stock: requested 5, available 4',
  'TC-STK-05: stock check enforced when grade_tag_id is NULL'
);

-- 5. TC-STK-04: vendor_catalog bypasses stock-grade check
SELECT lives_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_cart_id bigint;
    v_ci_id bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;
    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.catalog_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
    INSERT INTO public.shop_cart_items (cart_id, product_id, name, quantity)
    VALUES (v_cart_id, c.product_id, 'Test Item', 6) RETURNING id INTO v_ci_id;
    PERFORM public.update_shop_cart_item_qty(v_ci_id, 50);
    DELETE FROM public.shop_carts WHERE id = v_cart_id;
  END $b$;
  $t$,
  'TC-STK-04: vendor_catalog bypasses stock-grade check'
);

-- 6. TC-QTY-04: update_shop_cart_item_qty with p_quantity <= 0 removes item
DO $$
DECLARE
  c _cart_test_ctx%ROWTYPE;
  v_cart_id bigint;
  v_ci_id bigint;
  v_rem int;
BEGIN
  SELECT * INTO c FROM _cart_test_ctx;
  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (c.tenant_id, c.catalog_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
  INSERT INTO public.shop_cart_items (cart_id, product_id, name, quantity)
  VALUES (v_cart_id, c.product_id, 'Test Item', 6) RETURNING id INTO v_ci_id;
  PERFORM public.update_shop_cart_item_qty(v_ci_id, 0);
  SELECT count(*)::int INTO v_rem FROM public.shop_cart_items WHERE id = v_ci_id;
  IF v_rem <> 0 THEN
    RAISE EXCEPTION 'Expected cart item % to be removed, found %', v_ci_id, v_rem;
  END IF;
  DELETE FROM public.shop_carts WHERE id = v_cart_id;
END $$;
SELECT pass('TC-QTY-04: p_quantity <= 0 removes cart item');

-- 7. TC-PRC-07: submit_shop_order_from_cart enforces price floor even when currency IDs differ
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_cart_id bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;
    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.dropship_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
    INSERT INTO public.shop_cart_items (
      cart_id, product_id, listing_id, grade_tag_id, name, quantity,
      customer_sell_price_amount, customer_sell_price_currency_id,
      unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id
    ) VALUES (
      v_cart_id, c.product_id, c.listing_id, c.grade_tag_id, 'Test Item', 1,
      100, c.usd_id, 500, c.bdt_id
    );
    PERFORM public.submit_shop_order_from_cart(v_cart_id, 'Test', '01712345678', 'Dhaka');
  END $b$;
  $t$,
  NULL,
  'price floor violation: some items are priced below the minimum sell price',
  'TC-PRC-07: submit_shop_order_from_cart rejects price floor violation across differing currency IDs'
);

-- 8. TC-STK-06 & TC-IDM-03: submit_shop_order_from_cart deducts global_stocks, converts cart, and rejects replay
DO $$
DECLARE
  c _cart_test_ctx%ROWTYPE;
  v_cart_id bigint;
  v_res jsonb;
  v_gs_after int;
  v_cart_status text;
BEGIN
  SELECT * INTO c FROM _cart_test_ctx;
  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (c.tenant_id, c.dropship_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;

  INSERT INTO public.shop_cart_items (
    cart_id, product_id, listing_id, grade_tag_id, global_stock_id, global_stock_allocation_id,
    name, quantity, unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id
  ) VALUES (
    v_cart_id, c.product_id, c.listing_id, c.grade_tag_id, c.gs_id, NULL,
    'Dropship Item', 3, 600, c.bdt_id, 600, c.bdt_id, 500, c.bdt_id
  );

  v_res := public.submit_shop_order_from_cart(v_cart_id, 'Rahim', '01712345678', 'House 12, Dhaka');

  SELECT quantity INTO v_gs_after FROM public.global_stocks WHERE id = c.gs_id;
  SELECT status::text INTO v_cart_status FROM public.shop_carts WHERE id = v_cart_id;

  IF v_gs_after <> 17 OR v_cart_status <> 'converted' THEN
    RAISE EXCEPTION 'Stock deduction/conversion mismatch: gs=%, status=%',
      v_gs_after, v_cart_status;
  END IF;

  BEGIN
    PERFORM public.submit_shop_order_from_cart(v_cart_id, 'Rahim', '01712345678', 'House 12, Dhaka');
    RAISE EXCEPTION 'Expected replay to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'active cart not found' THEN
      RAISE EXCEPTION 'Unexpected replay error: %', SQLERRM;
    END IF;
  END;
END $$;
SELECT pass('TC-STK-06, TC-IDM-03: global_stocks deducted, cart converted, replay rejected');

-- 8b. TC-STK-03: submit_dropship_order_from_cart deducts display_quantity_override and deactivates listing
DO $$
DECLARE
  c _cart_test_ctx%ROWTYPE;
  v_cart_id bigint;
  v_res jsonb;
  v_override_after int;
  v_is_active boolean;
  v_cart_status text;
BEGIN
  SELECT * INTO c FROM _cart_test_ctx;
  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (c.tenant_id, c.dropship_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;

  INSERT INTO public.shop_cart_items (
    cart_id, product_id, listing_id, grade_tag_id, global_stock_id,
    name, quantity, unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id
  ) VALUES (
    v_cart_id, c.product_id, c.listing_id, c.grade_tag_id, c.gs_id,
    'Dropship Item', 3, 600, c.bdt_id, 600, c.bdt_id, 500, c.bdt_id
  );

  v_res := public.submit_dropship_order_from_cart(c.dropship_shop_id, 'Rahim', '01712345678', 'House 12, Dhaka');

  SELECT display_quantity_override, is_active INTO v_override_after, v_is_active
  FROM public.shop_product_listings WHERE id = c.listing_id;
  SELECT status::text INTO v_cart_status FROM public.shop_carts WHERE id = v_cart_id;

  IF v_override_after <> 0 OR v_is_active IS NOT FALSE OR v_cart_status <> 'converted' THEN
    RAISE EXCEPTION 'Dropship listing deduction mismatch: override=%, active=%, status=%',
      v_override_after, v_is_active, v_cart_status;
  END IF;
END $$;
SELECT pass('TC-STK-03: submit_dropship_order_from_cart deducts display_quantity_override and deactivates listing');

-- 9. TC-CNV-01a: vendor_catalog creates order with status = submitted
DO $$
DECLARE
  c _cart_test_ctx%ROWTYPE;
  v_cart_id bigint;
  v_status text;
BEGIN
  SELECT * INTO c FROM _cart_test_ctx;
  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (c.tenant_id, c.catalog_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
  INSERT INTO public.shop_cart_items (cart_id, product_id, name, quantity, unit_list_price_amount, unit_list_price_currency_id)
  VALUES (v_cart_id, c.product_id, 'Cat Item', 6, 200, c.bdt_id);
  v_status := (public.submit_shop_order_from_cart(v_cart_id, '', '', '')) ->> 'status';
  IF v_status <> 'submitted' THEN
    RAISE EXCEPTION 'Expected submitted, got %', v_status;
  END IF;
END $$;
SELECT pass('TC-CNV-01a: vendor_catalog order starts with status submitted');

-- 10. TC-CNV-01b: fixed_price (checkout_fixed) creates order with status = confirmed
DO $$
DECLARE
  c _cart_test_ctx%ROWTYPE;
  v_cart_id bigint;
  v_status text;
BEGIN
  SELECT * INTO c FROM _cart_test_ctx;
  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (c.tenant_id, c.fixed_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
  INSERT INTO public.shop_cart_items (cart_id, product_id, name, quantity, unit_sell_price_amount, unit_sell_price_currency_id)
  VALUES (v_cart_id, c.product_id, 'Fix Item', 2, 300, c.bdt_id);
  v_status := (public.submit_shop_order_from_cart(v_cart_id, '', '', '')) ->> 'status';
  IF v_status <> 'confirmed' THEN
    RAISE EXCEPTION 'Expected confirmed, got %', v_status;
  END IF;
END $$;
SELECT pass('TC-CNV-01b: fixed_price checkout_fixed order starts with status confirmed');

-- 11. TC-CNV-02: fixed_price (non-checkout_fixed) falls back to status = submitted
DO $$
DECLARE
  c _cart_test_ctx%ROWTYPE;
  v_cart_id bigint;
  v_status text;
BEGIN
  SELECT * INTO c FROM _cart_test_ctx;
  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (c.tenant_id, c.fixed_submitted_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
  INSERT INTO public.shop_cart_items (cart_id, product_id, name, quantity, unit_sell_price_amount, unit_sell_price_currency_id)
  VALUES (v_cart_id, c.product_id, 'Fix Sub Item', 2, 300, c.bdt_id);
  v_status := (public.submit_shop_order_from_cart(v_cart_id, '', '', '')) ->> 'status';
  IF v_status <> 'submitted' THEN
    RAISE EXCEPTION 'Expected submitted, got %', v_status;
  END IF;
END $$;
SELECT pass('TC-CNV-02: fixed_price non-checkout_fixed falls back to status submitted');

-- 12. TC-CNV-05a: empty cart rejected
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_cart_id bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;
    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.fixed_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
    PERFORM public.submit_shop_order_from_cart(v_cart_id, '', '', '');
  END $b$;
  $t$,
  NULL,
  'cart is empty',
  'TC-CNV-05a: empty cart rejected at conversion'
);

-- 13. TC-CNV-05b: unauthorized customer group rejected
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_cart_id bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;
    UPDATE public.shop_customer_group_access SET can_place_order = false
    WHERE shop_id = c.fixed_shop_id AND customer_group_id = c.cg_id;

    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.fixed_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
    INSERT INTO public.shop_cart_items (cart_id, product_id, name, quantity)
    VALUES (v_cart_id, c.product_id, 'Fix Item', 1);

    PERFORM public.submit_shop_order_from_cart(v_cart_id, '', '', '');
  END $b$;
  $t$,
  NULL,
  'checkout not allowed for this customer group',
  'TC-CNV-05b: unauthorized customer group rejected at conversion'
);

-- 14. TC-PRC-01 (DB): submit_dropship_order_from_cart rejects price floor violation
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_cart_id bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;
    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.dropship_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
    INSERT INTO public.shop_cart_items (
      cart_id, product_id, listing_id, grade_tag_id, name, quantity,
      customer_sell_price_amount, customer_sell_price_currency_id,
      unit_minimum_sell_price_amount, unit_minimum_sell_price_currency_id
    ) VALUES (
      v_cart_id, c.product_id, c.listing_id, c.grade_tag_id, 'Test Item', 1,
      450, c.bdt_id, 500, c.bdt_id
    );
    PERFORM public.submit_dropship_order_from_cart(c.dropship_shop_id, 'Rahim', '01712345678', 'Dhaka');
  END $b$;
  $t$,
  NULL,
  'price floor violation: some items are priced below the minimum sell price',
  'TC-PRC-01: submit_dropship_order_from_cart rejects price floor violation'
);

-- 15. Cart charges RPC updates caller group cart
DO $$
DECLARE
  c _cart_test_ctx%ROWTYPE;
  v_cart_id bigint;
  v_res jsonb;
  v_delivery numeric;
BEGIN
  SELECT * INTO c FROM _cart_test_ctx;
  INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
  VALUES (c.tenant_id, c.fixed_shop_id, c.cg_id, 'active') RETURNING id INTO v_cart_id;
  INSERT INTO public.shop_cart_items (cart_id, product_id, name, quantity)
  VALUES (v_cart_id, c.product_id, 'Charge Item', 1);

  v_res := public.update_shop_cart_charges(
    c.fixed_shop_id,
    jsonb_build_object('delivery_charge_amount', 77, 'cod_charge_amount', 12),
    v_cart_id
  );

  SELECT delivery_charge_amount INTO v_delivery
  FROM public.shop_carts
  WHERE id = v_cart_id;

  IF coalesce((v_res -> 'cart' ->> 'id')::bigint, 0) <> v_cart_id OR v_delivery <> 77 THEN
    RAISE EXCEPTION 'Expected charges on own cart, delivery=%, res=%', v_delivery, v_res;
  END IF;
END $$;
SELECT pass('update_shop_cart_charges updates active cart for caller customer group');

-- 16. Guessing another group cart id does not change that cart charges
SELECT throws_ok(
  $t$
  DO $b$
  DECLARE
    c _cart_test_ctx%ROWTYPE;
    v_other_cart_id bigint;
    v_cg_other bigint;
  BEGIN
    SELECT * INTO c FROM _cart_test_ctx;

    INSERT INTO public.customer_groups (tenant_id, name, is_active)
    VALUES (c.tenant_id, 'pgTAP Other CG', true)
    RETURNING id INTO v_cg_other;

    INSERT INTO public.shop_customer_group_access (
      shop_id, customer_group_id, status, can_browse, can_add_to_cart, can_place_order
    ) VALUES (c.fixed_shop_id, v_cg_other, true, true, true, true);

    INSERT INTO public.shop_carts (tenant_id, shop_id, customer_group_id, status)
    VALUES (c.tenant_id, c.fixed_shop_id, v_cg_other, 'active') RETURNING id INTO v_other_cart_id;

    PERFORM public.update_shop_cart_charges(
      c.fixed_shop_id,
      jsonb_build_object('delivery_charge_amount', 999),
      v_other_cart_id
    );
  END $b$;
  $t$,
  NULL,
  'cart does not belong to your customer group',
  'update_shop_cart_charges rejects another customer group cart id'
);

SELECT finish();

ROLLBACK;
