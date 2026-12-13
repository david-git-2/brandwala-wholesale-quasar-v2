-- add_to_shop_cart: global_stock_id vs global_stock_allocation_id must not be coalesced.

BEGIN;

SELECT plan(4);

CREATE TEMP TABLE _cart_stock_pin_ctx (
  tenant_id bigint,
  cg_id bigint,
  product_id bigint,
  shop_a bigint,
  shop_b bigint,
  gs_id bigint,
  alloc_key bigint,
  listing_a bigint,
  grade_tag_id bigint,
  bdt_id bigint,
  member_email text
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_bdt bigint;
  v_cg_id bigint;
  v_product_id bigint;
  v_grade_tag_id bigint;
  v_shop_a bigint;
  v_shop_b bigint;
  v_gs_id bigint;
  v_alloc_key bigint;
  v_listing_a bigint;
  v_shipment_id bigint;
  v_si_id bigint;
  v_suffix text := substr(md5(random()::text), 1, 8);
  v_email text := 'pgtap+stockpin+' || v_suffix || '@test.local';
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  v_grade_tag_id := public.default_stock_grade_tag_id();

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant, 'pgTAP Stock Pin ' || v_suffix, true)
  RETURNING id INTO v_cg_id;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_id, 'Member', v_email, 'staff', true);

  INSERT INTO public.products (tenant_id, name, product_code)
  VALUES (v_tenant, 'pgTAP Stock Pin Prod ' || v_suffix, 'SP-' || v_suffix)
  RETURNING id INTO v_product_id;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Shop A ' || v_suffix, 'pgtap-spa-' || v_suffix,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_shop_a;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Shop B ' || v_suffix, 'pgtap-spb-' || v_suffix,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_shop_b;

  INSERT INTO public.shop_customer_group_access (
    shop_id, customer_group_id, status, can_browse, can_add_to_cart, can_place_order
  ) VALUES
    (v_shop_a, v_cg_id, true, true, true, true),
    (v_shop_b, v_cg_id, true, true, true, true);

  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant, 'pgTAP Ship SP ' || v_suffix, 'received')
  RETURNING id INTO v_shipment_id;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, ordered_quantity, name)
  VALUES (v_shipment_id, v_product_id, 15, 'pgTAP SI ' || v_suffix)
  RETURNING id INTO v_si_id;

  INSERT INTO public.global_stocks (
    tenant_id, shipment_item_id, product_id, stock_type_id, grade_tag_id, quantity, availability
  ) VALUES (
    v_tenant, v_si_id, v_product_id, NULL, v_grade_tag_id, 15, 'sellable'::public.stock_availability
  ) RETURNING id INTO v_gs_id;

  v_alloc_key := 880000000 + (v_gs_id % 1000000);

  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, product_id, grade_tag_id, global_stock_id, global_stock_allocation_id,
    sell_price_amount, sell_price_currency_id, is_active
  ) VALUES (
    v_tenant, v_shop_a, v_product_id, v_grade_tag_id, v_gs_id, v_alloc_key,
    500, v_bdt, true
  ) RETURNING id INTO v_listing_a;

  INSERT INTO _cart_stock_pin_ctx VALUES (
    v_tenant, v_cg_id, v_product_id, v_shop_a, v_shop_b,
    v_gs_id, v_alloc_key, v_listing_a, v_grade_tag_id, v_bdt, v_email
  );
END $$;

GRANT SELECT ON TABLE _cart_stock_pin_ctx TO authenticated, anon;

CREATE OR REPLACE FUNCTION pg_temp.act_as(p_email text, p_role text DEFAULT 'authenticated') RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', p_role, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object('email', p_email, 'role', 'authenticated')::text, true);
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END $$;

SELECT pg_temp.act_as((SELECT member_email FROM _cart_stock_pin_ctx LIMIT 1));

SELECT throws_ok(
  format(
    $f$SELECT public.add_to_shop_cart(
      p_shop_id := %s,
      p_product_id := %s,
      p_global_stock_allocation_id := %s,
      p_quantity := 1,
      p_listing_id := NULL::bigint,
      p_grade_slug := NULL::text
    )$f$,
    (SELECT shop_a FROM _cart_stock_pin_ctx),
    (SELECT product_id FROM _cart_stock_pin_ctx),
    (SELECT gs_id FROM _cart_stock_pin_ctx)
  ),
  'p_global_stock_allocation_id must be global_stock_allocations.id, not global_stocks.id',
  'add_to_shop_cart rejects stock id in allocation parameter'
);

DO $$
DECLARE
  c _cart_stock_pin_ctx%ROWTYPE;
  v_cart jsonb;
  v_ci bigint;
  v_ca bigint;
BEGIN
  SELECT * INTO c FROM _cart_stock_pin_ctx;

  v_cart := public.add_to_shop_cart(
    c.shop_a, c.product_id, NULL::bigint, 1, NULL::numeric, NULL::bigint, c.gs_id, NULL::bigint, NULL::text
  );

  SELECT ci.global_stock_id, ci.global_stock_allocation_id
  INTO v_ci, v_ca
  FROM public.shop_cart_items ci
  JOIN public.shop_carts sc ON sc.id = ci.cart_id
  WHERE sc.shop_id = c.shop_a
    AND sc.status = 'active'
  ORDER BY ci.id DESC
  LIMIT 1;

  IF v_ci IS DISTINCT FROM c.gs_id OR v_ca IS NOT NULL THEN
    RAISE EXCEPTION 'Expected stock % with null allocation, got stock % alloc %', c.gs_id, v_ci, v_ca;
  END IF;

  DELETE FROM public.shop_carts WHERE shop_id = c.shop_a AND status = 'active';
END $$;
SELECT pass('9-arg add_to_shop_cart stores global_stock_id for lot listing');

DO $$
DECLARE
  c _cart_stock_pin_ctx%ROWTYPE;
  v_ci_stock bigint;
  v_ci_alloc bigint;
BEGIN
  SELECT * INTO c FROM _cart_stock_pin_ctx;

  PERFORM public.add_to_shop_cart(
    c.shop_a, c.product_id, c.alloc_key, 1, NULL::numeric, NULL::bigint, c.gs_id, NULL::bigint, NULL::text
  );

  SELECT ci.global_stock_id, ci.global_stock_allocation_id
  INTO v_ci_stock, v_ci_alloc
  FROM public.shop_cart_items ci
  JOIN public.shop_carts sc ON sc.id = ci.cart_id
  WHERE sc.shop_id = c.shop_a AND sc.status = 'active'
  ORDER BY ci.id DESC LIMIT 1;

  IF v_ci_stock IS DISTINCT FROM c.gs_id OR v_ci_alloc IS DISTINCT FROM c.alloc_key THEN
    RAISE EXCEPTION 'Allocation add mismatch: stock % alloc %', v_ci_stock, v_ci_alloc;
  END IF;

  DELETE FROM public.shop_carts WHERE shop_id = c.shop_a AND status = 'active';
END $$;
SELECT pass('9-arg add_to_shop_cart stores both stock and allocation ids when provided');

SELECT throws_ok(
  format(
    $f$SELECT public.add_to_shop_cart(
      p_shop_id := %s,
      p_product_id := %s,
      p_global_stock_allocation_id := %s,
      p_quantity := 1,
      p_global_stock_id := %s
    )$f$,
    (SELECT shop_b FROM _cart_stock_pin_ctx),
    (SELECT product_id FROM _cart_stock_pin_ctx),
    (SELECT alloc_key FROM _cart_stock_pin_ctx),
    (SELECT gs_id FROM _cart_stock_pin_ctx)
  ),
  'active product listing not found on this shop',
  'add_to_shop_cart rejects allocation from another shop'
);

SELECT * FROM finish();
ROLLBACK;