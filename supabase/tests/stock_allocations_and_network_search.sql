BEGIN;
SELECT plan(60);

-- =========================================================================
-- Test helpers & isolated fixture state
-- =========================================================================
CREATE TEMP TABLE _sans_ctx (
  parent_a bigint,
  child_a1 bigint,
  child_a2 bigint,
  parent_b bigint,
  owner_a_uid uuid,
  owner_a_email text,
  staff_a_limited_uid uuid,
  staff_a_limited_email text,
  staff_a_inactive_uid uuid,
  staff_a_inactive_email text,
  staff_child_a1_uid uuid,
  staff_child_a1_email text,
  owner_b_uid uuid,
  owner_b_email text,
  loc_pickable bigint,
  loc_unpickable bigint,
  prod_alpha bigint,
  prod_beta bigint,
  prod_gamma bigint,
  sh_recv_unassigned bigint,
  sh_recv_child1 bigint,
  sh_recv_child2 bigint,
  sh_draft bigint,
  sh_in_transit bigint,
  sh_archived_draft bigint,
  sh_cancelled bigint,
  sh_b_recv bigint,
  sh_b_draft bigint,
  s_alpha_old bigint,
  s_alpha_new bigint,
  s_alpha_unpickable bigint,
  s_beta_child2 bigint,
  s_gamma bigint,
  s_held bigint,
  s_unsellable bigint,
  s_zero bigint,
  s_archived bigint,
  s_draft_ship bigint,
  s_b bigint,
  bcl_a bigint,
  order_fifo bigint,
  order_fifo_item1 bigint,
  order_closed bigint,
  order_two_lines bigint,
  pbc_file_a bigint,
  pbc_item1 bigint,
  mv_a1 bigint,
  mv_a2 bigint,
  mv_a3 bigint,
  mv_b1 bigint
);
GRANT SELECT ON _sans_ctx TO authenticated, anon;

CREATE OR REPLACE FUNCTION pg_temp.set_actor(p_uid uuid, p_email text, p_tenant_id bigint DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  EXECUTE 'SET LOCAL role = authenticated';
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
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  IF p_tenant_id IS NOT NULL THEN
    PERFORM set_config('request.jwt.claim.tenant_id', p_tenant_id::text, true);
  ELSE
    PERFORM set_config('request.jwt.claim.tenant_id', '', true);
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.set_anon()
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  EXECUTE 'SET LOCAL role = anon';
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.email', '', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
  PERFORM set_config('request.jwt.claim.tenant_id', '', true);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.reset_postgres()
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  EXECUTE 'RESET role';
  PERFORM set_config('request.jwt.claims', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.email', '', true);
  PERFORM set_config('request.jwt.claim.role', '', true);
  PERFORM set_config('request.jwt.claim.tenant_id', '', true);
END;
$$;

DO $$
DECLARE
  v_suffix text := substr(md5(random()::text), 1, 8);
  v_parent_a bigint;
  v_child_a1 bigint;
  v_child_a2 bigint;
  v_parent_b bigint;
  v_owner_a_uid uuid := gen_random_uuid();
  v_owner_a_email text := 'sans-owner-a-' || v_suffix || '@test.local';
  v_staff_lim_uid uuid := gen_random_uuid();
  v_staff_lim_email text := 'sans-staff-lim-' || v_suffix || '@test.local';
  v_staff_inact_uid uuid := gen_random_uuid();
  v_staff_inact_email text := 'sans-staff-inact-' || v_suffix || '@test.local';
  v_staff_c1_uid uuid := gen_random_uuid();
  v_staff_c1_email text := 'sans-staff-c1-' || v_suffix || '@test.local';
  v_owner_b_uid uuid := gen_random_uuid();
  v_owner_b_email text := 'sans-owner-b-' || v_suffix || '@test.local';
  v_loc_pick bigint;
  v_loc_unpick bigint;
  v_prod_alpha bigint;
  v_prod_beta bigint;
  v_prod_gamma bigint;
  v_sh_recv_unassigned bigint;
  v_sh_recv_child1 bigint;
  v_sh_recv_child2 bigint;
  v_sh_draft bigint;
  v_sh_in_transit bigint;
  v_sh_archived_draft bigint;
  v_sh_cancelled bigint;
  v_sh_b_recv bigint;
  v_sh_b_draft bigint;
  v_si_alpha_old bigint;
  v_si_alpha_new bigint;
  v_si_alpha_unpick bigint;
  v_si_beta_child2 bigint;
  v_si_gamma bigint;
  v_si_held bigint;
  v_si_unsellable bigint;
  v_si_zero bigint;
  v_si_archived bigint;
  v_si_draft bigint;
  v_si_b bigint;
  v_s_alpha_old bigint;
  v_s_alpha_new bigint;
  v_s_alpha_unpick bigint;
  v_s_beta_child2 bigint;
  v_s_gamma bigint;
  v_s_held bigint;
  v_s_unsellable bigint;
  v_s_zero bigint;
  v_s_archived bigint;
  v_s_draft bigint;
  v_s_b bigint;
  v_bcl_a bigint;
  v_bdt_id bigint;
  v_shop_a bigint;
  v_order_fifo bigint;
  v_order_fifo_item1 bigint;
  v_order_closed bigint;
  v_order_two_lines bigint;
  v_profile_a bigint;
  v_pbc_file_a bigint;
  v_pbc_item1 bigint;
  v_mv_a1 bigint;
  v_mv_a2 bigint;
  v_mv_a3 bigint;
  v_mv_b1 bigint;
BEGIN
  -- 1. Tenants (parent A, children A1/A2, unrelated parent B)
  ALTER TABLE public.tenants DISABLE TRIGGER USER;
  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('SANS Parent A', 'sans-parent-a-' || v_suffix, true, NULL)
  RETURNING id INTO v_parent_a;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('SANS Child A1', 'sans-child-a1-' || v_suffix, true, v_parent_a)
  RETURNING id INTO v_child_a1;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('SANS Child A2', 'sans-child-a2-' || v_suffix, true, v_parent_a)
  RETURNING id INTO v_child_a2;

  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('SANS Parent B', 'sans-parent-b-' || v_suffix, true, NULL)
  RETURNING id INTO v_parent_b;
  ALTER TABLE public.tenants ENABLE TRIGGER USER;

  -- 2. Auth users (confirmed emails)
  INSERT INTO auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, raw_user_meta_data, created_at, updated_at)
  VALUES
    (v_owner_a_uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_owner_a_email, '', now(), '{"email_verified":true}'::jsonb, now(), now()),
    (v_staff_lim_uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_staff_lim_email, '', now(), '{"email_verified":true}'::jsonb, now(), now()),
    (v_staff_inact_uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_staff_inact_email, '', now(), '{"email_verified":true}'::jsonb, now(), now()),
    (v_staff_c1_uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_staff_c1_email, '', now(), '{"email_verified":true}'::jsonb, now(), now()),
    (v_owner_b_uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', v_owner_b_email, '', now(), '{"email_verified":true}'::jsonb, now(), now());

  -- 3. Memberships & active tenant modules
  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES
    (v_parent_a, v_owner_a_email, 'owner'::public.app_role, true),
    (v_parent_a, v_staff_lim_email, 'staff'::public.app_role, true),
    (v_parent_a, v_staff_inact_email, 'owner'::public.app_role, false),
    (v_child_a1, v_staff_c1_email, 'manager'::public.app_role, true),
    (v_parent_b, v_owner_b_email, 'owner'::public.app_role, true);

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES
    (v_parent_a, 'shop_order_mgmt', true),
    (v_child_a1, 'shop_order_mgmt', true),
    (v_parent_b, 'shop_order_mgmt', true)
  ON CONFLICT DO NOTHING;

  -- 4. Stock locations on parent A
  INSERT INTO public.stock_locations (tenant_id, code, name, is_pickable, is_active)
  VALUES (v_parent_a, 'BIN-PICK-' || v_suffix, 'Pickable Bin', true, true)
  RETURNING id INTO v_loc_pick;

  INSERT INTO public.stock_locations (tenant_id, code, name, is_pickable, is_active)
  VALUES (v_parent_a, 'BIN-NOPICK-' || v_suffix, 'Quarantine Bin', false, true)
  RETURNING id INTO v_loc_unpick;

  -- 5. Products
  INSERT INTO public.products (name, barcode, product_code)
  VALUES ('Alpha Serum 50ml', '8801000000011', 'ALP-001')
  RETURNING id INTO v_prod_alpha;

  INSERT INTO public.products (name, barcode, product_code)
  VALUES ('Beta Cream 100ml', '8801000000022', 'BET-002')
  RETURNING id INTO v_prod_beta;

  INSERT INTO public.products (name, barcode, product_code)
  VALUES ('Gamma Toner 150ml', '8801000000033', 'GAM-003')
  RETURNING id INTO v_prod_gamma;

  -- 6. Global Shipments
  INSERT INTO public.global_shipments (tenant_id, name, status, assigned_child_tenant_id, is_archived)
  VALUES (v_parent_a, 'SH-A-UNASSIGNED', 'received', NULL, false)
  RETURNING id INTO v_sh_recv_unassigned;

  INSERT INTO public.global_shipments (tenant_id, name, status, assigned_child_tenant_id, is_archived)
  VALUES (v_parent_a, 'SH-A-CHILD1', 'received', v_child_a1, false)
  RETURNING id INTO v_sh_recv_child1;

  INSERT INTO public.global_shipments (tenant_id, name, status, assigned_child_tenant_id, is_archived)
  VALUES (v_parent_a, 'SH-A-CHILD2', 'received', v_child_a2, false)
  RETURNING id INTO v_sh_recv_child2;

  INSERT INTO public.global_shipments (tenant_id, name, status, is_archived)
  VALUES (v_parent_a, 'SH-A-DRAFT', 'draft', false)
  RETURNING id INTO v_sh_draft;

  INSERT INTO public.global_shipments (tenant_id, name, status, is_archived)
  VALUES (v_parent_a, 'SH-A-TRANSIT', 'in_transit', false)
  RETURNING id INTO v_sh_in_transit;

  INSERT INTO public.global_shipments (tenant_id, name, status, is_archived)
  VALUES (v_parent_a, 'SH-A-ARCH-DRAFT', 'draft', true)
  RETURNING id INTO v_sh_archived_draft;

  INSERT INTO public.global_shipments (tenant_id, name, status, is_archived)
  VALUES (v_parent_a, 'SH-A-CANCELLED', 'cancelled', false)
  RETURNING id INTO v_sh_cancelled;

  INSERT INTO public.global_shipments (tenant_id, name, status, is_archived)
  VALUES (v_parent_b, 'SH-B-RECV', 'received', false)
  RETURNING id INTO v_sh_b_recv;

  INSERT INTO public.global_shipments (tenant_id, name, status, is_archived)
  VALUES (v_parent_b, 'SH-B-DRAFT', 'draft', false)
  RETURNING id INTO v_sh_b_draft;

  -- 7. Shipment items & global stocks
  ALTER TABLE public.global_shipment_items DISABLE TRIGGER trg_global_shipment_items_guard_landed_cost;
  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_unassigned, v_prod_alpha, 'Alpha Serum 50ml', '8801000000011', 'ALP-001', 6, 100.00)
  RETURNING id INTO v_si_alpha_old;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_child1, v_prod_alpha, 'Alpha Serum 50ml', '8801000000011', 'ALP-001', 5, 120.00)
  RETURNING id INTO v_si_alpha_new;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_unassigned, v_prod_alpha, 'Alpha Serum 50ml', '8801000000011', 'ALP-001', 4, 100.00)
  RETURNING id INTO v_si_alpha_unpick;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_child2, v_prod_beta, 'Beta Cream 100ml', '8801000000022', 'BET-002', 8, 50.00)
  RETURNING id INTO v_si_beta_child2;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_unassigned, v_prod_gamma, 'Gamma Toner 150ml', '8801000000033', 'GAM-003', 10, 25.50)
  RETURNING id INTO v_si_gamma;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_unassigned, v_prod_alpha, 'Alpha Serum 50ml', '8801000000011', 'ALP-001', 3, 100.00)
  RETURNING id INTO v_si_held;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_unassigned, v_prod_beta, 'Beta Cream 100ml', '8801000000022', 'BET-002', 2, 50.00)
  RETURNING id INTO v_si_unsellable;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_unassigned, v_prod_beta, 'Beta Cream 100ml', '8801000000022', 'BET-002', 1, 50.00)
  RETURNING id INTO v_si_zero;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_recv_unassigned, v_prod_alpha, 'Alpha Serum 50ml', '8801000000011', 'ALP-001', 10, 100.00)
  RETURNING id INTO v_si_archived;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_draft, v_prod_alpha, 'Alpha Serum 50ml', '8801000000011', 'ALP-001', 7, 100.00)
  RETURNING id INTO v_si_draft;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, barcode, product_code, ordered_quantity, landed_cost_bdt)
  VALUES (v_sh_b_recv, v_prod_alpha, 'Alpha Serum 50ml', '8801000000011', 'ALP-001', 99, 500.00)
  RETURNING id INTO v_si_b;
  ALTER TABLE public.global_shipment_items ENABLE TRIGGER trg_global_shipment_items_guard_landed_cost;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived, created_at)
  VALUES (v_parent_a, v_si_alpha_old, v_prod_alpha, 6, 'sellable', v_loc_pick, false, now() - interval '10 days')
  RETURNING id INTO v_s_alpha_old;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived, created_at)
  VALUES (v_parent_a, v_si_alpha_new, v_prod_alpha, 5, 'sellable', v_loc_pick, false, now() - interval '2 days')
  RETURNING id INTO v_s_alpha_new;

  -- Oldest created_at, but in non-pickable location -> FIFO must skip it
  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived, created_at)
  VALUES (v_parent_a, v_si_alpha_unpick, v_prod_alpha, 4, 'sellable', v_loc_unpick, false, now() - interval '20 days')
  RETURNING id INTO v_s_alpha_unpick;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived, created_at)
  VALUES (v_parent_a, v_si_beta_child2, v_prod_beta, 8, 'sellable', v_loc_pick, false, now() - interval '5 days')
  RETURNING id INTO v_s_beta_child2;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived, created_at)
  VALUES (v_parent_a, v_si_gamma, v_prod_gamma, 10, 'sellable', v_loc_pick, false, now() - interval '3 days')
  RETURNING id INTO v_s_gamma;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived)
  VALUES (v_parent_a, v_si_held, v_prod_alpha, 3, 'held', v_loc_pick, false)
  RETURNING id INTO v_s_held;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived)
  VALUES (v_parent_a, v_si_unsellable, v_prod_beta, 2, 'unsellable', v_loc_pick, false)
  RETURNING id INTO v_s_unsellable;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived)
  VALUES (v_parent_a, v_si_zero, v_prod_beta, 0, 'sellable', v_loc_pick, false)
  RETURNING id INTO v_s_zero;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived)
  VALUES (v_parent_a, v_si_archived, v_prod_alpha, 10, 'sellable', v_loc_pick, true)
  RETURNING id INTO v_s_archived;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived)
  VALUES (v_parent_a, v_si_draft, v_prod_alpha, 7, 'sellable', v_loc_pick, false)
  RETURNING id INTO v_s_draft;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, product_id, quantity, availability, location_id, is_archived)
  VALUES (v_parent_b, v_si_b, v_prod_alpha, 99, 'sellable', NULL, false)
  RETURNING id INTO v_s_b;

  -- 8. Batch code list with 1 seed item
  INSERT INTO public.batch_code_lists (tenant_id, shipment_id)
  VALUES (v_parent_a, v_sh_recv_unassigned)
  RETURNING id INTO v_bcl_a;

  INSERT INTO public.batch_code_items (list_id, barcode, product_code, batch_id, manufacturing_date, expire_date)
  VALUES (v_bcl_a, 'INIT-BC', 'INIT-PC', 'B0', DATE '2025-01-15', NULL);

  -- 9. Stock movements (3 on parent_a, 1 on parent_b)
  INSERT INTO public.stock_movements (tenant_id, movement_no, movement_type, notes, is_posted)
  VALUES (v_parent_a, 'MV-A1-' || v_suffix, 'receive_putaway', 'first', true)
  RETURNING id INTO v_mv_a1;

  INSERT INTO public.stock_movements (tenant_id, movement_no, movement_type, notes, is_posted)
  VALUES (v_parent_a, 'MV-A2-' || v_suffix, 'location_transfer', 'second', true)
  RETURNING id INTO v_mv_a2;

  INSERT INTO public.stock_movements (tenant_id, movement_no, movement_type, notes, is_posted)
  VALUES (v_parent_a, 'MV-A3-' || v_suffix, 'adjustment', 'third', true)
  RETURNING id INTO v_mv_a3;

  INSERT INTO public.stock_movements (tenant_id, movement_no, movement_type, notes, is_posted)
  VALUES (v_parent_b, 'MV-B1-' || v_suffix, 'receive_putaway', 'other tenant', true)
  RETURNING id INTO v_mv_b1;

  -- 10. Shop + Shop Orders + PBC Costing File for FIFO preorder demand tests
  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT' LIMIT 1;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, vendor_code,
    buy_currency_id, sell_currency_id, default_currency_id,
    pricing_method, quantity_display_mode, is_active
  )
  VALUES (
    v_child_a1, 'SANS Vendor Shop', 'sans-shop-' || v_suffix,
    'vendor_catalog', 'procurement_intent', 'VTEST',
    v_bdt_id, v_bdt_id, v_bdt_id,
    'direct_cost', 'original', true
  )
  RETURNING id INTO v_shop_a;

  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, status, created_by_email
  )
  VALUES (
    v_child_a1, v_shop_a, 'ORD-FIFO-' || v_suffix, 'FIFO Order',
    'vendor_catalog', 'procurement_intent', 'procuring', v_staff_c1_email
  )
  RETURNING id INTO v_order_fifo;

  -- Item 1: needs 8 of prod_alpha (6 from oldest pickable + 2 from newer pickable)
  INSERT INTO public.shop_order_items (order_id, product_id, name, quantity, confirmed_quantity)
  VALUES (v_order_fifo, v_prod_alpha, 'Alpha Serum 50ml', 8, 8)
  RETURNING id INTO v_order_fifo_item1;

  -- Item 2: needs 100 of prod_beta (only 8 available -> all-or-nothing skip)
  INSERT INTO public.shop_order_items (order_id, product_id, name, quantity, confirmed_quantity)
  VALUES (v_order_fifo, v_prod_beta, 'Beta Cream 100ml', 100, 100);

  -- Item 3: null product_id (customer_stock gift) -> skip
  INSERT INTO public.shop_order_items (order_id, product_id, name, quantity, is_gift, gift_source)
  VALUES (v_order_fifo, NULL, 'Manual Unlinked Item', 2, true, 'customer_stock');

  -- Closed/delivered shop order -> must reject
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, status, created_by_email
  )
  VALUES (
    v_child_a1, v_shop_a, 'ORD-CLOSED-' || v_suffix, 'Closed Order',
    'vendor_catalog', 'procurement_intent', 'delivered', v_staff_c1_email
  )
  RETURNING id INTO v_order_closed;

  -- Two-line same-product shop order (4 + 6 = 10 against prod_gamma stock of 10)
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name,
    shop_type_snapshot, order_mode_snapshot, status, created_by_email
  )
  VALUES (
    v_child_a1, v_shop_a, 'ORD-2LINE-' || v_suffix, 'Two Line Same Product Order',
    'vendor_catalog', 'procurement_intent', 'procuring', v_staff_c1_email
  )
  RETURNING id INTO v_order_two_lines;

  INSERT INTO public.shop_order_items (order_id, product_id, name, quantity, confirmed_quantity)
  VALUES
    (v_order_two_lines, v_prod_gamma, 'Gamma Toner 150ml - Line 1', 4, 4),
    (v_order_two_lines, v_prod_gamma, 'Gamma Toner 150ml - Line 2', 6, 6);

  -- Profile + PBC costing file on parent_a
  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name)
  VALUES (v_parent_a, 'customer'::public.profile_party_type, 999001, 'SANS Customer')
  RETURNING id INTO v_profile_a;

  INSERT INTO public.product_based_costing_files (
    tenant_id, profile_id, name, status,
    buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
  )
  VALUES (
    v_parent_a, v_profile_a, 'PBC-FIFO-' || v_suffix, 'procuring',
    v_bdt_id, 'BDT', v_bdt_id, 'BDT'
  )
  RETURNING id INTO v_pbc_file_a;

  ALTER TABLE public.product_based_costing_items DISABLE TRIGGER trg_pbc_items_auto_backlog;
  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, product_id, name, quantity, confirmed_quantity, assigned_shipment_id
  )
  VALUES (v_pbc_file_a, v_prod_beta, 'Beta Cream 100ml', 3, 3, NULL)
  RETURNING id INTO v_pbc_item1;

  -- Assigned shipment item must be skipped (need_qty = 0)
  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, product_id, name, quantity, confirmed_quantity, assigned_shipment_id
  )
  VALUES (v_pbc_file_a, v_prod_beta, 'Beta Cream Already Assigned', 2, 2, v_sh_recv_unassigned);
  ALTER TABLE public.product_based_costing_items ENABLE TRIGGER trg_pbc_items_auto_backlog;

  INSERT INTO _sans_ctx VALUES (
    v_parent_a, v_child_a1, v_child_a2, v_parent_b,
    v_owner_a_uid, v_owner_a_email,
    v_staff_lim_uid, v_staff_lim_email,
    v_staff_inact_uid, v_staff_inact_email,
    v_staff_c1_uid, v_staff_c1_email,
    v_owner_b_uid, v_owner_b_email,
    v_loc_pick, v_loc_unpick,
    v_prod_alpha, v_prod_beta, v_prod_gamma,
    v_sh_recv_unassigned, v_sh_recv_child1, v_sh_recv_child2,
    v_sh_draft, v_sh_in_transit, v_sh_archived_draft, v_sh_cancelled,
    v_sh_b_recv, v_sh_b_draft,
    v_s_alpha_old, v_s_alpha_new, v_s_alpha_unpick, v_s_beta_child2, v_s_gamma,
    v_s_held, v_s_unsellable, v_s_zero, v_s_archived, v_s_draft, v_s_b,
    v_bcl_a, v_order_fifo, v_order_fifo_item1, v_order_closed, v_order_two_lines,
    v_pbc_file_a, v_pbc_item1,
    v_mv_a1, v_mv_a2, v_mv_a3, v_mv_b1
  );
END;
$$;

-- =========================================================================
-- Section 1: upsert_global_stock_allocation
-- =========================================================================
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

SELECT is(
  (SELECT public.upsert_global_stock_allocation(parent_a, child_a1, s_alpha_old, 2) ->> 'status' FROM _sans_ctx),
  'retired',
  'upsert_global_stock_allocation returns retired status for authenticated owner'
);

SELECT pg_temp.set_anon();
-- BUG-HUNT: upsert_global_stock_allocation is SECURITY DEFINER with EXECUTE granted to PUBLIC/anon and no auth guard
SELECT throws_ok(
  $$SELECT public.upsert_global_stock_allocation(parent_a, child_a1, s_alpha_old, 2) FROM _sans_ctx$$,
  NULL,
  'BUG-HUNT: anon should be rejected from executing upsert_global_stock_allocation'
);

-- =========================================================================
-- Section 2: get_allocation_reconciliation
-- =========================================================================
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

-- BUG-HUNT: get_allocation_reconciliation references dropped table public.global_stock_allocations (SQLSTATE 42P01)
SELECT lives_ok(
  $$SELECT stock_id, global_qty, allocated_qty, unallocated_qty, is_reconciled
    FROM public.get_allocation_reconciliation((SELECT s_alpha_old FROM _sans_ctx))$$,
  'BUG-HUNT: get_allocation_reconciliation should execute cleanly for owned stock without failing on missing table'
);

SELECT pg_temp.set_actor(owner_b_uid, owner_b_email, parent_b) FROM _sans_ctx;
-- BUG-HUNT: get_allocation_reconciliation is SECURITY DEFINER with zero tenant membership/authorization check
SELECT throws_matching(
  $$SELECT * FROM public.get_allocation_reconciliation((SELECT s_alpha_old FROM _sans_ctx))$$,
  '(access denied|not authorized|not allowed|permission denied)',
  'BUG-HUNT: cross-tenant user should be rejected with authorization error by get_allocation_reconciliation'
);

SELECT pg_temp.set_anon();
-- BUG-HUNT: get_allocation_reconciliation is granted to PUBLIC/anon with zero auth check
SELECT throws_matching(
  $$SELECT * FROM public.get_allocation_reconciliation((SELECT s_alpha_old FROM _sans_ctx))$$,
  '(access denied|not authorized|not allowed|permission denied)',
  'BUG-HUNT: anon should be rejected with permission/auth error by get_allocation_reconciliation'
);

-- =========================================================================
-- Section 3: search_stock_network & count_search_stock_network
-- =========================================================================
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

SELECT is(
  (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx))),
  5,
  'search_stock_network default returns 5 received non-archived sellable qty>0 stocks for parent_a'
);

SELECT is(
  (SELECT public.count_search_stock_network((SELECT parent_a FROM _sans_ctx))),
  5::bigint,
  'count_search_stock_network matches search_stock_network default row count (5)'
);

SELECT is(
  (SELECT jsonb_build_object(
     'pickable', (SELECT is_pickable FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx)) WHERE global_stock_id = (SELECT s_alpha_old FROM _sans_ctx)),
     'unpickable', (SELECT is_pickable FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx)) WHERE global_stock_id = (SELECT s_alpha_unpickable FROM _sans_ctx))
   )),
  jsonb_build_object('pickable', true, 'unpickable', false),
  'search_stock_network reports is_pickable accurately from stock_locations'
);

-- Child tenant isolation & own-tenant ranking
SELECT pg_temp.set_actor(staff_child_a1_uid, staff_child_a1_email, child_a1) FROM _sans_ctx;

SELECT is(
  (SELECT jsonb_build_object(
     'total_visible', (SELECT count(*)::integer FROM public.search_stock_network((SELECT child_a1 FROM _sans_ctx))),
     'sees_sibling_child2', EXISTS (SELECT 1 FROM public.search_stock_network((SELECT child_a1 FROM _sans_ctx)) WHERE global_stock_id = (SELECT s_beta_child2 FROM _sans_ctx)),
     'own_sort_rank', (SELECT sort_rank FROM public.search_stock_network((SELECT child_a1 FROM _sans_ctx)) WHERE global_stock_id = (SELECT s_alpha_new FROM _sans_ctx)),
     'own_flag', (SELECT is_own_tenant FROM public.search_stock_network((SELECT child_a1 FROM _sans_ctx)) WHERE global_stock_id = (SELECT s_alpha_new FROM _sans_ctx)),
     'parent_sort_rank', (SELECT sort_rank FROM public.search_stock_network((SELECT child_a1 FROM _sans_ctx)) WHERE global_stock_id = (SELECT s_alpha_old FROM _sans_ctx)),
     'parent_flag', (SELECT is_own_tenant FROM public.search_stock_network((SELECT child_a1 FROM _sans_ctx)) WHERE global_stock_id = (SELECT s_alpha_old FROM _sans_ctx))
   )),
  jsonb_build_object(
    'total_visible', 4,
    'sees_sibling_child2', false,
    'own_sort_rank', 0,
    'own_flag', true,
    'parent_sort_rank', 1,
    'parent_flag', false
  ),
  'child tenant sees unassigned + own stocks, hides sibling child2, and ranks own tenant first'
);

-- Back to parent_a owner for status, search, product/shipment filters, and pagination
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

SELECT is(
  (SELECT jsonb_build_object(
     'held_qty', (SELECT reserved_qty FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_status => 'held') LIMIT 1),
     'unsellable_qty', (SELECT box_damage_qty FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_status => 'unsellable') LIMIT 1),
     'all_incl_zero_count', (SELECT public.count_search_stock_network((SELECT parent_a FROM _sans_ctx), p_status => 'all', p_exclude_zero_qty => false))
   )),
  jsonb_build_object('held_qty', 3, 'unsellable_qty', 2, 'all_incl_zero_count', 8),
  'search_stock_network filters by held, unsellable, and all with p_exclude_zero_qty=false'
);

SELECT is(
  (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_search => 'alpha 50ml', p_search_field => 'name')),
  3,
  'search_stock_network multi-word name search matches all 3 sellable Alpha Serum stocks'
);

SELECT is(
  (SELECT jsonb_build_object(
     'by_barcode', (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_search => '8801000000022', p_search_field => 'barcode')),
     'by_code', (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_search => 'BET-002', p_search_field => 'product_code'))
   )),
  jsonb_build_object('by_barcode', 1, 'by_code', 1),
  'search_stock_network filters by barcode and product_code'
);

SELECT is(
  (SELECT jsonb_build_object(
     'by_prod', (SELECT public.count_search_stock_network((SELECT parent_a FROM _sans_ctx), p_product_id => (SELECT prod_gamma FROM _sans_ctx))),
     'by_ship', (SELECT public.count_search_stock_network((SELECT parent_a FROM _sans_ctx), p_shipment_id => (SELECT sh_recv_child1 FROM _sans_ctx)))
   )),
  jsonb_build_object('by_prod', 1, 'by_ship', 1),
  'count_search_stock_network filters accurately by p_product_id and p_shipment_id'
);

SELECT is(
  (SELECT jsonb_build_object(
     'page1_len', (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_limit => 2, p_offset => 0)),
     'page2_len', (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_limit => 2, p_offset => 2)),
     'page3_len', (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_limit => 2, p_offset => 4)),
     'distinct_union', (
       SELECT count(DISTINCT global_stock_id)::integer FROM (
         SELECT global_stock_id FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_limit => 2, p_offset => 0)
         UNION ALL
         SELECT global_stock_id FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_limit => 2, p_offset => 2)
         UNION ALL
         SELECT global_stock_id FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx), p_limit => 2, p_offset => 4)
       ) u
     )
   )),
  jsonb_build_object('page1_len', 2, 'page2_len', 2, 'page3_len', 1, 'distinct_union', 5),
  'search_stock_network pagination returns disjoint pages summing to total count'
);

-- Tenant B isolation & cross-tenant rejection
SELECT pg_temp.set_actor(owner_b_uid, owner_b_email, parent_b) FROM _sans_ctx;

SELECT is(
  (SELECT count(*)::integer FROM public.search_stock_network((SELECT parent_b FROM _sans_ctx))),
  1,
  'owner_b search_stock_network on parent_b returns only parent_b stock (1)'
);

SELECT throws_ok(
  $$SELECT * FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx))$$,
  'not allowed',
  'cross-tenant user rejected by search_stock_network'
);

SELECT throws_ok(
  $$SELECT public.count_search_stock_network((SELECT parent_a FROM _sans_ctx))$$,
  'not allowed',
  'cross-tenant user rejected by count_search_stock_network'
);

SELECT pg_temp.set_actor(staff_a_inactive_uid, staff_a_inactive_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT * FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx))$$,
  'not allowed',
  'inactive member rejected by search_stock_network'
);

SELECT pg_temp.set_anon();
SELECT throws_ok(
  $$SELECT * FROM public.search_stock_network((SELECT parent_a FROM _sans_ctx))$$,
  'not allowed',
  'anon rejected by search_stock_network'
);

-- =========================================================================
-- Section 4: paste_batch_code_items
-- =========================================================================
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

SELECT is(
  (SELECT public.paste_batch_code_items(
     bcl_a,
     0,
     jsonb_build_array(
       jsonb_build_object('barcode', '  BC-UPDATED  ', 'manufacturing_date', '2025-06-01'),
       jsonb_build_object('barcode', 'BC-NEW-2', 'product_code', 'PC-2', 'batch_id', 'B2', 'manufacturing_date', '2025-03-10', 'expire_date', '2027-03-10')
     )
   ) FROM _sans_ctx),
  jsonb_build_object('created', 1, 'updated', 2),
  'paste_batch_code_items creates missing rows and updates existing rows'
);

-- Verify partial update preserved product_code, trimmed barcode, and auto-filled expire_date (+36 months)
SELECT is(
  (SELECT jsonb_build_object(
     'barcode', i.barcode,
     'product_code', i.product_code,
     'mfg', i.manufacturing_date,
     'exp', i.expire_date
   )
   FROM public.batch_code_items i
   WHERE i.list_id = (SELECT bcl_a FROM _sans_ctx)
   ORDER BY i.id ASC
   LIMIT 1),
  jsonb_build_object(
    'barcode', 'BC-UPDATED',
    'product_code', 'INIT-PC',
    'mfg', DATE '2025-06-01',
    'exp', DATE '2028-06-01'
  ),
  'paste_batch_code_items preserves omitted fields, trims text, and defaults expire_date to +36 months'
);

-- Invalid date fallback + blank string -> NULL
SELECT is(
  (SELECT (
     public.paste_batch_code_items(
       bcl_a,
       0,
       jsonb_build_array(
         jsonb_build_object('batch_id', '   ', 'manufacturing_date', 'not-a-date', 'expire_date', 'bad-date')
       )
     ) ->> 'updated'
   )::integer FROM _sans_ctx),
  1,
  'paste_batch_code_items handles invalid dates without error'
);

SELECT is(
  (SELECT jsonb_build_object('batch_id', i.batch_id, 'mfg', i.manufacturing_date, 'exp', i.expire_date)
   FROM public.batch_code_items i
   WHERE i.list_id = (SELECT bcl_a FROM _sans_ctx)
   ORDER BY i.id ASC
   LIMIT 1),
  jsonb_build_object('batch_id', NULL, 'mfg', DATE '2025-06-01', 'exp', DATE '2028-06-01'),
  'paste_batch_code_items clears blank string to NULL and retains prior dates on invalid date input'
);

-- Offset beyond current length auto-creates intermediate rows
SELECT is(
  (SELECT public.paste_batch_code_items(
     bcl_a,
     4,
     jsonb_build_array(jsonb_build_object('barcode', 'BC-ROW-5'))
   ) FROM _sans_ctx),
  jsonb_build_object('created', 3, 'updated', 1),
  'paste_batch_code_items at offset 4 creates 3 missing rows and updates 1'
);

-- Empty array returns 0/0
SELECT is(
  (SELECT public.paste_batch_code_items(bcl_a, 0, '[]'::jsonb) FROM _sans_ctx),
  jsonb_build_object('created', 0, 'updated', 0),
  'paste_batch_code_items returns 0 created / 0 updated for empty array'
);

-- Negative start_row_index rejected
SELECT throws_ok(
  $$SELECT public.paste_batch_code_items((SELECT bcl_a FROM _sans_ctx), -1, '[{"barcode":"X"}]'::jsonb)$$,
  'start_row_index must be >= 0',
  'paste_batch_code_items rejects negative start_row_index'
);

-- Missing list rejected
SELECT throws_ok(
  $$SELECT public.paste_batch_code_items(-999999, 0, '[{"barcode":"X"}]'::jsonb)$$,
  'Batch list not found',
  'paste_batch_code_items rejects non-existent list_id'
);

-- Unprivileged staff, cross-tenant, and anon rejected
SELECT pg_temp.set_actor(staff_a_limited_uid, staff_a_limited_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.paste_batch_code_items((SELECT bcl_a FROM _sans_ctx), 0, '[{"barcode":"UNAUTH"}]'::jsonb)$$,
  'Access denied',
  'unprivileged staff rejected by paste_batch_code_items'
);

SELECT pg_temp.set_actor(owner_b_uid, owner_b_email, parent_b) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.paste_batch_code_items((SELECT bcl_a FROM _sans_ctx), 0, '[{"barcode":"CROSS"}]'::jsonb)$$,
  'Access denied',
  'cross-tenant user rejected by paste_batch_code_items'
);

SELECT pg_temp.set_anon();
SELECT throws_ok(
  $$SELECT public.paste_batch_code_items((SELECT bcl_a FROM _sans_ctx), 0, '[{"barcode":"ANON"}]'::jsonb)$$,
  'Access denied',
  'anon rejected by paste_batch_code_items for non-empty paste'
);

-- =========================================================================
-- Section 5: fill_preorder_demand_oldest_stock_for_document
-- =========================================================================
SELECT pg_temp.set_actor(staff_child_a1_uid, staff_child_a1_email, child_a1) FROM _sans_ctx;

SELECT is(
  (SELECT public.fill_preorder_demand_oldest_stock_for_document(child_a1, 'shop_order', order_fifo) FROM _sans_ctx),
  (SELECT jsonb_build_object(
     'document_type', 'shop_order',
     'document_id', order_fifo,
     'updated_count', 1,
     'skipped_count', 2
   ) FROM _sans_ctx),
  'fill_preorder_demand_oldest_stock_for_document fills satisfiable line and skips insufficient/unlinked lines'
);

-- Verify FIFO order: 6 from s_alpha_old (oldest pickable) + 2 from s_alpha_new; s_alpha_unpickable ignored
SELECT is(
  (SELECT jsonb_build_object(
     'delivered_quantity', pd.delivered_quantity,
     'pick0_id', (pd.stock_picks -> 0 ->> 'global_stock_id')::bigint,
     'pick0_qty', (pd.stock_picks -> 0 ->> 'quantity')::integer,
     'pick1_id', (pd.stock_picks -> 1 ->> 'global_stock_id')::bigint,
     'pick1_qty', (pd.stock_picks -> 1 ->> 'quantity')::integer,
     'pick_count', jsonb_array_length(pd.stock_picks)
   )
   FROM public.preorder_demand pd
   WHERE pd.source_type = 'shop_order_item'
     AND pd.source_id = (SELECT order_fifo_item1 FROM _sans_ctx)),
  (SELECT jsonb_build_object(
     'delivered_quantity', 8,
     'pick0_id', s_alpha_old,
     'pick0_qty', 6,
     'pick1_id', s_alpha_new,
     'pick1_qty', 2,
     'pick_count', 2
   ) FROM _sans_ctx),
  'FIFO allocation picks oldest pickable stock first, splits across lots, and excludes non-pickable bin'
);

-- Idempotent re-run skips already-picked line
SELECT is(
  (SELECT public.fill_preorder_demand_oldest_stock_for_document(child_a1, 'shop_order', order_fifo) FROM _sans_ctx),
  (SELECT jsonb_build_object(
     'document_type', 'shop_order',
     'document_id', order_fifo,
     'updated_count', 0,
     'skipped_count', 3
   ) FROM _sans_ctx),
  're-running fill_preorder_demand_oldest_stock_for_document is idempotent and skips already-picked lines'
);

-- BUG-HUNT: Multi-line same-product allocation double-subtracts Line 1 picks (v_db_reserved + v_run_reserved)
-- s_gamma has ATP = 10; order_two_lines has Line 1 (qty 4) + Line 2 (qty 6) = 10 total.
SELECT is(
  (SELECT public.fill_preorder_demand_oldest_stock_for_document(child_a1, 'shop_order', order_two_lines) FROM _sans_ctx),
  (SELECT jsonb_build_object(
     'document_type', 'shop_order',
     'document_id', order_two_lines,
     'updated_count', 2,
     'skipped_count', 0
   ) FROM _sans_ctx),
  'BUG-HUNT: two lines for same product totaling exact stock ATP (4+6=10) should both be filled without double-counting reservation'
);

-- PBC costing file happy path (as parent_a owner)
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

SELECT is(
  (SELECT public.fill_preorder_demand_oldest_stock_for_document(parent_a, 'pbc_costing_file', pbc_file_a) FROM _sans_ctx),
  (SELECT jsonb_build_object(
     'document_type', 'pbc_costing_file',
     'document_id', pbc_file_a,
     'updated_count', 1,
     'skipped_count', 1
   ) FROM _sans_ctx),
  'fill_preorder_demand_oldest_stock_for_document fills unassigned PBC item and skips assigned_shipment_id item'
);

-- Parent owner can invoke for child_a1 shop_order using parent_a context
SELECT is(
  (SELECT (public.fill_preorder_demand_oldest_stock_for_document(parent_a, 'shop_order', order_fifo) ->> 'skipped_count')::integer FROM _sans_ctx),
  3,
  'parent owner can invoke fill_preorder_demand_oldest_stock_for_document for child shop_order'
);

-- Closed/delivered document rejected
SELECT throws_ok(
  $$SELECT public.fill_preorder_demand_oldest_stock_for_document((SELECT parent_a FROM _sans_ctx), 'shop_order', (SELECT order_closed FROM _sans_ctx))$$,
  'document is not open for stock pick updates',
  'closed/delivered document rejected by fill_preorder_demand_oldest_stock_for_document'
);

-- Invalid document_type rejected
SELECT throws_ok(
  $$SELECT public.fill_preorder_demand_oldest_stock_for_document((SELECT parent_a FROM _sans_ctx), 'invalid_doc', (SELECT order_fifo FROM _sans_ctx))$$,
  'invalid document_type: invalid_doc',
  'invalid document_type rejected by fill_preorder_demand_oldest_stock_for_document'
);

-- Unprivileged staff rejected
SELECT pg_temp.set_actor(staff_a_limited_uid, staff_a_limited_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.fill_preorder_demand_oldest_stock_for_document((SELECT parent_a FROM _sans_ctx), 'pbc_costing_file', (SELECT pbc_file_a FROM _sans_ctx))$$,
  'access denied',
  'unprivileged staff rejected by fill_preorder_demand_oldest_stock_for_document'
);

-- Cross-tenant mismatch & cross-tenant auth rejected
SELECT pg_temp.set_actor(owner_b_uid, owner_b_email, parent_b) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.fill_preorder_demand_oldest_stock_for_document((SELECT parent_b FROM _sans_ctx), 'shop_order', (SELECT order_fifo FROM _sans_ctx))$$,
  'tenant mismatch for demand document',
  'cross-tenant document rejected with tenant mismatch by fill_preorder_demand_oldest_stock_for_document'
);

SELECT throws_ok(
  $$SELECT public.fill_preorder_demand_oldest_stock_for_document((SELECT parent_a FROM _sans_ctx), 'shop_order', (SELECT order_fifo FROM _sans_ctx))$$,
  'access denied',
  'cross-tenant user passing parent_a rejected by fill_preorder_demand_oldest_stock_for_document'
);

SELECT pg_temp.set_anon();
SELECT throws_ok(
  $$SELECT public.fill_preorder_demand_oldest_stock_for_document((SELECT parent_a FROM _sans_ctx), 'shop_order', (SELECT order_fifo FROM _sans_ctx))$$,
  'access denied',
  'anon rejected by fill_preorder_demand_oldest_stock_for_document'
);

-- =========================================================================
-- Section 6: list_stock_movements
-- =========================================================================
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

SELECT is(
  (SELECT jsonb_build_object(
     'total', (res ->> 'total')::integer,
     'len', jsonb_array_length(res -> 'data'),
     'first_id', (res -> 'data' -> 0 ->> 'id')::bigint,
     'last_id', (res -> 'data' -> 2 ->> 'id')::bigint
   )
   FROM (SELECT public.list_stock_movements((SELECT parent_a FROM _sans_ctx)) AS res) q),
  (SELECT jsonb_build_object(
     'total', 3,
     'len', 3,
     'first_id', mv_a3,
     'last_id', mv_a1
   ) FROM _sans_ctx),
  'list_stock_movements returns tenant-scoped rows ordered by id DESC with accurate total'
);

SELECT is(
  (SELECT jsonb_build_object(
     'total', (res ->> 'total')::integer,
     'len', jsonb_array_length(res -> 'data'),
     'first_id', (res -> 'data' -> 0 ->> 'id')::bigint,
     'second_id', (res -> 'data' -> 1 ->> 'id')::bigint
   )
   FROM (SELECT public.list_stock_movements((SELECT parent_a FROM _sans_ctx), 2, 1) AS res) q),
  (SELECT jsonb_build_object(
     'total', 3,
     'len', 2,
     'first_id', mv_a2,
     'second_id', mv_a1
   ) FROM _sans_ctx),
  'list_stock_movements respects p_limit and p_offset pagination'
);

SELECT pg_temp.set_actor(owner_b_uid, owner_b_email, parent_b) FROM _sans_ctx;

SELECT is(
  (SELECT jsonb_build_object(
     'total', (res ->> 'total')::integer,
     'only_id', (res -> 'data' -> 0 ->> 'id')::bigint
   )
   FROM (SELECT public.list_stock_movements((SELECT parent_b FROM _sans_ctx)) AS res) q),
  (SELECT jsonb_build_object('total', 1, 'only_id', mv_b1) FROM _sans_ctx),
  'list_stock_movements isolates parent_b movements from parent_a'
);

SELECT throws_ok(
  $$SELECT public.list_stock_movements((SELECT parent_a FROM _sans_ctx))$$,
  'not authorized',
  'cross-tenant user rejected by list_stock_movements'
);

SELECT pg_temp.set_actor(staff_a_inactive_uid, staff_a_inactive_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.list_stock_movements((SELECT parent_a FROM _sans_ctx))$$,
  'not authorized',
  'inactive member rejected by list_stock_movements'
);

SELECT pg_temp.set_anon();
SELECT throws_ok(
  $$SELECT public.list_stock_movements((SELECT parent_a FROM _sans_ctx))$$,
  'not authorized',
  'anon rejected by list_stock_movements'
);

-- =========================================================================
-- Section 7: rpc_shipments_dashboard_summary
-- =========================================================================
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

SELECT is(
  (SELECT public.rpc_shipments_dashboard_summary(parent_a) FROM _sans_ctx),
  jsonb_build_object('draft', 1, 'in_transit', 1, 'total', 2),
  'rpc_shipments_dashboard_summary counts only active non-archived draft and in_transit shipments for tenant'
);

SELECT pg_temp.set_actor(owner_b_uid, owner_b_email, parent_b) FROM _sans_ctx;

SELECT is(
  (SELECT public.rpc_shipments_dashboard_summary(parent_b) FROM _sans_ctx),
  jsonb_build_object('draft', 1, 'in_transit', 0, 'total', 1),
  'rpc_shipments_dashboard_summary isolates parent_b summary'
);

SELECT throws_ok(
  $$SELECT public.rpc_shipments_dashboard_summary((SELECT parent_a FROM _sans_ctx))$$,
  'access denied',
  'cross-tenant user rejected by rpc_shipments_dashboard_summary'
);

SELECT pg_temp.set_actor(staff_a_limited_uid, staff_a_limited_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.rpc_shipments_dashboard_summary((SELECT parent_a FROM _sans_ctx))$$,
  'access denied',
  'unprivileged staff without global_shipment:view rejected by rpc_shipments_dashboard_summary'
);

SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.rpc_shipments_dashboard_summary(NULL)$$,
  'access denied',
  'NULL tenant_id rejected by rpc_shipments_dashboard_summary'
);

SELECT pg_temp.set_anon();
SELECT throws_ok(
  $$SELECT public.rpc_shipments_dashboard_summary((SELECT parent_a FROM _sans_ctx))$$,
  '42501',
  NULL,
  'anon denied EXECUTE on rpc_shipments_dashboard_summary'
);

-- =========================================================================
-- Section 8: rpc_unsold_stock_dashboard_summary
-- =========================================================================
SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;

-- Sellable: 6(100) + 5(120) + 4(100) + 8(50) + 10(25.50) + 7(100) = 40 qty, 2955.00 value
-- Held: 3(100) = 3 qty, 300.00 value
-- Unsellable: 2(50) = 2 qty, 100.00 value
-- Total: 45 qty, 3355.00 value (excludes s_zero, s_archived, and parent_b)
SELECT is(
  (SELECT public.rpc_unsold_stock_dashboard_summary(parent_a) FROM _sans_ctx),
  jsonb_build_object(
    'available_qty', 40,
    'held_qty', 3,
    'unsellable_qty', 2,
    'total_qty', 45,
    'total_value_bdt', 3355.00
  ),
  'rpc_unsold_stock_dashboard_summary aggregates availability buckets and landed value accurately'
);

SELECT pg_temp.set_actor(owner_b_uid, owner_b_email, parent_b) FROM _sans_ctx;

SELECT is(
  (SELECT public.rpc_unsold_stock_dashboard_summary(parent_b) FROM _sans_ctx),
  jsonb_build_object(
    'available_qty', 99,
    'held_qty', 0,
    'unsellable_qty', 0,
    'total_qty', 99,
    'total_value_bdt', 49500.00
  ),
  'rpc_unsold_stock_dashboard_summary isolates parent_b summary'
);

SELECT throws_ok(
  $$SELECT public.rpc_unsold_stock_dashboard_summary((SELECT parent_a FROM _sans_ctx))$$,
  'access denied',
  'cross-tenant user rejected by rpc_unsold_stock_dashboard_summary'
);

SELECT pg_temp.set_actor(staff_a_limited_uid, staff_a_limited_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.rpc_unsold_stock_dashboard_summary((SELECT parent_a FROM _sans_ctx))$$,
  'access denied',
  'unprivileged staff without global_stock:view rejected by rpc_unsold_stock_dashboard_summary'
);

SELECT pg_temp.set_actor(owner_a_uid, owner_a_email, parent_a) FROM _sans_ctx;
SELECT throws_ok(
  $$SELECT public.rpc_unsold_stock_dashboard_summary(NULL)$$,
  'access denied',
  'NULL tenant_id rejected by rpc_unsold_stock_dashboard_summary'
);

SELECT pg_temp.set_anon();
SELECT throws_ok(
  $$SELECT public.rpc_unsold_stock_dashboard_summary((SELECT parent_a FROM _sans_ctx))$$,
  '42501',
  NULL,
  'anon denied EXECUTE on rpc_unsold_stock_dashboard_summary'
);

SELECT pg_temp.reset_postgres();
SELECT * FROM finish();
ROLLBACK;
