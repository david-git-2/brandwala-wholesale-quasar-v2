-- Bug-hunting pgTAP suite for:
--   1. Receiving & Putaway (ReceiveShipmentPage, StockMovementsPage, StockLocationsPage)
--   2. Procurement Demand (ProcurementDemandPage, ProcurementDemandBuyDocumentPage)
--   3. Public Shipment Tracking (PublicShipmentTrackingPage)

BEGIN;

SELECT plan(24);

CREATE TEMP TABLE _rpt_ctx (
  tenant_a bigint,
  tenant_b bigint,
  bdt_id bigint,
  loc_a_zone bigint,
  loc_a_bin1 bigint,
  loc_a_bin2 bigint,
  loc_a_inactive bigint,
  loc_b_bin bigint,
  ship_a bigint,
  ship_a_item bigint,
  ship_a_out_sell bigint,
  ship_a_out_dmg bigint,
  ship_a_cancelled bigint,
  ship_b bigint,
  ship_b_item bigint,
  gs_b bigint,
  flow_a bigint,
  tag_active bigint,
  tag_inactive bigint,
  vendor_a bigint,
  vendor_b bigint,
  shop_order_a bigint,
  shop_order_item_a bigint,
  pbc_file_a bigint,
  pbc_item_open bigint,
  pbc_item_assigned bigint,
  email_admin_a text,
  email_viewer_a text,
  email_admin_b text
);

GRANT SELECT ON TABLE _rpt_ctx TO authenticated, anon;

CREATE OR REPLACE FUNCTION pg_temp.set_auth(p_email text, p_role text DEFAULT 'authenticated', p_tenant_id bigint DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
  v_uid uuid;
BEGIN
  RESET role;
  IF p_role = 'anon' OR p_email IS NULL THEN
    PERFORM set_config('role', 'anon', true);
    PERFORM set_config('request.jwt.claims', jsonb_build_object('role', 'anon')::text, true);
    PERFORM set_config('request.jwt.claim.sub', '', true);
    PERFORM set_config('request.jwt.claim.role', 'anon', true);
    PERFORM set_config('request.jwt.claim.tenant_id', '', true);
    RETURN;
  END IF;

  SELECT id INTO v_uid FROM auth.users WHERE email = p_email LIMIT 1;
  IF v_uid IS NULL THEN
    INSERT INTO auth.users (
      instance_id, id, aud, role, email, encrypted_password,
      email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
      created_at, updated_at
    ) VALUES (
      '00000000-0000-0000-0000-000000000000',
      gen_random_uuid(),
      'authenticated',
      'authenticated',
      p_email,
      'x',
      now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      '{}'::jsonb,
      now(),
      now()
    )
    RETURNING id INTO v_uid;
  END IF;

  PERFORM set_config('role', p_role, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', v_uid::text,
      'email', p_email,
      'role', p_role,
      'tenant_id', p_tenant_id
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', v_uid::text, true);
  PERFORM set_config('request.jwt.claim.role', p_role, true);
  PERFORM set_config('request.jwt.claim.tenant_id', coalesce(p_tenant_id::text, ''), true);
END;
$$;

-- Bootstrap isolated fixtures as postgres
DO $$
DECLARE
  v_kernel jsonb;
  v_tenant_a bigint;
  v_tenant_b bigint;
  v_bdt bigint;
  v_suf text := substr(md5(random()::text), 1, 8);
  v_email_admin_a text := 'pgtap+money@kernel.test';
  v_email_viewer_a text := 'pgtap-viewer-' || v_suf || '@kernel.test';
  v_email_admin_b text := 'pgtap-admin-b-' || v_suf || '@kernel.test';
  v_loc_zone bigint;
  v_loc_bin1 bigint;
  v_loc_bin2 bigint;
  v_loc_inact bigint;
  v_loc_b bigint;
  v_ship_a bigint;
  v_ship_a_item bigint;
  v_out_sell bigint;
  v_out_dmg bigint;
  v_ship_can bigint;
  v_ship_b bigint;
  v_ship_b_item bigint;
  v_gs_b bigint;
  v_flow_a bigint;
  v_tag_act bigint;
  v_tag_inact bigint;
  v_vendor_a bigint;
  v_vendor_b bigint;
  v_shop_a bigint;
  v_cg_a bigint;
  v_prof_a bigint;
  v_prod_a bigint;
  v_order_a bigint;
  v_order_item_a bigint;
  v_pbc_a bigint;
  v_pbc_open bigint;
  v_pbc_assigned bigint;
  v_stock_type_a bigint;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant_a := (v_kernel ->> 'tenant_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');

  -- Viewer member in Tenant A (active membership, non-owner/non-manager role)
  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_tenant_a, v_email_viewer_a, 'viewer', true);

  -- Tenant B + owner
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('pgTAP RPT B ' || v_suf, 'pgtap-rpt-b-' || v_suf, true)
  RETURNING id INTO v_tenant_b;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_tenant_b, v_email_admin_b, 'owner', true);

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES (v_tenant_a, 'shop_order_mgmt', true)
  ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

  -- Ensure auth.users rows exist
  PERFORM pg_temp.set_auth(v_email_viewer_a, 'authenticated', v_tenant_a);
  PERFORM pg_temp.set_auth(v_email_admin_b, 'authenticated', v_tenant_b);
  PERFORM pg_temp.set_auth(v_email_admin_a, 'authenticated', v_tenant_a);
  RESET role;

  -- Stock locations for Tenant A (zone -> bin1, bin2, inactive) and Tenant B
  INSERT INTO public.stock_locations (tenant_id, code, name, kind, is_default, is_pickable, is_active)
  VALUES (v_tenant_a, 'Z-' || v_suf, 'Zone A', 'zone', false, false, true)
  RETURNING id INTO v_loc_zone;

  INSERT INTO public.stock_locations (tenant_id, parent_location_id, code, name, kind, is_default, is_pickable, is_active)
  VALUES (v_tenant_a, v_loc_zone, 'B1-' || v_suf, 'Bin A1', 'bin', true, true, true)
  RETURNING id INTO v_loc_bin1;

  INSERT INTO public.stock_locations (tenant_id, parent_location_id, code, name, kind, is_default, is_pickable, is_active)
  VALUES (v_tenant_a, v_loc_zone, 'B2-' || v_suf, 'Bin A2', 'bin', false, true, true)
  RETURNING id INTO v_loc_bin2;

  INSERT INTO public.stock_locations (tenant_id, parent_location_id, code, name, kind, is_default, is_pickable, is_active)
  VALUES (v_tenant_a, v_loc_zone, 'BI-' || v_suf, 'Bin Inactive', 'bin', false, true, false)
  RETURNING id INTO v_loc_inact;

  INSERT INTO public.stock_locations (tenant_id, code, name, kind, is_default, is_pickable, is_active)
  VALUES (v_tenant_b, 'BB-' || v_suf, 'Bin B', 'bin', true, true, true)
  RETURNING id INTO v_loc_b;

  -- Default sellable stock type for Tenant A
  SELECT id INTO v_stock_type_a
  FROM public.global_stock_types
  WHERE tenant_id = v_tenant_a AND is_sellable = true
  LIMIT 1;
  IF v_stock_type_a IS NULL THEN
    INSERT INTO public.global_stock_types (tenant_id, description, is_sellable, sort_order)
    VALUES (v_tenant_a, 'Standard ' || v_suf, true, 0)
    RETURNING id INTO v_stock_type_a;
  END IF;

  -- Progress flow & tags for Tenant A
  INSERT INTO public.shipment_progress_flows (tenant_id, name, slug, is_default)
  VALUES (v_tenant_a, 'Flow ' || v_suf, 'flow-' || v_suf, false)
  RETURNING id INTO v_flow_a;

  INSERT INTO public.tags (tenant_id, name, slug, color, is_active, sort_order)
  VALUES (v_tenant_a, 'In Transit ' || v_suf, 'in-transit-' || v_suf, '#2196F3', true, 1)
  RETURNING id INTO v_tag_act;

  INSERT INTO public.tags (tenant_id, name, slug, color, is_active, sort_order)
  VALUES (v_tenant_a, 'Hidden Tag ' || v_suf, 'hidden-tag-' || v_suf, '#999999', false, 2)
  RETURNING id INTO v_tag_inact;

  INSERT INTO public.shipment_progress_flow_stages (flow_id, tag_id, sort_order)
  VALUES (v_flow_a, v_tag_act, 1), (v_flow_a, v_tag_inact, 2);

  -- Shipments for Tenant A
  INSERT INTO public.global_shipments (
    tenant_id, name, type, status, received_weight, total_weight_kg,
    progress_flow_id, progress_tag_id
  ) VALUES (
    v_tenant_a, 'SHP-A-' || v_suf, 'local', 'in_transit', 2, 2,
    v_flow_a, v_tag_act
  )
  RETURNING id INTO v_ship_a;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, product_weight, package_weight
  ) VALUES (
    v_ship_a, 'Widget A ' || v_suf, 10, 0, 100, 100, 0
  )
  RETURNING id INTO v_ship_a_item;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant_a, v_ship_a_item, 6, 'sellable', 'general', 100)
  RETURNING id INTO v_out_sell;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant_a, v_ship_a_item, 2, 'unsellable', 'damaged', 100)
  RETURNING id INTO v_out_dmg;

  -- Cancelled shipment for Tenant A
  INSERT INTO public.global_shipments (tenant_id, name, type, status, received_weight, total_weight_kg)
  VALUES (v_tenant_a, 'SHP-CAN-' || v_suf, 'local', 'cancelled', 1, 1)
  RETURNING id INTO v_ship_can;

  -- Shipment + Stock for Tenant B
  INSERT INTO public.global_shipments (tenant_id, name, type, status, received_weight, total_weight_kg)
  VALUES (v_tenant_b, 'SHP-B-' || v_suf, 'local', 'received', 1, 1)
  RETURNING id INTO v_ship_b;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, product_weight, package_weight
  ) VALUES (v_ship_b, 'Widget B ' || v_suf, 5, 5, 50, 100, 0)
  RETURNING id INTO v_ship_b_item;

  INSERT INTO public.global_stocks (
    tenant_id, shipment_item_id, stock_type_id, quantity, is_usable, availability, location_id, grade_tag_id
  ) VALUES (
    v_tenant_b, v_ship_b_item, NULL, 5, true, 'sellable', v_loc_b, public.default_stock_grade_tag_id()
  )
  RETURNING id INTO v_gs_b;

  -- Vendors for Tenant A & Tenant B
  INSERT INTO public.vendors (tenant_id, name, code, market_code)
  VALUES (v_tenant_a, 'Vendor A ' || v_suf, 'VA-' || v_suf, 'BD')
  RETURNING id INTO v_vendor_a;

  INSERT INTO public.vendors (tenant_id, name, code, market_code)
  VALUES (v_tenant_b, 'Vendor B ' || v_suf, 'VB-' || v_suf, 'BD')
  RETURNING id INTO v_vendor_b;

  -- Customer group, profile, product, shop, shop_order (vendor_catalog, procuring)
  INSERT INTO public.customer_groups (tenant_id, name)
  VALUES (v_tenant_a, 'CG RPT ' || v_suf)
  RETURNING id INTO v_cg_a;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, customer_group_id, name, phone, is_active)
  VALUES (v_tenant_a, 'customer', v_cg_a, v_cg_a, 'Customer RPT ' || v_suf, '01700000001', true)
  RETURNING id INTO v_prof_a;

  INSERT INTO public.products (tenant_id, name, product_code)
  VALUES (v_tenant_a, 'Demand Prod ' || v_suf, 'DP-' || v_suf)
  RETURNING id INTO v_prod_a;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, vendor_code, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant_a, 'Vendor Shop ' || v_suf, 'vshop-' || v_suf,
    'vendor_catalog'::public.shop_type_enum, 'PC', 'procurement_intent'::public.shop_order_mode_enum, true,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  )
  RETURNING id INTO v_shop_a;

  INSERT INTO public.shop_orders (
    tenant_id, shop_id, shop_type_snapshot, order_mode_snapshot, customer_group_id, profile_id,
    order_no, name, status, created_by_email
  ) VALUES (
    v_tenant_a, v_shop_a, 'vendor_catalog', 'procurement_intent'::public.shop_order_mode_enum, v_cg_a, v_prof_a,
    'SO-RPT-' || v_suf, 'Order RPT ' || v_suf, 'procuring', v_email_admin_a
  )
  RETURNING id INTO v_order_a;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity, confirmed_quantity
  ) VALUES (
    v_order_a, v_prod_a, 'Demand Prod ' || v_suf, 5, 5
  )
  RETURNING id INTO v_order_item_a;

  -- PBC costing file (procuring) with 1 open item (qty 4) + 1 assigned_shipment_id item (qty 3, excluded)
  INSERT INTO public.product_based_costing_files (
    tenant_id, name, status, profile_id, customer_group_id, vendor_id
  ) VALUES (
    v_tenant_a, 'PBC-RPT-' || v_suf, 'procuring', v_prof_a, v_cg_a, v_vendor_a
  )
  RETURNING id INTO v_pbc_a;

  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, product_id, name, quantity, confirmed_quantity, price_gbp
  ) VALUES (
    v_pbc_a, v_prod_a, 'PBC Open ' || v_suf, 4, 4, 80
  )
  RETURNING id INTO v_pbc_open;

  INSERT INTO public.product_based_costing_items (
    product_based_costing_file_id, product_id, name, quantity, confirmed_quantity, price_gbp, assigned_shipment_id
  ) VALUES (
    v_pbc_a, v_prod_a, 'PBC Assigned ' || v_suf, 3, 3, 80, v_ship_a
  )
  RETURNING id INTO v_pbc_assigned;

  INSERT INTO _rpt_ctx VALUES (
    v_tenant_a, v_tenant_b, v_bdt,
    v_loc_zone, v_loc_bin1, v_loc_bin2, v_loc_inact, v_loc_b,
    v_ship_a, v_ship_a_item, v_out_sell, v_out_dmg, v_ship_can,
    v_ship_b, v_ship_b_item, v_gs_b,
    v_flow_a, v_tag_act, v_tag_inact,
    v_vendor_a, v_vendor_b,
    v_order_a, v_order_item_a,
    v_pbc_a, v_pbc_open, v_pbc_assigned,
    v_email_admin_a, v_email_viewer_a, v_email_admin_b
  );
END;
$$;

-- =========================================================================
-- AREA 1: RECEIVING & PUTAWAY
-- =========================================================================

-- T1: Partial receiving + damaged/shortage variance
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_res jsonb;
  v_sell_qty int;
  v_dmg_qty int;
  v_rec_qty int;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  v_res := public.post_shipment_outcome_stock(
    c.ship_a,
    jsonb_build_array(
      jsonb_build_object('outcome_id', c.ship_a_out_sell, 'location_id', c.loc_a_bin1)
    )
  );

  SELECT coalesce(sum(quantity), 0)::int INTO v_sell_qty
  FROM public.global_stocks WHERE outcome_id = c.ship_a_out_sell;

  SELECT coalesce(sum(quantity), 0)::int INTO v_dmg_qty
  FROM public.global_stocks WHERE outcome_id = c.ship_a_out_dmg;

  SELECT received_quantity INTO v_rec_qty
  FROM public.global_shipment_items WHERE id = c.ship_a_item;

  IF v_sell_qty <> 6 OR v_dmg_qty <> 0 OR v_rec_qty <> 8 THEN
    RAISE EXCEPTION 'unexpected partial receive state: sell=%, dmg=%, rec=%', v_sell_qty, v_dmg_qty, v_rec_qty;
  END IF;
END;
$$;
SELECT ok(true, 'T1: partial receiving posts sellable stock, skips unsellable, updates received_quantity');

-- T2: Incremental partial receiving idempotency (delta-only posting)
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_res jsonb;
  v_sell_qty int;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  v_res := public.post_shipment_outcome_stock(c.ship_a, NULL);
  IF (v_res ->> 'stock_rows_posted')::int <> 0 THEN
    RAISE EXCEPTION 'expected 0 stock_rows_posted on idempotent retry, got %', v_res;
  END IF;

  UPDATE public.global_shipment_item_outcomes
  SET quantity = 8
  WHERE id = c.ship_a_out_sell;

  v_res := public.post_shipment_outcome_stock(
    c.ship_a,
    jsonb_build_array(
      jsonb_build_object('outcome_id', c.ship_a_out_sell, 'location_id', c.loc_a_bin1)
    )
  );

  SELECT coalesce(sum(quantity), 0)::int INTO v_sell_qty
  FROM public.global_stocks WHERE outcome_id = c.ship_a_out_sell;

  IF v_sell_qty <> 8 THEN
    RAISE EXCEPTION 'expected total sellable stock 8 after +2 delta, got %', v_sell_qty;
  END IF;
END;
$$;
SELECT ok(true, 'T2: incremental partial receiving posts only delta without double counting');

-- T3: post_shipment_outcome_stock rejects cancelled shipment and non-leaf/inactive/cross-tenant location
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  BEGIN
    PERFORM public.post_shipment_outcome_stock(c.ship_a_cancelled, NULL);
    RAISE EXCEPTION 'expected error on cancelled shipment';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%cancelled%' THEN RAISE; END IF;
  END;

  UPDATE public.global_shipment_item_outcomes SET quantity = 9 WHERE id = c.ship_a_out_sell;

  BEGIN
    PERFORM public.post_shipment_outcome_stock(
      c.ship_a,
      jsonb_build_array(jsonb_build_object('outcome_id', c.ship_a_out_sell, 'location_id', c.loc_a_zone))
    );
    RAISE EXCEPTION 'expected error on non-leaf putaway location';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid put-away location%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.post_shipment_outcome_stock(
      c.ship_a,
      jsonb_build_array(jsonb_build_object('outcome_id', c.ship_a_out_sell, 'location_id', c.loc_a_inactive))
    );
    RAISE EXCEPTION 'expected error on inactive putaway location';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid put-away location%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.post_shipment_outcome_stock(
      c.ship_a,
      jsonb_build_array(jsonb_build_object('outcome_id', c.ship_a_out_sell, 'location_id', c.loc_b_bin))
    );
    RAISE EXCEPTION 'expected error on cross-tenant putaway location';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid put-away location%' THEN RAISE; END IF;
  END;

  UPDATE public.global_shipment_item_outcomes SET quantity = 8 WHERE id = c.ship_a_out_sell;
END;
$$;
SELECT ok(true, 'T3: post_shipment_outcome_stock rejects cancelled shipment and non-leaf/inactive/cross-tenant locations');

-- T4: Stock locations CRUD happy path (upsert, set_default, delete promotes another leaf)
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_new_loc public.stock_locations;
  v_def_loc public.stock_locations;
  v_has_def boolean;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  v_new_loc := public.upsert_stock_location(
    c.tenant_a, 'B3-TMP', 'Bin Temp', 'warehouse', true, 10, true, false, NULL, NULL
  );
  v_def_loc := public.set_default_stock_location(v_new_loc.id);
  IF NOT v_def_loc.is_default THEN
    RAISE EXCEPTION 'expected v_new_loc to become default';
  END IF;

  PERFORM public.delete_stock_location(v_new_loc.id);

  SELECT EXISTS (
    SELECT 1 FROM public.stock_locations
    WHERE tenant_id = c.tenant_a AND is_default = true AND is_active = true
  ) INTO v_has_def;

  IF NOT v_has_def THEN
    RAISE EXCEPTION 'expected another active leaf to be promoted to default after delete';
  END IF;
END;
$$;
SELECT ok(true, 'T4: stock_locations upsert, set_default, and delete promotes fallback leaf default');

-- T5: Stock locations guards: non-leaf default, inactive default, self-parent, viewer denied
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  BEGIN
    PERFORM public.set_default_stock_location(c.loc_a_zone);
    RAISE EXCEPTION 'expected error setting non-leaf zone as default';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%leaf%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.set_default_stock_location(c.loc_a_inactive);
    RAISE EXCEPTION 'expected error setting inactive bin as default';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%inactive%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.upsert_stock_location(
      c.tenant_a, 'B2-SELF', 'Bin Self', 'warehouse', true, 0, true, false, c.loc_a_bin2, c.loc_a_bin2
    );
    RAISE EXCEPTION 'expected error on self-parent';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%own parent%' AND SQLERRM NOT ILIKE '%nesting%' AND SQLERRM NOT ILIKE '%cannot%' AND SQLERRM NOT ILIKE '%warehouse%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp.set_auth(c.email_viewer_a, 'authenticated', c.tenant_a);
  BEGIN
    PERFORM public.upsert_stock_location(
      c.tenant_a, 'B-UNAUTH', 'Unauth Bin', 'warehouse', true, 0, true, false, NULL, NULL
    );
    RAISE EXCEPTION 'expected viewer to be denied upsert_stock_location';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%not allowed%' THEN RAISE; END IF;
  END;
END;
$$;
SELECT ok(true, 'T5: stock_locations guards reject non-leaf/inactive default, self-parent, and viewer');

-- T6: Stock movement location_transfer happy path (partial split Bin1 -> Bin2)
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_gs_id bigint;
  v_mov jsonb;
  v_mov_id bigint;
  v_q1 int;
  v_q2 int;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  SELECT id INTO v_gs_id
  FROM public.global_stocks
  WHERE outcome_id = c.ship_a_out_sell AND location_id = c.loc_a_bin1
  LIMIT 1;

  v_mov := public.create_stock_movement(c.tenant_a, 'location_transfer', 'Move 3 to Bin2', NULL, NULL);
  v_mov_id := (v_mov -> 'movement' ->> 'id')::bigint;

  PERFORM public.add_stock_movement_line(
    v_mov_id, v_gs_id, 3, c.loc_a_bin1, c.loc_a_bin2, 'sellable', 'sellable', NULL, NULL
  );
  PERFORM public.post_stock_movement(v_mov_id);

  SELECT coalesce(sum(quantity), 0)::int INTO v_q1
  FROM public.global_stocks WHERE shipment_item_id = c.ship_a_item AND location_id = c.loc_a_bin1;
  SELECT coalesce(sum(quantity), 0)::int INTO v_q2
  FROM public.global_stocks WHERE shipment_item_id = c.ship_a_item AND location_id = c.loc_a_bin2;

  IF v_q1 <> 5 OR v_q2 <> 3 THEN
    RAISE EXCEPTION 'expected Bin1=5, Bin2=3 after transfer, got Bin1=%, Bin2=%', v_q1, v_q2;
  END IF;
END;
$$;
SELECT ok(true, 'T6: location_transfer splits stock cleanly from Bin1 (8->5) to Bin2 (3)');

-- T7: Negative stock prevention & idempotency on post_stock_movement
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_gs_id bigint;
  v_mov_id bigint;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  SELECT id INTO v_gs_id
  FROM public.global_stocks
  WHERE shipment_item_id = c.ship_a_item AND location_id = c.loc_a_bin1
  LIMIT 1;

  v_mov_id := (public.create_stock_movement(c.tenant_a, 'location_transfer', 'Over transfer', NULL, NULL) -> 'movement' ->> 'id')::bigint;
  PERFORM public.add_stock_movement_line(v_mov_id, v_gs_id, 50, c.loc_a_bin1, c.loc_a_bin2, NULL, NULL, NULL, NULL);
  BEGIN
    PERFORM public.post_stock_movement(v_mov_id);
    RAISE EXCEPTION 'expected insufficient stock error on over-transfer';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%insufficient stock%' THEN RAISE; END IF;
  END;

  v_mov_id := (public.create_stock_movement(c.tenant_a, 'adjustment', 'Over adjust', NULL, NULL) -> 'movement' ->> 'id')::bigint;
  PERFORM public.add_stock_movement_line(v_mov_id, v_gs_id, 50, c.loc_a_bin1, NULL, 'sellable', NULL, NULL, NULL);
  BEGIN
    PERFORM public.post_stock_movement(v_mov_id);
    RAISE EXCEPTION 'expected negative stock error on adjustment';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%negative%' THEN RAISE; END IF;
  END;

  SELECT id INTO v_mov_id FROM public.stock_movements WHERE tenant_id = c.tenant_a AND is_posted = true LIMIT 1;
  BEGIN
    PERFORM public.post_stock_movement(v_mov_id);
    RAISE EXCEPTION 'expected already posted error';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%already posted%' THEN RAISE; END IF;
  END;
END;
$$;
SELECT ok(true, 'T7: post_stock_movement prevents negative stock on transfer/adjustment and blocks double-post');

-- T8: BUG-HUNT: location_transfer split must preserve outcome_id so re-receiving does not double-count
SELECT is(
  (
    SELECT coalesce(sum(gs.quantity), 0)::int
    FROM public.global_stocks gs, _rpt_ctx c
    WHERE gs.outcome_id = c.ship_a_out_sell
  ),
  8,
  'BUG-HUNT T8: location_transfer preserves outcome_id on split global_stocks row (total outcome stock stays 8)'
);

-- T9: BUG-HUNT: Cross-tenant stock_id in add_stock_movement_line / post_stock_movement must be rejected
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_mov_id bigint;
  v_rejected boolean := false;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);
  v_mov_id := (public.create_stock_movement(c.tenant_a, 'adjustment', 'Cross-tenant steal', NULL, NULL) -> 'movement' ->> 'id')::bigint;
  BEGIN
    PERFORM public.add_stock_movement_line(v_mov_id, c.gs_b, 2, c.loc_b_bin, NULL, 'sellable', NULL, NULL, NULL);
    PERFORM public.post_stock_movement(v_mov_id);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := true;
  END;
  PERFORM set_config('rpt.t9', CASE WHEN v_rejected THEN 'ok' ELSE 'bug' END, true);
END;
$$;
SELECT ok(current_setting('rpt.t9', true) = 'ok', 'BUG-HUNT T9: Tenant A movement must reject Tenant B stock_id');

-- T10: BUG-HUNT: post_stock_movement must reject inactive, non-leaf, or cross-tenant to_location_id
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_gs_id bigint;
  v_mov_id bigint;
  v_rejected boolean := false;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);
  SELECT id INTO v_gs_id FROM public.global_stocks WHERE shipment_item_id = c.ship_a_item AND location_id = c.loc_a_bin1 LIMIT 1;
  v_mov_id := (public.create_stock_movement(c.tenant_a, 'location_transfer', 'Bad dest loc', NULL, NULL) -> 'movement' ->> 'id')::bigint;
  BEGIN
    PERFORM public.add_stock_movement_line(v_mov_id, v_gs_id, 1, c.loc_a_bin1, c.loc_a_inactive, 'sellable', 'sellable', NULL, NULL);
    PERFORM public.post_stock_movement(v_mov_id);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := true;
  END;
  PERFORM set_config('rpt.t10', CASE WHEN v_rejected THEN 'ok' ELSE 'bug' END, true);
END;
$$;
SELECT ok(current_setting('rpt.t10', true) = 'ok', 'BUG-HUNT T10: post_stock_movement must reject inactive/non-leaf/cross-tenant destination location');

-- T11: BUG-HUNT: Unprivileged viewer member must NOT be allowed to create_stock_movement or insert into stock_movements
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_rejected boolean := false;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_viewer_a, 'authenticated', c.tenant_a);
  BEGIN
    PERFORM public.create_stock_movement(c.tenant_a, 'adjustment', 'Viewer abuse', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := true;
  END;
  PERFORM set_config('rpt.t11', CASE WHEN v_rejected THEN 'ok' ELSE 'bug' END, true);
END;
$$;
SELECT ok(current_setting('rpt.t11', true) = 'ok', 'BUG-HUNT T11: unprivileged viewer member must be denied create_stock_movement');

-- T12: BUG-HUNT: Fractional line quantity (0.4) must NOT silently truncate to 0 and mark movement posted
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_gs_id bigint;
  v_mov_id bigint;
  v_rejected boolean := false;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);
  SELECT id INTO v_gs_id FROM public.global_stocks WHERE shipment_item_id = c.ship_a_item AND location_id = c.loc_a_bin1 LIMIT 1;
  v_mov_id := (public.create_stock_movement(c.tenant_a, 'location_transfer', 'Fractional qty', NULL, NULL) -> 'movement' ->> 'id')::bigint;
  BEGIN
    PERFORM public.add_stock_movement_line(v_mov_id, v_gs_id, 0.4, c.loc_a_bin1, c.loc_a_bin2, 'sellable', 'sellable', NULL, NULL);
    PERFORM public.post_stock_movement(v_mov_id);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := true;
  END;
  PERFORM set_config('rpt.t12', CASE WHEN v_rejected THEN 'ok' ELSE 'bug' END, true);
END;
$$;
SELECT ok(current_setting('rpt.t12', true) = 'ok', 'BUG-HUNT T12: fractional stock movement quantity must be rejected instead of truncating to 0');

-- =========================================================================
-- AREA 2: PROCUREMENT DEMAND
-- =========================================================================

-- T13: Demand aggregation from shop_order & pbc_costing_file (excluding assigned_shipment_id lines)
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_list jsonb;
  v_doc_so jsonb;
  v_doc_pbc jsonb;
  v_get_so jsonb;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  v_list := public.list_procurement_demand_buy_documents(c.tenant_a, NULL, NULL, 50, 0);

  SELECT d.value INTO v_doc_so
  FROM jsonb_array_elements(v_list -> 'documents') d(value)
  WHERE d.value ->> 'document_type' = 'shop_order'
    AND (d.value ->> 'document_id')::bigint = c.shop_order_a;

  SELECT d.value INTO v_doc_pbc
  FROM jsonb_array_elements(v_list -> 'documents') d(value)
  WHERE d.value ->> 'document_type' = 'pbc_costing_file'
    AND (d.value ->> 'document_id')::bigint = c.pbc_file_a;

  IF v_doc_so IS NULL OR (v_doc_so ->> 'total_need_quantity')::int <> 5 THEN
    RAISE EXCEPTION 'expected shop_order total_need_quantity=5, got %', v_doc_so;
  END IF;

  IF v_doc_pbc IS NULL OR (v_doc_pbc ->> 'total_need_quantity')::int <> 4 THEN
    RAISE EXCEPTION 'expected pbc_costing_file total_need_quantity=4 (excluding assigned_shipment_id), got %', v_doc_pbc;
  END IF;

  v_get_so := public.get_procurement_demand_buy_document(c.tenant_a, 'shop_order', c.shop_order_a, NULL, 50, NULL);
  IF jsonb_array_length(v_get_so -> 'items') <> 1 THEN
    RAISE EXCEPTION 'expected 1 item in get_procurement_demand_buy_document, got %', v_get_so;
  END IF;
END;
$$;
SELECT ok(true, 'T13: demand aggregation sums shop_order (5) and open pbc_costing_file (4) excluding assigned lines');

-- T14: upsert_preorder_demand, bulk_upsert_preorder_demand_vendor_placements, fill_preorder_demand_placed_quantities_for_document
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_bulk jsonb;
  v_fill jsonb;
  v_placed int;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  v_bulk := public.bulk_upsert_preorder_demand_vendor_placements(
    c.tenant_a,
    jsonb_build_array(
      jsonb_build_object(
        'source_type', 'shop_order_item',
        'source_id', c.shop_order_item_a,
        'vendor_placements', jsonb_build_array(
          jsonb_build_object(
            'vendor_id', c.vendor_a,
            'vendor_code', (SELECT code FROM public.vendors WHERE id = c.vendor_a),
            'quantity', 3
          )
        )
      )
    )
  );
  IF (v_bulk ->> 'updated_count')::int <> 1 THEN
    RAISE EXCEPTION 'expected updated_count=1, got %', v_bulk;
  END IF;

  SELECT placed_quantity INTO v_placed
  FROM public.preorder_demand
  WHERE source_type = 'shop_order_item' AND source_id = c.shop_order_item_a;

  IF v_placed <> 3 THEN
    RAISE EXCEPTION 'expected placed_quantity=3 after bulk upsert, got %', v_placed;
  END IF;

  v_fill := public.fill_preorder_demand_placed_quantities_for_document(c.tenant_a, 'shop_order', c.shop_order_a);
  SELECT placed_quantity INTO v_placed
  FROM public.preorder_demand
  WHERE source_type = 'shop_order_item' AND source_id = c.shop_order_item_a;

  IF v_placed <> 5 THEN
    RAISE EXCEPTION 'expected placed_quantity=5 after fill, got %', v_placed;
  END IF;
END;
$$;
SELECT ok(true, 'T14: bulk_upsert_preorder_demand_vendor_placements & fill_preorder_demand_placed_quantities work');

-- T15: Demand guards: negative placed_quantity, delivered > open_qty, non-procuring status
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  BEGIN
    PERFORM public.upsert_preorder_demand(c.tenant_a, 'shop_order_item', c.shop_order_item_a, c.vendor_a, -1, NULL, NULL, NULL);
    RAISE EXCEPTION 'expected error on negative placed_quantity';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%negative%' THEN RAISE; END IF;
  END;

  -- Non-procuring status (temporarily set to dispatch)
  UPDATE public.shop_orders SET status = 'dispatch' WHERE id = c.shop_order_a;
  BEGIN
    PERFORM public.upsert_preorder_demand(c.tenant_a, 'shop_order_item', c.shop_order_item_a, c.vendor_a, 2, NULL, NULL, NULL);
    RAISE EXCEPTION 'expected error updating placed_quantity on dispatch order';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%procuring%' THEN RAISE; END IF;
  END;
  UPDATE public.shop_orders SET status = 'procuring' WHERE id = c.shop_order_a;
END;
$$;
SELECT ok(true, 'T15: upsert_preorder_demand rejects negative placed_quantity and non-procuring placement updates');

-- T16: Cross-tenant & unprivileged access denied on procurement demand RPCs
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;

  PERFORM pg_temp.set_auth(c.email_admin_b, 'authenticated', c.tenant_b);
  BEGIN
    PERFORM public.list_procurement_demand_buy_documents(c.tenant_a, NULL, NULL, 50, 0);
    RAISE EXCEPTION 'expected Tenant B to be denied list_procurement_demand_buy_documents on Tenant A';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.upsert_preorder_demand(c.tenant_a, 'shop_order_item', c.shop_order_item_a, c.vendor_a, 1, NULL, NULL, NULL);
    RAISE EXCEPTION 'expected Tenant B to be denied upsert_preorder_demand on Tenant A';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access denied%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp.set_auth(c.email_viewer_a, 'authenticated', c.tenant_a);
  BEGIN
    PERFORM public.set_preorder_demand_vendor_for_document(c.tenant_a, 'shop_order', c.shop_order_a, c.vendor_a);
    RAISE EXCEPTION 'expected viewer to be denied set_preorder_demand_vendor_for_document';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access denied%' THEN RAISE; END IF;
  END;
END;
$$;
SELECT ok(true, 'T16: cross-tenant and viewer callers denied on procurement demand RPCs');

-- T17: BUG-HUNT: set_preorder_demand_vendor_for_document must reject cross-tenant vendor_id
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_rejected boolean := false;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);
  BEGIN
    PERFORM public.set_preorder_demand_vendor_for_document(c.tenant_a, 'shop_order', c.shop_order_a, c.vendor_b);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := true;
  END;
  PERFORM set_config('rpt.t17', CASE WHEN v_rejected THEN 'ok' ELSE 'bug' END, true);
END;
$$;
SELECT ok(current_setting('rpt.t17', true) = 'ok', 'BUG-HUNT T17: set_preorder_demand_vendor_for_document must reject vendor_id from another tenant');

-- T18: close_preorder_demand_document requires dispatch status and valid close_action
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);

  BEGIN
    PERFORM public.close_preorder_demand_document(c.tenant_a, 'shop_order', c.shop_order_a, 'take');
    RAISE EXCEPTION 'expected error closing procuring document';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%dispatch%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.close_preorder_demand_document(c.tenant_a, 'shop_order', c.shop_order_a, 'invalid_action');
    RAISE EXCEPTION 'expected error on invalid close_action';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%close_action%' THEN RAISE; END IF;
  END;
END;
$$;
SELECT ok(true, 'T18: close_preorder_demand_document enforces dispatch status and valid close_action');

-- =========================================================================
-- AREA 3: PUBLIC SHIPMENT TRACKING
-- =========================================================================

-- T19: generate_shipment_tracking_token + anon get_shipment_public_status returns milestones & excludes inactive tags
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_tok text;
  v_res jsonb;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);
  v_tok := public.generate_shipment_tracking_token(c.ship_a);

  IF v_tok IS NULL OR length(v_tok) < 16 THEN
    RAISE EXCEPTION 'expected valid tracking token, got %', v_tok;
  END IF;

  PERFORM pg_temp.set_auth(NULL, 'anon', NULL);
  v_res := public.get_shipment_public_status(v_tok);

  IF v_res IS NULL
    OR (v_res ->> 'id')::bigint <> c.ship_a
    OR (v_res -> 'progress_tag' ->> 'id')::bigint <> c.tag_active
    OR jsonb_array_length(v_res -> 'progress_tags') <> 1
  THEN
    RAISE EXCEPTION 'unexpected public tracking payload (inactive tag should be excluded): %', v_res;
  END IF;
END;
$$;
SELECT ok(true, 'T19: anon get_shipment_public_status returns safe milestones and excludes inactive tags');

-- T20: No PII / supplier / cost / internal notes leak in get_shipment_public_status
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_tok text;
  v_res jsonb;
  v_keys text[];
  v_forbidden text[] := ARRAY[
    'vendor_id', 'vendor_name', 'purchase_price', 'cost', 'total_cost',
    'email', 'phone', 'address', 'profile_id', 'tenant_id',
    'public_tracking_token', 'notes', 'created_by_email'
  ];
  v_k text;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  RESET role;
  SELECT public_tracking_token INTO v_tok FROM public.global_shipments WHERE id = c.ship_a;

  PERFORM pg_temp.set_auth(NULL, 'anon', NULL);
  v_res := public.get_shipment_public_status(v_tok);

  SELECT array_agg(k) INTO v_keys FROM jsonb_object_keys(v_res) AS k;
  FOREACH v_k IN ARRAY v_forbidden LOOP
    IF v_k = ANY(v_keys) THEN
      RAISE EXCEPTION 'forbidden PII/cost/supplier key % leaked in public tracking!', v_k;
    END IF;
  END LOOP;
END;
$$;
SELECT ok(true, 'T20: get_shipment_public_status exposes no supplier, cost, notes, or customer PII');

-- T21: Null, empty, unknown, and revoked tokens return NULL
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_tok text;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  RESET role;
  SELECT public_tracking_token INTO v_tok FROM public.global_shipments WHERE id = c.ship_a;

  PERFORM pg_temp.set_auth(NULL, 'anon', NULL);
  IF public.get_shipment_public_status(NULL) IS NOT NULL
     OR public.get_shipment_public_status('') IS NOT NULL
     OR public.get_shipment_public_status('nonexistent-token-xyz') IS NOT NULL THEN
    RAISE EXCEPTION 'expected NULL for null/empty/unknown token';
  END IF;

  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);
  PERFORM public.revoke_shipment_tracking_token(c.ship_a);

  PERFORM pg_temp.set_auth(NULL, 'anon', NULL);
  IF public.get_shipment_public_status(v_tok) IS NOT NULL THEN
    RAISE EXCEPTION 'expected NULL after token revocation';
  END IF;
END;
$$;
SELECT ok(true, 'T21: get_shipment_public_status returns NULL for null/empty/unknown/revoked tokens');

-- T22: Cross-tenant isolation on generate/revoke tracking token
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_b, 'authenticated', c.tenant_b);

  BEGIN
    PERFORM public.generate_shipment_tracking_token(c.ship_a);
    RAISE EXCEPTION 'expected Tenant B to be denied generate_shipment_tracking_token on Tenant A';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%not authorized%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.revoke_shipment_tracking_token(c.ship_a);
    RAISE EXCEPTION 'expected Tenant B to be denied revoke_shipment_tracking_token on Tenant A';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%not authorized%' THEN RAISE; END IF;
  END;
END;
$$;
SELECT ok(true, 'T22: cross-tenant user denied generate/revoke shipment tracking token');

-- T23: BUG-HUNT: Unprivileged viewer member must NOT be allowed to generate/revoke tracking token
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
  v_rejected boolean := false;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_viewer_a, 'authenticated', c.tenant_a);
  BEGIN
    PERFORM public.generate_shipment_tracking_token(c.ship_a);
  EXCEPTION WHEN OTHERS THEN
    v_rejected := true;
  END;
  PERFORM set_config('rpt.t23', CASE WHEN v_rejected THEN 'ok' ELSE 'bug' END, true);
END;
$$;
SELECT ok(current_setting('rpt.t23', true) = 'ok', 'BUG-HUNT T23: unprivileged viewer member must be denied generate_shipment_tracking_token');

-- T24: BUG-HUNT: get_shipment_public_status must return NULL for cancelled or archived shipments
DO $$
DECLARE
  c _rpt_ctx%ROWTYPE;
BEGIN
  SELECT * INTO c FROM _rpt_ctx;
  PERFORM pg_temp.set_auth(c.email_admin_a, 'authenticated', c.tenant_a);
END;
$$;
SELECT is(
  (
    WITH tok AS (
      SELECT public.generate_shipment_tracking_token(c.ship_a_cancelled) AS t
      FROM _rpt_ctx c
    )
    SELECT public.get_shipment_public_status((SELECT t FROM tok))
  ),
  NULL::jsonb,
  'BUG-HUNT T24: get_shipment_public_status must return NULL for cancelled shipments'
);

SELECT * FROM finish();

ROLLBACK;
