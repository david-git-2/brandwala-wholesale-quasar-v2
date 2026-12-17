-- Phase 1: Purchase requests, order lines, staff/supplier placement, purchase batches & origin parcels.

BEGIN;

SELECT plan(7);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_supp_group_id bigint;
  v_supp_member_id bigint;

  v_req jsonb;
  v_req_id bigint;
  v_draft_del_id bigint;
  v_line1 jsonb;
  v_line1_id bigint;
  v_line2 jsonb;
  v_line2_id bigint;
  v_line3 jsonb;
  v_line3_id bigint;
  v_line_host_b jsonb;
  v_line_host_b_id bigint;

  v_batch1 jsonb;
  v_batch1_id bigint;
  v_batch2 jsonb;
  v_batch2_id bigint;
  v_batch_del jsonb;
  v_line_shared_a_id bigint;
  v_line_shared_b_id bigint;
  v_shared_b1_id bigint;
  v_shared_b2_id bigint;
  v_shared_p1 bigint;
  v_shared_p2 bigint;

  v_parcel1 jsonb;
  v_parcel1_id bigint;
  v_parcel2 jsonb;
  v_parcel2_id bigint;
  v_ship jsonb;
  v_ship_id bigint;
  v_err text;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;
  v_supp_group_id := (v_ctx ->> 'supplier_group_id')::bigint;
  v_supp_member_id := (v_ctx ->> 'supplier_member_id')::bigint;

  -- =========================================================================
  -- 1. Request lifecycle (customer draft -> add/update/delete -> post)
  -- =========================================================================
  PERFORM public._test_pp_auth_customer();

  v_req := public.create_pp_purchase_request_draft(v_tenant_id);
  v_req_id := (v_req ->> 'id')::bigint;

  IF (v_req ->> 'status') IS DISTINCT FROM 'draft' THEN
    RAISE EXCEPTION 'expected draft status, got %', v_req ->> 'status';
  END IF;

  -- Posting an empty draft must fail
  BEGIN
    PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);
    RAISE EXCEPTION 'posting empty draft should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  v_line1 := public.add_pp_order_line(v_tenant_id, v_req_id, 'https://shop.example.com/item-1', 5, 'First item');
  v_line1_id := (v_line1 ->> 'id')::bigint;

  v_line2 := public.add_pp_order_line(v_tenant_id, v_req_id, 'https://shop.example.com/item-2', 2, 'Second item');
  v_line2_id := (v_line2 ->> 'id')::bigint;

  v_line3 := public.add_pp_order_line(v_tenant_id, v_req_id, 'https://shop.example.com/item-3', 1, 'To delete');
  v_line3_id := (v_line3 ->> 'id')::bigint;

  v_line_host_b := public.add_pp_order_line(v_tenant_id, v_req_id, 'https://other-store.example.org/item-4', 1, 'Different host');
  v_line_host_b_id := (v_line_host_b ->> 'id')::bigint;

  -- Update and delete draft lines
  PERFORM public.update_pp_order_line(v_tenant_id, v_req_id, v_line2_id, 'https://shop.example.com/item-2-v2', 3, 'Updated');
  PERFORM public.delete_pp_order_line(v_tenant_id, v_req_id, v_line3_id);

  -- Post request
  v_req := public.post_pp_purchase_request(v_tenant_id, v_req_id);
  IF (v_req ->> 'status') IS DISTINCT FROM 'requested' OR nullif(v_req ->> 'request_number', '') IS NULL THEN
    RAISE EXCEPTION 'expected requested status with request_number, got %', v_req;
  END IF;

  -- Re-posting must fail
  BEGIN
    PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);
    RAISE EXCEPTION 're-posting should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Draft-only delete must fail after posting
  BEGIN
    PERFORM public.delete_pp_purchase_request_draft(v_tenant_id, v_req_id);
    RAISE EXCEPTION 'deleting posted request should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Draft-only delete succeeds on an unposted draft
  v_draft_del_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  PERFORM public.delete_pp_purchase_request_draft(v_tenant_id, v_draft_del_id);

  -- =========================================================================
  -- 2. Staff & supplier placement
  -- =========================================================================
  PERFORM public._test_pp_auth_staff();

  -- Invalid currency rejected
  BEGIN
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id,
      p_line_id => v_line1_id,
      p_currency_code => 'INVALID_CCY',
      p_patch_fields => ARRAY['currency_code']
    );
    RAISE EXCEPTION 'invalid currency should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Invalid supplier group (customer group) rejected
  BEGIN
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id,
      p_line_id => v_line1_id,
      p_pp_supplier_group_id => v_cust_group_id,
      p_patch_fields => ARRAY['pp_supplier_group_id']
    );
    RAISE EXCEPTION 'non-supplier group should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Assign supplier, currency, unit_price, and move to added_to_cart (with cart_qty) for lines 1, 2, and host_b
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_line_id => v_line1_id,
    p_unit_price => 25,
    p_pp_supplier_group_id => v_supp_group_id,
    p_placement_status => 'added_to_cart',
    p_cart_qty => 5,
    p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );

  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_line_id => v_line2_id,
    p_unit_price => 15,
    p_pp_supplier_group_id => v_supp_group_id,
    p_placement_status => 'added_to_cart',
    p_cart_qty => 3,
    p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );

  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_line_id => v_line_host_b_id,
    p_unit_price => 12,
    p_pp_supplier_group_id => v_supp_group_id,
    p_placement_status => 'added_to_cart',
    p_cart_qty => 1,
    p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );

  -- Supplier placement validations
  PERFORM public._test_pp_auth_supplier();

  -- Missing origin_order_number / payment_ref must fail
  BEGIN
    PERFORM public.update_pp_order_line_supplier(
      v_tenant_id, v_supp_member_id, v_line2_id, 3, 'order_placed', NULL, NULL
    );
    RAISE EXCEPTION 'order_placed without order number & payment ref should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- bulk_place_pp_order_lines_supplier currently requires active tenant membership in addition to supplier member
  BEGIN
    PERFORM public.bulk_place_pp_order_lines_supplier(
      v_tenant_id, v_supp_member_id, ARRAY[v_line2_id, v_line_host_b_id], 'ORD-BULK-1', 'PAY-1', NULL
    );
    RAISE EXCEPTION 'bulk place without tenant membership should have failed';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;

  -- Grant tenant membership to supplier email inside test tx to exercise bulk place host & happy-path guards
  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_tenant_id, 'staff'::public.app_role, true, v_ctx ->> 'supplier_email')
  ON CONFLICT DO NOTHING;

  -- Mixed store URL hosts in bulk_place_pp_order_lines_supplier must fail
  BEGIN
    PERFORM public.bulk_place_pp_order_lines_supplier(
      v_tenant_id, v_supp_member_id, ARRAY[v_line2_id, v_line_host_b_id], 'ORD-BULK-1', 'PAY-1', NULL
    );
    RAISE EXCEPTION 'bulk place with mixed hosts should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Single-line supplier place creates purchase batch & defaults web_purchase_price from unit_price
  PERFORM public.update_pp_order_line_supplier(
    v_tenant_id, v_supp_member_id, v_line2_id, 3, 'order_placed', 'ORD-L2-1', 'PAY-L2'
  );

  -- Reverting order_placed -> added_to_cart must fail
  BEGIN
    PERFORM public.update_pp_order_line_supplier(
      v_tenant_id, v_supp_member_id, v_line2_id, NULL, 'added_to_cart', NULL, NULL
    );
    RAISE EXCEPTION 'reverting order_placed to added_to_cart should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- =========================================================================
  -- 3. Purchase batches: split batches, qty conservation & web_purchase_price
  -- =========================================================================

  -- Line 1 has needed_qty = 5, unit_price = 25.
  -- Batch 1: placed_qty = 3, web_purchase_price = NULL -> trigger defaults to 25
  v_batch1 := public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id,
    p_order_line_id => v_line1_id,
    p_origin_order_number => 'ORD-SPLIT-A',
    p_placed_qty => 3,
    p_payment_ref => 'PAY-A',
    p_web_purchase_price => NULL
  );
  SELECT b.id INTO v_batch1_id
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = v_tenant_id
    AND b.order_line_id = v_line1_id
    AND b.origin_order_number = 'ORD-SPLIT-A'
    AND b.deleted_at IS NULL;

  IF (SELECT b.web_purchase_price FROM public.pp_purchase_batches b WHERE b.id = v_batch1_id) IS DISTINCT FROM 25 THEN
    RAISE EXCEPTION 'expected defaulted web_purchase_price = 25 on batch %', v_batch1_id;
  END IF;

  -- Batch 2: placed_qty = 2, web_purchase_price = 22 (total placed = 5 = needed_qty)
  v_batch2 := public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id,
    p_order_line_id => v_line1_id,
    p_origin_order_number => 'ORD-SPLIT-B',
    p_placed_qty => 2,
    p_payment_ref => 'PAY-B',
    p_web_purchase_price => 22
  );
  SELECT b.id INTO v_batch2_id
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = v_tenant_id
    AND b.order_line_id = v_line1_id
    AND b.origin_order_number = 'ORD-SPLIT-B'
    AND b.deleted_at IS NULL;

  -- Batch 3 exceeding needed_qty (5 + 1 > 5) must fail conservation trigger
  BEGIN
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id,
      p_order_line_id => v_line1_id,
      p_origin_order_number => 'ORD-SPLIT-C',
      p_placed_qty => 1,
      p_payment_ref => 'PAY-C',
      p_web_purchase_price => 20
    );
    RAISE EXCEPTION 'exceeding needed_qty across batches should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Delete batch 2 via RPC, then re-add replacement batch (proves soft-delete frees capacity)
  PERFORM public.delete_pp_order_line_purchase_batch(v_tenant_id, v_batch2_id);
  v_batch_del := public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id,
    p_order_line_id => v_line1_id,
    p_origin_order_number => 'ORD-SPLIT-B2',
    p_placed_qty => 2,
    p_payment_ref => 'PAY-B2',
    p_web_purchase_price => 23
  );
  SELECT b.id INTO v_batch2_id
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = v_tenant_id
    AND b.order_line_id = v_line1_id
    AND b.origin_order_number = 'ORD-SPLIT-B2'
    AND b.deleted_at IS NULL;

  -- Staff update guard: origin_order_number on line is protected when batches exist
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_line_id => v_line1_id,
    p_origin_order_number => 'SHOULD-NOT-OVERWRITE',
    p_patch_fields => ARRAY['origin_order_number']
  );
  IF (SELECT l.origin_order_number FROM public.pp_order_lines l WHERE l.id = v_line1_id) = 'SHOULD-NOT-OVERWRITE' THEN
    RAISE EXCEPTION 'origin_order_number should not be overwritten when batches exist';
  END IF;

  -- =========================================================================
  -- 4. Origin parcels, UK receiving, unreceive guards & placement recompute
  -- =========================================================================
  v_parcel1 := public.upsert_pp_batch_parcel(
    p_tenant_id => v_tenant_id,
    p_batch_id => v_batch1_id,
    p_tracking_number => 'TRK-UK-1',
    p_allocated_qty => 3
  );
  v_parcel1_id := public._test_pp_parcel_id_for_batch(v_tenant_id, v_batch1_id);

  -- Allocated qty above placed on the batch's parcel slot must fail
  BEGIN
    PERFORM public.upsert_pp_batch_parcel(
      p_tenant_id => v_tenant_id,
      p_batch_id => v_batch1_id,
      p_tracking_number => 'TRK-UK-OVER',
      p_allocated_qty => 4
    );
    RAISE EXCEPTION 'allocated_qty exceeding placed_qty should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Receive parcel 1 as 2 good + 1 damaged (creates open damaged complaint)
  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    v_parcel1_id,
    jsonb_build_array(
      jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 2, 'item_condition', 'good'),
      jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 1, 'item_condition', 'damaged', 'comment', 'Scratched box')
    )
  );

  IF public._pp_order_line_uk_good_sum(v_tenant_id, v_line1_id) <> 2 THEN
    RAISE EXCEPTION 'expected uk_good_sum = 2, got %', public._pp_order_line_uk_good_sum(v_tenant_id, v_line1_id);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.pp_uk_complaints c
    WHERE c.tenant_id = v_tenant_id AND c.parcel_id = v_parcel1_id AND c.issue_type = 'damaged' AND c.status = 'open'
  ) THEN
    RAISE EXCEPTION 'expected open damaged complaint on parcel %', v_parcel1_id;
  END IF;

  -- Unreceive parcel 1 when not on any shipment -> succeeds & clears complaint
  PERFORM public.unreceive_pp_origin_parcel(v_tenant_id, v_parcel1_id);

  IF public._pp_order_line_uk_good_sum(v_tenant_id, v_line1_id) <> 0 THEN
    RAISE EXCEPTION 'expected uk_good_sum = 0 after unreceive';
  END IF;

  -- Calling unreceive again on pending parcel must fail
  BEGIN
    PERFORM public.unreceive_pp_origin_parcel(v_tenant_id, v_parcel1_id);
    RAISE EXCEPTION 'unreceive on pending parcel should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Re-receive parcel 1 as 3 good, allocate 2 onto a cargo shipment, then verify unreceive is blocked
  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    v_parcel1_id,
    jsonb_build_array(
      jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 3, 'item_condition', 'good')
    )
  );

  v_ship := public.create_pp_shipment(v_tenant_id, 'Flight UK-1', NULL);
  v_ship_id := (v_ship ->> 'id')::bigint;
  PERFORM public.add_pp_shipment_lines(
    v_tenant_id,
    v_ship_id,
    jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 2))
  );

  BEGIN
    PERFORM public.unreceive_pp_origin_parcel(v_tenant_id, v_parcel1_id);
    RAISE EXCEPTION 'unreceive should be blocked when shipment consumes UK good qty';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN
      v_err := SQLERRM;
      IF v_err NOT ILIKE '%cargo shipment%' THEN
        RAISE EXCEPTION 'unexpected error on blocked unreceive: %', v_err;
      END IF;
  END;

  -- Shared default Parcel 1 per store order # (two lines on same request)
  PERFORM public._test_pp_auth_staff();
  v_line_shared_a_id := (public.add_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_request_id => v_req_id,
    p_url => 'https://shop.example.com/shared-a',
    p_needed_qty => 1,
    p_unit_price => 9,
    p_pp_supplier_group_id => v_supp_group_id
  ) ->> 'id')::bigint;
  v_line_shared_b_id := (public.add_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_request_id => v_req_id,
    p_url => 'https://shop.example.com/shared-b',
    p_needed_qty => 1,
    p_unit_price => 11,
    p_pp_supplier_group_id => v_supp_group_id
  ) ->> 'id')::bigint;

  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id,
    p_order_line_id => v_line_shared_a_id,
    p_origin_order_number => 'ORD-SHARED',
    p_placed_qty => 1,
    p_payment_ref => 'PAY-SHA',
    p_web_purchase_price => 9
  );
  SELECT b.id INTO v_shared_b1_id
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = v_tenant_id
    AND b.order_line_id = v_line_shared_a_id
    AND b.origin_order_number = 'ORD-SHARED'
    AND b.deleted_at IS NULL;

  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id,
    p_order_line_id => v_line_shared_b_id,
    p_origin_order_number => 'ORD-SHARED',
    p_placed_qty => 1,
    p_payment_ref => 'PAY-SHB',
    p_web_purchase_price => 11
  );
  SELECT b.id INTO v_shared_b2_id
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = v_tenant_id
    AND b.order_line_id = v_line_shared_b_id
    AND b.origin_order_number = 'ORD-SHARED'
    AND b.deleted_at IS NULL;

  v_shared_p1 := public._test_pp_parcel_id_for_batch(v_tenant_id, v_shared_b1_id);
  v_shared_p2 := public._test_pp_parcel_id_for_batch(v_tenant_id, v_shared_b2_id);
  IF v_shared_p1 IS NULL OR v_shared_p2 IS NULL OR v_shared_p1 IS DISTINCT FROM v_shared_p2 THEN
    RAISE EXCEPTION 'expected one shared parcel for ORD-SHARED, got % and %', v_shared_p1, v_shared_p2;
  END IF;

  -- Placement recompute: while flight is open (draft), placement stays order_placed (not local_warehouse)
  PERFORM public.pp_recompute_order_line_placement(v_tenant_id, v_line1_id);
  IF (SELECT l.placement_status FROM public.pp_order_lines l WHERE l.id = v_line1_id) = 'local_warehouse' THEN
    RAISE EXCEPTION 'line should not be local_warehouse while open flight exists';
  END IF;
END $$;

SELECT ok(true, 'Request lifecycle, placement, batches, and origin parcel invariants passed');
SELECT ok(true, 'Shared default parcel per store order number');

-- Verify key functions exist
SELECT has_function('public', 'create_pp_purchase_request_draft', ARRAY['bigint']);
SELECT has_function('public', 'post_pp_purchase_request', ARRAY['bigint', 'bigint']);
SELECT has_function('public', 'delete_pp_purchase_request_draft', ARRAY['bigint', 'bigint']);
SELECT has_function('public', 'bulk_place_pp_order_lines_supplier', ARRAY['bigint', 'bigint', 'bigint[]', 'text', 'text', 'numeric']);
SELECT has_function('public', 'pp_recompute_order_line_placement', ARRAY['bigint', 'bigint']);

SELECT finish();
ROLLBACK;
