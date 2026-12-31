-- Phase 4 pgTAP Suite: Shop Setup, Auto-Gifts, Catalog Procurement & Wholesale Draft Bills
-- Covers:
--   1. upsert_shop & delete_shop
--   2. upsert_shop_auto_gift_item & delete_shop_auto_gift_item
--   3. customer_counter_offer, staff_counter_offer & staff_finalize_catalog_prices
--   4. staff_start_catalog_procurement, staff_set_catalog_ordered_qty,
--      staff_set_catalog_delivered_qty & staff_close_catalog_procurement
--   5. create_catalog_shop_order_wholesale_draft_bill,
--      list_catalog_draft_bill_lines & set_catalog_draft_bill_stock_qtys

BEGIN;

SELECT plan(38);

CREATE OR REPLACE FUNCTION pg_temp.set_auth(p_email text, p_sub uuid DEFAULT gen_random_uuid())
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub::text,
      'email', p_email,
      'role', 'authenticated'
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_sub::text, true);
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END;
$$;

CREATE TEMP TABLE pg_temp.sc_ctx (
  tenant_id bigint,
  other_tenant_id bigint,
  customer_profile_id bigint,
  customer_group_id bigint,
  bdt_id bigint,
  gbp_id bigint,
  product_id bigint,
  stock_id bigint,
  shop_id bigint,
  temp_shop_id bigint,
  auto_gift_id bigint,
  cat_order_id bigint,
  cat_order_item_id bigint,
  cat_order_accept_id bigint,
  cat_order_accept_item_id bigint,
  draft_bill_id bigint
);

GRANT SELECT, UPDATE ON pg_temp.sc_ctx TO PUBLIC;

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_other_tenant bigint;
  v_cust_profile bigint;
  v_cg_id bigint;
  v_bdt bigint;
  v_gbp bigint;
  v_product_id bigint;
  v_loc_id bigint;
  v_grade_id bigint;
  v_ship_id bigint;
  v_ship_item_id bigint;
  v_stock_id bigint;
  v_shop_id bigint;
  v_order1 bigint;
  v_item1 bigint;
  v_order2 bigint;
  v_item2 bigint;
  v_bill_id bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_profile := (v_ctx ->> 'customer_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  v_gbp := public._test_ensure_global_currency('GBP', 'British Pound', '£');

  SELECT customer_group_id INTO v_cg_id FROM public.profiles WHERE id = v_cust_profile;
  IF v_cg_id IS NULL THEN
    INSERT INTO public.customer_groups (tenant_id, name, is_active)
    VALUES (v_tenant, 'Catalog CG', true)
    RETURNING id INTO v_cg_id;
    UPDATE public.profiles SET customer_group_id = v_cg_id WHERE id = v_cust_profile;
  END IF;

  PERFORM public._test_enable_tenant_module(v_tenant, 'shop_order_mgmt');
  PERFORM public._test_enable_tenant_module(v_tenant, 'global_invoice');
  PERFORM public._test_enable_tenant_module(v_tenant, 'bills_pays');
  PERFORM public.upsert_membership_grant(
    (SELECT m.id FROM public.memberships m WHERE m.tenant_id = v_tenant AND lower(m.email) = 'pgtap+money@kernel.test' LIMIT 1),
    'shop_order_mgmt', 'view', 'allow'
  );
  PERFORM public.upsert_membership_grant(
    (SELECT m.id FROM public.memberships m WHERE m.tenant_id = v_tenant AND lower(m.email) = 'pgtap+money@kernel.test' LIMIT 1),
    'global_invoice', 'view', 'allow'
  );
  PERFORM public.upsert_membership_grant(
    (SELECT m.id FROM public.memberships m WHERE m.tenant_id = v_tenant AND lower(m.email) = 'pgtap+money@kernel.test' LIMIT 1),
    'bills_pays', 'edit', 'allow'
  );

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('SC Outsider Tenant', 'sc-outsider-' || substr(md5(random()::text), 1, 8), true)
  RETURNING id INTO v_other_tenant;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_other_tenant, 'outsider@sc-phase4.test', 'staff', true);

  INSERT INTO public.products (tenant_id, name, list_price_amount, list_price_currency_id)
  VALUES (v_tenant, 'Catalog Test Product', 1000.00, v_bdt)
  RETURNING id INTO v_product_id;

  v_loc_id := public.default_returns_stock_location_id(v_tenant);
  v_grade_id := public.default_stock_grade_tag_id();

  INSERT INTO public.global_shipments (tenant_id, name, status, stock_ready)
  VALUES (v_tenant, 'SC Phase4 Ship', 'received', true)
  RETURNING id INTO v_ship_id;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, ordered_quantity)
  VALUES (v_ship_id, v_product_id, 'Catalog Test Product', 30)
  RETURNING id INTO v_ship_item_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, availability, location_id, grade_tag_id)
  VALUES (v_tenant, v_ship_item_id, 30, 'sellable', NULL, v_grade_id)
  RETURNING id INTO v_stock_id;

  -- Create a vendor_catalog shop via upsert_shop (newer 28-param overload with p_description)
  SELECT s.id INTO v_shop_id
  FROM public.upsert_shop(
    p_tenant_id => v_tenant,
    p_name => 'UK Vendor Catalog',
    p_slug => 'uk-vendor-cat-' || substr(md5(random()::text), 1, 6),
    p_order_mode => 'procurement_intent'::public.shop_order_mode_enum,
    p_is_negotiable => true,
    p_show_stock_quantity => true,
    p_is_active => true,
    p_shop_type => 'vendor_catalog'::public.shop_type_enum,
    p_vendor_code => 'PC',
    p_default_currency_id => v_bdt,
    p_buy_currency_id => v_gbp,
    p_sell_currency_id => v_bdt,
    p_pricing_method => 'markup',
    p_markup_percentage => 15,
    p_quantity_display_mode => 'original',
    p_description => 'Phase 4 catalog shop'
  ) s;

  -- Order 1: priced negotiable vendor_catalog order (for counter -> final_offer -> confirm -> procure -> pack -> deliver -> close)
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    is_negotiable_snapshot, status, profile_id, customer_group_id, created_by_email, negotiate_round
  ) VALUES (
    v_tenant, v_shop_id, 'P4-CAT-1-' || substr(md5(random()::text), 1, 6), 'Catalog Order 1',
    'vendor_catalog', 'procurement_intent',
    true, 'priced', v_cust_profile, v_cg_id, 'pgtap+money@kernel.test', 1
  ) RETURNING id INTO v_order1;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity,
    unit_list_price_amount, unit_list_price_currency_id,
    unit_sell_price_amount, unit_sell_price_currency_id,
    staff_offer_amount, staff_offer_currency_id
  ) VALUES (
    v_order1, v_product_id, 'Catalog Test Product', 5,
    1000.00, v_bdt, 1200.00, v_bdt, 1150.00, v_bdt
  ) RETURNING id INTO v_item1;

  -- Order 2: priced negotiable vendor_catalog order where customer accepts staff offer (auto-confirm)
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    is_negotiable_snapshot, status, profile_id, customer_group_id, created_by_email, negotiate_round
  ) VALUES (
    v_tenant, v_shop_id, 'P4-CAT-2-' || substr(md5(random()::text), 1, 6), 'Catalog Order 2',
    'vendor_catalog', 'procurement_intent',
    true, 'priced', v_cust_profile, v_cg_id, 'pgtap+money@kernel.test', 1
  ) RETURNING id INTO v_order2;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity,
    unit_list_price_amount, unit_list_price_currency_id,
    unit_sell_price_amount, unit_sell_price_currency_id,
    staff_offer_amount, staff_offer_currency_id
  ) VALUES (
    v_order2, v_product_id, 'Catalog Test Product', 3,
    1000.00, v_bdt, 1200.00, v_bdt, 1150.00, v_bdt
  ) RETURNING id INTO v_item2;

  -- Create a draft wholesale bill directly via money_kernel for list_catalog_draft_bill_lines & set_catalog_draft_bill_stock_qtys
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, counterparty_profile_id, currency_code,
    total_amount, due_amount, paid_amount, invoice_date, meta
  ) VALUES (
    v_tenant, 'sales_invoice_wholesale', 'draft', v_cust_profile, 'BDT',
    0, 0, 0, current_date,
    jsonb_build_object('shop_order_id', v_order1, 'settlement_kind', 'take')
  ) RETURNING id INTO v_bill_id;

  INSERT INTO pg_temp.sc_ctx VALUES (
    v_tenant, v_other_tenant, v_cust_profile, v_cg_id, v_bdt, v_gbp,
    v_product_id, v_stock_id, v_shop_id, NULL, NULL,
    v_order1, v_item1, v_order2, v_item2, v_bill_id
  );
END;
$$;

-- =========================================================================
-- Section 1: upsert_shop & delete_shop
-- =========================================================================

-- 1. Outsider denied creating shop
SELECT pg_temp.set_auth('outsider@sc-phase4.test');
SELECT throws_ok(
  format(
    'SELECT * FROM public.upsert_shop(p_tenant_id => %s, p_name => ''Evil'', p_slug => ''evil'', p_order_mode => ''checkout_fixed'', p_is_negotiable => false, p_show_stock_quantity => false, p_is_active => true, p_shop_type => ''dropship'', p_description => ''x'')',
    (SELECT tenant_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'not allowed',
  'upsert_shop denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 2. Validation: dropship shop cannot be negotiable
SELECT throws_ok(
  format(
    'SELECT * FROM public.upsert_shop(p_tenant_id => %s, p_name => ''Bad DS'', p_slug => ''bad-ds'', p_order_mode => ''checkout_fixed'', p_is_negotiable => true, p_show_stock_quantity => false, p_is_active => true, p_shop_type => ''dropship'', p_description => ''x'')',
    (SELECT tenant_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'dropship shops cannot be negotiable',
  'upsert_shop rejects negotiable dropship shop'
);

-- 3. Validation: negative markup rejected
SELECT throws_ok(
  format(
    'SELECT * FROM public.upsert_shop(p_tenant_id => %s, p_name => ''Bad Markup'', p_slug => ''bad-mk'', p_order_mode => ''checkout_fixed'', p_is_negotiable => false, p_show_stock_quantity => false, p_is_active => true, p_shop_type => ''dropship'', p_markup_percentage => -5, p_description => ''x'')',
    (SELECT tenant_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'markup percentage must be non-negative',
  'upsert_shop rejects negative markup percentage'
);

-- 4. Validation: invalid pricing_method rejected
SELECT throws_ok(
  format(
    'SELECT * FROM public.upsert_shop(p_tenant_id => %s, p_name => ''Bad PM'', p_slug => ''bad-pm'', p_order_mode => ''checkout_fixed'', p_is_negotiable => false, p_show_stock_quantity => false, p_is_active => true, p_shop_type => ''dropship'', p_pricing_method => ''bogus'', p_description => ''x'')',
    (SELECT tenant_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'invalid pricing method',
  'upsert_shop rejects invalid pricing method'
);

-- 5. Happy path: create & update dropship shop, then soft delete via delete_shop
DO $$
DECLARE
  v_id bigint;
BEGIN
  SELECT id INTO v_id
  FROM public.upsert_shop(
    p_tenant_id => (SELECT tenant_id FROM pg_temp.sc_ctx),
    p_name => 'Temp DS Shop',
    p_slug => 'temp-ds-' || substr(md5(random()::text), 1, 6),
    p_order_mode => 'checkout_fixed',
    p_is_negotiable => false,
    p_show_stock_quantity => true,
    p_is_active => true,
    p_shop_type => 'dropship',
    p_description => 'Initial'
  );
  UPDATE pg_temp.sc_ctx SET temp_shop_id = v_id;
END;
$$;

SELECT is(
  (SELECT name FROM public.upsert_shop(
    p_tenant_id => (SELECT tenant_id FROM pg_temp.sc_ctx),
    p_id => (SELECT temp_shop_id FROM pg_temp.sc_ctx),
    p_name => 'Updated DS Shop',
    p_slug => 'updated-ds-' || substr(md5(random()::text), 1, 6),
    p_order_mode => 'checkout_fixed',
    p_is_negotiable => false,
    p_show_stock_quantity => false,
    p_is_active => true,
    p_description => 'Updated desc'
  )),
  'Updated DS Shop',
  'upsert_shop updates existing shop metadata'
);

-- 6. delete_shop denies outsider
SELECT pg_temp.set_auth('outsider@sc-phase4.test');
SELECT throws_ok(
  format(
    'SELECT public.delete_shop(%s, %s)',
    (SELECT temp_shop_id FROM pg_temp.sc_ctx),
    (SELECT tenant_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'not allowed',
  'delete_shop denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 7. delete_shop soft-deletes shop
SELECT lives_ok(
  format(
    'SELECT public.delete_shop(%s, %s)',
    (SELECT temp_shop_id FROM pg_temp.sc_ctx),
    (SELECT tenant_id FROM pg_temp.sc_ctx)
  ),
  'delete_shop soft-deletes active shop'
);

SELECT ok(
  (SELECT deleted_at IS NOT NULL AND is_active = false FROM public.shops WHERE id = (SELECT temp_shop_id FROM pg_temp.sc_ctx)),
  'delete_shop sets deleted_at and is_active=false'
);

-- 9. delete_shop rejects already-deleted shop
SELECT throws_ok(
  format(
    'SELECT public.delete_shop(%s, %s)',
    (SELECT temp_shop_id FROM pg_temp.sc_ctx),
    (SELECT tenant_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'shop not found or already deleted',
  'delete_shop rejects already-deleted shop'
);

-- =========================================================================
-- Section 2: upsert_shop_auto_gift_item & delete_shop_auto_gift_item
-- =========================================================================

-- 10. Outsider denied upserting auto-gift
SELECT pg_temp.set_auth('outsider@sc-phase4.test');
SELECT is(
  (public.upsert_shop_auto_gift_item(
    (SELECT shop_id FROM pg_temp.sc_ctx),
    jsonb_build_object('product_id', (SELECT product_id FROM pg_temp.sc_ctx), 'quantity', 1, 'gift_source', 'stock', 'gift_cost_amount', 0)
  )->>'error'),
  'access denied',
  'upsert_shop_auto_gift_item denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 11. Rejects invalid gift_source
SELECT is(
  (public.upsert_shop_auto_gift_item(
    (SELECT shop_id FROM pg_temp.sc_ctx),
    jsonb_build_object('product_id', (SELECT product_id FROM pg_temp.sc_ctx), 'quantity', 1, 'gift_source', 'bad')
  )->>'error'),
  'invalid gift_source',
  'upsert_shop_auto_gift_item rejects invalid gift_source'
);

-- 12. Rejects cost > 0 without gift_cost_charged_to
SELECT is(
  (public.upsert_shop_auto_gift_item(
    (SELECT shop_id FROM pg_temp.sc_ctx),
    jsonb_build_object('product_id', (SELECT product_id FROM pg_temp.sc_ctx), 'quantity', 1, 'gift_source', 'stock', 'gift_cost_amount', 25)
  )->>'error'),
  'gift_cost_charged_to required when cost > 0',
  'upsert_shop_auto_gift_item requires gift_cost_charged_to when cost > 0'
);

-- 13. Happy path: insert & update auto-gift
DO $$
DECLARE
  v_res jsonb;
BEGIN
  v_res := public.upsert_shop_auto_gift_item(
    (SELECT shop_id FROM pg_temp.sc_ctx),
    jsonb_build_object(
      'product_id', (SELECT product_id FROM pg_temp.sc_ctx),
      'quantity', 2,
      'gift_source', 'stock',
      'gift_cost_amount', 30,
      'gift_cost_charged_to', 'tenant',
      'is_active', true
    )
  );
  UPDATE pg_temp.sc_ctx SET auto_gift_id = (v_res->'row'->>'id')::bigint;
END;
$$;

SELECT ok(
  (SELECT auto_gift_id IS NOT NULL FROM pg_temp.sc_ctx),
  'upsert_shop_auto_gift_item inserts stock auto-gift'
);

-- 14. Update existing auto-gift to customer_stock zeros out cost
SELECT is(
  (public.upsert_shop_auto_gift_item(
    (SELECT shop_id FROM pg_temp.sc_ctx),
    jsonb_build_object(
      'id', (SELECT auto_gift_id FROM pg_temp.sc_ctx),
      'quantity', 3,
      'gift_source', 'customer_stock',
      'gift_cost_amount', 99
    )
  )->'row'->>'gift_cost_amount')::numeric,
  0::numeric,
  'upsert_shop_auto_gift_item forces cost=0 for customer_stock source'
);

-- 15. delete_shop_auto_gift_item denies outsider
SELECT pg_temp.set_auth('outsider@sc-phase4.test');
SELECT is(
  (public.delete_shop_auto_gift_item((SELECT auto_gift_id FROM pg_temp.sc_ctx))->>'error'),
  'access denied',
  'delete_shop_auto_gift_item denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 16. delete_shop_auto_gift_item succeeds and second call returns not found
SELECT is(
  (public.delete_shop_auto_gift_item((SELECT auto_gift_id FROM pg_temp.sc_ctx))->>'success')::boolean,
  true,
  'delete_shop_auto_gift_item deletes auto-gift row'
);
SELECT is(
  (public.delete_shop_auto_gift_item((SELECT auto_gift_id FROM pg_temp.sc_ctx))->>'error'),
  'not found',
  'delete_shop_auto_gift_item returns not found on already-deleted id'
);

-- =========================================================================
-- Section 3: customer_counter_offer, staff_counter_offer, staff_finalize_catalog_prices
-- =========================================================================

-- 18. customer_counter_offer with matching offer auto-confirms vendor_catalog order
SELECT lives_ok(
  format(
    'SELECT public.customer_counter_offer(%s, jsonb_build_array(jsonb_build_object(''id'', %s, ''customer_offer_amount'', 1150, ''customer_offer_currency_id'', %s)))',
    (SELECT cat_order_accept_id FROM pg_temp.sc_ctx),
    (SELECT cat_order_accept_item_id FROM pg_temp.sc_ctx),
    (SELECT bdt_id FROM pg_temp.sc_ctx)
  ),
  'customer_counter_offer accepts matching offer on vendor_catalog order'
);

SELECT is(
  (SELECT status::text FROM public.shop_orders WHERE id = (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)),
  'confirmed',
  'customer_counter_offer auto-confirms order when customer offer matches staff offer'
);

-- 20. customer_counter_offer with lower counter transitions priced -> countered and bumps negotiate_round
SELECT lives_ok(
  format(
    'SELECT public.customer_counter_offer(%s, jsonb_build_array(jsonb_build_object(''id'', %s, ''customer_offer_amount'', 1050, ''customer_offer_currency_id'', %s)))',
    (SELECT cat_order_id FROM pg_temp.sc_ctx),
    (SELECT cat_order_item_id FROM pg_temp.sc_ctx),
    (SELECT bdt_id FROM pg_temp.sc_ctx)
  ),
  'customer_counter_offer submits lower counter on vendor_catalog order'
);

SELECT is(
  (SELECT status::text FROM public.shop_orders WHERE id = (SELECT cat_order_id FROM pg_temp.sc_ctx)),
  'countered',
  'customer_counter_offer transitions order to countered when offer differs'
);

SELECT is(
  (SELECT negotiate_round FROM public.shop_orders WHERE id = (SELECT cat_order_id FROM pg_temp.sc_ctx)),
  2,
  'customer_counter_offer increments negotiate_round'
);

-- 23. staff_finalize_catalog_prices denies outsider
SELECT pg_temp.set_auth('outsider@sc-phase4.test');
SELECT throws_ok(
  format(
    'SELECT public.staff_finalize_catalog_prices(%s, ''[]''::jsonb)',
    (SELECT cat_order_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'access denied',
  'staff_finalize_catalog_prices denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 24. staff_finalize_catalog_prices transitions countered -> final_offered
SELECT lives_ok(
  format(
    'SELECT public.staff_finalize_catalog_prices(%s, jsonb_build_array(jsonb_build_object(''id'', %s, ''final_offer_amount'', 1100, ''final_offer_currency_id'', %s, ''is_final_offer_manual'', true)))',
    (SELECT cat_order_id FROM pg_temp.sc_ctx),
    (SELECT cat_order_item_id FROM pg_temp.sc_ctx),
    (SELECT bdt_id FROM pg_temp.sc_ctx)
  ),
  'staff_finalize_catalog_prices sends final offer on countered catalog order'
);

SELECT is(
  (SELECT status::text FROM public.shop_orders WHERE id = (SELECT cat_order_id FROM pg_temp.sc_ctx)),
  'final_offered',
  'staff_finalize_catalog_prices transitions status to final_offered'
);

-- 26. staff_counter_offer denies outsider and updates staff_offer_amount for staff
SELECT pg_temp.set_auth('outsider@sc-phase4.test');
SELECT throws_ok(
  format(
    'SELECT public.staff_counter_offer(%s, ''[]''::jsonb)',
    (SELECT cat_order_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'access denied',
  'staff_counter_offer denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);
SELECT lives_ok(
  format(
    'SELECT public.staff_counter_offer(%s, jsonb_build_array(jsonb_build_object(''id'', %s, ''staff_offer_amount'', 1120, ''staff_offer_currency_id'', %s)))',
    (SELECT cat_order_id FROM pg_temp.sc_ctx),
    (SELECT cat_order_item_id FROM pg_temp.sc_ctx),
    (SELECT bdt_id FROM pg_temp.sc_ctx)
  ),
  'staff_counter_offer updates staff_offer_amount and sets negotiating'
);

-- =========================================================================
-- Section 4: Catalog Procurement Lifecycle
-- (staff_start_catalog_procurement -> staff_set_catalog_ordered_qty ->
--  staff_set_catalog_delivered_qty -> staff_close_catalog_procurement)
-- =========================================================================

-- 28. staff_start_catalog_procurement rejects non-confirmed order
SELECT throws_ok(
  format(
    'SELECT public.staff_start_catalog_procurement(%s)',
    (SELECT cat_order_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  NULL,
  'staff_start_catalog_procurement rejects order not in confirmed status'
);

-- 29. staff_start_catalog_procurement transitions confirmed -> procuring (on cat_order_accept_id)
SELECT lives_ok(
  format(
    'SELECT public.staff_start_catalog_procurement(%s)',
    (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)
  ),
  'staff_start_catalog_procurement transitions confirmed order to procuring'
);

SELECT is(
  (SELECT status::text FROM public.shop_orders WHERE id = (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)),
  'procuring',
  'order status is procuring after staff_start_catalog_procurement'
);

-- 31. staff_close_catalog_procurement rejects before delivered
SELECT throws_ok(
  format(
    'SELECT public.staff_close_catalog_procurement(%s)',
    (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)
  ),
  NULL,
  'order must be delivered to close',
  'staff_close_catalog_procurement rejects non-delivered order'
);

-- 32. BUG-HUNT: staff_set_catalog_ordered_qty calls stale add_demand_bucket_item_internal signature on shortfall
SELECT lives_ok(
  format(
    'SELECT public.staff_set_catalog_ordered_qty(%s, ''[]''::jsonb)',
    (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)
  ),
  'BUG-HUNT: staff_set_catalog_ordered_qty transitions procuring order to packed without stale add_demand_bucket_item_internal call'
);

SELECT is(
  (SELECT status::text FROM public.shop_orders WHERE id = (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)),
  'packed',
  'order status is packed after staff_set_catalog_ordered_qty'
);

-- 34. staff_set_catalog_delivered_qty transitions packed -> delivered
SELECT lives_ok(
  format(
    'SELECT public.staff_set_catalog_delivered_qty(%s, ''[]''::jsonb)',
    (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)
  ),
  'staff_set_catalog_delivered_qty transitions order to delivered'
);

-- 35. staff_close_catalog_procurement transitions delivered -> closed
SELECT lives_ok(
  format(
    'SELECT public.staff_close_catalog_procurement(%s)',
    (SELECT cat_order_accept_id FROM pg_temp.sc_ctx)
  ),
  'staff_close_catalog_procurement transitions delivered order to closed'
);

-- =========================================================================
-- Section 5: Wholesale Draft Bill RPCs
-- (list_catalog_draft_bill_lines, set_catalog_draft_bill_stock_qtys,
--  create_catalog_shop_order_wholesale_draft_bill)
-- =========================================================================

-- 36. list_catalog_draft_bill_lines returns empty lines for new draft bill
SELECT is(
  (public.list_catalog_draft_bill_lines((SELECT draft_bill_id FROM pg_temp.sc_ctx))->>'success')::boolean,
  true,
  'list_catalog_draft_bill_lines returns success=true for tenant draft bill'
);

-- 37. set_catalog_draft_bill_stock_qtys picks stock and updates draft bill lines
-- Move cat_order_id to procuring so stock picking is allowed by _shop_order_allows_stock_pick
UPDATE public.shop_orders SET status = 'procuring' WHERE id = (SELECT cat_order_id FROM pg_temp.sc_ctx);

SELECT is(
  (public.set_catalog_draft_bill_stock_qtys(
    (SELECT tenant_id FROM pg_temp.sc_ctx),
    (SELECT draft_bill_id FROM pg_temp.sc_ctx),
    (SELECT cat_order_item_id FROM pg_temp.sc_ctx),
    jsonb_build_array(
      jsonb_build_object('global_stock_id', (SELECT stock_id FROM pg_temp.sc_ctx), 'quantity', 2)
    )
  )->>'success')::boolean,
  true,
  'set_catalog_draft_bill_stock_qtys picks stock and updates draft bill lines'
);

-- Pick stock on cat_order_accept_id so create_catalog_shop_order_wholesale_draft_bill has picked lines to bill
DO $$
BEGIN
  PERFORM public.add_shop_order_item_stock_pick(
    (SELECT cat_order_accept_item_id FROM pg_temp.sc_ctx),
    (SELECT stock_id FROM pg_temp.sc_ctx),
    2,
    NULL::text,
    50,
    0
  );
END;
$$;

-- 38. BUG-HUNT: create_catalog_shop_order_wholesale_draft_bill updates non-updatable public.bills view
SELECT is(
  (public.create_catalog_shop_order_wholesale_draft_bill(
    (SELECT tenant_id FROM pg_temp.sc_ctx),
    (SELECT cat_order_accept_id FROM pg_temp.sc_ctx),
    'take'::public.bill_settlement_kind
  )->>'success')::boolean,
  true,
  'BUG-HUNT: create_catalog_shop_order_wholesale_draft_bill should create draft bill without updating non-updatable public.bills view'
);

SELECT * FROM finish();
ROLLBACK;
