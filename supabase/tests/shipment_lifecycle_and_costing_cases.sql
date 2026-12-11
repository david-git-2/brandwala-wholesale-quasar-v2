-- Backend pgTAP tests for Global Shipment costing, locking, putaway, sections, discounts, and purchase balance.
-- Covers TC-03, TC-10, TC-11, TC-12, TC-13, TC-15, TC-16, TC-18, TC-19, TC-20, TC-21, TC-23.
BEGIN;

SELECT plan(10);

-- 1. TC-10: Local/domestic shipment costing skips FX & secondary buckets
DO $$
DECLARE
  v_kernel jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_out1 bigint;
  v_landed1 numeric;
  v_landed2 numeric;
  v_out_cost1 numeric;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant := (v_kernel ->> 'tenant_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  INSERT INTO public.global_shipments (tenant_id, name, type, status, received_weight, total_weight_kg)
  VALUES (v_tenant, 'pgtap-local-ship', 'local', 'in_transit', 3, 3)
  RETURNING id INTO v_ship;

  -- Item 1: 10 units * 100g = 1 kg, price 200 BDT; Item 2: 10 units * 200g = 2 kg, price 500 BDT
  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, product_weight, package_weight
  ) VALUES
    (v_ship, 'Local Item A', 10, 10, 200, 100, 0),
    (v_ship, 'Local Item B', 10, 10, 500, 200, 0);

  SELECT id INTO v_item1 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'Local Item A';
  SELECT id INTO v_item2 FROM public.global_shipment_items WHERE shipment_id = v_ship AND name = 'Local Item B';

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant, v_item1, 10, 'sellable', 'general', 200)
  RETURNING id INTO v_out1;

  PERFORM public.stamp_global_shipment_landed_costs(v_ship);

  SELECT landed_cost_bdt INTO v_landed1 FROM public.global_shipment_items WHERE id = v_item1;
  SELECT landed_cost_bdt INTO v_landed2 FROM public.global_shipment_items WHERE id = v_item2;
  SELECT cost INTO v_out_cost1 FROM public.global_shipment_item_outcomes WHERE id = v_out1;

  IF v_landed1 <> 200 OR v_landed2 <> 500 OR v_out_cost1 <> 200 THEN
    RAISE EXCEPTION 'local shipment costing unexpected: item1=%, item2=%, out=%', v_landed1, v_landed2, v_out_cost1;
  END IF;
END;
$$;
SELECT ok(true, 'TC-10: local shipment costing skips FX and secondary buckets');

-- 2. TC-03 + TC-11: Zero-price item freight-only costing & material surplus allocation
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_mat_bill bigint;
  v_fre_bill bigint;
  v_payer bigint;
  v_pot_gbp bigint;
  v_dep jsonb;
  v_free_item bigint;
  v_paid_item bigint;
  v_free_landed numeric;
  v_paid_landed numeric;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_mat_bill := (v_ctx ->> 'material_bill_id')::bigint;
  v_fre_bill := (v_ctx ->> 'freight_bill_id')::bigint;
  v_payer := (v_kernel ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  PERFORM public._test_enable_tenant_module(v_tenant, 'payments');

  -- Add a zero-price item (10 units * 100g = 1kg) to S54
  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, product_weight, package_weight
  ) VALUES (v_ship, 'Zero Price Bonus Item', 10, 10, 0, 100, 0)
  RETURNING id INTO v_free_item;

  SELECT id INTO v_paid_item
  FROM public.global_shipment_items
  WHERE shipment_id = v_ship AND purchase_price > 0
  ORDER BY id
  LIMIT 1;

  v_dep := public.rpc_deposit(
    v_tenant, v_payer, 10000, 'GBP', NULL, '{}'::jsonb,
    'pgtap-zero-price-' || v_ship::text, 168::numeric, 'main'
  );
  v_pot_gbp := NULLIF(v_dep ->> 'cash_bundle_id', '')::bigint;
  PERFORM public._test_flush_kernel_pays();

  -- Pay material and freight bills in full (material bill covers S54 items + surplus if any)
  PERFORM public.rpc_pay_bills(
    v_tenant, v_payer, v_pot_gbp, 4695,
    jsonb_build_array(jsonb_build_object('bill_id', v_mat_bill, 'amount', 4695)),
    NULL, NULL, '{}'::jsonb, 'pgtap-zp-mat-' || v_ship::text
  );
  PERFORM public.rpc_pay_bills(
    v_tenant, v_payer, v_pot_gbp, 2050.78,
    jsonb_build_array(jsonb_build_object('bill_id', v_fre_bill, 'amount', 2050.78)),
    NULL, NULL, '{}'::jsonb, 'pgtap-zp-fre-' || v_ship::text
  );
  PERFORM public._test_flush_kernel_pays();

  PERFORM public.stamp_global_shipment_landed_costs(v_ship);

  SELECT landed_cost_bdt INTO v_free_landed FROM public.global_shipment_items WHERE id = v_free_item;
  SELECT landed_cost_bdt INTO v_paid_landed FROM public.global_shipment_items WHERE id = v_paid_item;

  IF coalesce(v_free_landed, 0) <= 0 THEN
    RAISE EXCEPTION 'zero-price weighted item must have positive freight-only landed_cost_bdt, got %', v_free_landed;
  END IF;
  IF coalesce(v_paid_landed, 0) <= 0 THEN
    RAISE EXCEPTION 'paid item must have positive landed_cost_bdt, got %', v_paid_landed;
  END IF;
END;
$$;
SELECT ok(true, 'TC-03/11: zero-price weighted item receives freight-only landed cost');

-- 3. TC-12: Zero-weight item receives freight remainder allocation
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_fre_bill bigint;
  v_payer bigint;
  v_pot_gbp bigint;
  v_dep jsonb;
  v_zw_item bigint;
  v_zw_landed numeric;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;
  v_fre_bill := (v_ctx ->> 'freight_bill_id')::bigint;
  v_payer := (v_kernel ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  PERFORM public._test_enable_tenant_module(v_tenant, 'payments');

  -- Zero out all existing item weights so v_freight_assigned = 0 and all freight goes to v_zero_weight_qty
  PERFORM set_config('app.skip_item_landed_restamp', '1', true);
  UPDATE public.global_shipment_items
  SET product_weight = 0, package_weight = 0
  WHERE shipment_id = v_ship;
  PERFORM set_config('app.skip_item_landed_restamp', '0', true);

  UPDATE public.global_shipments
  SET received_weight = 100, total_weight_kg = 100
  WHERE id = v_ship;

  SELECT id INTO v_zw_item FROM public.global_shipment_items WHERE shipment_id = v_ship ORDER BY id LIMIT 1;

  v_dep := public.rpc_deposit(
    v_tenant, v_payer, 5000, 'GBP', NULL, '{}'::jsonb,
    'pgtap-zw-dep-' || v_ship::text, 166::numeric, 'main'
  );
  v_pot_gbp := NULLIF(v_dep ->> 'cash_bundle_id', '')::bigint;
  PERFORM public._test_flush_kernel_pays();

  PERFORM public.rpc_pay_bills(
    v_tenant, v_payer, v_pot_gbp, 2050.78,
    jsonb_build_array(jsonb_build_object('bill_id', v_fre_bill, 'amount', 2050.78)),
    NULL, NULL, '{}'::jsonb, 'pgtap-zw-fre-' || v_ship::text
  );
  PERFORM public._test_flush_kernel_pays();

  PERFORM public.stamp_global_shipment_landed_costs(v_ship);

  SELECT landed_cost_bdt INTO v_zw_landed FROM public.global_shipment_items WHERE id = v_zw_item;
  -- Even with 0 weight, freight remainder is distributed across zero-weight units (> purchase_price * 1)
  IF coalesce(v_zw_landed, 0) <= (SELECT purchase_price FROM public.global_shipment_items WHERE id = v_zw_item) THEN
    RAISE EXCEPTION 'zero-weight item did not receive freight remainder: %', v_zw_landed;
  END IF;
END;
$$;
SELECT ok(true, 'TC-12: zero-weight items receive freight remainder allocation');

-- 4. TC-15: Cost lock preconditions & post-lock immutability
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_unposted_ship bigint;
  v_item bigint;
  v_before_landed numeric;
  v_after_landed numeric;
  v_err text;
  v_uid uuid;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;

  SELECT id INTO v_uid FROM auth.users LIMIT 1;
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('email', 'pgtap+money@kernel.test', 'sub', v_uid, 'role', 'authenticated')::text,
    true
  );
  PERFORM public._test_set_workspace_tenant(v_tenant);

  -- Force draft status => lock must fail
  UPDATE public.global_shipments SET status = 'draft' WHERE id = v_ship;
  BEGIN
    PERFORM public.lock_global_shipment_costs(v_ship);
    RAISE EXCEPTION 'expected draft shipment lock to fail';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
    IF v_err NOT ILIKE '%in transit or received%' THEN
      RAISE EXCEPTION 'unexpected draft lock error: %', v_err;
    END IF;
  END;

  -- Fresh in_transit shipment with stock_ready = false => lock must fail
  INSERT INTO public.global_shipments (tenant_id, name, type, status, stock_ready, inventory_added)
  VALUES (v_tenant, 'pgtap-unposted-lock', 'international', 'in_transit', false, false)
  RETURNING id INTO v_unposted_ship;

  BEGIN
    PERFORM public.lock_global_shipment_costs(v_unposted_ship);
    RAISE EXCEPTION 'expected unposted stock lock to fail';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
    IF v_err NOT ILIKE '%not posted%' THEN
      RAISE EXCEPTION 'unexpected unposted lock error: %', v_err;
    END IF;
  END;

  -- Restore S54 to received & stamp a known landed_cost_bdt, then lock
  UPDATE public.global_shipments
  SET status = 'received', stock_ready = true, inventory_added = true
  WHERE id = v_ship;

  SELECT id INTO v_item FROM public.global_shipment_items WHERE shipment_id = v_ship LIMIT 1;
  PERFORM set_config('app.allow_landed_cost_stamp', '1', true);
  UPDATE public.global_shipment_items SET landed_cost_bdt = 999.1234 WHERE id = v_item;
  v_before_landed := 999.1234;

  PERFORM public.lock_global_shipment_costs(v_ship);

  -- Second lock must fail
  BEGIN
    PERFORM public.lock_global_shipment_costs(v_ship);
    RAISE EXCEPTION 'expected double lock to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%already locked%' THEN
      RAISE EXCEPTION 'unexpected double lock error: %', SQLERRM;
    END IF;
  END;

  -- Editing purchase_price after lock must NOT restamp landed_cost_bdt
  UPDATE public.global_shipment_items SET purchase_price = purchase_price + 1 WHERE id = v_item;
  SELECT landed_cost_bdt INTO v_after_landed FROM public.global_shipment_items WHERE id = v_item;
  IF v_after_landed <> v_before_landed THEN
    RAISE EXCEPTION 'landed_cost_bdt changed after lock: % -> %', v_before_landed, v_after_landed;
  END IF;
END;
$$;
SELECT ok(true, 'TC-15: lock_global_shipment_costs enforces preconditions and freezes restamping');

  -- 5. TC-16: revise_global_shipment_costs preconditions & unlocked revision
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_unposted_ship bigint;
  v_uid uuid;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship := (v_ctx ->> 'shipment_id')::bigint;

  SELECT id INTO v_uid FROM auth.users LIMIT 1;
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('email', 'pgtap+money@kernel.test', 'sub', v_uid, 'role', 'authenticated')::text,
    true
  );
  PERFORM public._test_set_workspace_tenant(v_tenant);

  -- Unposted shipment (in_transit, stock_ready = false) must reject revise
  INSERT INTO public.global_shipments (tenant_id, name, type, status, stock_ready, inventory_added)
  VALUES (v_tenant, 'pgtap-unposted-revise', 'international', 'in_transit', false, false)
  RETURNING id INTO v_unposted_ship;
  BEGIN
    PERFORM public.revise_global_shipment_costs(
      v_unposted_ship,
      '[{"cost_bucket":"material","cost_component":"product","amount":100}]'::jsonb
    );
    RAISE EXCEPTION 'expected revise on unposted shipment to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%not finalized%' THEN
      RAISE EXCEPTION 'unexpected unposted revise error: %', SQLERRM;
    END IF;
  END;

  -- Posted & unlocked shipment rejects empty array
  UPDATE public.global_shipments SET stock_ready = true, inventory_added = true WHERE id = v_ship;
  BEGIN
    PERFORM public.revise_global_shipment_costs(v_ship, '[]'::jsonb);
    RAISE EXCEPTION 'expected empty revise entries to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%non-empty array%' THEN
      RAISE EXCEPTION 'unexpected empty revise error: %', SQLERRM;
    END IF;
  END;

  -- Locked shipment rejects revise
  PERFORM public.lock_global_shipment_costs(v_ship);
  BEGIN
    PERFORM public.revise_global_shipment_costs(
      v_ship,
      '[{"cost_bucket":"material","cost_component":"product","amount":5000}]'::jsonb
    );
    RAISE EXCEPTION 'expected locked revise to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%locked%' THEN
      RAISE EXCEPTION 'unexpected locked revise error: %', SQLERRM;
    END IF;
  END;
END;
$$;
SELECT ok(true, 'TC-16: revise_global_shipment_costs enforces posted, non-empty, and unlocked guards');

-- 6. TC-18 + TC-19: Incremental putaway skips ordered/unsellable and is idempotent
DO $$
DECLARE
  v_kernel jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_item bigint;
  v_loc bigint;
  v_stock_type bigint;
  v_sellable_out bigint;
  v_unsellable_out bigint;
  v_ordered_out bigint;
  v_qty_after_first int;
  v_qty_after_second int;
  v_qty_after_bump int;
  v_unsellable_stocks int;
  v_ordered_stocks int;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant := (v_kernel ->> 'tenant_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  INSERT INTO public.stock_locations (tenant_id, name, code, is_default)
  VALUES (v_tenant, 'pgTAP Main WH', 'PGTAP-WH', true)
  ON CONFLICT DO NOTHING;
  SELECT id INTO v_loc FROM public.stock_locations WHERE tenant_id = v_tenant LIMIT 1;

  INSERT INTO public.global_stock_types (tenant_id, description, is_sellable)
  VALUES (v_tenant, 'General', true)
  RETURNING id INTO v_stock_type;

  INSERT INTO public.global_shipments (tenant_id, name, type, status)
  VALUES (v_tenant, 'pgtap-putaway', 'international', 'received')
  RETURNING id INTO v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price, product_weight, package_weight
  ) VALUES (v_ship, 'Putaway SKU', 15, 12, 5, 100, 10)
  RETURNING id INTO v_item;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant, v_item, 1, 'sellable', 'ordered', 5)
  RETURNING id INTO v_ordered_out;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant, v_item, 10, 'sellable', 'general', 5)
  RETURNING id INTO v_sellable_out;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES
    (v_tenant, v_item, 2, 'unsellable', 'damaged', 5)
  RETURNING id INTO v_unsellable_out;

  -- First putaway
  PERFORM public.post_shipment_outcome_stock(
    v_ship,
    jsonb_build_array(jsonb_build_object(
      'outcome_id', v_sellable_out,
      'location_id', v_loc,
      'stock_type_id', v_stock_type
    ))
  );

  SELECT coalesce(sum(quantity), 0)::int INTO v_qty_after_first
  FROM public.global_stocks WHERE outcome_id = v_sellable_out;
  SELECT count(*)::int INTO v_unsellable_stocks
  FROM public.global_stocks WHERE outcome_id = v_unsellable_out;
  SELECT count(*)::int INTO v_ordered_stocks
  FROM public.global_stocks WHERE outcome_id = v_ordered_out;

  IF v_qty_after_first <> 10 OR v_unsellable_stocks <> 0 OR v_ordered_stocks <> 0 THEN
    RAISE EXCEPTION 'putaway mismatch: sellable=%, unsellable=%, ordered=%',
      v_qty_after_first, v_unsellable_stocks, v_ordered_stocks;
  END IF;

  -- Re-run putaway (idempotent)
  PERFORM public.post_shipment_outcome_stock(v_ship);
  SELECT coalesce(sum(quantity), 0)::int INTO v_qty_after_second
  FROM public.global_stocks WHERE outcome_id = v_sellable_out;
  IF v_qty_after_second <> 10 THEN
    RAISE EXCEPTION 'expected idempotent putaway qty 10, got %', v_qty_after_second;
  END IF;

  -- Increase sellable outcome qty by 2 and re-run => incremental +2
  UPDATE public.global_shipment_item_outcomes SET quantity = 12 WHERE id = v_sellable_out;
  PERFORM public.post_shipment_outcome_stock(
    v_ship,
    jsonb_build_array(jsonb_build_object(
      'outcome_id', v_sellable_out,
      'location_id', v_loc,
      'stock_type_id', v_stock_type
    ))
  );
  SELECT coalesce(sum(quantity), 0)::int INTO v_qty_after_bump
  FROM public.global_stocks WHERE outcome_id = v_sellable_out;
  IF v_qty_after_bump <> 12 THEN
    RAISE EXCEPTION 'expected incremental putaway qty 12, got %', v_qty_after_bump;
  END IF;
END;
$$;
SELECT ok(true, 'TC-18/19: putaway is incremental, idempotent, and skips ordered/unsellable');

-- 7. TC-19b: Cancelled and closed shipments reject post_shipment_outcome_stock
DO $$
DECLARE
  v_kernel jsonb;
  v_tenant bigint;
  v_ship bigint;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant := (v_kernel ->> 'tenant_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  PERFORM public._test_enable_tenant_module(v_tenant, 'shop_order_mgmt');

  INSERT INTO public.global_shipments (tenant_id, name, type, status)
  VALUES (v_tenant, 'pgtap-cancelled', 'international', 'cancelled')
  RETURNING id INTO v_ship;

  BEGIN
    PERFORM public.post_shipment_outcome_stock(v_ship);
    RAISE EXCEPTION 'expected cancelled shipment putaway to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%cancelled%' THEN
      RAISE EXCEPTION 'unexpected cancelled putaway error: %', SQLERRM;
    END IF;
  END;

  UPDATE public.global_shipments SET status = 'received', is_closed = true WHERE id = v_ship;
  BEGIN
    PERFORM public.post_shipment_outcome_stock(v_ship);
    RAISE EXCEPTION 'expected closed shipment putaway to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%closed%' THEN
      RAISE EXCEPTION 'unexpected closed putaway error: %', SQLERRM;
    END IF;
  END;
END;
$$;
SELECT ok(true, 'TC-19b: cancelled and closed shipments block post_shipment_outcome_stock');

-- 8. TC-20: Section duplicate product conflict detection
DO $$
DECLARE
  v_kernel jsonb;
  v_tenant bigint;
  v_vendor bigint;
  v_ship bigint;
  v_sec1 bigint;
  v_sec2 bigint;
  v_prod bigint;
  v_item1 bigint;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant := (v_kernel ->> 'tenant_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  INSERT INTO public.vendors (tenant_id, name, code, market_code)
  VALUES (v_tenant, 'pgTAP Vendor', 'PGV', 'GB')
  RETURNING id INTO v_vendor;

  INSERT INTO public.products (tenant_id, name)
  VALUES (v_tenant, 'pgTAP Conflict Product')
  RETURNING id INTO v_prod;

  INSERT INTO public.global_shipments (tenant_id, name, type, status)
  VALUES (v_tenant, 'pgtap-sec-conflict', 'international', 'draft')
  RETURNING id INTO v_ship;

  INSERT INTO public.global_shipment_sections (tenant_id, shipment_id, vendor_id, title, sort_order)
  VALUES (v_tenant, v_ship, v_vendor, 'Sec 1', 0) RETURNING id INTO v_sec1;
  INSERT INTO public.global_shipment_sections (tenant_id, shipment_id, vendor_id, title, sort_order)
  VALUES (v_tenant, v_ship, v_vendor, 'Sec 2', 1) RETURNING id INTO v_sec2;

  INSERT INTO public.global_shipment_items (
    shipment_id, section_id, product_id, name, ordered_quantity, purchase_price
  ) VALUES (v_ship, v_sec1, v_prod, 'pgTAP Conflict Product', 5, 10)
  RETURNING id INTO v_item1;

  IF NOT public.global_shipment_item_conflicts_in_section(v_ship, v_sec1, v_prod, NULL, NULL, NULL) THEN
    RAISE EXCEPTION 'expected conflict in same section';
  END IF;
  IF public.global_shipment_item_conflicts_in_section(v_ship, v_sec1, v_prod, NULL, NULL, v_item1) THEN
    RAISE EXCEPTION 'expected no conflict when excluding self item_id';
  END IF;
  IF public.global_shipment_item_conflicts_in_section(v_ship, v_sec2, v_prod, NULL, NULL, NULL) THEN
    RAISE EXCEPTION 'expected no conflict in different section';
  END IF;
END;
$$;
SELECT ok(true, 'TC-20: global_shipment_item_conflicts_in_section scopes conflicts per section');

-- 9. TC-21: Outcome vendor discount guards & credit amount math
DO $$
DECLARE
  v_kernel jsonb;
  v_tenant bigint;
  v_ship bigint;
  v_item bigint;
  v_ord_out bigint;
  v_gen_out bigint;
  v_credit numeric;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_tenant := (v_kernel ->> 'tenant_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  PERFORM public._test_enable_tenant_module(v_tenant, 'shop_order_mgmt');

  INSERT INTO public.global_shipments (tenant_id, name, type, status)
  VALUES (v_tenant, 'pgtap-discount', 'international', 'received')
  RETURNING id INTO v_ship;

  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, received_quantity, purchase_price
  ) VALUES (v_ship, 'Discount SKU', 24, 24, 7.60)
  RETURNING id INTO v_item;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES (v_tenant, v_item, 1, 'sellable', 'ordered', 7.60)
  RETURNING id INTO v_ord_out;

  INSERT INTO public.global_shipment_item_outcomes (
    tenant_id, shipment_item_id, quantity, kind, reason, purchase_price
  ) VALUES (v_tenant, v_item, 24, 'sellable', 'general', 7.60)
  RETURNING id INTO v_gen_out;

  -- Reject ordered row
  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_ord_out, 1, 5.00);
    RAISE EXCEPTION 'expected ordered outcome discount to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%ordered%' THEN
      RAISE EXCEPTION 'unexpected ordered discount error: %', SQLERRM;
    END IF;
  END;

  -- Reject qty > split qty
  BEGIN
    PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_gen_out, 25, 5.00);
    RAISE EXCEPTION 'expected excess qty discount to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%exceeds%' THEN
      RAISE EXCEPTION 'unexpected excess qty error: %', SQLERRM;
    END IF;
  END;

  -- Valid partial discount: 10 units from 7.60 -> 6.50 => credit 11.0000
  PERFORM public.apply_shipment_outcome_vendor_discount(v_ship, v_gen_out, 10, 6.50);
  SELECT credit_amount INTO v_credit
  FROM public.global_shipment_outcome_vendor_credits
  WHERE shipment_id = v_ship AND outcome_id = v_gen_out;

  IF v_credit <> 11.0000 THEN
    RAISE EXCEPTION 'expected vendor credit 11.0000, got %', v_credit;
  END IF;
END;
$$;
SELECT ok(true, 'TC-21: apply_shipment_outcome_vendor_discount enforces guards and computes credit');

-- 10. TC-09/23: apply_global_shipment_purchase_balance (happy path + guards) & close_global_shipment
DO $$
DECLARE
  v_kernel jsonb;
  v_ctx jsonb;
  v_tenant bigint;
  v_ship_s54 bigint;
  v_ship_empty bigint;
  v_item_s54 bigint;
  v_item_foreign bigint;
  v_pb_res jsonb;
  v_new_price numeric;
  v_close1 jsonb;
  v_close2 jsonb;
BEGIN
  v_kernel := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_shipment_s54((v_kernel ->> 'tenant_id')::bigint);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ship_s54 := (v_ctx ->> 'shipment_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  PERFORM public._test_enable_tenant_module(v_tenant, 'shop_order_mgmt');

  SELECT id INTO v_item_s54 FROM public.global_shipment_items WHERE shipment_id = v_ship_s54 ORDER BY id LIMIT 1;

  INSERT INTO public.global_shipments (tenant_id, name, type, status)
  VALUES (v_tenant, 'pgtap-close-pb', 'international', 'received') RETURNING id INTO v_ship_empty;
  INSERT INTO public.global_shipment_items (shipment_id, name, ordered_quantity, purchase_price)
  VALUES (v_ship_empty, 'Foreign Item', 5, 10) RETURNING id INTO v_item_foreign;

  -- Reject empty adjustments
  BEGIN
    PERFORM public.apply_global_shipment_purchase_balance(v_ship_s54, '[]'::jsonb);
    RAISE EXCEPTION 'expected empty purchase balance adjustments to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%At least one purchase price adjustment%' THEN
      RAISE EXCEPTION 'unexpected empty adjustments error: %', SQLERRM;
    END IF;
  END;

  -- Reject shipment with no material AP bill or purchase_invoice_total
  BEGIN
    PERFORM public.apply_global_shipment_purchase_balance(
      v_ship_empty, jsonb_build_array(jsonb_build_object('item_id', v_item_foreign, 'purchase_price', 11))
    );
    RAISE EXCEPTION 'expected missing material total to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%Product cost entry amount%' THEN
      RAISE EXCEPTION 'unexpected missing material error: %', SQLERRM;
    END IF;
  END;

  -- Reject foreign item_id on S54
  BEGIN
    PERFORM public.apply_global_shipment_purchase_balance(
      v_ship_s54, jsonb_build_array(jsonb_build_object('item_id', v_item_foreign, 'purchase_price', 11))
    );
    RAISE EXCEPTION 'expected foreign item_id to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%do not belong to this shipment%' THEN
      RAISE EXCEPTION 'unexpected foreign item error: %', SQLERRM;
    END IF;
  END;

  -- Happy path on S54 (uses money_kernel material bill)
  v_pb_res := public.apply_global_shipment_purchase_balance(
    v_ship_s54, jsonb_build_array(jsonb_build_object('item_id', v_item_s54, 'purchase_price', 2.50))
  );
  SELECT purchase_price INTO v_new_price FROM public.global_shipment_items WHERE id = v_item_s54;
  IF v_new_price <> 2.50 OR coalesce((v_pb_res ->> 'actual_total')::numeric, 0) <= 0 THEN
    RAISE EXCEPTION 'purchase balance happy path failed: price=%, res=%', v_new_price, v_pb_res;
  END IF;

  -- Close shipment & verify idempotency
  v_close1 := public.close_global_shipment(v_ship_empty);
  IF coalesce((v_close1 ->> 'success')::boolean, false) IS NOT TRUE
     OR coalesce((v_close1 ->> 'is_closed')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'expected close_global_shipment success, got %', v_close1;
  END IF;

  v_close2 := public.close_global_shipment(v_ship_empty);
  IF coalesce((v_close2 ->> 'success')::boolean, false) IS NOT TRUE
     OR (v_close2 ->> 'message') <> 'already closed' THEN
    RAISE EXCEPTION 'expected idempotent close message, got %', v_close2;
  END IF;
END;
$$;
SELECT ok(true, 'TC-09/23: apply_global_shipment_purchase_balance happy path & close_global_shipment idempotency');

SELECT * FROM finish();
ROLLBACK;
