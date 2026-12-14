-- Phase 4: Bundle boxes, packed qty conservation, weight, handover & sync_pp_bundle_boxes_to_billed.

BEGIN;

SELECT plan(6);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_cust_profile_id bigint;
  v_supp_group_id bigint;

  v_req_id bigint;
  v_line1_id bigint;
  v_batch1_id bigint;
  v_ship_id bigint;

  v_ar_bill_id bigint;
  v_bundle_res jsonb;
  v_bundle_id bigint;
  v_boxes jsonb;
  v_box1_id bigint;
  v_box2_res jsonb;
  v_box2_id bigint;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  PERFORM public._test_set_workspace_tenant(v_tenant_id);
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;
  v_cust_profile_id := (v_ctx ->> 'customer_profile_id')::bigint;
  v_supp_group_id := (v_ctx ->> 'supplier_group_id')::bigint;

  -- Arrange: 1 line (needed_qty = 4) through local warehouse + issued AR bill
  PERFORM public._test_pp_auth_customer();
  v_req_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line1_id := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/uk/bag', 4, 'Bag') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);

  PERFORM public._test_pp_auth_staff();
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line1_id, p_unit_price => 20,
    p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 4, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line1_id,
    p_origin_order_number => 'ZARA-BND-1', p_placed_qty => 4, p_payment_ref => 'PAY-BND', p_web_purchase_price => 18
  );
  SELECT b.id INTO v_batch1_id FROM public.pp_purchase_batches b WHERE b.order_line_id = v_line1_id AND b.deleted_at IS NULL LIMIT 1;

  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    (SELECT p.id FROM public.pp_origin_parcels p WHERE p.purchase_batch_id = v_batch1_id LIMIT 1),
    jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 4, 'item_condition', 'good'))
  );

  v_ship_id := (public.create_pp_shipment(v_tenant_id, 'Bundle Flight', NULL) ->> 'id')::bigint;
  PERFORM public.add_pp_shipment_lines(v_tenant_id, v_ship_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 4)));
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'cargo_warehouse', NULL, false, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line1_id, 4, NULL, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'in_flight', NULL, false, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'local_warehouse', NULL, false, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line1_id, NULL, 4, 0);

  v_ar_bill_id := (public.create_pp_ar_bill_from_lines(
    v_tenant_id, ARRAY[v_line1_id], 10, 150, 'Bundle AR', NULL, 0, 0, 0, false, NULL, gen_random_uuid()
  ) ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant_id, v_ar_bill_id);

  -- Create open bill bundle containing the AR bill
  v_bundle_res := public.rpc_create_bill_bundle(
    v_tenant_id, 'general', 'Customer Bundle 1', v_cust_profile_id, 'BDT', ARRAY[v_ar_bill_id], NULL, '{}'::jsonb
  );
  v_bundle_id := COALESCE(
    (v_bundle_res ->> 'bundle_id')::bigint,
    (v_bundle_res ->> 'id')::bigint,
    (v_bundle_res #>> '{bundle,id}')::bigint
  );
  IF v_bundle_id IS NULL THEN
    SELECT bb.id INTO v_bundle_id
    FROM money_kernel.bill_bundles bb
    WHERE bb.tenant_id = v_tenant_id
    ORDER BY bb.id DESC
    LIMIT 1;
  END IF;

  -- =========================================================================
  -- 1. Default box creation & auto-packing
  -- =========================================================================
  v_boxes := public.ensure_pp_bundle_default_box(v_tenant_id, v_bundle_id);
  SELECT bx.id INTO v_box1_id
  FROM public.pp_bundle_boxes bx
  WHERE bx.tenant_id = v_tenant_id AND bx.bundle_id = v_bundle_id AND bx.box_no = 1 AND bx.deleted_at IS NULL;

  IF v_box1_id IS NULL THEN
    RAISE EXCEPTION 'expected default box 1 to be created';
  END IF;

  IF (SELECT bln.packed_qty FROM public.pp_bundle_box_lines bln WHERE bln.box_id = v_box1_id AND bln.order_line_id = v_line1_id AND bln.deleted_at IS NULL) <> 4 THEN
    RAISE EXCEPTION 'expected Box 1 packed_qty = 4';
  END IF;

  -- =========================================================================
  -- 2. Create Box 2, over-pack guard, and split packing
  -- =========================================================================
  v_box2_res := public.create_pp_bundle_box(v_tenant_id, v_bundle_id);
  v_box2_id := (v_box2_res ->> 'id')::bigint;

  -- Over-packing Box 2 with 1 while Box 1 still has 4 (total 5 > billed 4) must fail
  BEGIN
    PERFORM public.save_pp_bundle_box_lines(
      v_tenant_id, v_box2_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'packed_qty', 1))
    );
    RAISE EXCEPTION 'over-packing beyond billed qty should have failed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLSTATE NOT IN ('22023', 'P0001') THEN RAISE; END IF;
  END;

  -- Reduce Box 1 to 3, then pack 1 in Box 2 -> succeeds
  PERFORM public.save_pp_bundle_box_lines(
    v_tenant_id, v_box1_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'packed_qty', 3))
  );
  PERFORM public.save_pp_bundle_box_lines(
    v_tenant_id, v_box2_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'packed_qty', 1))
  );

  -- =========================================================================
  -- 3. Box weight & handover
  -- =========================================================================
  BEGIN
    PERFORM public.set_pp_bundle_box_weight(v_tenant_id, v_box1_id, -0.5);
    RAISE EXCEPTION 'negative weight should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  PERFORM public.set_pp_bundle_box_weight(v_tenant_id, v_box1_id, 2.3456);
  IF (SELECT bx.weight_kg FROM public.pp_bundle_boxes bx WHERE bx.id = v_box1_id) <> 2.346 THEN
    RAISE EXCEPTION 'expected rounded weight_kg 2.346';
  END IF;

  PERFORM public.handover_pp_bundle_box(v_tenant_id, v_box1_id);
  IF (SELECT bln.delivered_qty FROM public.pp_bundle_box_lines bln WHERE bln.box_id = v_box1_id AND bln.order_line_id = v_line1_id) <> 3 THEN
    RAISE EXCEPTION 'expected Box 1 delivered_qty = 3 after handover';
  END IF;
  IF (SELECT bln.delivered_qty FROM public.pp_bundle_box_lines bln WHERE bln.box_id = v_box2_id AND bln.order_line_id = v_line1_id) <> 0 THEN
    RAISE EXCEPTION 'expected Box 2 delivered_qty to remain 0';
  END IF;

  -- =========================================================================
  -- 4. Sync to billed trims excess when bill is removed from bundle
  -- =========================================================================
  PERFORM public.rpc_remove_bill_from_bundle(v_tenant_id, v_bundle_id, v_ar_bill_id);
  PERFORM public.sync_pp_bundle_boxes_to_billed(v_tenant_id, v_bundle_id);

  IF COALESCE((
    SELECT sum(bln.packed_qty)
    FROM public.pp_bundle_box_lines bln
    INNER JOIN public.pp_bundle_boxes bx ON bx.id = bln.box_id
    WHERE bx.bundle_id = v_bundle_id AND bln.deleted_at IS NULL
  ), 0) <> 0 THEN
    RAISE EXCEPTION 'expected all box lines trimmed after bill removed from bundle';
  END IF;
END $$;

SELECT ok(true, 'Bundle boxes, over-pack guard, weight, handover, and sync invariants passed');

SELECT has_function('public', 'ensure_pp_bundle_default_box', ARRAY['bigint', 'bigint']);
SELECT has_function('public', 'create_pp_bundle_box', ARRAY['bigint', 'bigint']);
SELECT has_function('public', 'save_pp_bundle_box_lines', ARRAY['bigint', 'bigint', 'jsonb']);
SELECT has_function('public', 'set_pp_bundle_box_weight', ARRAY['bigint', 'bigint', 'numeric']);
SELECT has_function('public', 'handover_pp_bundle_box', ARRAY['bigint', 'bigint']);

SELECT finish();
ROLLBACK;
