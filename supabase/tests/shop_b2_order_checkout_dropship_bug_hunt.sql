-- Group B2 Bug-Hunt: Shop Order, Checkout & Dropship Fulfillment
-- Covers:
--   1. Stock availability validation, cart-to-order conversion, & duplicate order submission
--   2. Order-to-AR-bill creation, status transitions, & stock reservation/release on cancellation
--   3. Dropship partial/full return finalization, COD settlement reconciliation, & commission/payout RPCs

BEGIN;

SELECT plan(18);

CREATE TEMP TABLE _b2_ctx (
  tenant_id bigint,
  other_tenant_id bigint,
  bdt_id bigint,
  usd_id bigint,
  cg_id bigint,
  customer_profile_id bigint,
  product_id bigint,
  grade_tag_id bigint,
  dropship_shop_id bigint,
  listing_id bigint,
  gs_id bigint,
  courier_id uuid,
  cashbook_point_id bigint,
  cashbook_pot_id bigint,
  other_pot_id bigint,
  owner_email text,
  customer_email text,
  other_email text
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_other_tenant bigint;
  v_bdt bigint;
  v_usd bigint;
  v_cg_id bigint;
  v_cust_profile bigint;
  v_product_id bigint;
  v_grade_tag_id bigint;
  v_shop_id bigint;
  v_listing_id bigint;
  v_shipment_id bigint;
  v_si_id bigint;
  v_gs_id bigint;
  v_loc_id bigint;
  v_courier_id uuid;
  v_cp_id bigint;
  v_pot_id bigint;
  v_other_ca_id bigint;
  v_other_cp_id bigint;
  v_other_pot_id bigint;
  v_owner_email text := 'pgtap+money@kernel.test';
  v_cust_email text := 'b2cust+' || substr(md5(random()::text), 1, 6) || '@test.local';
  v_other_email text := 'b2other+' || substr(md5(random()::text), 1, 6) || '@test.local';
  v_suffix text := substr(md5(random()::text), 1, 8);
  v_tenant_profile_id bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  PERFORM public._test_set_workspace_tenant(v_tenant);
  v_cust_profile := (v_ctx ->> 'customer_profile_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  v_usd := public._test_ensure_global_currency('USD', 'US Dollar', '$');
  v_grade_tag_id := public.default_stock_grade_tag_id();

  PERFORM public._test_enable_tenant_module(v_tenant, 'shop_order_mgmt');
  PERFORM public._test_enable_tenant_module(v_tenant, 'global_invoice');

  -- Other tenant for cross-tenant security tests
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('B2 Other Tenant ' || v_suffix, 'b2-other-' || v_suffix, true)
  RETURNING id INTO v_other_tenant;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_other_tenant, v_other_email, 'owner', true);

  -- Customer group + member (separate email from tenant owner so RLS/customer checks are realistic)
  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant, 'B2 CG ' || v_suffix, true)
  RETURNING id INTO v_cg_id;

  UPDATE public.profiles
  SET customer_group_id = v_cg_id
  WHERE id = v_cust_profile;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_id, 'B2 Customer', v_cust_email, 'staff', true);

  -- Product + Stock
  INSERT INTO public.products (tenant_id, name, product_code, inserted_by_tenant_id, source, is_available)
  VALUES (v_tenant, 'B2 Product ' || v_suffix, 'B2-' || v_suffix, v_tenant, 'website', true)
  RETURNING id INTO v_product_id;

  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant, 'B2 Ship ' || v_suffix, 'received')
  RETURNING id INTO v_shipment_id;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, ordered_quantity, name)
  VALUES (v_shipment_id, v_product_id, 10, 'B2 Ship Item ' || v_suffix)
  RETURNING id INTO v_si_id;

  SELECT id INTO v_loc_id FROM public.stock_locations
  WHERE tenant_id = v_tenant AND is_active = true
  ORDER BY is_default DESC, id ASC LIMIT 1;

  INSERT INTO public.global_stocks (
    tenant_id, product_id, shipment_item_id, quantity, availability, grade_tag_id, location_id
  )
  VALUES (v_tenant, v_product_id, v_si_id, 10, 'sellable'::public.stock_availability, v_grade_tag_id, v_loc_id)
  RETURNING id INTO v_gs_id;

  -- Dropship Shop + Listing (min sell 700, sell 800)
  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  )
  VALUES (
    v_tenant, 'B2 Dropship ' || v_suffix, 'b2-ds-' || v_suffix,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  )
  RETURNING id INTO v_shop_id;

  INSERT INTO public.shop_customer_group_access (
    shop_id, customer_group_id, status, can_browse, can_add_to_cart, can_place_order,
    can_negotiate, can_set_dropship_price
  )
  VALUES (v_shop_id, v_cg_id, true, true, true, true, false, true);

  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, product_id, grade_tag_id, global_stock_id,
    sell_price_amount, sell_price_currency_id,
    minimum_sell_price_amount, minimum_sell_price_currency_id,
    is_active
  )
  VALUES (v_tenant, v_shop_id, v_product_id, v_grade_tag_id, v_gs_id, 800, v_bdt, 700, v_bdt, true)
  RETURNING id INTO v_listing_id;

  -- Courier service
  INSERT INTO public.courier_services (
    tenant_id, code, name, is_active, cod_fee_mode, inside_dhaka_fee, outside_dhaka_fee,
    wallet_entity_id
  )
  VALUES (v_tenant, 'B2-C-' || substr(v_suffix, 1, 5), 'B2 Courier', true, 'none', 80, 120, v_tenant * 1000 + 41)
  RETURNING id INTO v_courier_id;

  -- Cashbook point & pot for v_tenant (from bootstrap)
  v_cp_id := (v_ctx ->> 'cashbook_point_id')::bigint;
  PERFORM public._test_fund_cashbook_pot(v_tenant, v_cp_id, 50000.00, 'BDT');

  SELECT cb.id INTO v_pot_id
  FROM money_kernel.cash_bundles cb
  WHERE cb.cash_location_id = v_cp_id
    AND upper(btrim(cb.currency_code)) = 'BDT'
    AND cb.closed_at IS NULL
  LIMIT 1;

  -- Second cash location & bundle for cross-location/cross-tenant bundle test
  SELECT cb.id INTO v_other_pot_id
  FROM money_kernel.cash_bundles cb
  WHERE cb.cash_location_id <> v_cp_id
    AND cb.closed_at IS NULL
  LIMIT 1;

  IF v_other_pot_id IS NULL THEN
    INSERT INTO money_kernel.cash_locations (tenant_id, cashbook_id, location_code, name, is_active)
    SELECT cl.tenant_id, cl.cashbook_id, 'b2_second_loc', 'B2 Second Point', true
    FROM money_kernel.cash_locations cl
    WHERE cl.id = v_cp_id
    RETURNING id INTO v_other_cp_id;

    INSERT INTO money_kernel.cash_bundles (
      tenant_id, cash_location_id, currency_code, currency_id, amount, books_rate
    )
    VALUES (v_tenant, v_other_cp_id, 'BDT', v_bdt, 0, 1)
    RETURNING id INTO v_other_pot_id;
  END IF;

  INSERT INTO _b2_ctx VALUES (
    v_tenant, v_other_tenant, v_bdt, v_usd, v_cg_id, v_cust_profile,
    v_product_id, v_grade_tag_id, v_shop_id, v_listing_id, v_gs_id,
    v_courier_id, v_cp_id, v_pot_id, v_other_pot_id,
    v_owner_email, v_cust_email, v_other_email
  );
END;
$$;

GRANT SELECT ON _b2_ctx TO authenticated;

CREATE OR REPLACE FUNCTION pg_temp.act_as(p_email text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config(
    'request.jwt.claims',
    json_build_object('role', 'authenticated', 'email', p_email, 'sub', md5(p_email))::text,
    true
  );
END;
$$;

-- ============================================================================
-- AREA 1: Stock validation, cart-to-order conversion, & idempotency
-- ============================================================================

-- Test 1: Happy path cart-to-order conversion
SELECT lives_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_res jsonb;
    v_order_id bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    PERFORM pg_temp.act_as(v.customer_email);

    PERFORM public.add_to_shop_cart(
      p_shop_id => v.dropship_shop_id,
      p_product_id => v.product_id,
      p_quantity => 2,
      p_customer_sell_price_amount => 900,
      p_customer_sell_price_currency_id => v.bdt_id,
      p_listing_id => v.listing_id
    );

    v_res := public.submit_dropship_order_from_cart(
      p_shop_id => v.dropship_shop_id,
      p_recipient_name => 'B2 Recipient 1',
      p_recipient_phone => '+8801711000001',
      p_shipping_address => 'House 1, Dhaka'
    );
    v_order_id := (v_res ->> 'order_id')::bigint;
    IF v_order_id IS NULL OR (v_res ->> 'status') <> 'confirmed' THEN
      RAISE EXCEPTION 'expected confirmed order, got %', v_res;
    END IF;
  END;
  $t$;
  $outer$,
  '1. Happy path: add_to_shop_cart + submit_dropship_order_from_cart creates confirmed order'
);

-- Test 2: BUG-HUNT — add_to_shop_cart must reject p_quantity <= 0
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE v _b2_ctx%ROWTYPE;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    PERFORM pg_temp.act_as(v.customer_email);

    PERFORM public.add_to_shop_cart(
      p_shop_id => v.dropship_shop_id,
      p_product_id => v.product_id,
      p_quantity => 3,
      p_customer_sell_price_amount => 850,
      p_customer_sell_price_currency_id => v.bdt_id,
      p_listing_id => v.listing_id
    );

    -- Negative quantity on existing item must fail instead of reducing qty!
    PERFORM public.add_to_shop_cart(
      p_shop_id => v.dropship_shop_id,
      p_product_id => v.product_id,
      p_quantity => -1,
      p_customer_sell_price_amount => 850,
      p_customer_sell_price_currency_id => v.bdt_id,
      p_listing_id => v.listing_id
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '2. -- BUG-HUNT: add_to_shop_cart must reject p_quantity <= 0'
);

-- Test 3: BUG-HUNT — add_to_shop_cart must enforce minimum sell price even when p_customer_sell_price_currency_id is NULL
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE v _b2_ctx%ROWTYPE;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    PERFORM pg_temp.act_as(v.customer_email);

    PERFORM public.add_to_shop_cart(
      p_shop_id => v.dropship_shop_id,
      p_product_id => v.product_id,
      p_quantity => 1,
      p_customer_sell_price_amount => 100, -- below minimum 700
      p_customer_sell_price_currency_id => NULL,
      p_listing_id => v.listing_id
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '3. -- BUG-HUNT: add_to_shop_cart must not bypass minimum sell price when currency_id is NULL'
);

-- Test 4: BUG-HUNT — update_shop_cart_item_price must deny when shop access is disabled (status = false)
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_cart_res jsonb;
    v_item_id bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;

    -- Ensure item is in cart while allowed, then disable shop access
    PERFORM pg_temp.act_as(v.customer_email);
    v_cart_res := public.add_to_shop_cart(
      p_shop_id => v.dropship_shop_id,
      p_product_id => v.product_id,
      p_quantity => 1,
      p_customer_sell_price_amount => 800,
      p_customer_sell_price_currency_id => v.bdt_id,
      p_listing_id => v.listing_id
    );

    SELECT id INTO v_item_id FROM public.shop_cart_items
    WHERE cart_id = (v_cart_res -> 'cart' ->> 'id')::bigint
    LIMIT 1;

    RESET role;
    UPDATE public.shop_customer_group_access
    SET status = false
    WHERE shop_id = v.dropship_shop_id AND customer_group_id = v.cg_id;

    PERFORM pg_temp.act_as(v.customer_email);
    PERFORM public.update_shop_cart_item_price(v_item_id, 950);
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '4. -- BUG-HUNT: update_shop_cart_item_price must deny when shop access is revoked'
);

-- Restore status = true
RESET role;
UPDATE public.shop_customer_group_access
SET status = true
WHERE shop_id = (SELECT dropship_shop_id FROM _b2_ctx)
  AND customer_group_id = (SELECT cg_id FROM _b2_ctx);

-- Test 5: BUG-HUNT — submit_dropship_order_from_cart must reject negative charges / negative discount
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE v _b2_ctx%ROWTYPE;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    PERFORM pg_temp.act_as(v.customer_email);

    PERFORM public.submit_dropship_order_from_cart(
      p_shop_id => v.dropship_shop_id,
      p_recipient_name => 'Neg Charge Test',
      p_recipient_phone => '+8801711000002',
      p_shipping_address => 'Dhaka',
      p_discount_amount => -500
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '5. -- BUG-HUNT: submit_dropship_order_from_cart must reject negative p_discount_amount'
);

-- Test 6: BUG-HUNT — submit_dropship_order_from_cart must re-validate stock availability at checkout time
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE v _b2_ctx%ROWTYPE;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    PERFORM pg_temp.act_as(v.customer_email);

    PERFORM public.add_to_shop_cart(
      p_shop_id => v.dropship_shop_id,
      p_product_id => v.product_id,
      p_quantity => 2,
      p_customer_sell_price_amount => 800,
      p_customer_sell_price_currency_id => v.bdt_id,
      p_listing_id => v.listing_id
    );

    -- Simulate stock depleted to 0 before checkout
    RESET role;
    UPDATE public.global_stocks SET quantity = 0 WHERE id = v.gs_id;

    PERFORM pg_temp.act_as(v.customer_email);
    PERFORM public.submit_dropship_order_from_cart(
      p_shop_id => v.dropship_shop_id,
      p_recipient_name => 'OOS Checkout',
      p_recipient_phone => '+8801711000003',
      p_shipping_address => 'Dhaka'
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '6. -- BUG-HUNT: submit_dropship_order_from_cart must reject checkout when stock was depleted after add-to-cart'
);

-- Restore stock to 10
RESET role;
UPDATE public.global_stocks SET quantity = 10 WHERE id = (SELECT gs_id FROM _b2_ctx);

-- Test 7: BUG-HUNT — submit_shop_order_from_cart must reject negative discount
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_cart_res jsonb;
    v_cart_id bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    PERFORM pg_temp.act_as(v.customer_email);

    v_cart_res := public.add_to_shop_cart(
      p_shop_id => v.dropship_shop_id,
      p_product_id => v.product_id,
      p_quantity => 1,
      p_customer_sell_price_amount => 800,
      p_customer_sell_price_currency_id => v.bdt_id,
      p_listing_id => v.listing_id
    );
    v_cart_id := (v_cart_res -> 'cart' ->> 'id')::bigint;

    PERFORM public.submit_shop_order_from_cart(
      p_cart_id => v_cart_id,
      p_recipient_name => 'Neg Discount',
      p_recipient_phone => '+8801711000004',
      p_shipping_address => 'Dhaka',
      p_discount_amount => -100
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '7. -- BUG-HUNT: submit_shop_order_from_cart must reject negative p_discount_amount'
);

-- Test 8: BUG-HUNT — shop_orders must enforce UNIQUE(cart_id) to prevent duplicate orders from same cart
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_existing_cart_id bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    SELECT cart_id INTO v_existing_cart_id FROM public.shop_orders
    WHERE tenant_id = v.tenant_id AND cart_id IS NOT NULL
    ORDER BY id DESC LIMIT 1;

    INSERT INTO public.shop_orders (
      tenant_id, shop_id, customer_group_id, cart_id, order_no, name,
      shop_type_snapshot, order_mode_snapshot, status, created_by_email
    )
    VALUES (
      v.tenant_id, v.dropship_shop_id, v.cg_id, v_existing_cart_id,
      'DUP-CART-' || substr(md5(random()::text), 1, 6), 'Dup Cart Order',
      'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum,
      'confirmed'::public.shop_order_status, v.customer_email
    );
  END;
  $t$;
  $outer$,
  '23505',
  NULL,
  '8. -- BUG-HUNT: shop_orders must enforce unique cart_id to prevent duplicate order submission'
);

-- ============================================================================
-- AREA 2: Order-to-AR-bill creation, status transitions, & stock release
-- ============================================================================

CREATE TEMP TABLE _b2_flags (
  ship_ok boolean DEFAULT false,
  cancel_ok boolean DEFAULT false,
  ship_order_id bigint,
  cancel_order_id bigint
);
GRANT SELECT ON _b2_flags TO authenticated;

DO $$
DECLARE
  v _b2_ctx%ROWTYPE;
  v_oid bigint;
  v_oi_id bigint;
  v_res jsonb;
  v_inv_id bigint;
  v_inv_status public.global_invoice_status;
BEGIN
  SELECT * INTO v FROM _b2_ctx;
  SELECT id INTO v_oid FROM public.shop_orders WHERE tenant_id = v.tenant_id ORDER BY id ASC LIMIT 1;
  SELECT id INTO v_oi_id FROM public.shop_order_items WHERE order_id = v_oid LIMIT 1;

  -- Staff flow: verify recipient -> processing -> pick stock -> consignment -> ready_for_pickup -> ship
  PERFORM pg_temp.act_as(v.owner_email);

  UPDATE public.shop_orders
  SET profile_id = coalesce(profile_id, v.customer_profile_id),
      recipient_verified_at = now(),
      sender_name = 'B2 Sender',
      pickup_phone = '+8801700000099',
      pickup_address = 'Warehouse 1, Dhaka',
      courier_service_id = v.courier_id,
      courier_name = 'B2 Courier',
      delivery_zone = 'inside_dhaka'
  WHERE id = v_oid;

  v_res := public.advance_dropship_order_status(v_oid, 'processing'::public.shop_order_status);
  IF coalesce(v_res ->> 'success', 'false') <> 'true' THEN
    RAISE EXCEPTION 'advance processing failed: %', v_res;
  END IF;

  PERFORM public.add_shop_order_item_stock_pick(v_oi_id, v.gs_id, 2, NULL::text, 50, 0);

  v_res := public.advance_dropship_order_status(v_oid, 'ready_for_pickup'::public.shop_order_status);
  IF coalesce(v_res ->> 'success', 'false') <> 'true' THEN
    RAISE EXCEPTION 'advance ready_for_pickup failed: %', v_res;
  END IF;

  v_res := public.ship_dropship_order_and_issue_merchant_bill(v.tenant_id, v_oid);
  IF coalesce(v_res ->> 'success', 'false') <> 'true' THEN
    RAISE EXCEPTION 'ship failed: %', v_res;
  END IF;

  RESET role;
  SELECT global_invoice_id INTO v_inv_id FROM public.shop_orders WHERE id = v_oid;
  SELECT invoice_status INTO v_inv_status FROM public.bills WHERE id = v_inv_id;

  IF v_inv_id IS NOT NULL AND v_inv_status IN ('draft'::public.global_invoice_status, 'issued'::public.global_invoice_status) THEN
    INSERT INTO _b2_flags (ship_ok, ship_order_id) VALUES (true, v_oid);
  ELSE
    INSERT INTO _b2_flags (ship_ok, ship_order_id) VALUES (false, v_oid);
  END IF;
END;
$$;

-- Re-sync test 9 properly (we used WHERE false above, so let's not have a dead query; pgTAP counts each SELECT ok/throws_ok/is)
SELECT ok(
  coalesce((SELECT ship_ok FROM _b2_flags LIMIT 1), false),
  '9. Happy path: ship_dropship_order_and_issue_merchant_bill issues merchant AR bill and transitions to shipped'
);

-- Test 10: BUG-HUNT — Customer must NOT be able to directly UPDATE shop_orders via RLS
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_oid bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    SELECT ship_order_id INTO v_oid FROM _b2_flags LIMIT 1;

    PERFORM pg_temp.act_as(v.customer_email);
    UPDATE public.shop_orders
    SET status = 'delivered'::public.shop_order_status, cod_collect_amount = 0
    WHERE id = v_oid;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'blocked by RLS';
    END IF;
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '10. -- BUG-HUNT: shop_orders_customer_owner RLS must not allow customer to directly UPDATE shop_orders'
);

-- Test 11: BUG-HUNT — Customer must NOT be able to directly UPDATE shop_order_items via RLS
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_oid bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    SELECT ship_order_id INTO v_oid FROM _b2_flags LIMIT 1;

    PERFORM pg_temp.act_as(v.customer_email);
    UPDATE public.shop_order_items
    SET final_price_amount = 0.01
    WHERE order_id = v_oid;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'blocked by RLS';
    END IF;
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '11. -- BUG-HUNT: shop_order_items_customer_owner RLS must not allow customer to directly UPDATE shop_order_items'
);

-- Test 12: BUG-HUNT — update_shop_order_status_for_staff must reject invalid backward transition (shipped -> confirmed)
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_oid bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    SELECT ship_order_id INTO v_oid FROM _b2_flags LIMIT 1;

    PERFORM pg_temp.act_as(v.owner_email);
    PERFORM public.update_shop_order_status_for_staff(v.tenant_id, v_oid, 'confirmed');
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '12. -- BUG-HUNT: update_shop_order_status_for_staff must reject invalid backward transition shipped -> confirmed'
);

-- Test 13: Cancel from ready_for_pickup via cancel_shop_order_dropship releases held stock & clears picks

DO $$
DECLARE
  v _b2_ctx%ROWTYPE;
  v_oid bigint;
  v_oi_id bigint;
  v_sellable_before integer;
  v_sellable_after integer;
  v_pick_count integer;
  v_res jsonb;
BEGIN
  SELECT * INTO v FROM _b2_ctx;
  RESET role;

  -- Create a fresh confirmed order & move to ready_for_pickup with 1 unit picked
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, customer_group_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, status, created_by_email,
    recipient_name, recipient_phone, shipping_address, recipient_verified_at
  )
  VALUES (
    v.tenant_id, v.dropship_shop_id, v.cg_id,
    'B2-CANCEL-' || substr(md5(random()::text), 1, 6), 'Cancel Order',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum,
    'confirmed'::public.shop_order_status, v.customer_email,
    'Cancel Recip', '+8801711000099', 'Dhaka', now()
  )
  RETURNING id INTO v_oid;

  INSERT INTO public.shop_order_items (
    order_id, product_id, listing_id, grade_tag_id, name, quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id, cost_price_amount, cost_price_currency_id
  )
  VALUES (
    v_oid, v.product_id, v.listing_id, v.grade_tag_id, 'B2 Product', 1,
    800, v.bdt_id, 800, v.bdt_id, 800, v.bdt_id, 500, v.bdt_id
  )
  RETURNING id INTO v_oi_id;

  PERFORM pg_temp.act_as(v.owner_email);
  PERFORM public.advance_dropship_order_status(v_oid, 'processing'::public.shop_order_status);

  SELECT coalesce(sum(quantity), 0) INTO v_sellable_before
  FROM public.global_stocks
  WHERE tenant_id = v.tenant_id AND product_id = v.product_id AND availability = 'sellable';

  PERFORM public.add_shop_order_item_stock_pick(v_oi_id, v.gs_id, 1, NULL::text, 50, 0);
  PERFORM public.advance_dropship_order_status(v_oid, 'ready_for_pickup'::public.shop_order_status);

  v_res := public.cancel_shop_order_dropship(v_oid, 'Customer cancelled');

  SELECT coalesce(sum(quantity), 0) INTO v_sellable_after
  FROM public.global_stocks
  WHERE tenant_id = v.tenant_id AND product_id = v.product_id AND availability = 'sellable';

  SELECT count(*) INTO v_pick_count
  FROM public.shop_order_item_stock_picks WHERE order_id = v_oid;

  RESET role;
  IF NOT (coalesce(v_res ->> 'success', 'false') = 'true' AND v_sellable_after = v_sellable_before AND v_pick_count = 0) THEN
    RAISE NOTICE 'Test 13 debug: res=%, sellable_before=%, sellable_after=%, pick_count=%', v_res, v_sellable_before, v_sellable_after, v_pick_count;
  END IF;
  UPDATE _b2_flags
  SET cancel_ok = (coalesce(v_res ->> 'success', 'false') = 'true' AND v_sellable_after = v_sellable_before AND v_pick_count = 0),
      cancel_order_id = v_oid;
END;
$$;

SELECT ok(
  coalesce((SELECT cancel_ok FROM _b2_flags LIMIT 1), false),
  '13. cancel_shop_order_dropship from ready_for_pickup releases held stock back to sellable and clears picks'
);

-- Test 14: BUG-HUNT — advance_dropship_order_status(id, 'cancelled') must also clear shop_order_item_stock_picks
CREATE TEMP TABLE _b2_t14 (pick_count int);
DO $$
DECLARE
  v _b2_ctx%ROWTYPE;
  v_oid bigint;
  v_oi_id bigint;
  v_picks int;
BEGIN
  SELECT * INTO v FROM _b2_ctx;
  RESET role;

  INSERT INTO public.shop_orders (
    tenant_id, shop_id, customer_group_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, status, created_by_email,
    recipient_name, recipient_phone, shipping_address, recipient_verified_at
  )
  VALUES (
    v.tenant_id, v.dropship_shop_id, v.cg_id,
    'B2-ADV-C-' || substr(md5(random()::text), 1, 6), 'Adv Cancel',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum,
    'confirmed'::public.shop_order_status, v.customer_email,
    'Adv Recip', '+8801711000088', 'Dhaka', now()
  )
  RETURNING id INTO v_oid;

  INSERT INTO public.shop_order_items (
    order_id, product_id, listing_id, grade_tag_id, name, quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id, cost_price_amount, cost_price_currency_id
  )
  VALUES (
    v_oid, v.product_id, v.listing_id, v.grade_tag_id, 'B2 Product', 1,
    800, v.bdt_id, 800, v.bdt_id, 800, v.bdt_id, 500, v.bdt_id
  )
  RETURNING id INTO v_oi_id;

  PERFORM pg_temp.act_as(v.owner_email);
  PERFORM public.advance_dropship_order_status(v_oid, 'processing'::public.shop_order_status);
  PERFORM public.add_shop_order_item_stock_pick(v_oi_id, v.gs_id, 1, NULL::text, 50, 0);
  PERFORM public.advance_dropship_order_status(v_oid, 'cancelled'::public.shop_order_status);

  SELECT count(*) INTO v_picks FROM public.shop_order_item_stock_picks WHERE order_id = v_oid;
  RESET role;
  INSERT INTO _b2_t14 VALUES (v_picks);
END;
$$;

SELECT is(
  (SELECT pick_count FROM _b2_t14 LIMIT 1),
  0,
  '14. -- BUG-HUNT: advance_dropship_order_status(cancelled) must delete shop_order_item_stock_picks'
);

-- ============================================================================
-- AREA 3: Dropship returns, COD settlement reconciliation, & commission/payout
-- ============================================================================

-- First mark ship_order_id as delivered and record courier remittance for tests 15-16
DO $$
DECLARE
  v _b2_ctx%ROWTYPE;
  v_oid bigint;
  v_res jsonb;
BEGIN
  SELECT * INTO v FROM _b2_ctx;
  SELECT ship_order_id INTO v_oid FROM _b2_flags LIMIT 1;

  -- Ensure order is in 'shipped' state in case Test 12's bug reverted it to 'confirmed'
  RESET role;
  UPDATE public.shop_orders SET status = 'shipped'::public.shop_order_status WHERE id = v_oid;

  PERFORM pg_temp.act_as(v.owner_email);
  v_res := public.mark_dropship_order_delivered(v.tenant_id, v_oid, '{}'::jsonb);
  IF coalesce(v_res ->> 'success', 'false') <> 'true' THEN
    RAISE EXCEPTION 'mark delivered failed: %', v_res;
  END IF;

  -- Ensure linked invoice is issued before remittance if mark_dropship_order_delivered left it draft
  RESET role;
  IF (
    SELECT b.invoice_status
    FROM public.shop_orders o
    JOIN public.bills b ON b.id = o.global_invoice_id
    WHERE o.id = v_oid
  ) = 'draft'::public.global_invoice_status THEN
    PERFORM public.post_sales_invoice((SELECT global_invoice_id FROM public.shop_orders WHERE id = v_oid));
  END IF;
  PERFORM pg_temp.act_as(v.owner_email);

  v_res := public.record_dropship_courier_remittance(
    p_order_id => v_oid,
    p_net_amount => 1720,
    p_remittance_ref => 'B2-REMIT-' || v_oid,
    p_method => 'bank_transfer',
    p_courier_charge => 80,
    p_cashbook_point_id => v.cashbook_point_id
  );
  IF coalesce(v_res ->> 'success', 'false') <> 'true' THEN
    RAISE EXCEPTION 'remittance failed: %', v_res;
  END IF;
END;
$$;

-- Test 15: BUG-HUNT — record_dropship_courier_remittance must deny cross-tenant user even when already remitted
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_oid bigint;
    v_res jsonb;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    SELECT ship_order_id INTO v_oid FROM _b2_flags LIMIT 1;

    PERFORM pg_temp.act_as(v.other_email);
    v_res := public.record_dropship_courier_remittance(
      p_order_id => v_oid,
      p_net_amount => 1720,
      p_remittance_ref => 'PROBE-REF',
      p_cashbook_point_id => v.cashbook_point_id
    );
    -- If it returned already_recorded=true instead of raising/denying, that is an auth bypass leak
    IF coalesce(v_res ->> 'success', 'false') = 'true' THEN
      RAISE EXCEPTION 'Cross-tenant user should not get success=true';
    END IF;
  END;
  $t$;
  $outer$,
  'P0001',
  'Permission denied: Staff or Admin role required',
  '15. -- BUG-HUNT: record_dropship_courier_remittance must check auth before returning already_recorded metadata'
);

-- Test 16: BUG-HUNT — finalize_dropship_return with empty p_items must NOT mark return_finalized
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_oid bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    SELECT ship_order_id INTO v_oid FROM _b2_flags LIMIT 1;

    PERFORM pg_temp.act_as(v.owner_email);
    PERFORM public.finalize_dropship_return(
      p_order_id => v_oid,
      p_items => '[]'::jsonb,
      p_actual_return_charge => 0
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '16. -- BUG-HUNT: finalize_dropship_return must reject empty p_items instead of marking return_finalized'
);

-- Test 17: BUG-HUNT — _kernel_post_commission_payout must reject p_cashbook_point_pot_id belonging to another tenant
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE v _b2_ctx%ROWTYPE;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    PERFORM pg_temp.act_as(v.owner_email);

    PERFORM public._kernel_post_commission_payout(
      p_tenant_id => v.tenant_id,
      p_profile_id => v.customer_profile_id,
      p_paid_on => current_date,
      p_amount => 50,
      p_cashbook_point_id => v.cashbook_point_id,
      p_cashbook_point_pot_id => v.other_pot_id
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '17. -- BUG-HUNT: _kernel_post_commission_payout must reject p_cashbook_point_pot_id from another tenant/point'
);

-- Test 18: BUG-HUNT — _kernel_post_commission_payout must reject reusing p_idempotency_key with a different p_amount
SELECT throws_ok(
  $outer$
  DO $t$
  DECLARE
    v _b2_ctx%ROWTYPE;
    v_oid bigint;
  BEGIN
    SELECT * INTO v FROM _b2_ctx;
    SELECT ship_order_id INTO v_oid FROM _b2_flags LIMIT 1;
    PERFORM pg_temp.act_as(v.owner_email);

    -- Ensure earned profit exists in cashbook_entries for payout
    RESET role;
    INSERT INTO public.cashbook_entries (
      tenant_id, entity_type, entity_id, type, base_amount, amount,
      currency_code, exchange_rate, source_type, source_id, metadata
    )
    VALUES (
      v.tenant_id, 'customer', v.customer_profile_id, 'credit', 200, 200,
      'BDT', 1, 'shop_order', v_oid::text,
      jsonb_build_object('section', 'payout_earned', 'profile_id', v.customer_profile_id)
    );

    PERFORM pg_temp.act_as(v.owner_email);
    PERFORM public._kernel_post_commission_payout(
      p_tenant_id => v.tenant_id,
      p_profile_id => v.customer_profile_id,
      p_paid_on => current_date,
      p_amount => 50,
      p_cashbook_point_id => v.cashbook_point_id,
      p_idempotency_key => 'B2-IDEMP-KEY-1'
    );

    -- Reusing same idempotency key with different amount must raise conflict
    PERFORM public._kernel_post_commission_payout(
      p_tenant_id => v.tenant_id,
      p_profile_id => v.customer_profile_id,
      p_paid_on => current_date,
      p_amount => 75,
      p_cashbook_point_id => v.cashbook_point_id,
      p_idempotency_key => 'B2-IDEMP-KEY-1'
    );
  END;
  $t$;
  $outer$,
  NULL,
  NULL,
  '18. -- BUG-HUNT: _kernel_post_commission_payout must reject reusing p_idempotency_key with different p_amount'
);

SELECT * FROM finish();
ROLLBACK;
