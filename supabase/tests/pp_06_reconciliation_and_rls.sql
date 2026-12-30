-- Phase 5: Billing snapshots, reconciliation report, portal summaries & RLS/auth isolation.

BEGIN;

SELECT plan(10);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_supp_group_id bigint;

  v_req_id bigint;
  v_line1_id bigint;
  v_batch1_id bigint;
  v_ship_id bigint;

  v_ap_bill_id bigint;
  v_ar_bill_id bigint;
  v_cn_bill_id bigint;

  v_report jsonb;
  v_cust_summary jsonb;
  v_supp_summary jsonb;
  v_cust_row jsonb;
  v_ap_row jsonb;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;
  v_supp_group_id := (v_ctx ->> 'supplier_group_id')::bigint;

  -- =========================================================================
  -- 1. Full mini-lifecycle: Request -> Batch -> UK Receive -> Shipment -> AP -> AR -> CN
  -- =========================================================================
  PERFORM public._test_pp_auth_customer();
  v_req_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line1_id := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/uk/coat', 2, 'Coat') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);

  PERFORM public._test_pp_auth_staff();
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line1_id, p_unit_price => 20,
    p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 2, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line1_id,
    p_origin_order_number => 'ZARA-REC-1', p_placed_qty => 2, p_payment_ref => 'PAY-REC', p_web_purchase_price => 18
  );
  SELECT b.id INTO v_batch1_id FROM public.pp_purchase_batches b WHERE b.order_line_id = v_line1_id AND b.deleted_at IS NULL LIMIT 1;

  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    public._test_pp_parcel_id_for_batch(v_tenant_id, v_batch1_id),
    jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 2, 'item_condition', 'good'))
  );

  v_ship_id := (public.create_pp_shipment(v_tenant_id, 'Recon Flight', NULL) ->> 'id')::bigint;
  PERFORM public.add_pp_shipment_lines(v_tenant_id, v_ship_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 2)));
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'cargo_warehouse', NULL, false, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line1_id, 2, NULL, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'in_flight', NULL, false, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'local_warehouse', NULL, false, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line1_id, NULL, 2, 0);

  -- Update auto-created AP Bill (2 * 18 + 4 shipping = 40 GBP) and issue
  SELECT b.id INTO v_ap_bill_id
  FROM money_kernel.bills b
  WHERE b.tenant_id = v_tenant_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status = 'draft'
    AND b.meta->>'pp_origin_order_number' = 'ZARA-REC-1'
  ORDER BY b.id DESC
  LIMIT 1;

  IF v_ap_bill_id IS NULL THEN
    RAISE EXCEPTION 'expected auto-created draft AP bill for ZARA-REC-1';
  END IF;

  PERFORM public.update_pp_ap_bill_draft(
    v_tenant_id, v_ap_bill_id, ARRAY[v_line1_id], 'GBP', 'Recon AP', current_date,
    NULL, NULL, 4, 0, 0, gen_random_uuid()
  );
  PERFORM public.rpc_issue_bill(v_tenant_id, v_ap_bill_id);

  -- Issue AR Bill (2 * 20 * 1.10 * 150 = 6600 BDT)
  v_ar_bill_id := (public.create_pp_ar_bill_from_lines(
    v_tenant_id, ARRAY[v_line1_id], 10, 150, 'Recon AR', NULL, 0, 0, 0, false, NULL, gen_random_uuid()
  ) ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant_id, v_ar_bill_id);

  -- =========================================================================
  -- 2. Refresh billing snapshots & assert reconciliation report
  -- =========================================================================
  PERFORM public.refresh_pp_billing_snapshots(v_tenant_id);
  v_report := public.get_pp_billing_reconciliation_report(v_tenant_id);

  IF (v_report #>> '{meta,is_stale}')::boolean IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'expected snapshot meta.is_stale = false after refresh';
  END IF;

  -- Updating order line marks snapshot stale
  UPDATE public.pp_order_lines SET updated_at = now() WHERE id = v_line1_id;
  IF NOT (SELECT is_stale FROM public.pp_report_snapshot_meta WHERE tenant_id = v_tenant_id) THEN
    RAISE EXCEPTION 'expected snapshot is_stale = true after pp_order_lines update';
  END IF;

  PERFORM public.refresh_pp_billing_snapshots(v_tenant_id);
  IF (SELECT is_stale FROM public.pp_report_snapshot_meta WHERE tenant_id = v_tenant_id) THEN
    RAISE EXCEPTION 'expected snapshot is_stale = false after refresh';
  END IF;

  -- Updating customer group marks snapshot stale
  UPDATE public.pp_people_group SET updated_at = now() WHERE id = v_cust_group_id;
  IF NOT (SELECT is_stale FROM public.pp_report_snapshot_meta WHERE tenant_id = v_tenant_id) THEN
    RAISE EXCEPTION 'expected snapshot is_stale = true after pp_people_group update';
  END IF;

  PERFORM public.refresh_pp_billing_snapshots(v_tenant_id);

  SELECT elem INTO v_cust_row
  FROM jsonb_array_elements(v_report -> 'by_customer') elem
  WHERE (elem ->> 'pp_customer_group_id')::bigint = v_cust_group_id;

  IF (v_cust_row ->> 'total_billed_bdt')::numeric <> 6600 OR (v_cust_row ->> 'due_bdt')::numeric <> 6600 THEN
    RAISE EXCEPTION 'expected customer total_billed_bdt=6600 & due_bdt=6600, got %', v_cust_row;
  END IF;

  SELECT elem INTO v_ap_row
  FROM jsonb_array_elements(v_report -> 'by_ap_bill') elem
  WHERE (elem ->> 'ap_bill_id')::bigint = v_ap_bill_id;

  IF (v_ap_row ->> 'total_amount')::numeric <> 40 OR (v_ap_row ->> 'shipping_paid')::numeric <> 4 THEN
    RAISE EXCEPTION 'expected AP snapshot total_amount=40 & shipping_paid=4, got %', v_ap_row;
  END IF;

  -- =========================================================================
  -- 3. Portal summaries & RLS / role isolation
  -- =========================================================================
  -- Customer portal sees own summary, blocked from staff/supplier RPCs
  PERFORM public._test_pp_auth_customer();
  v_cust_summary := public.get_pp_customer_billing_summary(v_tenant_id);
  IF (v_cust_summary #>> '{summary,total_billed_bdt}')::numeric <> 6600 THEN
    RAISE EXCEPTION 'expected customer portal total_billed_bdt=6600, got %', v_cust_summary;
  END IF;

  BEGIN
    PERFORM public.get_pp_billing_reconciliation_report(v_tenant_id);
    RAISE EXCEPTION 'customer should not access staff reconciliation report';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;

  BEGIN
    PERFORM public.get_pp_supplier_billing_summary(v_tenant_id);
    RAISE EXCEPTION 'customer should not access supplier billing summary';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;

  -- Supplier portal sees own AP summary, blocked from customer summary & staff AR billing
  PERFORM public._test_pp_auth_supplier();
  v_supp_summary := public.get_pp_supplier_billing_summary(v_tenant_id);
  IF jsonb_array_length(v_supp_summary -> 'ap_bills') <> 1 THEN
    RAISE EXCEPTION 'expected 1 AP bill in supplier summary, got %', v_supp_summary;
  END IF;

  BEGIN
    PERFORM public.get_pp_customer_billing_summary(v_tenant_id);
    RAISE EXCEPTION 'supplier should not access customer billing summary';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;

  BEGIN
    PERFORM public.create_pp_people_group(v_tenant_id, 'Unauthorized', 'customer', 8);
    RAISE EXCEPTION 'supplier should not create people groups';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;

  -- =========================================================================
  -- 4. Snapshot refresh & stale-marking permission checks
  -- =========================================================================
  -- Customer cannot refresh billing snapshots
  PERFORM public._test_pp_auth_customer();
  BEGIN
    PERFORM public.refresh_pp_billing_snapshots(v_tenant_id);
    RAISE EXCEPTION 'customer should not refresh billing snapshots';
  EXCEPTION
    WHEN SQLSTATE '42501' OR SQLSTATE 'P0001' THEN NULL;
  END;

  -- Supplier cannot refresh billing snapshots
  PERFORM public._test_pp_auth_supplier();
  BEGIN
    PERFORM public.refresh_pp_billing_snapshots(v_tenant_id);
    RAISE EXCEPTION 'supplier should not refresh billing snapshots';
  EXCEPTION
    WHEN SQLSTATE '42501' OR SQLSTATE 'P0001' THEN NULL;
  END;

  -- Staff cannot refresh billing snapshots for a different tenant
  PERFORM public._test_pp_auth_staff();
  BEGIN
    PERFORM public.refresh_pp_billing_snapshots(v_tenant_id + 999999);
    RAISE EXCEPTION 'staff should not refresh billing snapshots for another tenant';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;

  -- Authenticated role cannot directly execute internal _pp_mark_report_snapshot_stale
  SET LOCAL ROLE authenticated;
  BEGIN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
    RAISE EXCEPTION 'authenticated should not execute _pp_mark_report_snapshot_stale';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;
  RESET ROLE;

  -- Anon role cannot execute refresh_pp_billing_snapshots or _pp_mark_report_snapshot_stale
  PERFORM set_config('request.jwt.claims', '{}', true);
  SET LOCAL ROLE anon;
  BEGIN
    PERFORM public.refresh_pp_billing_snapshots(v_tenant_id);
    RAISE EXCEPTION 'anon should not execute refresh_pp_billing_snapshots';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;
  BEGIN
    PERFORM public._pp_mark_report_snapshot_stale(v_tenant_id);
    RAISE EXCEPTION 'anon should not execute _pp_mark_report_snapshot_stale';
  EXCEPTION
    WHEN SQLSTATE '42501' THEN NULL;
  END;
  RESET ROLE;

  -- =========================================================================
  -- 5. Shipment P&L report: weighted AP FX breakdown & partial-shipment AP allocation
  -- =========================================================================
  DECLARE
    v_pnl jsonb;
    v_ap_bill_elem jsonb;
    v_req2_id bigint;
    v_ship_line_a bigint;
    v_unship_line_b bigint;
    v_batch_a bigint;
    v_ship2_id bigint;
    v_split_ap_id bigint;
    v_cargo_ap_id bigint;
    v_cargo_group_id bigint := (v_ctx ->> 'cargo_group_id')::bigint;
  BEGIN
    PERFORM public._test_pp_auth_customer();
    v_req2_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
    v_ship_line_a := (public.add_pp_order_line(v_tenant_id, v_req2_id, 'https://hm.com/uk/a', 1, 'Shipped A') ->> 'id')::bigint;
    v_unship_line_b := (public.add_pp_order_line(v_tenant_id, v_req2_id, 'https://hm.com/uk/b', 1, 'Unshipped B') ->> 'id')::bigint;
    PERFORM public.post_pp_purchase_request(v_tenant_id, v_req2_id);

    PERFORM public._test_pp_auth_staff();
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id, p_line_id => v_ship_line_a, p_unit_price => 40,
      p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
      p_cart_qty => 1, p_currency_code => 'GBP',
      p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
    );
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id, p_line_id => v_unship_line_b, p_unit_price => 20,
      p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
      p_cart_qty => 1, p_currency_code => 'GBP',
      p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
    );

    -- Both lines share the same store order 'HM-SPLIT-1' -> 1 AP bill (40 + 20 = 60 GBP)
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_ship_line_a,
      p_origin_order_number => 'HM-SPLIT-1', p_placed_qty => 1, p_payment_ref => 'CARD-S', p_web_purchase_price => 40
    );
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_unship_line_b,
      p_origin_order_number => 'HM-SPLIT-1', p_placed_qty => 1, p_payment_ref => 'CARD-S', p_web_purchase_price => 20
    );

    SELECT b.id INTO v_batch_a FROM public.pp_purchase_batches b WHERE b.order_line_id = v_ship_line_a AND b.deleted_at IS NULL LIMIT 1;
    SELECT b.id INTO v_split_ap_id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.meta->>'pp_origin_order_number' = 'HM-SPLIT-1'
    LIMIT 1;

    -- Stamp Store AP FX = 167, Cargo AP FX = 164
    UPDATE money_kernel.bills
    SET meta = meta || jsonb_build_object('books_exchange_rate', 167)
    WHERE id = v_split_ap_id;
    PERFORM public.rpc_issue_bill(v_tenant_id, v_split_ap_id);

    -- Receive and ship ONLY Line A (40 GBP) in Shipment 2; Line B (20 GBP) stays unshipped
    PERFORM public.receive_pp_origin_parcel(
      v_tenant_id,
      public._test_pp_parcel_id_for_batch(v_tenant_id, v_batch_a),
      jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch_a, 'received_qty', 1, 'item_condition', 'good'))
    );
    v_ship2_id := (public.create_pp_shipment(v_tenant_id, 'Split Bill Flight', v_cargo_group_id) ->> 'id')::bigint;
    PERFORM public.add_pp_shipment_lines(v_tenant_id, v_ship2_id, jsonb_build_array(jsonb_build_object('order_line_id', v_ship_line_a, 'qty', 1)));

    -- Cargo AP bill = 10 GBP @ 164 -> total allocated AP = 40*167 + 10*164 = 6680 + 1640 = 8320 BDT / 50 GBP = 166.40
    v_cargo_ap_id := (public.create_pp_cargo_bill_from_shipment(
      v_tenant_id, v_ship2_id, 10, 'GBP', 'Split cargo', current_date, 'CWH-SPLIT'
    ) ->> 'bill_id')::bigint;
    UPDATE money_kernel.bills
    SET meta = meta || jsonb_build_object('books_exchange_rate', 164)
    WHERE id = v_cargo_ap_id;
    PERFORM public.rpc_issue_bill(v_tenant_id, v_cargo_ap_id);

    v_pnl := public.get_pp_shipment_pnl_report(v_tenant_id, v_ship2_id, true);

    IF (v_pnl ->> 'settlement_fx_rate')::numeric <> 166.4 THEN
      RAISE EXCEPTION 'expected weighted settlement_fx_rate = 166.4, got % (fx_breakdown=%)',
        v_pnl ->> 'settlement_fx_rate', v_pnl -> 'fx_breakdown';
    END IF;
    IF (v_pnl #>> '{fx_breakdown,store_ap_fx}')::numeric <> 167
       OR (v_pnl #>> '{fx_breakdown,cargo_ap_fx}')::numeric <> 164 THEN
      RAISE EXCEPTION 'expected fx_breakdown store=167 cargo=164, got %', v_pnl -> 'fx_breakdown';
    END IF;

    SELECT elem INTO v_ap_bill_elem
    FROM jsonb_array_elements(v_pnl -> 'bills_json') elem
    WHERE (elem ->> 'id')::bigint = v_split_ap_id;

    IF (v_ap_bill_elem ->> 'is_partial_shipment')::boolean IS DISTINCT FROM true
       OR (v_ap_bill_elem ->> 'allocated_source_amount')::numeric <> 40
       OR (v_ap_bill_elem ->> 'allocated_bdt_amount')::numeric <> 6680
       OR (v_ap_bill_elem ->> 'bdt_amount')::numeric <> 10020 THEN
      RAISE EXCEPTION 'expected partial shipment AP bill alloc=40 GBP / 6680 BDT (full 10020 BDT), got %', v_ap_bill_elem;
    END IF;
  END;
END $$;

SELECT ok(true, 'Billing snapshots, reconciliation report, portal summaries & RLS isolation passed');

SELECT has_function('public', 'refresh_pp_billing_snapshots', ARRAY['bigint']);
SELECT has_function('public', 'get_pp_billing_reconciliation_report', ARRAY['bigint']);
SELECT has_function('public', 'get_pp_customer_billing_summary', ARRAY['bigint']);
SELECT has_function('public', 'get_pp_supplier_billing_summary', ARRAY['bigint']);
SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'public.refresh_pp_billing_snapshots(bigint)', 'EXECUTE'),
  'anon cannot execute refresh_pp_billing_snapshots'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'public._pp_mark_report_snapshot_stale(bigint)', 'EXECUTE'),
  'anon cannot execute _pp_mark_report_snapshot_stale'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('authenticated', 'public._pp_mark_report_snapshot_stale(bigint)', 'EXECUTE'),
  'authenticated cannot execute _pp_mark_report_snapshot_stale'
);
SELECT ok(
  pg_catalog.has_function_privilege('authenticated', 'public.refresh_pp_billing_snapshots(bigint)', 'EXECUTE'),
  'authenticated can execute refresh_pp_billing_snapshots'
);
SELECT ok(
  (SELECT relrowsecurity FROM pg_class WHERE relname = 'pp_purchase_requests'),
  'RLS is enabled on pp_purchase_requests'
);

SELECT finish();
ROLLBACK;
