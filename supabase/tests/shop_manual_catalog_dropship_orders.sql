-- Manual & Catalog Orders, AR Bill Creation, Status Transitions & Stock Reservation/Release
-- Covers:
--   1. staff_create_vendor_catalog_order (standard + old_order modes + validation)
--   2. staff_create_dropship_order (stock deduction, price floor, oversell guard)
--   3. Dropship status transitions (confirmed -> processing -> ready_for_pickup + guards)
--   4. Cancellation & stock release (cancel_shop_order_dropship, held & unheld stock, terminal guard)
--   5. Cancelled order bulk deletion (delete_shop_orders_for_staff + non-cancelled guard)
--   6. Catalog Order-to-AR-Bill (draft bill, settlement_kind, bulk FIFO pick, bulk clear, delete draft bill)

BEGIN;

SELECT plan(22);

CREATE TEMP TABLE _manual_order_test_ctx (
  tenant_id bigint,
  bdt_id bigint,
  cg_id bigint,
  customer_profile_id bigint,
  mirror_profile_id bigint,
  product_id bigint,
  grade_tag_id bigint,
  dropship_shop_id bigint,
  catalog_shop_id bigint,
  gs_id bigint,
  listing_id bigint,
  catalog_order_id bigint,
  catalog_order_item_id bigint,
  catalog_bill_id bigint,
  dropship_order_id bigint,
  dropship_order_2_id bigint,
  t9_status text,
  t9_cancel_reason text,
  t9_gs_qty integer,
  t9_override_qty integer
);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_bdt bigint;
  v_cg_id bigint;
  v_customer_profile_id bigint;
  v_mirror_profile_id bigint;
  v_product_id bigint;
  v_grade_tag_id bigint;
  v_dropship_shop bigint;
  v_catalog_shop bigint;
  v_shipment_id bigint;
  v_si_id bigint;
  v_gs_id bigint;
  v_listing_id bigint;
  v_email text := 'pgtap+money@kernel.test';
  v_suffix text := substr(md5(random()::text), 1, 8);
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  PERFORM public._test_pgtap_auth();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  PERFORM public._test_set_workspace_tenant(v_tenant);
  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES (v_tenant, 'shop_order_mgmt', true)
  ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;
  v_customer_profile_id := (v_ctx ->> 'customer_profile_id')::bigint;
  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  v_grade_tag_id := public.default_stock_grade_tag_id();
  v_mirror_profile_id := public._kernel_tenant_mirror_profile_id(v_tenant);

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant, 'pgTAP Manual CG ' || v_suffix, true)
  RETURNING id INTO v_cg_id;

  INSERT INTO public.customer_group_members (customer_group_id, name, email, role, is_active)
  VALUES (v_cg_id, 'pgTAP Member', v_email, 'staff', true);

  INSERT INTO public.products (tenant_id, name, product_code, available_units)
  VALUES (v_tenant, 'pgTAP Manual Prod ' || v_suffix, 'MPROD-' || v_suffix, 10)
  RETURNING id INTO v_product_id;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active
  ) VALUES (
    v_tenant, 'pgTAP Manual Dropship', 'pgtap-mds-' || v_suffix,
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum, false,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true
  ) RETURNING id INTO v_dropship_shop;

  INSERT INTO public.shops (
    tenant_id, name, slug, shop_type, vendor_code, order_mode, is_negotiable,
    buy_currency_id, sell_currency_id, default_currency_id, pricing_method,
    quantity_display_mode, is_active, min_available_units
  ) VALUES (
    v_tenant, 'pgTAP Manual Catalog', 'pgtap-mcat-' || v_suffix,
    'vendor_catalog'::public.shop_type_enum, 'PC', 'procurement_intent'::public.shop_order_mode_enum, true,
    v_bdt, v_bdt, v_bdt, 'direct_cost', 'original', true, 1
  ) RETURNING id INTO v_catalog_shop;

  INSERT INTO public.shop_customer_group_access (
    shop_id, customer_group_id, status, can_place_order, can_negotiate
  ) VALUES
    (v_dropship_shop, v_cg_id, true, true, false),
    (v_catalog_shop, v_cg_id, true, true, true);

  INSERT INTO public.global_shipments (tenant_id, name, status)
  VALUES (v_tenant, 'pgTAP Manual Ship ' || v_suffix, 'received')
  RETURNING id INTO v_shipment_id;

  INSERT INTO public.global_shipment_items (
    shipment_id, product_id, ordered_quantity, name
  ) VALUES (
    v_shipment_id, v_product_id, 10, 'pgTAP Manual Ship Item ' || v_suffix
  ) RETURNING id INTO v_si_id;

  INSERT INTO public.global_stocks (
    tenant_id, shipment_item_id, quantity,
    availability, grade_tag_id
  ) VALUES (
    v_tenant, v_si_id, 10,
    'sellable'::public.stock_availability, v_grade_tag_id
  ) RETURNING id INTO v_gs_id;

  INSERT INTO public.shop_product_listings (
    tenant_id, shop_id, product_id, global_stock_id, grade_tag_id,
    sell_price_amount, sell_price_currency_id,
    minimum_sell_price_amount, minimum_sell_price_currency_id,
    display_quantity_override, is_active
  ) VALUES (
    v_tenant, v_dropship_shop, v_product_id, v_gs_id, v_grade_tag_id,
    250, v_bdt,
    300, v_bdt,
    10, true
  ) RETURNING id INTO v_listing_id;

  INSERT INTO _manual_order_test_ctx (
    tenant_id, bdt_id, cg_id, customer_profile_id, mirror_profile_id,
    product_id, grade_tag_id, dropship_shop_id, catalog_shop_id, gs_id, listing_id
  ) VALUES (
    v_tenant, v_bdt, v_cg_id, v_customer_profile_id, v_mirror_profile_id,
    v_product_id, v_grade_tag_id, v_dropship_shop, v_catalog_shop, v_gs_id, v_listing_id
  );
END $$;

-- Test 1: staff_create_vendor_catalog_order (standard mode)
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
  v_order_id bigint;
  v_order public.shop_orders%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_res := public.staff_create_vendor_catalog_order(
    p_shop_id => v_ctx.catalog_shop_id,
    p_customer_group_id => v_ctx.cg_id,
    p_items => jsonb_build_array(jsonb_build_object('product_id', v_ctx.product_id, 'quantity', 4)),
    p_recorded_at => '2026-12-01T12:00:00Z'::timestamptz,
    p_hidden_from_customer => true,
    p_create_mode => 'standard'
  );

  v_order_id := (v_res ->> 'order_id')::bigint;
  UPDATE _manual_order_test_ctx SET catalog_order_id = v_order_id;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_order_id;
  IF v_order.status <> 'submitted'::public.shop_order_status
     OR v_order.hidden_from_customer IS DISTINCT FROM true
     OR v_order.placement_scope IS DISTINCT FROM 'app'
     OR NOT (v_order.status_set_at ? 'submitted') THEN
    RAISE EXCEPTION 'Expected standard catalog order submitted/hidden/app with status_set_at, got status=%, hidden=%, scope=%',
      v_order.status, v_order.hidden_from_customer, v_order.placement_scope;
  END IF;

  UPDATE _manual_order_test_ctx
  SET catalog_order_item_id = (
    SELECT id FROM public.shop_order_items WHERE order_id = v_order_id LIMIT 1
  );
END $$;
SELECT pass('Test 1: staff_create_vendor_catalog_order standard mode creates submitted order with status_set_at');

-- Test 2: staff_create_vendor_catalog_order (old_order mode + invalid status rejection)
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
  v_old_id bigint;
  v_order public.shop_orders%rowtype;
  v_item public.shop_order_items%rowtype;
  v_err text;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_res := public.staff_create_vendor_catalog_order(
    p_shop_id => v_ctx.catalog_shop_id,
    p_customer_group_id => v_ctx.cg_id,
    p_items => jsonb_build_array(jsonb_build_object(
      'product_id', v_ctx.product_id,
      'quantity', 2,
      'sell_price_amount', 420,
      'cost_price_amount', 200
    )),
    p_recorded_at => '2026-11-15T12:00:00Z'::timestamptz,
    p_hidden_from_customer => true,
    p_create_mode => 'old_order',
    p_initial_status => 'procuring',
    p_rates => jsonb_build_object(
      'conversion_rate', 155,
      'cargo_rate', 1200,
      'profit_rate', 15,
      'profit_basis', 'total_cost'
    )
  );
  v_old_id := (v_res ->> 'order_id')::bigint;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_old_id;
  SELECT * INTO v_item FROM public.shop_order_items WHERE order_id = v_old_id LIMIT 1;

  IF v_order.status <> 'procuring'::public.shop_order_status
     OR v_item.final_price_amount IS DISTINCT FROM 420 THEN
    RAISE EXCEPTION 'Expected old_order procuring with final_price_amount=420, got status=%, final_price=%',
      v_order.status, v_item.final_price_amount;
  END IF;

  BEGIN
    PERFORM public.staff_create_vendor_catalog_order(
      p_shop_id => v_ctx.catalog_shop_id,
      p_customer_group_id => v_ctx.cg_id,
      p_items => jsonb_build_array(jsonb_build_object(
        'product_id', v_ctx.product_id,
        'quantity', 1,
        'sell_price_amount', 400
      )),
      p_recorded_at => '2026-11-15T12:00:00Z'::timestamptz,
      p_create_mode => 'old_order',
      p_initial_status => 'submitted',
      p_rates => jsonb_build_object('conversion_rate', 1, 'cargo_rate', 0, 'profit_rate', 0, 'profit_basis', 'total_cost')
    );
    RAISE EXCEPTION 'Expected old_order with initial_status=submitted to fail';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
    IF v_err NOT LIKE '%invalid initial status for old order%' THEN
      RAISE EXCEPTION 'Unexpected error for old_order invalid status: %', v_err;
    END IF;
  END;
END $$;
SELECT pass('Test 2: staff_create_vendor_catalog_order old_order mode sets procuring/prices and rejects invalid initial status');

-- Test 3: staff_create_dropship_order enforces minimum_sell_price_amount floor
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_err text;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  BEGIN
    PERFORM public.staff_create_dropship_order(
      p_shop_id => v_ctx.dropship_shop_id,
      p_customer_group_id => v_ctx.cg_id,
      p_items => jsonb_build_array(jsonb_build_object(
        'product_id', v_ctx.product_id,
        'listing_id', v_ctx.listing_id,
        'global_stock_id', v_ctx.gs_id,
        'quantity', 1,
        'customer_sell_price_amount', 250,
        'customer_sell_price_currency_id', v_ctx.bdt_id
      )),
      p_recipient_name => 'Test Recipient',
      p_recipient_phone => '01711000111',
      p_shipping_address => 'Dhaka'
    );
    RAISE EXCEPTION 'Expected price floor violation';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
    IF v_err NOT LIKE '%price floor violation%' THEN
      RAISE EXCEPTION 'Unexpected error for price floor: %', v_err;
    END IF;
  END;
END $$;
SELECT pass('Test 3: staff_create_dropship_order rejects customer_sell_price_amount below minimum_sell_price_amount');

-- Test 4: staff_create_dropship_order rejects oversell
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_err text;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  BEGIN
    PERFORM public.staff_create_dropship_order(
      p_shop_id => v_ctx.dropship_shop_id,
      p_customer_group_id => v_ctx.cg_id,
      p_items => jsonb_build_array(jsonb_build_object(
        'product_id', v_ctx.product_id,
        'listing_id', v_ctx.listing_id,
        'global_stock_id', v_ctx.gs_id,
        'quantity', 11,
        'customer_sell_price_amount', 350,
        'customer_sell_price_currency_id', v_ctx.bdt_id
      )),
      p_recipient_name => 'Test Recipient',
      p_recipient_phone => '01711000111',
      p_shipping_address => 'Dhaka'
    );
    RAISE EXCEPTION 'Expected insufficient stock error';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
    IF v_err NOT LIKE '%insufficient stock%' THEN
      RAISE EXCEPTION 'Unexpected error for oversell: %', v_err;
    END IF;
  END;
END $$;
SELECT pass('Test 4: staff_create_dropship_order rejects oversell above available stock');

-- Test 5: staff_create_dropship_order reserves/deducts stock & creates confirmed order
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
  v_order_id bigint;
  v_gs_qty integer;
  v_override_qty integer;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_res := public.staff_create_dropship_order(
    p_shop_id => v_ctx.dropship_shop_id,
    p_customer_group_id => v_ctx.cg_id,
    p_items => jsonb_build_array(jsonb_build_object(
      'product_id', v_ctx.product_id,
      'listing_id', v_ctx.listing_id,
      'global_stock_id', v_ctx.gs_id,
      'quantity', 3,
      'customer_sell_price_amount', 350,
      'customer_sell_price_currency_id', v_ctx.bdt_id
    )),
    p_recipient_name => 'Dropship Buyer',
    p_recipient_phone => '01711000222',
    p_shipping_address => 'Banani, Dhaka'
  );

  v_order_id := (v_res ->> 'order_id')::bigint;
  UPDATE _manual_order_test_ctx SET dropship_order_id = v_order_id;

  SELECT quantity INTO v_gs_qty FROM public.global_stocks WHERE id = v_ctx.gs_id;
  SELECT display_quantity_override INTO v_override_qty FROM public.shop_product_listings WHERE id = v_ctx.listing_id;

  IF (v_res ->> 'status') <> 'confirmed' OR v_gs_qty <> 7 OR v_override_qty <> 7 THEN
    RAISE EXCEPTION 'Expected confirmed status and stock 10->7, got status=%, gs_qty=%, override=%',
      v_res ->> 'status', v_gs_qty, v_override_qty;
  END IF;
END $$;
SELECT pass('Test 5: staff_create_dropship_order creates confirmed order and deducts global_stocks + listing override');

-- Test 5b–5d: generic status override cannot skip dropship workflow (confirmed order)
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_err text;
  v_status text;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;
  FOREACH v_status IN ARRAY ARRAY['processing', 'ready_for_pickup', 'shipped'] LOOP
    BEGIN
      PERFORM public.update_shop_order_status_for_staff(
        v_ctx.tenant_id,
        v_ctx.dropship_order_id,
        v_status
      );
      RAISE EXCEPTION 'Expected override to % to be rejected', v_status;
    EXCEPTION
      WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
        IF v_err NOT LIKE '%advance_dropship_order_status%' THEN
          RAISE EXCEPTION 'Unexpected error for override to %: %', v_status, v_err;
        END IF;
    END;
  END LOOP;
END $$;
SELECT pass('Test 5b–5d: update_shop_order_status_for_staff rejects dropship skip overrides from confirmed');

-- Test 6: advance_dropship_order_status blocks confirmed -> processing without recipient verification
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;
  v_res := public.advance_dropship_order_status(v_ctx.dropship_order_id, 'processing'::public.shop_order_status);

  IF coalesce((v_res ->> 'success')::boolean, true) IS NOT false
     OR (v_res ->> 'error') NOT LIKE '%Recipient must confirm by phone%' THEN
    RAISE EXCEPTION 'Expected recipient verification guard, got %', v_res;
  END IF;
END $$;
SELECT pass('Test 6: advance_dropship_order_status blocks confirmed -> processing before recipient phone verification');

-- Test 7: confirm_dropship_recipient_call -> processing, then commit_dropship_ready_for_pickup_bundle -> ready_for_pickup
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
  v_order public.shop_orders%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_res := public.confirm_dropship_recipient_call(v_ctx.dropship_order_id, v_ctx.tenant_id);
  IF coalesce((v_res ->> 'success')::boolean, false) IS NOT true
     OR (v_res ->> 'new_status') <> 'processing' THEN
    RAISE EXCEPTION 'Expected confirm_dropship_recipient_call -> processing, got %', v_res;
  END IF;

  v_res := public.commit_dropship_ready_for_pickup_bundle(
    p_tenant_id => v_ctx.tenant_id,
    p_order_id => v_ctx.dropship_order_id
  );
  IF coalesce((v_res ->> 'success')::boolean, false) IS NOT true
     OR (v_res ->> 'new_status') <> 'ready_for_pickup' THEN
    RAISE EXCEPTION 'Expected commit_dropship_ready_for_pickup_bundle -> ready_for_pickup, got %', v_res;
  END IF;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_ctx.dropship_order_id;
  IF NOT (v_order.status_set_at ? 'confirmed')
     OR NOT (v_order.status_set_at ? 'processing')
     OR NOT (v_order.status_set_at ? 'ready_for_pickup') THEN
    RAISE EXCEPTION 'Expected status_set_at keys for confirmed/processing/ready_for_pickup, got %', v_order.status_set_at;
  END IF;
END $$;
SELECT pass('Test 7: dropship transitions confirmed -> processing -> ready_for_pickup and records status_set_at');

-- Test 7b: generic override cannot jump ready_for_pickup -> shipped on dropship
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_err text;
  v_order public.shop_orders%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  BEGIN
    PERFORM public.update_shop_order_status_for_staff(
      v_ctx.tenant_id,
      v_ctx.dropship_order_id,
      'shipped'
    );
    RAISE EXCEPTION 'Expected ready_for_pickup -> shipped override to be rejected';
  EXCEPTION
    WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
      IF v_err NOT LIKE '%advance_dropship_order_status%' THEN
        RAISE EXCEPTION 'Unexpected error for ready -> shipped override: %', v_err;
      END IF;
  END;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_ctx.dropship_order_id;
  IF v_order.status::text <> 'ready_for_pickup' THEN
    RAISE EXCEPTION 'Override must not change status (got %)', v_order.status;
  END IF;
END $$;
SELECT pass('Test 7b: update_shop_order_status_for_staff rejects dropship ready_for_pickup -> shipped');

-- Test 8: advance_dropship_order_status blocks direct advance to delivered/shipped
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;
  v_res := public.advance_dropship_order_status(v_ctx.dropship_order_id, 'delivered'::public.shop_order_status);

  IF coalesce((v_res ->> 'success')::boolean, true) IS NOT false THEN
    RAISE EXCEPTION 'Expected direct advance to delivered to be blocked, got %', v_res;
  END IF;
END $$;
SELECT pass('Test 8: advance_dropship_order_status blocks direct transition to delivered');

-- Test 8b: status override to cancelled must not bypass cancel_shop_order_dropship (stock stays reserved)
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_err text;
  v_order public.shop_orders%rowtype;
  v_gs_qty integer;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  BEGIN
    PERFORM public.update_shop_order_status_for_staff(
      v_ctx.tenant_id,
      v_ctx.dropship_order_id,
      'cancelled'
    );
    RAISE EXCEPTION 'Expected status override to cancelled to be rejected';
  EXCEPTION
    WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
      IF v_err NOT LIKE '%cancel_shop_order_dropship%' THEN
        RAISE EXCEPTION 'Unexpected error for cancelled override: %', v_err;
      END IF;
  END;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_ctx.dropship_order_id;
  SELECT quantity INTO v_gs_qty FROM public.global_stocks WHERE id = v_ctx.gs_id;

  IF v_order.status::text <> 'ready_for_pickup' OR v_gs_qty <> 7 THEN
    RAISE EXCEPTION 'Override must not cancel or release stock (status=%, gs_qty=%)',
      v_order.status, v_gs_qty;
  END IF;
END $$;
SELECT pass('Test 8b: update_shop_order_status_for_staff rejects cancelled on dropship (stock unchanged)');

-- Test 9: cancel_shop_order_dropship releases reserved stock & sets cancel_reason
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
  v_gs_qty integer;
  v_override_qty integer;
  v_order public.shop_orders%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_res := public.cancel_shop_order_dropship(v_ctx.dropship_order_id, 'Customer changed mind');
  IF coalesce((v_res ->> 'success')::boolean, false) IS NOT true
     OR (v_res ->> 'new_status') <> 'cancelled' THEN
    RAISE EXCEPTION 'Expected cancel_shop_order_dropship success, got %', v_res;
  END IF;

  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_ctx.dropship_order_id;
  SELECT quantity INTO v_gs_qty FROM public.global_stocks WHERE id = v_ctx.gs_id;
  SELECT display_quantity_override INTO v_override_qty FROM public.shop_product_listings WHERE id = v_ctx.listing_id;

  UPDATE _manual_order_test_ctx SET
    t9_status = v_order.status::text,
    t9_cancel_reason = v_order.cancel_reason,
    t9_gs_qty = v_gs_qty,
    t9_override_qty = v_override_qty;
END $$;
SELECT ok(
  (SELECT t9_status = 'cancelled' AND t9_cancel_reason = 'Customer changed mind' AND t9_gs_qty = 10 AND t9_override_qty = 10 FROM _manual_order_test_ctx),
  'Test 9: cancel_shop_order_dropship cancels order and restores reserved stock (global_stocks 7 -> 10, override 7 -> 10)'
);

-- Test 10: cancel_shop_order_dropship rejects re-cancelling an already cancelled order
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;
  v_res := public.cancel_shop_order_dropship(v_ctx.dropship_order_id, 'Duplicate cancel');
  IF coalesce((v_res ->> 'success')::boolean, true) IS NOT false THEN
    RAISE EXCEPTION 'Expected duplicate cancel to fail, got %', v_res;
  END IF;
END $$;
SELECT pass('Test 10: cancel_shop_order_dropship rejects cancelling an already cancelled order');

-- Test 11: delete_shop_orders_for_staff rejects non-cancelled order
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
  v_active_id bigint;
  v_err text;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_res := public.staff_create_dropship_order(
    p_shop_id => v_ctx.dropship_shop_id,
    p_customer_group_id => v_ctx.cg_id,
    p_items => jsonb_build_array(jsonb_build_object(
      'product_id', v_ctx.product_id,
      'listing_id', v_ctx.listing_id,
      'global_stock_id', v_ctx.gs_id,
      'quantity', 1,
      'customer_sell_price_amount', 350,
      'customer_sell_price_currency_id', v_ctx.bdt_id
    )),
    p_recipient_name => 'Active Buyer',
    p_recipient_phone => '01711000333',
    p_shipping_address => 'Uttara, Dhaka'
  );
  v_active_id := (v_res ->> 'order_id')::bigint;
  UPDATE _manual_order_test_ctx SET dropship_order_2_id = v_active_id;

  BEGIN
    PERFORM public.delete_shop_orders_for_staff(v_ctx.tenant_id, ARRAY[v_active_id]);
    RAISE EXCEPTION 'Expected delete_shop_orders_for_staff to reject non-cancelled order';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_err = MESSAGE_TEXT;
    IF v_err NOT LIKE '%not cancelled%' THEN
      RAISE EXCEPTION 'Unexpected error deleting active order: %', v_err;
    END IF;
  END;
END $$;
SELECT pass('Test 11: delete_shop_orders_for_staff rejects deleting non-cancelled orders');

-- Test 12: delete_shop_orders_for_staff deletes cancelled order & items
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
  v_exists boolean;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_res := public.delete_shop_orders_for_staff(v_ctx.tenant_id, ARRAY[v_ctx.dropship_order_id]);
  IF coalesce((v_res ->> 'deleted_count')::int, 0) <> 1 THEN
    RAISE EXCEPTION 'Expected deleted_count=1, got %', v_res;
  END IF;

  SELECT EXISTS(SELECT 1 FROM public.shop_orders WHERE id = v_ctx.dropship_order_id) INTO v_exists;
  IF v_exists THEN
    RAISE EXCEPTION 'Expected deleted order % to be removed', v_ctx.dropship_order_id;
  END IF;
END $$;
SELECT pass('Test 12: delete_shop_orders_for_staff permanently deletes cancelled order');

-- Test 13: Catalog Order-to-AR-Bill creation + settlement_kind patch (take -> condition)
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_bill_res jsonb;
  v_bill_id bigint;
  v_patch_res jsonb;
  v_bill money_kernel.bills%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  PERFORM public.update_shop_order_status_for_staff(
    v_ctx.tenant_id,
    v_ctx.catalog_order_id,
    'procuring'
  );

  v_bill_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_ctx.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_ctx.customer_profile_id,
    'to_profile_id', v_ctx.mirror_profile_id,
    'counterparty_profile_id', v_ctx.customer_profile_id,
    'source_entity', 'public.shop_orders',
    'source_type', 'shop_order',
    'source_id', v_ctx.catalog_order_id::text,
    'source_key', 'catalog_wholesale:pgtap-' || v_ctx.catalog_order_id,
    'auto_issue', false,
    'lines', '[]'::jsonb,
    'meta', jsonb_build_object(
      'shop_order_id', v_ctx.catalog_order_id,
      'delivery_kind', 'take',
      'subtotal_amount', 0
    )
  ));

  v_bill_id := (v_bill_res ->> 'bill_id')::bigint;
  IF v_bill_id IS NULL OR (v_bill_res ->> 'status') <> 'draft' THEN
    RAISE EXCEPTION 'Expected draft AR bill, got %', v_bill_res;
  END IF;

  UPDATE _manual_order_test_ctx SET catalog_bill_id = v_bill_id;

  v_patch_res := public.patch_catalog_draft_bill_settlement(
    v_ctx.tenant_id,
    v_bill_id,
    'condition'::public.bill_settlement_kind
  );

  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = v_bill_id;
  IF coalesce((v_patch_res ->> 'success')::boolean, false) IS NOT true
     OR (v_bill.meta ->> 'delivery_kind') <> 'condition' THEN
    RAISE EXCEPTION 'Expected settlement_kind=condition, got res=%, meta=%', v_patch_res, v_bill.meta;
  END IF;
END $$;
SELECT pass('Test 13: Catalog Order-to-AR-Bill creates draft sales_invoice_wholesale and patches settlement_kind');

-- Test 14: bulk_fifo_pick_catalog_draft_bill reserves sellable -> held stock & populates bill lines
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_atp_before integer;
  v_atp_after integer;
  v_res jsonb;
  v_pick_qty integer;
  v_bill_line_count integer;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_atp_before := public.shop_product_grade_available_units(v_ctx.tenant_id, v_ctx.product_id, v_ctx.grade_tag_id);
  v_res := public.bulk_fifo_pick_catalog_draft_bill(
    v_ctx.tenant_id,
    v_ctx.catalog_bill_id,
    ARRAY[v_ctx.catalog_order_item_id]
  );

  IF coalesce((v_res ->> 'success')::boolean, false) IS NOT true THEN
    RAISE EXCEPTION 'Expected bulk_fifo_pick_catalog_draft_bill success, got %', v_res;
  END IF;

  v_atp_after := public.shop_product_grade_available_units(v_ctx.tenant_id, v_ctx.product_id, v_ctx.grade_tag_id);
  SELECT coalesce(sum(quantity), 0) INTO v_pick_qty
  FROM public.shop_order_item_stock_picks
  WHERE order_item_id = v_ctx.catalog_order_item_id;

  SELECT count(*) INTO v_bill_line_count
  FROM money_kernel.bill_lines
  WHERE bill_id = v_ctx.catalog_bill_id AND tenant_id = v_ctx.tenant_id;

  IF v_pick_qty <> 4 OR v_atp_after <> v_atp_before - 4 OR v_bill_line_count < 1 THEN
    RAISE EXCEPTION 'Expected 4 picked, ATP % -> %, bill_lines >= 1; got pick=%, atp_after=%, lines=%',
      v_atp_before, v_atp_before - 4, v_pick_qty, v_atp_after, v_bill_line_count;
  END IF;
END $$;
SELECT pass('Test 14: bulk_fifo_pick_catalog_draft_bill holds sellable stock and adds AR bill lines');

-- Test 15: bulk_clear_catalog_draft_bill_picks releases held stock back to sellable & clears bill lines
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_atp_before integer;
  v_atp_after integer;
  v_res jsonb;
  v_pick_count integer;
  v_bill_line_count integer;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_atp_before := public.shop_product_grade_available_units(v_ctx.tenant_id, v_ctx.product_id, v_ctx.grade_tag_id);
  v_res := public.bulk_clear_catalog_draft_bill_picks(
    v_ctx.tenant_id,
    v_ctx.catalog_bill_id,
    ARRAY[v_ctx.catalog_order_item_id]
  );

  IF coalesce((v_res ->> 'success')::boolean, false) IS NOT true THEN
    RAISE EXCEPTION 'Expected bulk_clear_catalog_draft_bill_picks success, got %', v_res;
  END IF;

  v_atp_after := public.shop_product_grade_available_units(v_ctx.tenant_id, v_ctx.product_id, v_ctx.grade_tag_id);
  SELECT count(*) INTO v_pick_count
  FROM public.shop_order_item_stock_picks
  WHERE order_item_id = v_ctx.catalog_order_item_id;

  SELECT count(*) INTO v_bill_line_count
  FROM money_kernel.bill_lines
  WHERE bill_id = v_ctx.catalog_bill_id AND tenant_id = v_ctx.tenant_id;

  IF v_pick_count <> 0 OR v_atp_after <> v_atp_before + 4 OR v_bill_line_count <> 0 THEN
    RAISE EXCEPTION 'Expected picks=0, ATP +4, bill_lines=0; got picks=%, atp_before=%, atp_after=%, lines=%',
      v_pick_count, v_atp_before, v_atp_after, v_bill_line_count;
  END IF;
END $$;
SELECT pass('Test 15: bulk_clear_catalog_draft_bill_picks releases held stock back to sellable and clears bill lines');

-- Test 16: delete_catalog_shop_order_draft_bill re-picks then deletes draft bill and releases held stock
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_atp_before_pick integer;
  v_atp_after_delete integer;
  v_del_res jsonb;
  v_bill_exists boolean;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_atp_before_pick := public.shop_product_grade_available_units(v_ctx.tenant_id, v_ctx.product_id, v_ctx.grade_tag_id);
  PERFORM public.bulk_fifo_pick_catalog_draft_bill(
    v_ctx.tenant_id,
    v_ctx.catalog_bill_id,
    ARRAY[v_ctx.catalog_order_item_id]
  );

  v_del_res := public.delete_catalog_shop_order_draft_bill(v_ctx.catalog_bill_id);
  IF coalesce((v_del_res ->> 'success')::boolean, false) IS NOT true THEN
    RAISE EXCEPTION 'Expected delete_catalog_shop_order_draft_bill success, got %', v_del_res;
  END IF;

  v_atp_after_delete := public.shop_product_grade_available_units(v_ctx.tenant_id, v_ctx.product_id, v_ctx.grade_tag_id);
  SELECT EXISTS(SELECT 1 FROM money_kernel.bills WHERE id = v_ctx.catalog_bill_id) INTO v_bill_exists;

  IF v_bill_exists OR v_atp_after_delete <> v_atp_before_pick THEN
    RAISE EXCEPTION 'Expected bill deleted and ATP restored to %, got exists=%, atp=%',
      v_atp_before_pick, v_bill_exists, v_atp_after_delete;
  END IF;
END $$;
SELECT pass('Test 16: delete_catalog_shop_order_draft_bill deletes draft bill and releases held stock');

-- Test 16b: bulk_fifo_pick_catalog_draft_bill reconciles stale picks whose held_stock_id was depleted to 0
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_bill_res jsonb;
  v_bill_id bigint;
  v_pick_res jsonb;
  v_held_id bigint;
  v_held_qty integer;
  v_line_stock_id bigint;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_bill_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_ctx.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_ctx.customer_profile_id,
    'to_profile_id', v_ctx.mirror_profile_id,
    'counterparty_profile_id', v_ctx.customer_profile_id,
    'source_entity', 'public.shop_orders',
    'source_type', 'shop_order',
    'source_id', v_ctx.catalog_order_id::text,
    'source_key', 'catalog_wholesale:pgtap-stale-' || v_ctx.catalog_order_id,
    'auto_issue', false,
    'lines', '[]'::jsonb,
    'meta', jsonb_build_object(
      'shop_order_id', v_ctx.catalog_order_id,
      'delivery_kind', 'take',
      'subtotal_amount', 0
    )
  ));
  v_bill_id := (v_bill_res ->> 'bill_id')::bigint;

  v_pick_res := public.bulk_fifo_pick_catalog_draft_bill(
    v_ctx.tenant_id,
    v_bill_id,
    ARRAY[v_ctx.catalog_order_item_id]
  );
  IF coalesce((v_pick_res ->> 'success')::boolean, false) IS NOT true THEN
    RAISE EXCEPTION 'Expected initial bulk_fifo_pick_catalog_draft_bill success, got %', v_pick_res;
  END IF;

  SELECT sp.held_stock_id
  INTO v_held_id
  FROM public.shop_order_item_stock_picks sp
  WHERE sp.order_item_id = v_ctx.catalog_order_item_id
  ORDER BY sp.id DESC
  LIMIT 1;

  -- Simulate held stock already consumed by an earlier issued bill (quantity = 0)
  -- and remove the draft bill line so bulk_fifo_pick_catalog_draft_bill must re-pick.
  UPDATE public.global_stocks SET quantity = 0 WHERE id = v_held_id;
  DELETE FROM money_kernel.bill_lines WHERE bill_id = v_bill_id;

  v_pick_res := public.bulk_fifo_pick_catalog_draft_bill(
    v_ctx.tenant_id,
    v_bill_id,
    ARRAY[v_ctx.catalog_order_item_id]
  );
  IF coalesce((v_pick_res ->> 'success')::boolean, false) IS NOT true THEN
    RAISE EXCEPTION 'Expected re-pick after depleted held stock to succeed, got %', v_pick_res;
  END IF;

  SELECT bl.global_stock_id, gs.quantity
  INTO v_line_stock_id, v_held_qty
  FROM money_kernel.bill_lines bl
  JOIN public.global_stocks gs ON gs.id = bl.global_stock_id
  WHERE bl.bill_id = v_bill_id
    AND bl.item_kind = 'stock'
  LIMIT 1;

  IF v_line_stock_id IS NULL OR coalesce(v_held_qty, 0) <= 0 THEN
    RAISE EXCEPTION 'Expected re-picked bill line to point to held stock with qty > 0, got stock=%, qty=%',
      v_line_stock_id, v_held_qty;
  END IF;

  PERFORM public.delete_catalog_shop_order_draft_bill(v_bill_id);
END $$;
SELECT pass('Test 16b: bulk_fifo_pick_catalog_draft_bill reconciles depleted held stock picks');

-- Test 17: cancel_shop_order deletes linked draft AR bill and sets cancel_reason
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_bill_res jsonb;
  v_bill_id bigint;
  v_cancel_res jsonb;
  v_bill_exists boolean;
  v_order public.shop_orders%rowtype;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;

  v_bill_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_ctx.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'BDT',
    'from_profile_id', v_ctx.customer_profile_id,
    'to_profile_id', v_ctx.mirror_profile_id,
    'counterparty_profile_id', v_ctx.customer_profile_id,
    'source_entity', 'public.shop_orders',
    'source_type', 'shop_order',
    'source_id', v_ctx.catalog_order_id::text,
    'source_key', 'catalog_wholesale:pgtap-cancel-' || v_ctx.catalog_order_id,
    'auto_issue', false,
    'lines', '[]'::jsonb,
    'meta', jsonb_build_object(
      'shop_order_id', v_ctx.catalog_order_id,
      'delivery_kind', 'take',
      'subtotal_amount', 0
    )
  ));

  v_bill_id := (v_bill_res ->> 'bill_id')::bigint;
  IF v_bill_id IS NULL THEN
    RAISE EXCEPTION 'Expected draft bill for cancel test, got %', v_bill_res;
  END IF;

  v_cancel_res := public.cancel_shop_order(v_ctx.catalog_order_id, 'Catalog cancel pgTAP');
  IF coalesce((v_cancel_res ->> 'success')::boolean, false) IS NOT true
     OR (v_cancel_res ->> 'new_status') <> 'cancelled' THEN
    RAISE EXCEPTION 'Expected cancel_shop_order success, got %', v_cancel_res;
  END IF;

  SELECT EXISTS(SELECT 1 FROM money_kernel.bills WHERE id = v_bill_id) INTO v_bill_exists;
  SELECT * INTO v_order FROM public.shop_orders WHERE id = v_ctx.catalog_order_id;
  IF v_bill_exists
     OR v_order.status <> 'cancelled'::public.shop_order_status
     OR v_order.cancel_reason <> 'Catalog cancel pgTAP' THEN
    RAISE EXCEPTION 'Expected draft bill removed and order cancelled with reason, bill_exists=%, status=%, reason=%',
      v_bill_exists, v_order.status, v_order.cancel_reason;
  END IF;
END $$;
SELECT pass('Test 17: cancel_shop_order removes draft bill, sets cancelled, and records cancel_reason');

-- Test 18: cancel_shop_order rejects re-cancelling an already cancelled order
DO $$
DECLARE
  v_ctx _manual_order_test_ctx%rowtype;
  v_res jsonb;
BEGIN
  SELECT * INTO v_ctx FROM _manual_order_test_ctx;
  v_res := public.cancel_shop_order(v_ctx.catalog_order_id, 'Duplicate cancel');
  IF coalesce((v_res ->> 'success')::boolean, false) IS NOT false THEN
    RAISE EXCEPTION 'Expected duplicate catalog cancel to fail, got %', v_res;
  END IF;
END $$;
SELECT pass('Test 18: cancel_shop_order rejects cancelling an already cancelled order');

SELECT * FROM finish();
ROLLBACK;
