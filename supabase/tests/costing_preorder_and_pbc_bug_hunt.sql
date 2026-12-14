-- Group B5: Preorder & Product-Based Costing SQL Bug-Hunt Suite
-- Covers:
--   1. Landed cost per unit, FX rate application, weight/cargo freight allocation,
--      auxiliary fee tiers, item-type surcharges, margin/markup rules, and BDT 0/5 rounding.
--   2. Product-based costing modes (landed_cost_plus, gbp_vat_then_profit) & summary rollups.
--   3. Constraints, normalization triggers, and cascade recalculations.
--   4. Role-scoped access (anon, customer, staff, admin, assigned viewer, cross-tenant).
--   5. BUG-HUNT assertions for suspected security & calculation bugs.
--
-- Note: No shared-preview token table/RPC exists in supabase/schemas/costing/ or public.sql;
-- viewer access is enforced via costing_file_viewers + memberships.is_active/role + file status.

BEGIN;

SELECT plan(44);

CREATE TEMP TABLE costing_tc_ctx (
  t_a             bigint,
  t_b             bigint,
  cg_a            bigint,
  cg_b            bigint,
  m_viewer_a      bigint,
  m_viewer_b      bigint,
  m_staff_a       bigint,
  curr_gbp_id     bigint,
  curr_bdt_id     bigint,
  cf_id           bigint,
  cf_item_low_id  bigint,
  cf_item_high_id bigint,
  pbc_file_id     bigint,
  pbc_item_1_id   bigint,
  pbc_item_2_id   bigint
);

GRANT SELECT ON costing_tc_ctx TO authenticated, anon;

CREATE OR REPLACE FUNCTION pg_temp._set_auth(p_uid uuid, p_email text)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_uid::text,
      'email', p_email,
      'role', 'authenticated',
      'user_metadata', jsonb_build_object('email_verified', true)
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp._set_anon()
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', 'anon', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
END;
$$;

-- Seed isolated fixtures as postgres
DO $$
DECLARE
  v_t_a          bigint;
  v_t_b          bigint;
  v_cg_a         bigint;
  v_cg_b         bigint;
  v_m_viewer_a   bigint;
  v_m_viewer_b   bigint;
  v_m_staff_a    bigint;
  v_curr_gbp_id  bigint;
  v_curr_bdt_id  bigint;
  v_cf_id        bigint;
  v_item_low     bigint;
  v_item_high    bigint;
  v_pbc_file_id  bigint;
  v_pbc_item_1   bigint;
  v_pbc_item_2   bigint;

  v_u_admin_a    uuid := '20000000-0000-0000-0000-000000000001';
  v_u_staff_a    uuid := '20000000-0000-0000-0000-000000000002';
  v_u_viewer_a   uuid := '20000000-0000-0000-0000-000000000003';
  v_u_viewer_un  uuid := '20000000-0000-0000-0000-000000000004';
  v_u_cust_a1    uuid := '20000000-0000-0000-0000-000000000005';
  v_u_cust_a2    uuid := '20000000-0000-0000-0000-000000000006';
  v_u_admin_b    uuid := '20000000-0000-0000-0000-000000000007';
BEGIN
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_u_admin_a,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin_a@costing.test',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_staff_a,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'staff_a@costing.test',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_viewer_a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'viewer_a@costing.test', 'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_viewer_un,'00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'viewer_un@costing.test','x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_cust_a1,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'cust_a1@costing.test',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_cust_a2,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'cust_a2@costing.test',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()),
    (v_u_admin_b,  '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin_b@costing.test',  'x', now(), '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('Costing Tenant A', 'costing-tc-a', true)
  RETURNING id INTO v_t_a;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('Costing Tenant B', 'costing-tc-b', true)
  RETURNING id INTO v_t_b;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_a, 'Costing CG A', true)
  RETURNING id INTO v_cg_a;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, customer_group_id, name, phone, is_active)
  VALUES (v_t_a, 'customer', v_cg_a, v_cg_a, 'Costing Profile A', '01700000000', true);

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_t_b, 'Costing CG B', true)
  RETURNING id INTO v_cg_b;

  -- owner satisfies is_network_owner -> is_tenant_admin -> can_admin_manage_costing_file
  -- admin satisfies is_tenant_staff -> can_staff_access_costing_file (not is_tenant_admin)
  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES
    (v_t_a, 'admin_a@costing.test',  'owner', true),
    (v_t_b, 'admin_b@costing.test',  'owner', true),
    (v_t_a, 'viewer_un@costing.test','viewer', true);

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES (v_t_a, 'shop_order_mgmt', true)
  ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_a, 'staff_a@costing.test', 'staff', true)
  RETURNING id INTO v_m_staff_a;

  PERFORM pg_temp._set_auth(v_u_admin_a, 'admin_a@costing.test');
  PERFORM public.upsert_membership_grant(v_m_staff_a, 'shop_order_mgmt', 'view', 'allow');
  RESET ROLE;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_a, 'viewer_a@costing.test', 'viewer', true)
  RETURNING id INTO v_m_viewer_a;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_t_b, 'viewer_b@costing.test', 'viewer', true)
  RETURNING id INTO v_m_viewer_b;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES
    (v_cg_a, 'Cust A1', 'cust_a1@costing.test', 'staff', true),
    (v_cg_a, 'Cust A2', 'cust_a2@costing.test', 'staff', true);

  SELECT id INTO v_curr_gbp_id FROM public.global_currencies WHERE code = 'GBP' LIMIT 1;
  IF v_curr_gbp_id IS NULL THEN
    INSERT INTO public.global_currencies (code, name, symbol) VALUES ('GBP', 'British Pound', '£') RETURNING id INTO v_curr_gbp_id;
  END IF;

  SELECT id INTO v_curr_bdt_id FROM public.global_currencies WHERE code = 'BDT' LIMIT 1;
  IF v_curr_bdt_id IS NULL THEN
    INSERT INTO public.global_currencies (code, name, symbol) VALUES ('BDT', 'Bangladeshi Taka', '৳') RETURNING id INTO v_curr_bdt_id;
  END IF;

  -- Seed a preorder costing file as admin_a
  INSERT INTO public.costing_files (
    tenant_id, customer_group_id, name, market,
    cargo_rate_1kg, cargo_rate_2kg, conversion_rate, admin_profit_rate,
    status, created_by_email
  )
  VALUES (
    v_t_a, v_cg_a, 'Preorder Costing 1', ' uk ',
    8.00, 12.00, 150.00, 20.00,
    'draft', 'admin_a@costing.test'
  )
  RETURNING id INTO v_cf_id;

  -- Low-value item (<= 10 GBP base -> aux=0, uses cargo_rate_1kg=8.00)
  -- web=8.00, deliv=1.50 => base=9.50 <= 10 => aux=0 => item_price=9.50
  -- weight=500g => freight = 0.5 * 8.00 = 4.00 => costing_gbp = 13.50
  -- costing_bdt = round_0_5(13.50 * 150 = 2025) = 2025
  -- offer_bdt = round_0_5(2025 * 1.20 = 2430) = 2430
  INSERT INTO public.costing_file_items (
    costing_file_id, website_url, quantity,
    product_weight, package_weight, price_in_web_gbp, delivery_price_gbp,
    created_by_email
  )
  VALUES (
    v_cf_id, 'https://example.com/low', 2,
    400, 100, 8.00, 1.50,
    'admin_a@costing.test'
  )
  RETURNING id INTO v_item_low;

  -- High-value item (> 100 GBP base -> aux=2+ceil((125-100)/50)=3.00, uses cargo_rate_2kg=12.00)
  -- web=120.00, deliv=5.00 => base=125.00 => aux=3.00 => item_price=128.00
  -- weight=250g => freight = 0.25 * 12.00 = 3.00 => costing_gbp = 131.00
  -- costing_bdt = round_0_5(131.00 * 150 = 19650) = 19650
  -- offer_bdt = round_0_5(19650 * 1.20 = 23580) = 23580
  INSERT INTO public.costing_file_items (
    costing_file_id, website_url, quantity,
    product_weight, package_weight, price_in_web_gbp, delivery_price_gbp,
    created_by_email
  )
  VALUES (
    v_cf_id, 'https://example.com/high', 1,
    200, 50, 120.00, 5.00,
    'admin_a@costing.test'
  )
  RETURNING id INTO v_item_high;

  -- Seed a product-based costing file
  INSERT INTO public.product_based_costing_files (
    tenant_id, customer_group_id, name,
    cargo_rate_kg_gbp, profit_rate, conversion_rate, vat_rate,
    offer_pricing_mode, status,
    buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
  )
  VALUES (
    v_t_a, v_cg_a, 'PBC File A',
    10.00, 25.00, 140.00, 20.00,
    'landed_cost_plus', 'pending',
    v_curr_gbp_id, 'GBP', v_curr_bdt_id, 'BDT'
  )
  RETURNING id INTO v_pbc_file_id;

  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, name, quantity,
    price_gbp, product_weight, package_weight, sort_order
  )
  VALUES (
    v_pbc_file_id, 'PBC Item 1', 3,
    10.00, 400, 100, 1
  )
  RETURNING id INTO v_pbc_item_1;

  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, name, quantity,
    price_gbp, product_weight, package_weight, is_offer_price_manual, offer_price, sort_order
  )
  VALUES (
    v_pbc_file_id, 'PBC Item 2', 2,
    20.00, 0, 0, true, 5001, 2
  )
  RETURNING id INTO v_pbc_item_2;

  INSERT INTO costing_tc_ctx VALUES (
    v_t_a, v_t_b, v_cg_a, v_cg_b,
    v_m_viewer_a, v_m_viewer_b, v_m_staff_a,
    v_curr_gbp_id, v_curr_bdt_id,
    v_cf_id, v_item_low, v_item_high,
    v_pbc_file_id, v_pbc_item_1, v_pbc_item_2
  );
END;
$$;

-- =========================================================================
-- SECTION 1: Costing Math, FX, Freight Allocation & Rounding (Tests 1-11)
-- =========================================================================

-- 1. Auxiliary fee tiers
SELECT is(
  ARRAY[
    public.calculate_costing_auxiliary_price_gbp(10.00, 0.00),
    public.calculate_costing_auxiliary_price_gbp(10.01, 0.00),
    public.calculate_costing_auxiliary_price_gbp(100.00, 0.00),
    public.calculate_costing_auxiliary_price_gbp(100.01, 0.00),
    public.calculate_costing_auxiliary_price_gbp(150.00, 0.00),
    public.calculate_costing_auxiliary_price_gbp(150.01, 0.00)
  ],
  ARRAY[0::numeric, 2::numeric, 2::numeric, 3.00::numeric, 3.00::numeric, 4.00::numeric],
  'T01: calculate_costing_auxiliary_price_gbp tier thresholds (<=10, <=100, >100 per 50 GBP)'
);

-- 2. Item type surcharge
SELECT is(
  ARRAY[
    public.calculate_costing_item_type_surcharge_gbp('watch'),
    public.calculate_costing_item_type_surcharge_gbp(' Perfume '),
    public.calculate_costing_item_type_surcharge_gbp('shoes'),
    public.calculate_costing_item_type_surcharge_gbp(NULL)
  ],
  ARRAY[3::numeric, 3::numeric, 0::numeric, 0::numeric],
  'T02: calculate_costing_item_type_surcharge_gbp applies 3 GBP for watch/perfume only'
);

-- 3. BDT 0/5 upward rounding
SELECT is(
  ARRAY[
    public.round_bdt_up_to_zero_or_five(0),
    public.round_bdt_up_to_zero_or_five(100.00),
    public.round_bdt_up_to_zero_or_five(100.01),
    public.round_bdt_up_to_zero_or_five(104.00),
    public.round_bdt_up_to_zero_or_five(105.00),
    public.round_bdt_up_to_zero_or_five(105.01)
  ],
  ARRAY[0, 100, 105, 105, 105, 110],
  'T03: round_bdt_up_to_zero_or_five rounds fractional and non-5 multiples up to 0 or 5'
);

-- 4. Low-value preorder item calculation (cargo_rate_1kg, aux=0)
SELECT is(
  (SELECT row(auxiliary_price_gbp, item_price_gbp, cargo_rate, costing_price_gbp, costing_price_bdt, offer_price_bdt)::text
   FROM public.costing_file_items WHERE id = (SELECT cf_item_low_id FROM costing_tc_ctx)),
  '(0.00,9.50,8.00,13.50,2025,2430)',
  'T04: Preorder low-value item uses cargo_rate_1kg, 0 aux, weight freight, FX, and profit markup'
);

-- 5. High-value preorder item calculation (cargo_rate_2kg, aux=3.00)
SELECT is(
  (SELECT row(auxiliary_price_gbp, item_price_gbp, cargo_rate, costing_price_gbp, costing_price_bdt, offer_price_bdt)::text
   FROM public.costing_file_items WHERE id = (SELECT cf_item_high_id FROM costing_tc_ctx)),
  '(3.00,128.00,12.00,131.00,19650,23580)',
  'T05: Preorder high-value item uses cargo_rate_2kg, tiered aux, weight freight, FX, and profit markup'
);

-- 6. Market normalization & completed->po_placed status normalization
SELECT is(
  (SELECT market FROM public.costing_files WHERE id = (SELECT cf_id FROM costing_tc_ctx)),
  'UK',
  'T06: normalize_costing_file_market trims and uppercases market'
);

-- 7. Manual cargo_rate_is_manual & offer_price_override_bdt + cascade on conversion_rate change
DO $$
DECLARE
  v_cf_id bigint := (SELECT cf_id FROM costing_tc_ctx);
  v_low_id bigint := (SELECT cf_item_low_id FROM costing_tc_ctx);
BEGIN
  UPDATE public.costing_file_items
  SET cargo_rate_is_manual = true, cargo_rate = 10.00, offer_price_override_bdt = 3333
  WHERE id = v_low_id;

  -- Update conversion_rate from 150 to 160 on parent file -> should cascade recalculate items
  -- New costing_gbp = 9.50 + 0.5*10.00 = 14.50; costing_bdt = 14.50*160 = 2320; offer_price_bdt keeps override 3333
  UPDATE public.costing_files
  SET conversion_rate = 160.00
  WHERE id = v_cf_id;
END;
$$;

SELECT is(
  (SELECT row(cargo_rate, costing_price_gbp, costing_price_bdt, offer_price_bdt)::text
   FROM public.costing_file_items WHERE id = (SELECT cf_item_low_id FROM costing_tc_ctx)),
  '(10.00,14.50,2320,3333)',
  'T07: Manual cargo_rate, offer_price_override_bdt, and parent conversion_rate cascade recalculation'
);

-- 8. BUG-HUNT: update_costing_file_item_offer overrides are clobbered by BEFORE UPDATE trigger
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000001', 'admin_a@costing.test');

SELECT results_eq(
  $$
    SELECT costing_price_gbp, costing_price_bdt, offer_price_bdt
    FROM public.update_costing_file_item_offer(
      (SELECT cf_item_high_id FROM costing_tc_ctx),
      NULL, NULL, NULL,
      999.00, 99995, 111111
    )
  $$,
  $$ VALUES (999.00::numeric(12,2), 99995::integer, 111111::integer) $$,
  -- BUG-HUNT: update_costing_file_item_offer accepts p_costing_price_gbp and p_costing_price_bdt overrides,
  -- but trg_costing_file_items_apply_calculations (BEFORE UPDATE) unconditionally overwrites them.
  'T08 [BUG-HUNT]: update_costing_file_item_offer preserves explicit costing_price_gbp & costing_price_bdt overrides'
);

-- 9. Product-based costing: landed_cost_plus mode
-- price=10, weight=500g, cargo=10 => unit_cost_gbp=15.00, fx=140 => unit_cost_bdt=2100, profit=25% => 2625
SELECT is(
  public.pbc_calculated_offer_price_bdt(10.00, 400, 100, 10.00, 140.00, 25.00, 20.00, 'landed_cost_plus'),
  2625::numeric,
  'T09: pbc_calculated_offer_price_bdt landed_cost_plus computes landed GBP->BDT + profit + 0/5 rounding'
);

-- 10. Product-based costing: gbp_vat_then_profit mode
-- price=10, vat=20% => 12; cargo on 500g at 10 => 5; landed GBP=17; fx=140 => 2380; profit 25% => 2975
SELECT is(
  public.pbc_calculated_offer_price_bdt(10.00, 400, 100, 10.00, 140.00, 25.00, 20.00, 'gbp_vat_then_profit'),
  2975::numeric,
  'T10: pbc_calculated_offer_price_bdt gbp_vat_then_profit applies VAT, then cargo, FX, and profit on BDT'
);

-- Same screen fixture: £20, VAT 20%, 600g, cargo 10, FX 150, profit 10% => 4950
SELECT is(
  public.pbc_calculated_offer_price_bdt(20.00, 500, 100, 10.00, 150.00, 10.00, 20.00, 'gbp_vat_then_profit'),
  4950::numeric,
  'T10b: VAT-then-profit screen example matches SQL'
);

-- 11. get_product_based_costing_file_summary totals & manual offer 0/5 rounding & incomplete line count
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000001', 'admin_a@costing.test');
SELECT is(
  (SELECT jsonb_build_object(
    'line_count', s->'line_count',
    'total_quantity', s->'total_quantity',
    'goods_cost_gbp', s->'goods_cost_gbp',
    'cargo_weight_kg', s->'cargo_weight_kg',
    'cargo_cost_gbp', s->'cargo_cost_gbp',
    'incomplete_line_count', s->'incomplete_line_count',
    'total_offer_price_bdt', s->'total_offer_price_bdt'
  )
   FROM public.get_product_based_costing_file_summary((SELECT pbc_file_id FROM costing_tc_ctx)) s),
  jsonb_build_object(
    'line_count', 2,
    'total_quantity', 5,
    'goods_cost_gbp', 70.00,
    'cargo_weight_kg', 1.5000000000000000,
    'cargo_cost_gbp', 15.0000000000000000,
    'incomplete_line_count', 1,
    'total_offer_price_bdt', 3*2625 + 2*5005
  ),
  'T11: get_product_based_costing_file_summary aggregates goods, cargo, incomplete lines, and rounds manual offer 5001->5005'
);

-- =========================================================================
-- SECTION 2: Data Integrity & Constraint Checks (Tests 12-16)
-- =========================================================================

-- Reset role to postgres for DDL/constraint checks
RESET ROLE;

-- 12. costing_file_items rejects quantity <= 0
SELECT throws_ok(
  $$ INSERT INTO public.costing_file_items (costing_file_id, website_url, quantity)
     VALUES ((SELECT cf_id FROM costing_tc_ctx), 'https://example.com/q0', 0) $$,
  '23514', NULL,
  'T12: costing_file_items rejects quantity <= 0'
);

-- 13. costing_file_items rejects negative price_in_web_gbp
SELECT throws_ok(
  $$ INSERT INTO public.costing_file_items (costing_file_id, website_url, quantity, price_in_web_gbp)
     VALUES ((SELECT cf_id FROM costing_tc_ctx), 'https://example.com/neg', 1, -1.00) $$,
  '23514', NULL,
  'T13: costing_file_items rejects negative price_in_web_gbp'
);

-- 14. costing_files rejects cross-tenant customer_group_id
SELECT throws_ok(
  $$ INSERT INTO public.costing_files (tenant_id, customer_group_id, name)
     VALUES ((SELECT t_a FROM costing_tc_ctx), (SELECT cg_b FROM costing_tc_ctx), 'Cross Tenant CG') $$,
  'P0001', NULL,
  'T14: validate_costing_file_customer_group rejects customer_group_id from another tenant'
);

-- 15. product_based_costing_items rejects quantity <= 0 and a negative price
SELECT throws_ok(
  $$ INSERT INTO public.product_based_costing_items (product_based_costing_file_id, name, quantity, price_gbp)
     VALUES ((SELECT pbc_file_id FROM costing_tc_ctx), 'Zero PBC', 0, 1.00) $$,
  '23514', NULL,
  'T15: product_based_costing_items rejects quantity <= 0'
);

SELECT throws_ok(
  $$ INSERT INTO public.product_based_costing_items (product_based_costing_file_id, name, quantity, price_gbp)
     VALUES ((SELECT pbc_file_id FROM costing_tc_ctx), 'Neg Price PBC', 1, -10.00) $$,
  '23514', NULL,
  'T15b: product_based_costing_items rejects a negative price_gbp'
);

-- 16. normalize_costing_file_status_po_placed rewrites 'completed' -> 'po_placed'
SELECT results_eq(
  $$
    INSERT INTO public.costing_files (tenant_id, customer_group_id, name, status)
    VALUES ((SELECT t_a FROM costing_tc_ctx), (SELECT cg_a FROM costing_tc_ctx), 'Completed File', 'completed')
    RETURNING status::text
  $$,
  $$ VALUES ('po_placed') $$,
  'T16: normalize_costing_file_status_po_placed normalizes completed to po_placed'
);

-- =========================================================================
-- SECTION 3: Anon & Cross-Tenant Isolation (Tests 17-21)
-- =========================================================================

-- 17. Anon cannot read costing_files via table or RPC
SELECT pg_temp._set_anon();
SELECT is(
  (SELECT count(*)::int FROM public.costing_files),
  0,
  'T17: anon sees 0 rows in costing_files'
);

-- 18. Anon cannot create costing_file via SECURITY DEFINER RPC
SELECT throws_ok(
  $$ SELECT * FROM public.create_costing_file(
       (SELECT t_a FROM costing_tc_ctx),
       (SELECT cg_a FROM costing_tc_ctx),
       'Anon File', 'UK'
     ) $$,
  'P0001', NULL,
  'T18: anon cannot call create_costing_file'
);

-- 19. Anon cannot read product_based_costing_files via get_product_based_costing_file_details_bundle
SELECT throws_ok(
  $$ SELECT public.get_product_based_costing_file_details_bundle((SELECT pbc_file_id FROM costing_tc_ctx)) $$,
  'P0001', NULL,
  'T19: anon blocked from get_product_based_costing_file_details_bundle'
);

-- 20. Cross-tenant Admin B cannot view Tenant A costing file or items
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000007', 'admin_b@costing.test');
SELECT is(
  (SELECT count(*)::int FROM public.get_costing_file_by_id((SELECT cf_id FROM costing_tc_ctx))),
  0,
  'T20: Cross-tenant admin_b cannot view Tenant A costing file via get_costing_file_by_id'
);

-- 21. Cross-tenant Admin B cannot update Tenant A costing file pricing
SELECT is(
  (SELECT count(*)::int FROM public.update_costing_file_pricing((SELECT cf_id FROM costing_tc_ctx), 1, 1, 100, 10)),
  0,
  'T21: Cross-tenant admin_b cannot update Tenant A costing file pricing'
);

-- =========================================================================
-- SECTION 4: Role-Scoped Preorder Costing Workflow (Tests 22-28)
-- =========================================================================

-- 22. Customer A1 creates a draft costing file and adds an item
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000005', 'cust_a1@costing.test');

-- 22a. BUG-HUNT: 4-arg create_costing_file(t_id, cg_id, name, market) fails with ambiguous column "id"
SELECT lives_ok(
  $$ SELECT * FROM public.create_costing_file(
       (SELECT t_a FROM costing_tc_ctx),
       (SELECT cg_a FROM costing_tc_ctx),
       'Customer Draft 4arg', 'UK'
     ) $$,
  -- BUG-HUNT: 4-arg create_costing_file in supabase/schemas/costing/03_rpcs.sql:340 has unqualified RETURNING id, name, ...
  -- which conflicts with RETURNS TABLE OUT parameters (SQLSTATE 42702).
  'T22a [BUG-HUNT]: 4-arg create_costing_file succeeds without ambiguous column error'
);

DO $$
DECLARE
  v_cust_cf_id bigint;
  v_cust_item_id bigint;
BEGIN
  SELECT id INTO v_cust_cf_id
  FROM public.create_costing_file(
    (SELECT cg_a FROM costing_tc_ctx),
    'UK',
    'Customer Draft 1',
    'draft',
    (SELECT t_a FROM costing_tc_ctx)
  );

  SELECT id INTO v_cust_item_id
  FROM public.create_costing_file_item_request(v_cust_cf_id, 'https://example.com/c1', 3, NULL::text);

  PERFORM set_config('costing.cust_cf_id', v_cust_cf_id::text, true);
  PERFORM set_config('costing.cust_item_id', v_cust_item_id::text, true);
END;
$$;

SELECT ok(
  nullif(current_setting('costing.cust_cf_id', true), '') IS NOT NULL
  AND nullif(current_setting('costing.cust_item_id', true), '') IS NOT NULL,
  'T22b: Customer A1 can create draft costing file (5-arg) and add item request'
);

-- 23. BUG-HUNT: Customer A2 (not creator) using 4-arg create_costing_file_item_request
-- 3-arg requires cf.created_by_email = current_user_email(), but 4-arg omits that check.
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000006', 'cust_a2@costing.test');
SELECT is(
  (SELECT count(*)::int FROM public.create_costing_file_item_request(
    current_setting('costing.cust_cf_id')::bigint,
    'https://example.com/c2-sneak',
    1,
    'watch'
  )),
  0,
  -- BUG-HUNT: 4-arg create_costing_file_item_request omits created_by_email = current_user_email() check present in 3-arg overload.
  'T23 [BUG-HUNT]: Non-creator customer A2 cannot insert into A1 draft via 4-arg create_costing_file_item_request'
);

-- 24. Customer A1 cannot update pricing/enrichment fields in draft
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000005', 'cust_a1@costing.test');
SELECT throws_ok(
  $$ UPDATE public.costing_file_items
     SET price_in_web_gbp = 1.00
     WHERE id = current_setting('costing.cust_item_id')::bigint $$,
  'P0001', NULL,
  'T24: Customer cannot update price_in_web_gbp in draft (enforce_costing_file_item_update_rules)'
);

-- 25. Customer A1 submits draft -> customer_submitted, but cannot jump to offered
SELECT is(
  (SELECT status::text FROM public.update_costing_file_status(current_setting('costing.cust_cf_id')::bigint, 'customer_submitted')),
  'customer_submitted',
  'T25a: Customer can submit draft -> customer_submitted'
);

SELECT is(
  (SELECT count(*)::int FROM public.update_costing_file_status(current_setting('costing.cust_cf_id')::bigint, 'offered')),
  0,
  'T25b: Customer cannot transition costing file to offered'
);

-- 26. Staff A can move customer_submitted -> in_review and enrich item, but cannot update offer_price_bdt
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000002', 'staff_a@costing.test');

SELECT is(
  (SELECT status::text FROM public.update_costing_file_status(current_setting('costing.cust_cf_id')::bigint, 'in_review')),
  'in_review',
  'T26a: Staff can transition customer_submitted -> in_review'
);

SELECT throws_ok(
  $$ UPDATE public.costing_file_items
     SET offer_price_override_bdt = 500
     WHERE id = (SELECT cf_item_low_id FROM costing_tc_ctx) $$,
  'P0001', NULL,
  'T26b: Staff can update enrichment fields only (blocked from offer_price_override_bdt)'
);

-- 27. Staff A cannot grant costing file viewer (admin only)
SELECT is(
  (SELECT count(*)::int FROM public.grant_costing_file_viewer(
    (SELECT cf_id FROM costing_tc_ctx),
    (SELECT m_viewer_a FROM costing_tc_ctx)
  )),
  0,
  'T27: Staff cannot grant costing_file_viewer (admin only)'
);

-- 28. Customer A1 can accept item & set customer_profit_rate when file is offered
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000001', 'admin_a@costing.test');
SELECT is(
  (SELECT status::text FROM public.update_costing_file_status(current_setting('costing.cust_cf_id')::bigint, 'offered')),
  'offered',
  'T28a: Admin transitions file to offered'
);

SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000005', 'cust_a1@costing.test');
SELECT is(
  (SELECT status::text FROM public.update_costing_file_item_status(current_setting('costing.cust_item_id')::bigint, 'accepted')),
  'accepted',
  'T28b: Customer can accept item when file is offered'
);

-- =========================================================================
-- SECTION 5: Viewer Access Enforcement (Tests 29-33)
-- =========================================================================

-- 29. Admin A grants viewer_a; cannot grant cross-tenant viewer_b
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000001', 'admin_a@costing.test');

SELECT is(
  (SELECT count(*)::int FROM public.grant_costing_file_viewer(
    (SELECT cf_id FROM costing_tc_ctx),
    (SELECT m_viewer_a FROM costing_tc_ctx)
  )),
  1,
  'T29a: Admin A can grant active viewer_a on Tenant A file'
);

SELECT is(
  (SELECT count(*)::int FROM public.grant_costing_file_viewer(
    (SELECT cf_id FROM costing_tc_ctx),
    (SELECT m_viewer_b FROM costing_tc_ctx)
  )),
  0,
  'T29b: Admin A cannot grant cross-tenant viewer_b on Tenant A file'
);

-- 30. Assigned viewer_a CANNOT view file while status is 'draft'
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000003', 'viewer_a@costing.test');
SELECT is(
  (SELECT count(*)::int FROM public.get_costing_file_by_id((SELECT cf_id FROM costing_tc_ctx))),
  0,
  'T30: Assigned viewer cannot view costing file while status is draft'
);

-- 31. Admin A moves file to po_placed -> assigned viewer_a CAN view file & items; unassigned viewer CANNOT
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000001', 'admin_a@costing.test');
SELECT is(
  (SELECT status::text FROM public.update_costing_file_status((SELECT cf_id FROM costing_tc_ctx), 'po_placed')),
  'po_placed',
  'T31a: Admin A transitions file to po_placed'
);

SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000003', 'viewer_a@costing.test');
SELECT is(
  (SELECT count(*)::int FROM public.list_costing_file_items((SELECT cf_id FROM costing_tc_ctx))),
  2,
  'T31b: Assigned active viewer CAN view costing file items once status is po_placed'
);

SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000004', 'viewer_un@costing.test');
SELECT is(
  (SELECT count(*)::int FROM public.get_costing_file_by_id((SELECT cf_id FROM costing_tc_ctx))),
  0,
  'T31c: Unassigned viewer cannot view po_placed costing file'
);

-- 32. Revoking viewer_a immediately blocks access
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000001', 'admin_a@costing.test');
SELECT count(*) FROM public.revoke_costing_file_viewer((SELECT cf_id FROM costing_tc_ctx), (SELECT m_viewer_a FROM costing_tc_ctx));

SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000003', 'viewer_a@costing.test');
SELECT is(
  (SELECT count(*)::int FROM public.get_costing_file_by_id((SELECT cf_id FROM costing_tc_ctx))),
  0,
  'T32: Revoked viewer can no longer view po_placed costing file'
);

-- =========================================================================
-- SECTION 6: Product-Based Costing Security Bug-Hunts (Tests 33-36)
-- =========================================================================

-- 33. Cross-tenant Admin B gets zeroed summary (no leaked data) from get_product_based_costing_file_summary
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000007', 'admin_b@costing.test');
SELECT ok(
  (SELECT (s->>'line_count')::int = 0 AND (s->>'total_offer_price_bdt')::numeric = 0
   FROM public.get_product_based_costing_file_summary((SELECT pbc_file_id FROM costing_tc_ctx)) s),
  'T33: Cross-tenant admin_b receives zeroed summary (no data leaked) from get_product_based_costing_file_summary'
);

-- 34. BUG-HUNT: recalculate_product_based_costing_file_offer_prices is SECURITY DEFINER with no auth check
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000007', 'admin_b@costing.test');
SELECT throws_ok(
  $$ SELECT public.recalculate_product_based_costing_file_offer_prices((SELECT pbc_file_id FROM costing_tc_ctx)) $$,
  'P0001', NULL,
  -- BUG-HUNT: recalculate_product_based_costing_file_offer_prices is SECURITY DEFINER without SET search_path or tenant auth check.
  'T34 [BUG-HUNT]: Cross-tenant admin_b is blocked from recalculate_product_based_costing_file_offer_prices'
);

-- 35. BUG-HUNT: update_product_based_costing_items_order is SECURITY DEFINER with no auth check
SELECT pg_temp._set_auth('20000000-0000-0000-0000-000000000007', 'admin_b@costing.test');
SELECT throws_ok(
  $$ SELECT public.update_product_based_costing_items_order(
       jsonb_build_array(jsonb_build_object('id', (SELECT pbc_item_1_id FROM costing_tc_ctx), 'sort_order', 999))
     ) $$,
  'P0001', NULL,
  -- BUG-HUNT: update_product_based_costing_items_order is SECURITY DEFINER with no tenant/permission check.
  'T35 [BUG-HUNT]: Cross-tenant admin_b is blocked from update_product_based_costing_items_order'
);

SELECT * FROM finish();
ROLLBACK;
