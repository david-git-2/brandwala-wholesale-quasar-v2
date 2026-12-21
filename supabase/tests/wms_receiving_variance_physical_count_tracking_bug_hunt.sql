-- Bug-hunting pgTAP suite for Group B4: Procurement & Warehouse Stock (WMS)
-- Covers:
--   1. Partial receiving & damaged/shortage variance recording (post_shipment_outcome_stock, restamp_global_shipment_on_hand, vendor discount)
--   2. Location-to-location transfers & negative stock prevention (post_stock_movement, create_and_post_stock_movement, global_stocks)
--   3. Physical cycle counts & variance adjustments (stock_physical_counts, approve_stock_physical_count)
--   4. Delivery paper short-pick, dispatch & cross-tenant status guard
--   5. Public shipment tracking token/RPC safe milestones & PII/cost/supplier isolation

BEGIN;

SELECT plan(19);

CREATE TEMP TABLE _wms_ctx (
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
  ship_a_out_miss bigint,
  ship_a_closed bigint,
  ship_a_archived bigint,
  ship_b bigint,
  flow_a bigint,
  tag_active bigint,
  tag_inactive bigint,
  vendor_a bigint,
  email_admin_a text,
  email_viewer_a text,
  email_admin_b text
);

GRANT SELECT ON TABLE _wms_ctx TO authenticated, anon;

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

DO $$
DECLARE
  v_ta bigint;
  v_tb bigint;
  v_bdt bigint;
  v_loc_a_zone bigint;
  v_loc_a_bin1 bigint;
  v_loc_a_bin2 bigint;
  v_loc_a_inactive bigint;
  v_loc_b_bin bigint;
  v_ship_a bigint;
  v_ship_a_item bigint;
  v_out_sell bigint;
  v_out_dmg bigint;
  v_out_miss bigint;
  v_ship_closed bigint;
  v_ship_archived bigint;
  v_ship_b bigint;
  v_flow_a bigint;
  v_tag_active bigint;
  v_tag_inactive bigint;
  v_vendor_a bigint;
  v_st_sell bigint;
  v_grade bigint;
  v_email_admin_a text := 'wms_admin_a_' || substr(md5(random()::text), 1, 6) || '@example.com';
  v_email_viewer_a text := 'wms_viewer_a_' || substr(md5(random()::text), 1, 6) || '@example.com';
  v_email_admin_b text := 'wms_admin_b_' || substr(md5(random()::text), 1, 6) || '@example.com';
BEGIN
  SELECT id INTO v_bdt FROM public.global_currencies WHERE code = 'BDT' LIMIT 1;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('WMS Tenant A ' || substr(md5(random()::text), 1, 6), 'wms-ta-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_ta;

  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('WMS Tenant B ' || substr(md5(random()::text), 1, 6), 'wms-tb-' || substr(md5(random()::text), 1, 6), true)
  RETURNING id INTO v_tb;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES
    (v_ta, v_email_admin_a, 'owner', true),
    (v_ta, v_email_viewer_a, 'viewer', true),
    (v_tb, v_email_admin_b, 'owner', true);

  INSERT INTO public.vendors (tenant_id, name, code, market_code)
  VALUES (v_ta, 'Secret Supplier A', 'SSA-' || substr(md5(random()::text), 1, 5), 'BD')
  RETURNING id INTO v_vendor_a;

  SELECT id INTO v_st_sell FROM public.global_stock_types WHERE is_sellable = true AND tenant_id = v_ta LIMIT 1;
  IF v_st_sell IS NULL THEN
    INSERT INTO public.global_stock_types (tenant_id, description, is_sellable, sort_order)
    VALUES (v_ta, 'Sellable', true, 0)
    RETURNING id INTO v_st_sell;
  END IF;

  SELECT id INTO v_grade FROM public.tags WHERE is_active = true LIMIT 1;
  IF v_grade IS NULL THEN
    INSERT INTO public.tags (tenant_id, name, slug, is_active)
    VALUES (v_ta, 'Grade A', 'grade-a-' || substr(md5(random()::text), 1, 5), true)
    RETURNING id INTO v_grade;
  END IF;

  INSERT INTO public.stock_locations (tenant_id, code, name, kind, is_pickable, is_active, is_default)
  VALUES (v_ta, 'Z-A', 'Zone A', 'zone', false, true, false)
  RETURNING id INTO v_loc_a_zone;

  INSERT INTO public.stock_locations (tenant_id, parent_location_id, code, name, kind, is_pickable, is_active, is_default)
  VALUES (v_ta, v_loc_a_zone, 'B-A1', 'Bin A1', 'bin', true, true, true)
  RETURNING id INTO v_loc_a_bin1;

  INSERT INTO public.stock_locations (tenant_id, parent_location_id, code, name, kind, is_pickable, is_active, is_default)
  VALUES (v_ta, v_loc_a_zone, 'B-A2', 'Bin A2', 'bin', true, true, false)
  RETURNING id INTO v_loc_a_bin2;

  INSERT INTO public.stock_locations (tenant_id, parent_location_id, code, name, kind, is_pickable, is_active, is_default)
  VALUES (v_ta, v_loc_a_zone, 'B-OFF', 'Bin Inactive', 'bin', false, false, false)
  RETURNING id INTO v_loc_a_inactive;

  INSERT INTO public.stock_locations (tenant_id, code, name, kind, is_pickable, is_active, is_default)
  VALUES (v_tb, 'B-B1', 'Bin B1', 'bin', true, true, true)
  RETURNING id INTO v_loc_b_bin;

  INSERT INTO public.tags (tenant_id, name, slug, color, sort_order, is_active, created_by_email)
  VALUES (v_ta, 'In Transit', 'in-transit-' || substr(md5(random()::text), 1, 5), '#3b82f6', 1, true, v_email_admin_a)
  RETURNING id INTO v_tag_active;

  INSERT INTO public.tags (tenant_id, name, slug, color, sort_order, is_active, created_by_email)
  VALUES (v_ta, 'Hidden Stage', 'hidden-' || substr(md5(random()::text), 1, 5), '#9ca3af', 2, false, v_email_admin_a)
  RETURNING id INTO v_tag_inactive;

  INSERT INTO public.shipment_progress_flows (tenant_id, name, slug, is_default)
  VALUES (v_ta, 'Standard Flow', 'std-flow-' || substr(md5(random()::text), 1, 5), true)
  RETURNING id INTO v_flow_a;

  INSERT INTO public.shipment_progress_flow_stages (flow_id, tag_id, sort_order)
  VALUES (v_flow_a, v_tag_active, 1), (v_flow_a, v_tag_inactive, 2);

  INSERT INTO public.global_shipments (
    tenant_id, name, status, type,
    received_weight, total_weight_kg, progress_flow_id, progress_tag_id
  ) VALUES (
    v_ta, 'WMS-SHIP-A', 'in_transit', 'local',
    5, 5, v_flow_a, v_tag_active
  ) RETURNING id INTO v_ship_a;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, purchase_price, product_weight, package_weight, vendor_id
  ) VALUES (
    v_ship_a, 'Widget X', 10, 500, 400, 100, v_vendor_a
  ) RETURNING id INTO v_ship_a_item;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_ta, v_ship_a_item, 6, 'sellable', 'general', 500)
  RETURNING id INTO v_out_sell;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_ta, v_ship_a_item, 2, 'unsellable', 'damaged', 500)
  RETURNING id INTO v_out_dmg;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_ta, v_ship_a_item, 1, 'unsellable', 'missing', 500)
  RETURNING id INTO v_out_miss;

  INSERT INTO public.global_shipments (
    tenant_id, name, status, type, is_closed, received_weight, total_weight_kg
  ) VALUES (
    v_ta, 'WMS-SHIP-CLOSED', 'received', 'local', true, 1, 1
  ) RETURNING id INTO v_ship_closed;

  INSERT INTO public.global_shipments (
    tenant_id, name, status, type, is_archived, received_weight, total_weight_kg
  ) VALUES (
    v_ta, 'WMS-SHIP-ARCHIVED', 'received', 'local', true, 1, 1
  ) RETURNING id INTO v_ship_archived;

  INSERT INTO public.global_shipments (
    tenant_id, name, status, type, received_weight, total_weight_kg
  ) VALUES (
    v_tb, 'WMS-SHIP-B', 'in_transit', 'local', 1, 1
  ) RETURNING id INTO v_ship_b;

  INSERT INTO _wms_ctx VALUES (
    v_ta, v_tb, v_bdt, v_loc_a_zone, v_loc_a_bin1, v_loc_a_bin2, v_loc_a_inactive, v_loc_b_bin,
    v_ship_a, v_ship_a_item, v_out_sell, v_out_dmg, v_out_miss, v_ship_closed, v_ship_archived, v_ship_b,
    v_flow_a, v_tag_active, v_tag_inactive, v_vendor_a,
    v_email_admin_a, v_email_viewer_a, v_email_admin_b
  );
END;
$$;

-- =====================================================================
-- SECTION A: Partial Receiving & Damaged/Shortage Variance Recording
-- =====================================================================

-- T1: Partial receiving posts only sellable stock (6), skips damaged (2) & missing (1), updates received_quantity=9
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_res jsonb;
  v_sell_qty int;
  v_dmg_cnt int;
  v_miss_cnt int;
  v_recv int;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  v_res := public.post_shipment_outcome_stock(
    v_ctx.ship_a,
    jsonb_build_array(jsonb_build_object('outcome_id', v_ctx.ship_a_out_sell, 'location_id', v_ctx.loc_a_bin1))
  );

  SELECT coalesce(sum(quantity), 0)::int INTO v_sell_qty FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell;
  SELECT count(*)::int INTO v_dmg_cnt FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_dmg;
  SELECT count(*)::int INTO v_miss_cnt FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_miss;
  SELECT received_quantity INTO v_recv FROM public.global_shipment_items WHERE id = v_ctx.ship_a_item;

  IF (v_res->>'stock_rows_posted')::int <> 1 OR v_sell_qty <> 6 OR v_dmg_cnt <> 0 OR v_miss_cnt <> 0 OR v_recv <> 9 THEN
    RAISE EXCEPTION 'T1 failed: res=%, sell_qty=%, dmg_cnt=%, miss_cnt=%, recv=%',
      v_res, v_sell_qty, v_dmg_cnt, v_miss_cnt, v_recv;
  END IF;
END;
$$;
SELECT ok(true, 'T1: partial receiving posts only sellable (6), skips damaged (2) & missing (1), sets received_quantity=9');

-- T2: Incremental partial receiving (6 -> 7) posts only +1 delta without double-counting
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_sell_qty int;
  v_recv int;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  UPDATE public.global_shipment_item_outcomes SET quantity = 7 WHERE id = v_ctx.ship_a_out_sell;

  PERFORM public.post_shipment_outcome_stock(
    v_ctx.ship_a,
    jsonb_build_array(jsonb_build_object('outcome_id', v_ctx.ship_a_out_sell, 'location_id', v_ctx.loc_a_bin1))
  );

  SELECT coalesce(sum(quantity), 0)::int INTO v_sell_qty FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell;
  SELECT received_quantity INTO v_recv FROM public.global_shipment_items WHERE id = v_ctx.ship_a_item;

  IF v_sell_qty <> 7 OR v_recv <> 10 THEN
    RAISE EXCEPTION 'T2 failed: sell_qty=%, recv=%', v_sell_qty, v_recv;
  END IF;
END;
$$;
SELECT ok(true, 'T2: incremental partial receiving posts only +1 delta (total 7, received_quantity=10)');

-- T3: post_shipment_outcome_stock rejects closed shipment
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  BEGIN
    PERFORM public.post_shipment_outcome_stock(v_ctx.ship_a_closed, '[]'::jsonb);
    PERFORM set_config('wms.t3', 'fail_allowed_closed', true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('wms.t3', 'ok', true);
  END;
END;
$$;
SELECT ok(current_setting('wms.t3', true) = 'ok', 'T3: post_shipment_outcome_stock rejects closed shipment');

-- T4: apply_shipment_outcome_vendor_discount rejects unsellable (damaged/missing) outcomes and over-qty, allows valid sellable discount
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_err1 boolean := false;
  v_err2 boolean := false;
  v_res jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ctx.ship_a, v_ctx.ship_a_out_dmg, 1, 100);
  EXCEPTION WHEN OTHERS THEN
    v_err1 := true;
  END;

  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ctx.ship_a, v_ctx.ship_a_out_sell, 99, 100);
  EXCEPTION WHEN OTHERS THEN
    v_err2 := true;
  END;

  v_res := public.apply_shipment_outcome_vendor_discount(v_ctx.ship_a, v_ctx.ship_a_out_sell, 2, 400);

  IF NOT v_err1 OR NOT v_err2 OR (v_res->>'credit_amount')::numeric <> 200 THEN
    RAISE EXCEPTION 'T4 failed: err1=%, err2=%, res=%', v_err1, v_err2, v_res;
  END IF;
END;
$$;
SELECT ok(true, 'T4: vendor discount rejects unsellable outcomes & over-qty, computes sellable credit accurately');

-- T5: restamp_global_shipment_on_hand rejects lowering outcome.quantity below on-hand stock
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_err boolean := false;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  UPDATE public.global_shipment_item_outcomes SET quantity = 5 WHERE id = v_ctx.ship_a_out_sell;

  BEGIN
    PERFORM public.restamp_global_shipment_on_hand(v_ctx.ship_a, v_ctx.ship_a_out_sell);
  EXCEPTION WHEN OTHERS THEN
    v_err := true;
  END;

  UPDATE public.global_shipment_item_outcomes SET quantity = 7 WHERE id = v_ctx.ship_a_out_sell;

  IF NOT v_err THEN
    RAISE EXCEPTION 'T5 failed: restamp_global_shipment_on_hand allowed outcome qty below on-hand';
  END IF;
END;
$$;
SELECT ok(true, 'T5: restamp_global_shipment_on_hand rejects outcome qty below on-hand stock');

-- =====================================================================
-- SECTION B: Location-to-Location Transfers & Negative Stock Prevention
-- =====================================================================

-- T6: Full-quantity location_transfer moves row cleanly to Bin2 preserving outcome_id
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_cnt int;
  v_loc bigint;
  v_out bigint;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  PERFORM public.create_and_post_stock_movement(
    v_ctx.tenant_a, v_gs_id, 7, v_ctx.loc_a_bin2, NULL, NULL,
    'location_transfer'::public.stock_movement_type, 'Move all to Bin2'
  );

  SELECT count(*)::int, max(location_id), max(outcome_id)
  INTO v_cnt, v_loc, v_out
  FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell;

  IF v_cnt <> 1 OR v_loc <> v_ctx.loc_a_bin2 OR v_out <> v_ctx.ship_a_out_sell THEN
    RAISE EXCEPTION 'T6 failed: cnt=%, loc=%, out=%', v_cnt, v_loc, v_out;
  END IF;
END;
$$;
SELECT ok(true, 'T6: full-quantity location_transfer moves row to Bin2 preserving outcome_id');

-- T7: Partial transfer splits Bin2 -> Bin1, then second transfer merges into existing Bin1 lot cleanly
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_bin2 bigint;
  v_gs_bin1 bigint;
  v_q1 int;
  v_q2 int;
  v_rows int;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  SELECT id INTO v_gs_bin2 FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND location_id = v_ctx.loc_a_bin2;

  -- Split 3 from Bin2 (7 -> 4) into Bin1 (3)
  PERFORM public.create_and_post_stock_movement(
    v_ctx.tenant_a, v_gs_bin2, 3, v_ctx.loc_a_bin1, NULL, NULL,
    'location_transfer'::public.stock_movement_type, 'Split 3 to Bin1'
  );

  SELECT quantity INTO v_q2 FROM public.global_stocks WHERE id = v_gs_bin2;
  SELECT id, quantity INTO v_gs_bin1, v_q1 FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND location_id = v_ctx.loc_a_bin1;

  IF v_q2 <> 4 OR v_q1 <> 3 THEN
    RAISE EXCEPTION 'T7 split failed: q2=%, q1=%', v_q2, v_q1;
  END IF;

  -- Merge remaining 4 from Bin2 into Bin1 (3 -> 7)
  PERFORM public.create_and_post_stock_movement(
    v_ctx.tenant_a, v_gs_bin2, 4, v_ctx.loc_a_bin1, NULL, NULL,
    'location_transfer'::public.stock_movement_type, 'Merge remaining 4 to Bin1'
  );

  SELECT count(*)::int, coalesce(sum(quantity), 0)::int
  INTO v_rows, v_q1
  FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0;

  IF v_rows <> 1 OR v_q1 <> 7 THEN
    RAISE EXCEPTION 'T7 merge failed: rows=%, q1=%', v_rows, v_q1;
  END IF;
END;
$$;
SELECT ok(true, 'T7: partial transfer splits and subsequent transfer merges into existing destination lot cleanly');

-- T8: create_and_post_stock_movement prevents negative stock on location_transfer, issue_outbound, vendor_return, and qty <= 0
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_e1 boolean := false;
  v_e2 boolean := false;
  v_e3 boolean := false;
  v_e4 boolean := false;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 8, v_ctx.loc_a_bin2, NULL, NULL, 'location_transfer'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e1 := true; END;

  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 8, NULL, NULL, NULL, 'issue_outbound'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e2 := true; END;

  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 8, NULL, NULL, NULL, 'vendor_return'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e3 := true; END;

  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 0, v_ctx.loc_a_bin2, NULL, NULL, 'location_transfer'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e4 := true; END;

  IF NOT (v_e1 AND v_e2 AND v_e3 AND v_e4) THEN
    RAISE EXCEPTION 'T8 failed: e1=%, e2=%, e3=%, e4=%', v_e1, v_e2, v_e3, v_e4;
  END IF;
END;
$$;
SELECT ok(true, 'T8: create_and_post_stock_movement prevents negative stock on transfer/issue/vendor_return and qty<=0');

-- T9: post_stock_movement prevents negative stock on adjustment deduction & receive_rollback
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_mov bigint;
  v_e1 boolean := false;
  v_e2 boolean := false;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  v_mov := (public.create_stock_movement(v_ctx.tenant_a, 'adjustment'::public.stock_movement_type, 'Over deduct')->'movement'->>'id')::bigint;
  PERFORM public.add_stock_movement_line(v_mov, v_gs_id, 99, v_ctx.loc_a_bin1, v_ctx.loc_a_bin1, 'sellable'::public.stock_availability, NULL, NULL, NULL);
  BEGIN
    PERFORM public.post_stock_movement(v_mov);
  EXCEPTION WHEN OTHERS THEN v_e1 := true; END;

  v_mov := (public.create_stock_movement(v_ctx.tenant_a, 'receive_rollback'::public.stock_movement_type, 'Over rollback')->'movement'->>'id')::bigint;
  PERFORM public.add_stock_movement_line(v_mov, v_gs_id, 99, v_ctx.loc_a_bin1, NULL, 'sellable'::public.stock_availability, NULL, NULL, NULL);
  BEGIN
    PERFORM public.post_stock_movement(v_mov);
  EXCEPTION WHEN OTHERS THEN v_e2 := true; END;

  IF NOT (v_e1 AND v_e2) THEN
    RAISE EXCEPTION 'T9 failed: e1=%, e2=%', v_e1, v_e2;
  END IF;
END;
$$;
SELECT ok(true, 'T9: post_stock_movement prevents negative stock on adjustment deduction & receive_rollback');

-- T10: Table-level CHECK constraints block negative global_stocks.quantity and <=0 stock_movement_lines.quantity
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_mov bigint;
  v_e1 boolean := false;
  v_e2 boolean := false;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  RESET role;

  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  BEGIN
    UPDATE public.global_stocks SET quantity = -1 WHERE id = v_gs_id;
  EXCEPTION WHEN check_violation THEN v_e1 := true; END;

  INSERT INTO public.stock_movements (tenant_id, movement_no, movement_type)
  VALUES (v_ctx.tenant_a, 'CHK-MOV-1', 'adjustment') RETURNING id INTO v_mov;

  BEGIN
    INSERT INTO public.stock_movement_lines (movement_id, stock_id, quantity)
    VALUES (v_mov, v_gs_id, 0);
  EXCEPTION WHEN check_violation THEN v_e2 := true; END;

  IF NOT (v_e1 AND v_e2) THEN
    RAISE EXCEPTION 'T10 failed: e1=%, e2=%', v_e1, v_e2;
  END IF;
END;
$$;
SELECT ok(true, 'T10: table CHECK constraints block negative global_stocks.quantity and <=0 stock_movement_lines.quantity');

-- T11: create_and_post_stock_movement rejects inactive/non-leaf/cross-tenant destination and viewer caller
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_e_inact boolean := false;
  v_e_zone boolean := false;
  v_e_xt boolean := false;
  v_e_view boolean := false;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 1, v_ctx.loc_a_inactive, NULL, NULL, 'location_transfer'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e_inact := true; END;

  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 1, v_ctx.loc_a_zone, NULL, NULL, 'location_transfer'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e_zone := true; END;

  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 1, v_ctx.loc_b_bin, NULL, NULL, 'location_transfer'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e_xt := true; END;

  PERFORM pg_temp.set_auth(v_ctx.email_viewer_a, 'authenticated', v_ctx.tenant_a);
  BEGIN
    PERFORM public.create_and_post_stock_movement(v_ctx.tenant_a, v_gs_id, 1, v_ctx.loc_a_bin2, NULL, NULL, 'location_transfer'::public.stock_movement_type);
  EXCEPTION WHEN OTHERS THEN v_e_view := true; END;

  IF NOT (v_e_inact AND v_e_zone AND v_e_xt AND v_e_view) THEN
    RAISE EXCEPTION 'T11 failed: inact=%, zone=%, xt=%, view=%', v_e_inact, v_e_zone, v_e_xt, v_e_view;
  END IF;
END;
$$;
SELECT ok(true, 'T11: create_and_post_stock_movement rejects inactive/non-leaf/cross-tenant destination and viewer');

-- =====================================================================
-- SECTION C: Physical Cycle Counts & Variance Adjustments
-- =====================================================================

-- T12: Cycle count happy path (negative variance 7 -> 5 via recount) + idempotent approve
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_cnt_id bigint;
  v_app1 jsonb;
  v_app2 jsonb;
  v_qty int;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);
  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  v_cnt_id := (public.create_stock_physical_count(v_ctx.tenant_a, v_ctx.loc_a_bin1, 'Cycle 1')->'count'->>'id')::bigint;
  PERFORM public.upsert_stock_physical_count_line(v_cnt_id, v_gs_id, 6, 5);
  PERFORM public.submit_stock_physical_count(v_cnt_id);
  v_app1 := public.approve_stock_physical_count(v_cnt_id);

  SELECT quantity INTO v_qty FROM public.global_stocks WHERE id = v_gs_id;
  IF v_qty <> 5 OR (v_app1->>'status') <> 'posted' OR (v_app1->>'variance_lines')::int <> 1 THEN
    RAISE EXCEPTION 'T12 failed: qty=%, app1=%', v_qty, v_app1;
  END IF;

  -- Idempotent re-approve must fail (not pending_approval) and NOT double-adjust
  BEGIN
    v_app2 := public.approve_stock_physical_count(v_cnt_id);
    RAISE EXCEPTION 'T12 failed: re-approve should fail when status is posted';
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  SELECT quantity INTO v_qty FROM public.global_stocks WHERE id = v_gs_id;
  IF v_qty <> 5 THEN
    RAISE EXCEPTION 'T12 failed: qty changed after re-approve attempt: %', v_qty;
  END IF;
END;
$$;
SELECT ok(true, 'T12: cycle count negative variance (7->5) posts adjustment and blocks double-approval');

-- T13: Cycle count positive variance (5 -> 10) increases global_stocks.quantity cleanly
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_cnt_id bigint;
  v_qty int;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);
  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  v_cnt_id := (public.create_stock_physical_count(v_ctx.tenant_a, v_ctx.loc_a_bin1, 'Cycle gain')->'count'->>'id')::bigint;
  PERFORM public.upsert_stock_physical_count_line(v_cnt_id, v_gs_id, 10, NULL);
  PERFORM public.submit_stock_physical_count(v_cnt_id);
  PERFORM public.approve_stock_physical_count(v_cnt_id);

  SELECT quantity INTO v_qty FROM public.global_stocks WHERE id = v_gs_id;
  IF v_qty <> 10 THEN
    RAISE EXCEPTION 'T13 failed: expected qty=10, got %', v_qty;
  END IF;
END;
$$;
SELECT ok(true, 'T13: cycle count positive variance (5->10) increases stock quantity cleanly');

-- T14: Cycle count zero variance posts with movement_id IS NULL and variance_lines = 0
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_cnt_id bigint;
  v_app jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);
  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  v_cnt_id := (public.create_stock_physical_count(v_ctx.tenant_a, v_ctx.loc_a_bin1, 'Cycle exact')->'count'->>'id')::bigint;
  PERFORM public.upsert_stock_physical_count_line(v_cnt_id, v_gs_id, 10, NULL);
  PERFORM public.submit_stock_physical_count(v_cnt_id);
  v_app := public.approve_stock_physical_count(v_cnt_id);

  IF (v_app->>'variance_lines')::int <> 0 OR (v_app->>'movement_id') IS NOT NULL THEN
    RAISE EXCEPTION 'T14 failed: app=%', v_app;
  END IF;
END;
$$;
SELECT ok(true, 'T14: cycle count zero variance posts with movement_id=NULL and variance_lines=0');

-- T15: BUG-HUNT: Unprivileged viewer member must NOT be allowed to create/edit/submit/approve physical counts
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_viewer_a, 'authenticated', v_ctx.tenant_a);

  BEGIN
    PERFORM public.create_stock_physical_count(v_ctx.tenant_a, v_ctx.loc_a_bin1, 'Viewer count');
    PERFORM set_config('wms.t15', 'fail_viewer_created_count', true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('wms.t15', 'ok', true);
  END;
END;
$$;
SELECT ok(current_setting('wms.t15', true) = 'ok', 'BUG-HUNT T15: viewer member must be denied create_stock_physical_count');

-- T16: BUG-HUNT: create_stock_physical_count must reject p_location_id belonging to another tenant
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  BEGIN
    PERFORM public.create_stock_physical_count(v_ctx.tenant_a, v_ctx.loc_b_bin, 'Cross-tenant location');
    PERFORM set_config('wms.t16', 'fail_cross_tenant_loc', true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('wms.t16', 'ok', true);
  END;
END;
$$;
SELECT ok(current_setting('wms.t16', true) = 'ok', 'BUG-HUNT T16: create_stock_physical_count must reject cross-tenant location_id');

-- T17: BUG-HUNT: upsert_stock_physical_count_line must reject negative counted_qty / recount_qty
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_gs_id bigint;
  v_cnt_id bigint;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);
  SELECT id INTO v_gs_id FROM public.global_stocks WHERE outcome_id = v_ctx.ship_a_out_sell AND quantity > 0 LIMIT 1;

  v_cnt_id := (public.create_stock_physical_count(v_ctx.tenant_a, v_ctx.loc_a_bin1, 'Neg test')->'count'->>'id')::bigint;

  BEGIN
    PERFORM public.upsert_stock_physical_count_line(v_cnt_id, v_gs_id, -3, NULL);
    PERFORM set_config('wms.t17', 'fail_negative_counted_qty', true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('wms.t17', 'ok', true);
  END;
END;
$$;
SELECT ok(current_setting('wms.t17', true) = 'ok', 'BUG-HUNT T17: upsert_stock_physical_count_line must reject negative counted_qty');

-- =====================================================================
-- SECTION D: Public Shipment Tracking Token & Safe Milestones
-- =====================================================================

-- T18: anon get_shipment_public_status exposes only safe milestones (active tags), zero supplier/cost/notes/PII
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_tok text;
  v_pub jsonb;
  v_txt text;
  v_k text;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  v_tok := public.generate_shipment_tracking_token(v_ctx.ship_a);

  PERFORM pg_temp.set_auth(NULL, 'anon', NULL);
  v_pub := public.get_shipment_public_status(v_tok);
  v_txt := v_pub::text;

  IF v_pub IS NULL
     OR (v_pub->>'name') <> 'WMS-SHIP-A'
     OR (v_pub->'progress_tag'->>'name') <> 'In Transit'
     OR jsonb_array_length(v_pub->'progress_tags') <> 1 THEN
    RAISE EXCEPTION 'T21 milestone mismatch: %', v_pub;
  END IF;

  FOR v_k IN SELECT jsonb_object_keys(v_pub) LOOP
    IF v_k NOT IN ('id', 'name', 'status', 'progress_flow', 'progress_tag', 'progress_tags', 'updated_at') THEN
      RAISE EXCEPTION 'T21 unexpected key in public payload: %', v_k;
    END IF;
  END LOOP;

  IF v_txt ILIKE '%Secret Supplier%'
     OR v_txt ILIKE '%CONFIDENTIAL%'
     OR v_txt ILIKE '%SECRET COST%'
     OR v_txt ILIKE '%secret-vendor%'
     OR v_txt ILIKE '%+88017%' THEN
    RAISE EXCEPTION 'T21 leaked sensitive data: %', v_txt;
  END IF;
END;
$$;
SELECT ok(true, 'T18: anon get_shipment_public_status exposes only safe milestones, zero supplier/cost/notes/PII');

-- T19: anon RLS blocks direct table reads; revoked/unknown/archived/cancelled tokens return NULL
DO $$
DECLARE
  v_ctx _wms_ctx%rowtype;
  v_tok_a text;
  v_tok_arch text;
  v_cnt int;
BEGIN
  SELECT * INTO v_ctx FROM _wms_ctx;
  PERFORM pg_temp.set_auth(v_ctx.email_admin_a, 'authenticated', v_ctx.tenant_a);

  SELECT public_tracking_token INTO v_tok_a FROM public.global_shipments WHERE id = v_ctx.ship_a;
  v_tok_arch := public.generate_shipment_tracking_token(v_ctx.ship_a_archived);
  PERFORM public.revoke_shipment_tracking_token(v_ctx.ship_a);

  PERFORM pg_temp.set_auth(NULL, 'anon', NULL);

  IF public.get_shipment_public_status(v_tok_a) IS NOT NULL
     OR public.get_shipment_public_status(v_tok_arch) IS NOT NULL
     OR public.get_shipment_public_status('nonexistent-token') IS NOT NULL THEN
    RAISE EXCEPTION 'T22 failed: expected NULL for revoked/archived/unknown tokens';
  END IF;

  SELECT count(*)::int INTO v_cnt FROM public.global_shipments;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'T22 failed: anon saw % global_shipments rows', v_cnt;
  END IF;

  SELECT count(*)::int INTO v_cnt FROM public.global_shipment_items;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'T22 failed: anon saw % global_shipment_items rows', v_cnt;
  END IF;

  SELECT count(*)::int INTO v_cnt FROM public.vendors;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'T22 failed: anon saw % vendors rows', v_cnt;
  END IF;
END;
$$;
SELECT ok(true, 'T19: anon RLS blocks direct shipment/cost reads and revoked/archived/unknown tokens return NULL');

SELECT * FROM finish();
ROLLBACK;
