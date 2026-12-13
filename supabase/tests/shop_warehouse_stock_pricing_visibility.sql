-- Bug-hunting pgTAP suite for Shop Warehouse Stock & Pricing & Customer Group Listing Visibility
-- Covers:
--   - ShopWarehouseStockPage.vue: list_allocated_stock_for_shop, list_listable_stock_for_shop, ATP/holds/pickability
--   - ShopPricingPage.vue: list_shop_product_listings, upsert_shop_product_listing, bulk_apply_shop_markup, upsert_shop_pricing_rule, delete_shop_product_listing
--   - ShopAccessMatrixPage.vue: get_shop_customer_access_page, upsert_shop_customer_group_access, list_shop_listing_group_visibility, set_shop_listing_group_visibility
--   - Customer enforcement: browse_shop_catalog_for_customer, search_shop_catalog_for_customer, get_shop_catalog_product_for_customer, add_to_shop_cart, submit_shop_order_from_cart

BEGIN;

SELECT plan(27);

CREATE TEMP TABLE _shop_wsp_ctx (
  tenant_a bigint,
  tenant_b bigint,
  bdt_id bigint,
  cg_a1 bigint,
  cg_a2 bigint,
  cg_b1 bigint,
  product_a bigint,
  product_b bigint,
  grade_tag_id bigint,
  dropship_shop_a bigint,
  fixed_shop_a bigint,
  dropship_shop_b bigint,
  gs_sellable_a bigint,
  gs_unpickable_a bigint,
  gs_damaged_a bigint,
  gs_sellable_b bigint,
  listing_a_unlocked bigint,
  listing_a_locked bigint,
  listing_b bigint,
  dropship_shop_a_slug text,
  product_a_name text,
  email_admin_a text,
  email_admin_b text,
  email_cust_a1 text,
  email_cust_a2 text
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_a bigint;
  v_tenant_b bigint;
  v_bdt bigint;
  v_cg_a1 bigint;
  v_cg_a2 bigint;
  v_cg_b1 bigint;
  v_prod_a bigint;
  v_prod_b bigint;
  v_grade bigint;
  v_ds_a bigint;
  v_fx_a bigint;
  v_ds_b bigint;
  v_ship_a bigint;
  v_ship_b bigint;
  v_si_a bigint;
  v_si_b bigint;
  v_loc_pick bigint;
  v_loc_nopick bigint;
  v_gs_sell_a bigint;
  v_gs_nopick_a bigint;
  v_gs_dmg_a bigint;
  v_gs_sell_b bigint;
  v_list_a_unl bigint;
  v_list_a_lck bigint;
  v_list_b bigint;
  v_suf text := substr(md5(random()::text), 1, 8);
  v_email_a text := 'pgtap+money@kernel.test';
  v_email_b text := 'pgtap-b-' || v_suf || '@kernel.test';
  v_email_c1 text := 'pgtap-c1-' || v_suf || '@kernel.test';
  v_email_c2 text := 'pgtap-c2-' || v_suf || '@kernel.test';
  v_ds_a_slug text := 'ds-a-' || v_suf;
  v_prod_a_name text := 'WSP Alpha ' || v_suf;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant_a := (v_ctx ->> 'tenant_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  v_grade := public.default_stock_grade_tag_id();

  -- Create Tenant B with its own admin membership
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('pgTAP Tenant B ' || v_suf, 'pgtap-tb-' || v_suf, true)
  RETURNING id INTO v_tenant_b;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_tenant_b, v_email_b, 'owner', true);

  -- Customer groups for Tenant A (cg_a1, cg_a2) and Tenant B (cg_b1)
  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_a, 'CG A1 ' || v_suf, true)
  RETURNING id INTO v_cg_a1;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_a, 'CG A2 ' || v_suf, true)
  RETURNING id INTO v_cg_a2;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant_b, 'CG B1 ' || v_suf, true)
  RETURNING id INTO v_cg_b1;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES
    (v_cg_a1, 'Cust A1', v_email_c1, 'staff', true),
    (v_cg_a2, 'Cust A2', v_email_c2, 'staff', true);

  -- Products
  INSERT INTO public.products (tenant_id, name, product_code, is_available)
  VALUES (v_tenant_a, 'WSP Alpha ' || v_suf, 'WSP-A-' || v_suf, true)
  RETURNING id INTO v_prod_a;

  INSERT INTO public.products (tenant_id, name, product_code, is_available)
  VALUES (v_tenant_b, 'WSP Beta ' || v_suf, 'WSP-B-' || v_suf, true)
  RETURNING id INTO v_prod_b;

  -- Shops
  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant_a, 'DS Shop A ' || v_suf, 'ds-a-' || v_suf,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_ds_a;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant_a, 'FX Shop A ' || v_suf, 'fx-a-' || v_suf,
    'fixed_price'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_fx_a;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant_b, 'DS Shop B ' || v_suf, 'ds-b-' || v_suf,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_ds_b;

  -- Access for CG A1 and CG A2 on DS Shop A
  INSERT INTO public.shop_customer_group_access (
    shop_id, customer_group_id, status, can_browse, can_see_buy_price, can_see_sell_price,
    can_see_resell_minimum_price, can_add_to_cart, can_place_order, can_view_quantity
  ) VALUES
    (v_ds_a, v_cg_a1, true, true, true, true, true, true, true, true),
    (v_ds_a, v_cg_a2, true, true, true, true, true, true, true, true);

  -- Locations
  INSERT INTO public.stock_locations (tenant_id, code, name, is_pickable)
  VALUES (v_tenant_a, 'PICK-' || v_suf, 'Pickable Loc ' || v_suf, true)
  RETURNING id INTO v_loc_pick;

  INSERT INTO public.stock_locations (tenant_id, code, name, is_pickable)
  VALUES (v_tenant_a, 'NOPICK-' || v_suf, 'NonPickable Loc ' || v_suf, false)
  RETURNING id INTO v_loc_nopick;

  -- Shipments & Stocks for Tenant A and Tenant B
  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant_a, 'Ship A ' || v_suf, 'received')
  RETURNING id INTO v_ship_a;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, ordered_quantity, name)
  VALUES (v_ship_a, v_prod_a, 30, 'WSP Alpha ' || v_suf)
  RETURNING id INTO v_si_a;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, location_id, grade_tag_id, quantity, availability, is_archived)
  VALUES (v_tenant_a, v_si_a, v_loc_pick, v_grade, 15, 'sellable'::public.stock_availability, false)
  RETURNING id INTO v_gs_sell_a;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, location_id, grade_tag_id, quantity, availability, is_archived)
  VALUES (v_tenant_a, v_si_a, v_loc_nopick, v_grade, 5, 'sellable'::public.stock_availability, false)
  RETURNING id INTO v_gs_nopick_a;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, location_id, grade_tag_id, quantity, availability, is_archived)
  VALUES (v_tenant_a, v_si_a, v_loc_pick, v_grade, 5, 'held'::public.stock_availability, false)
  RETURNING id INTO v_gs_dmg_a;

  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant_b, 'Ship B ' || v_suf, 'received')
  RETURNING id INTO v_ship_b;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, ordered_quantity, name)
  VALUES (v_ship_b, v_prod_b, 10, 'WSP Beta ' || v_suf)
  RETURNING id INTO v_si_b;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, grade_tag_id, quantity, availability, is_archived)
  VALUES (v_tenant_b, v_si_b, v_grade, 10, 'sellable'::public.stock_availability, false)
  RETURNING id INTO v_gs_sell_b;

  -- Pre-seed listings: one unlocked on DS Shop A, one locked on FX Shop A, one on DS Shop B
  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, global_stock_id, product_id, grade_tag_id,
    sell_price_amount, sell_price_currency_id,
    minimum_sell_price_amount, minimum_sell_price_currency_id,
    is_active, is_price_locked
  ) VALUES (
    v_tenant_a, v_ds_a, v_gs_sell_a, v_prod_a, v_grade,
    150.00, v_bdt, 120.00, v_bdt, true, false
  ) RETURNING id INTO v_list_a_unl;

  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, global_stock_id, product_id, grade_tag_id,
    sell_price_amount, sell_price_currency_id,
    minimum_sell_price_amount, minimum_sell_price_currency_id,
    is_active, is_price_locked
  ) VALUES (
    v_tenant_a, v_fx_a, v_gs_sell_a, v_prod_a, v_grade,
    200.00, v_bdt, 180.00, v_bdt, true, true
  ) RETURNING id INTO v_list_a_lck;

  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, global_stock_id, product_id, grade_tag_id,
    sell_price_amount, sell_price_currency_id,
    minimum_sell_price_amount, minimum_sell_price_currency_id,
    is_active, is_price_locked
  ) VALUES (
    v_tenant_b, v_ds_b, v_gs_sell_b, v_prod_b, v_grade,
    300.00, v_bdt, 250.00, v_bdt, true, false
  ) RETURNING id INTO v_list_b;

  INSERT INTO _shop_wsp_ctx VALUES (
    v_tenant_a, v_tenant_b, v_bdt, v_cg_a1, v_cg_a2, v_cg_b1,
    v_prod_a, v_prod_b, v_grade, v_ds_a, v_fx_a, v_ds_b,
    v_gs_sell_a, v_gs_nopick_a, v_gs_dmg_a, v_gs_sell_b,
    v_list_a_unl, v_list_a_lck, v_list_b,
    v_ds_a_slug, v_prod_a_name,
    v_email_a, v_email_b, v_email_c1, v_email_c2
  );
END $$;

GRANT SELECT ON TABLE _shop_wsp_ctx TO authenticated, anon;

CREATE OR REPLACE FUNCTION pg_temp.act_as(p_email text, p_role text DEFAULT 'authenticated') RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', p_role, true);
  IF p_role = 'anon' THEN
    PERFORM set_config('request.jwt.claims', '{}', true);
    PERFORM set_config('request.jwt.claim.email', '', true);
    PERFORM set_config('request.jwt.claim.role', 'anon', true);
  ELSE
    PERFORM set_config('request.jwt.claims', jsonb_build_object('email', p_email, 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.email', p_email, true);
    PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  END IF;
END $$;

-- ============================================================================
-- 1. Warehouse Stock Sync & ATP (ShopWarehouseStockPage.vue)
-- ============================================================================

-- T1: list_allocated_stock_for_shop returns only sellable + pickable stock for Tenant A
SELECT pg_temp.act_as((SELECT email_admin_a FROM _shop_wsp_ctx));
SELECT is(
  (
    SELECT count(*)::int
    FROM jsonb_array_elements(
      public.list_allocated_stock_for_shop((SELECT dropship_shop_a FROM _shop_wsp_ctx))->'data'
    ) elem
    WHERE (elem->>'global_stock_id')::bigint IN (
      (SELECT gs_sellable_a FROM _shop_wsp_ctx),
      (SELECT gs_unpickable_a FROM _shop_wsp_ctx),
      (SELECT gs_damaged_a FROM _shop_wsp_ctx),
      (SELECT gs_sellable_b FROM _shop_wsp_ctx)
    )
  ),
  1,
  'T1: list_allocated_stock_for_shop includes only own sellable+pickable stock'
);

-- T2: list_allocated_stock_for_shop rejects anon and cross-tenant user
SELECT pg_temp.act_as('', 'anon');
SELECT throws_ok(
  format('SELECT public.list_allocated_stock_for_shop(%s)', (SELECT dropship_shop_a FROM _shop_wsp_ctx)),
  'not authorized',
  'T2a: list_allocated_stock_for_shop rejects anon'
);

SELECT pg_temp.act_as((SELECT email_admin_b FROM _shop_wsp_ctx));
SELECT throws_ok(
  format('SELECT public.list_allocated_stock_for_shop(%s)', (SELECT dropship_shop_a FROM _shop_wsp_ctx)),
  'not authorized',
  'T2b: list_allocated_stock_for_shop rejects cross-tenant admin'
);

-- T3: BUG-HUNT: upsert_shop_product_listing(p_id := NULL, p_global_stock_id := ...) crashes with unassigned record v_existing,
-- and when it succeeds, list_allocated_stock_for_shop must report is_listed_on_shop = true
SELECT pg_temp.act_as((SELECT email_admin_a FROM _shop_wsp_ctx));
DO $$
DECLARE
  v_ctx _shop_wsp_ctx%ROWTYPE;
  v_new_shop bigint;
BEGIN
  SELECT * INTO v_ctx FROM _shop_wsp_ctx;
  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_ctx.tenant_a, 'Sync Check Shop', 'sync-check-' || substr(md5(random()::text), 1, 6),
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_ctx.bdt_id, v_ctx.bdt_id, v_ctx.bdt_id, 'direct_cost', 'original', true
  ) RETURNING id INTO v_new_shop;

  PERFORM set_config('pgtap.sync_shop_id', v_new_shop::text, true);
END $$;

SELECT lives_ok(
  format(
    'SELECT public.upsert_shop_product_listing(p_tenant_id := %s, p_shop_id := %s, p_global_stock_id := %s, p_sell_price_amount := 160.00, p_sell_price_currency_id := %s, p_is_active := true, p_product_id := NULL::bigint)',
    (SELECT tenant_a FROM _shop_wsp_ctx),
    current_setting('pgtap.sync_shop_id')::bigint,
    (SELECT gs_sellable_a FROM _shop_wsp_ctx),
    (SELECT bdt_id FROM _shop_wsp_ctx)
  ),
  'T3a: BUG-HUNT: upsert_shop_product_listing(p_id := NULL, p_global_stock_id) does not crash on unassigned v_existing'
);

-- BUG-HUNT: upsert_shop_product_listing(p_global_stock_id) inserts global_stock_id = NULL, so is_listed_on_shop is false
SELECT is(
  (
    SELECT (elem->>'is_listed_on_shop')::boolean
    FROM jsonb_array_elements(
      public.list_allocated_stock_for_shop(current_setting('pgtap.sync_shop_id')::bigint)->'data'
    ) elem
    WHERE (elem->>'global_stock_id')::bigint = (SELECT gs_sellable_a FROM _shop_wsp_ctx)
  ),
  true,
  'T3b: BUG-HUNT: list_allocated_stock_for_shop reports is_listed_on_shop = true after upsert_shop_product_listing(p_global_stock_id)'
);

-- ============================================================================
-- 2. Shop Pricing & Listing Security / Constraints (ShopPricingPage.vue)
-- ============================================================================

-- T4: BUG-HUNT: Tenant B admin cannot overwrite Tenant A listing by passing Tenant A p_id to upsert_shop_product_listing
SELECT pg_temp.act_as((SELECT email_admin_b FROM _shop_wsp_ctx));
SELECT throws_ok(
  format(
    'SELECT public.upsert_shop_product_listing(p_tenant_id := %s, p_shop_id := %s, p_id := %s, p_sell_price_amount := 1.00, p_sell_price_currency_id := %s, p_product_id := NULL::bigint)',
    (SELECT tenant_b FROM _shop_wsp_ctx),
    (SELECT dropship_shop_b FROM _shop_wsp_ctx),
    (SELECT listing_a_unlocked FROM _shop_wsp_ctx),
    (SELECT bdt_id FROM _shop_wsp_ctx)
  ),
  NULL,
  'T4: BUG-HUNT: upsert_shop_product_listing rejects cross-tenant p_id overwrite'
);

-- T5: BUG-HUNT: Tenant B admin cannot insert a listing into Tenant A shop_id
SELECT pg_temp.act_as((SELECT email_admin_b FROM _shop_wsp_ctx));
SELECT throws_ok(
  format(
    'SELECT public.upsert_shop_product_listing(p_tenant_id := %s, p_shop_id := %s, p_product_id := %s, p_sell_price_amount := 99.00, p_sell_price_currency_id := %s)',
    (SELECT tenant_b FROM _shop_wsp_ctx),
    (SELECT dropship_shop_a FROM _shop_wsp_ctx),
    (SELECT product_b FROM _shop_wsp_ctx),
    (SELECT bdt_id FROM _shop_wsp_ctx)
  ),
  NULL,
  'T5: BUG-HUNT: upsert_shop_product_listing rejects cross-tenant p_shop_id insert'
);

-- T6: BUG-HUNT: Negative sell_price_amount should be rejected
SELECT pg_temp.act_as((SELECT email_admin_a FROM _shop_wsp_ctx));
SELECT throws_ok(
  format(
    'SELECT public.upsert_shop_product_listing(p_tenant_id := %s, p_shop_id := %s, p_id := %s, p_sell_price_amount := -50.00, p_sell_price_currency_id := %s, p_product_id := NULL::bigint)',
    (SELECT tenant_a FROM _shop_wsp_ctx),
    (SELECT dropship_shop_a FROM _shop_wsp_ctx),
    (SELECT listing_a_unlocked FROM _shop_wsp_ctx),
    (SELECT bdt_id FROM _shop_wsp_ctx)
  ),
  NULL,
  'T6: BUG-HUNT: upsert_shop_product_listing rejects negative sell_price_amount'
);

-- T7: bulk_apply_shop_markup updates unlocked listing and skips locked listing
SELECT pg_temp.act_as((SELECT email_admin_a FROM _shop_wsp_ctx));
SELECT is(
  public.bulk_apply_shop_markup(
    (SELECT dropship_shop_a FROM _shop_wsp_ctx),
    10.00,
    'percentage',
    'sell_price',
    ARRAY[(SELECT listing_a_unlocked FROM _shop_wsp_ctx)]
  ),
  1,
  'T7a: bulk_apply_shop_markup updates unlocked listing count = 1'
);

SELECT is(
  (SELECT sell_price_amount FROM public.shop_product_listings WHERE id = (SELECT listing_a_unlocked FROM _shop_wsp_ctx)),
  132.0000,
  'T7b: bulk_apply_shop_markup applies 10% over minimum_sell_price_amount (120 -> 132)'
);

SELECT is(
  public.bulk_apply_shop_markup(
    (SELECT fixed_shop_a FROM _shop_wsp_ctx),
    50.00,
    'percentage',
    'sell_price',
    ARRAY[(SELECT listing_a_locked FROM _shop_wsp_ctx)]
  ),
  0,
  'T7c: bulk_apply_shop_markup skips price-locked listing'
);

-- T8: BUG-HUNT: bulk_apply_shop_markup with negative markup driving price < 0 should be rejected
SELECT throws_ok(
  $sql$
    SELECT public.bulk_apply_shop_markup(
      (SELECT dropship_shop_a FROM _shop_wsp_ctx),
      (-200.00)::numeric,
      'percentage'::text,
      'sell_price'::text,
      ARRAY[(SELECT listing_a_unlocked FROM _shop_wsp_ctx)]::bigint[]
    )
  $sql$,
  NULL,
  'T8: BUG-HUNT: bulk_apply_shop_markup rejects markup producing negative sell_price_amount'
);

-- T9: upsert_shop_pricing_rule saves rule and enforces non-negative markup check
SELECT is(
  (SELECT markup_percentage FROM public.upsert_shop_pricing_rule(
    (SELECT dropship_shop_a FROM _shop_wsp_ctx), 15.50, true, true, 5, 12.00
  )),
  15.50,
  'T9a: upsert_shop_pricing_rule persists markup_percentage'
);

SELECT throws_ok(
  format('SELECT public.upsert_shop_pricing_rule(%s, -5.00, false, true, 0, 0)', (SELECT dropship_shop_a FROM _shop_wsp_ctx)),
  NULL,
  'T9b: upsert_shop_pricing_rule rejects negative markup_percentage'
);

-- T10: delete_shop_product_listing cannot delete another tenant's listing (and BUG-HUNT: should return false when 0 rows deleted)
SELECT pg_temp.act_as((SELECT email_admin_a FROM _shop_wsp_ctx));
SELECT is(
  public.delete_shop_product_listing(
    (SELECT listing_b FROM _shop_wsp_ctx),
    (SELECT tenant_a FROM _shop_wsp_ctx)
  ),
  false,
  'T10: BUG-HUNT: delete_shop_product_listing returns false when target listing does not belong to tenant'
);

-- ============================================================================
-- 2b. Customer price tier (shop_customer_group_access.price_tier_code)
-- ============================================================================

SELECT pg_temp.act_as((SELECT email_admin_a FROM _shop_wsp_ctx));
UPDATE public.shop_customer_group_access sca
SET price_tier_code = 'tier1', updated_at = now()
FROM _shop_wsp_ctx ctx
WHERE sca.shop_id = ctx.dropship_shop_a
  AND sca.customer_group_id = ctx.cg_a1;

UPDATE public.shop_customer_group_access sca
SET price_tier_code = NULL, updated_at = now()
FROM _shop_wsp_ctx ctx
WHERE sca.shop_id = ctx.dropship_shop_a
  AND sca.customer_group_id = ctx.cg_a2;

SELECT pg_temp.act_as((SELECT email_cust_a2 FROM _shop_wsp_ctx));
SELECT is(
  (
    SELECT (elem->'sell_price'->>'amount')::numeric
    FROM jsonb_array_elements(
      public.browse_shop_catalog_for_customer(
        (SELECT tenant_a FROM _shop_wsp_ctx),
        (SELECT dropship_shop_a_slug FROM _shop_wsp_ctx)
      )->'data'
    ) elem
    WHERE (elem->>'listing_id')::bigint = (SELECT listing_a_unlocked FROM _shop_wsp_ctx)
    LIMIT 1
  ),
  132.00,
  'T10b: browse default-tier customer sees list sell_price (132 after T7 markup)'
);

SELECT pg_temp.act_as((SELECT email_cust_a1 FROM _shop_wsp_ctx));
SELECT is(
  (
    SELECT (elem->'sell_price'->>'amount')::numeric
    FROM jsonb_array_elements(
      public.browse_shop_catalog_for_customer(
        (SELECT tenant_a FROM _shop_wsp_ctx),
        (SELECT dropship_shop_a_slug FROM _shop_wsp_ctx)
      )->'data'
    ) elem
    WHERE (elem->>'listing_id')::bigint = (SELECT listing_a_unlocked FROM _shop_wsp_ctx)
    LIMIT 1
  ),
  120.00,
  'T10c: browse tier1 customer sees minimum tier sell_price (120)'
);

SELECT is(
  (
    SELECT (public.get_shop_catalog_product_for_customer(
      (SELECT tenant_a FROM _shop_wsp_ctx),
      (SELECT dropship_shop_a_slug FROM _shop_wsp_ctx),
      (SELECT product_a FROM _shop_wsp_ctx),
      (SELECT listing_a_unlocked FROM _shop_wsp_ctx)
    )->'data'->'minimum_sell_price_amount')::numeric
  ),
  120.00,
  'T10d: get_shop_catalog_product_for_customer still exposes floor for dropship'
);

-- ============================================================================
-- 3. Listing Visibility per Customer Group (ShopAccessMatrixPage.vue)
-- ============================================================================

-- T11: set_shop_listing_group_visibility hides listing for CG A1, leaves CG A2 visible, and rejects non-dropship shop
SELECT pg_temp.act_as((SELECT email_admin_a FROM _shop_wsp_ctx));
SELECT is(
  (public.set_shop_listing_group_visibility(
    (SELECT dropship_shop_a FROM _shop_wsp_ctx),
    (SELECT cg_a1 FROM _shop_wsp_ctx),
    (SELECT listing_a_unlocked FROM _shop_wsp_ctx),
    false
  )->>'is_visible')::boolean,
  false,
  'T11a: set_shop_listing_group_visibility hides listing for CG A1'
);

SELECT is(
  (
    SELECT (elem->>'is_visible')::boolean
    FROM jsonb_array_elements(
      public.list_shop_listing_group_visibility(
        (SELECT dropship_shop_a FROM _shop_wsp_ctx),
        (SELECT cg_a1 FROM _shop_wsp_ctx)
      )->'data'
    ) elem
    WHERE (elem->>'listing_id')::bigint = (SELECT listing_a_unlocked FROM _shop_wsp_ctx)
  ),
  false,
  'T11b: list_shop_listing_group_visibility reflects is_visible = false for CG A1'
);

SELECT is(
  (
    SELECT (elem->>'is_visible')::boolean
    FROM jsonb_array_elements(
      public.list_shop_listing_group_visibility(
        (SELECT dropship_shop_a FROM _shop_wsp_ctx),
        (SELECT cg_a2 FROM _shop_wsp_ctx)
      )->'data'
    ) elem
    WHERE (elem->>'listing_id')::bigint = (SELECT listing_a_unlocked FROM _shop_wsp_ctx)
  ),
  true,
  'T11c: list_shop_listing_group_visibility keeps is_visible = true for CG A2'
);

SELECT throws_ok(
  format(
    'SELECT public.set_shop_listing_group_visibility(%s, %s, %s, false)',
    (SELECT fixed_shop_a FROM _shop_wsp_ctx),
    (SELECT cg_a1 FROM _shop_wsp_ctx),
    (SELECT listing_a_locked FROM _shop_wsp_ctx)
  ),
  'listing visibility is only for dropship shops',
  'T11d: set_shop_listing_group_visibility rejects non-dropship shop'
);

-- T12: BUG-HUNT: set_shop_listing_group_visibility must reject customer_group_id belonging to another tenant
SELECT throws_ok(
  format(
    'SELECT public.set_shop_listing_group_visibility(%s, %s, %s, false)',
    (SELECT dropship_shop_a FROM _shop_wsp_ctx),
    (SELECT cg_b1 FROM _shop_wsp_ctx),
    (SELECT listing_a_unlocked FROM _shop_wsp_ctx)
  ),
  NULL,
  'T12: BUG-HUNT: set_shop_listing_group_visibility rejects cross-tenant customer_group_id'
);

-- T13: browse_shop_catalog_for_customer hides listing from CG A1 but shows to CG A2
SELECT pg_temp.act_as((SELECT email_cust_a1 FROM _shop_wsp_ctx));
SELECT is(
  (
    SELECT count(*)::int
    FROM jsonb_array_elements(
      public.browse_shop_catalog_for_customer(
        (SELECT tenant_a FROM _shop_wsp_ctx),
        (SELECT dropship_shop_a_slug FROM _shop_wsp_ctx)
      )->'data'
    ) elem
    WHERE (elem->>'product_id')::bigint = (SELECT product_a FROM _shop_wsp_ctx)
  ),
  0,
  'T13a: browse_shop_catalog_for_customer hides listing from CG A1'
);

SELECT pg_temp.act_as((SELECT email_cust_a2 FROM _shop_wsp_ctx));
SELECT is(
  (
    SELECT count(*)::int
    FROM jsonb_array_elements(
      public.browse_shop_catalog_for_customer(
        (SELECT tenant_a FROM _shop_wsp_ctx),
        (SELECT dropship_shop_a_slug FROM _shop_wsp_ctx)
      )->'data'
    ) elem
    WHERE (elem->>'product_id')::bigint = (SELECT product_a FROM _shop_wsp_ctx)
  ),
  1,
  'T13b: browse_shop_catalog_for_customer shows listing to CG A2'
);

-- T14: BUG-HUNT: search_shop_catalog_for_customer must NOT leak hidden listing to CG A1
SELECT pg_temp.act_as((SELECT email_cust_a1 FROM _shop_wsp_ctx));
SELECT is(
  (
    SELECT count(*)::int
    FROM jsonb_array_elements(
      public.search_shop_catalog_for_customer(
        (SELECT tenant_a FROM _shop_wsp_ctx),
        (SELECT product_a_name FROM _shop_wsp_ctx)
      )->'data'
    ) elem
    WHERE (elem->>'shop_id')::bigint = (SELECT dropship_shop_a FROM _shop_wsp_ctx)
      AND (elem->>'product_id')::bigint = (SELECT product_a FROM _shop_wsp_ctx)
  ),
  0,
  'T14: BUG-HUNT: search_shop_catalog_for_customer excludes listing hidden from CG A1'
);

-- T15: BUG-HUNT: add_to_shop_cart (9-arg) must reject adding a hidden listing for CG A1
SELECT pg_temp.act_as((SELECT email_cust_a1 FROM _shop_wsp_ctx));
SELECT throws_ok(
  format(
    'SELECT public.add_to_shop_cart(p_shop_id := %s, p_product_id := %s, p_quantity := 1, p_listing_id := %s)',
    (SELECT dropship_shop_a FROM _shop_wsp_ctx),
    (SELECT product_a FROM _shop_wsp_ctx),
    (SELECT listing_a_unlocked FROM _shop_wsp_ctx)
  ),
  'product not available for this customer',
  'T15: BUG-HUNT: add_to_shop_cart (9-arg) rejects hidden dropship listing for CG A1'
);

SELECT * FROM finish();

ROLLBACK;
