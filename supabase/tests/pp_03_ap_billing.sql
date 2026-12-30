-- Phase 3a: AP billing, cargo AP bills, draft updates/deletes & void_pp_store_ap_bill.

BEGIN;

SELECT plan(6);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_supp_group_id bigint;
  v_supp2_group_id bigint;
  v_cargo_group_id bigint;

  v_req jsonb;
  v_req_id bigint;
  v_line1_id bigint;
  v_line2_id bigint;
  v_line_other_host_id bigint;
  v_line_other_supp_id bigint;
  v_batch1_id bigint;

  v_ap_res jsonb;
  v_ap_bill_id bigint;
  v_ap_res2 jsonb;
  v_ap_bill2_id bigint;

  v_ship jsonb;
  v_ship_id bigint;
  v_cargo_res jsonb;
  v_cargo_bill_id bigint;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_supp_group_id := (v_ctx ->> 'supplier_group_id')::bigint;
  v_cargo_group_id := (v_ctx ->> 'cargo_group_id')::bigint;

  PERFORM public._test_pp_auth_staff();
  v_supp2_group_id := (public.create_pp_people_group(v_tenant_id, 'Second Supplier', 'supplier', 0) ->> 'id')::bigint;

  -- Arrange: customer request with 4 lines
  PERFORM public._test_pp_auth_customer();
  v_req := public.create_pp_purchase_request_draft(v_tenant_id);
  v_req_id := (v_req ->> 'id')::bigint;

  v_line1_id := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/uk/coat', 4, 'Coat') ->> 'id')::bigint;
  v_line2_id := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/uk/shirt', 2, 'Shirt') ->> 'id')::bigint;
  v_line_other_host_id := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://asos.com/uk/hat', 1, 'Hat') ->> 'id')::bigint;
  v_line_other_supp_id := (public.add_pp_order_line(v_tenant_id, v_req_id, 'https://zara.com/uk/tie', 1, 'Tie') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);

  PERFORM public._test_pp_auth_staff();

  -- Move lines to added_to_cart & place batches
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line1_id, p_unit_price => 30,
    p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 4, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line2_id, p_unit_price => 15,
    p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 2, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line_other_host_id, p_unit_price => 10,
    p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 1, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line_other_supp_id, p_unit_price => 10,
    p_pp_supplier_group_id => v_supp2_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 1, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );

  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line1_id,
    p_origin_order_number => 'ZARA-101', p_placed_qty => 4, p_payment_ref => 'CARD-1', p_web_purchase_price => 28
  );
  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line2_id,
    p_origin_order_number => 'ZARA-101', p_placed_qty => 2, p_payment_ref => 'CARD-1', p_web_purchase_price => 14
  );
  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line_other_host_id,
    p_origin_order_number => 'ASOS-101', p_placed_qty => 1, p_payment_ref => 'CARD-1', p_web_purchase_price => 10
  );
  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line_other_supp_id,
    p_origin_order_number => 'ZARA-202', p_placed_qty => 1, p_payment_ref => 'CARD-2', p_web_purchase_price => 10
  );

  SELECT b.id INTO v_batch1_id
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = v_tenant_id AND b.order_line_id = v_line1_id AND b.deleted_at IS NULL
  LIMIT 1;

  -- =========================================================================
  -- 1. Verify auto-created Store AP draft, update with store extras, then delete draft
  -- =========================================================================
  -- upsert_pp_order_line_purchase_batch auto-created a draft AP bill for ZARA-101:
  -- Line 1 (4 * 28 = 112) + Line 2 (2 * 14 = 28) = 140 GBP
  SELECT b.id INTO v_ap_bill_id
  FROM money_kernel.bills b
  WHERE b.tenant_id = v_tenant_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status = 'draft'
    AND b.meta->>'pp_origin_order_number' = 'ZARA-101'
  ORDER BY b.id DESC
  LIMIT 1;

  IF v_ap_bill_id IS NULL THEN
    RAISE EXCEPTION 'expected auto-created draft AP bill for ZARA-101';
  END IF;

  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ap_bill_id) <> 140 THEN
    RAISE EXCEPTION 'expected auto AP draft total 140, got %', (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ap_bill_id);
  END IF;

  IF public._pp_order_line_ap_billable_qty(v_tenant_id, v_line1_id) <> 0 THEN
    RAISE EXCEPTION 'expected ap_billable_qty = 0 while on auto-draft AP bill, got %', public._pp_order_line_ap_billable_qty(v_tenant_id, v_line1_id);
  END IF;

  IF (
    SELECT jsonb_array_length(public._pp_order_line_linked_bills_json(v_tenant_id, v_line1_id, 'proxy_purchase_ap'))
  ) <> 1 OR (
    SELECT public._pp_order_line_linked_bills_json(v_tenant_id, v_line1_id, 'proxy_purchase_ap')->0->>'status'
  ) <> 'draft' THEN
    RAISE EXCEPTION 'expected _pp_order_line_linked_bills_json to return draft AP bill for batch-linked line, got %',
      public._pp_order_line_linked_bills_json(v_tenant_id, v_line1_id, 'proxy_purchase_ap');
  END IF;

  -- Update AP draft to bump line 1 web_price = 29 and add store extras (5 + 3 + 2 = 10)
  PERFORM public.update_pp_ap_bill_draft(
    v_tenant_id,
    v_ap_bill_id,
    ARRAY[v_line1_id, v_line2_id],
    'GBP',
    'Updated AP draft',
    current_date,
    jsonb_build_object(v_line1_id::text, 4, v_line2_id::text, 2),
    jsonb_build_object(v_line1_id::text, 29),
    5, 3, 2,
    gen_random_uuid()
  );

  -- 4 * 29 + 2 * 14 + 10 = 116 + 28 + 10 = 154
  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ap_bill_id) <> 154 THEN
    RAISE EXCEPTION 'expected updated AP draft total 154, got %', (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ap_bill_id);
  END IF;

  -- Delete draft restores ap_billable_qty back to 4 and clears pp_order_lines.bill_id
  PERFORM public.delete_pp_ap_bill_draft(v_tenant_id, v_ap_bill_id);
  IF public._pp_order_line_ap_billable_qty(v_tenant_id, v_line1_id) <> 4 THEN
    RAISE EXCEPTION 'expected ap_billable_qty = 4 after draft delete, got %', public._pp_order_line_ap_billable_qty(v_tenant_id, v_line1_id);
  END IF;
  IF (SELECT l.bill_id FROM public.pp_order_lines l WHERE l.id = v_line1_id) IS NOT NULL THEN
    RAISE EXCEPTION 'expected pp_order_lines.bill_id cleared after draft delete';
  END IF;

  -- Clean up auto-drafts for ASOS-101 and ZARA-202 to test manual create guards
  PERFORM public.delete_pp_ap_bill_draft(
    v_tenant_id,
    (SELECT b.id FROM money_kernel.bills b WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.meta->>'pp_origin_order_number' = 'ASOS-101' LIMIT 1)
  );
  PERFORM public.delete_pp_ap_bill_draft(
    v_tenant_id,
    (SELECT b.id FROM money_kernel.bills b WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.meta->>'pp_origin_order_number' = 'ZARA-202' LIMIT 1)
  );

  -- Re-create AP bill for v_line1_id (uses source_entity = 'public.pp_purchase_batches')
  -- and verify _pp_order_line_billed_qty / _pp_order_line_ap_billable_qty prevent duplicate billing.
  v_ap_bill_id := (public.create_pp_ap_bill_from_lines(
    v_tenant_id,
    ARRAY[v_line1_id],
    'GBP'
  )->>'bill_id')::bigint;
  IF public._pp_order_line_billed_qty(v_tenant_id, v_line1_id, 'proxy_purchase_ap') <> 4 THEN
    RAISE EXCEPTION 'expected ap_billed_qty = 4 for pp_purchase_batches bill line, got %',
      public._pp_order_line_billed_qty(v_tenant_id, v_line1_id, 'proxy_purchase_ap');
  END IF;
  IF public._pp_order_line_ap_billable_qty(v_tenant_id, v_line1_id) <> 0 THEN
    RAISE EXCEPTION 'expected ap_billable_qty = 0 after create_pp_ap_bill_from_lines, got %',
      public._pp_order_line_ap_billable_qty(v_tenant_id, v_line1_id);
  END IF;
  BEGIN
    PERFORM public.create_pp_ap_bill_from_lines(v_tenant_id, ARRAY[v_line1_id], 'GBP');
    RAISE EXCEPTION 'expected duplicate create_pp_ap_bill_from_lines to fail';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT LIKE '%has no remaining billable quantity%' THEN
      RAISE EXCEPTION 'unexpected error on duplicate AP bill: %', SQLERRM;
    END IF;
  END;
  PERFORM public.delete_pp_ap_bill_draft(v_tenant_id, v_ap_bill_id);

  -- =========================================================================
  -- 2. Store AP bill creation guards (mixed supplier / mixed store host)
  -- =========================================================================
  BEGIN
    PERFORM public.create_pp_ap_bill_from_lines(
      v_tenant_id, ARRAY[v_line1_id, v_line_other_supp_id], 'GBP', 'Mixed supp', NULL, NULL, 0, 0, 0, gen_random_uuid()
    );
    RAISE EXCEPTION 'mixed suppliers in AP bill should have failed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%supplier%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.create_pp_ap_bill_from_lines(
      v_tenant_id, ARRAY[v_line1_id, v_line_other_host_id], 'GBP', 'Mixed host', NULL, NULL, 0, 0, 0, gen_random_uuid()
    );
    RAISE EXCEPTION 'mixed store hosts in AP bill should have failed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%store URL host%' THEN RAISE; END IF;
  END;

  -- =========================================================================
  -- 3. Issue Store AP bill & void via fixed void_pp_store_ap_bill
  -- =========================================================================
  v_ap_res2 := public.create_pp_ap_bill_from_lines(
    v_tenant_id, ARRAY[v_line1_id], 'GBP', 'To issue and void', NULL, NULL, 0, 0, 0, gen_random_uuid()
  );
  v_ap_bill2_id := (v_ap_res2 ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant_id, v_ap_bill2_id);

  -- Deleting an issued AP bill must fail
  BEGIN
    PERFORM public.delete_pp_ap_bill_draft(v_tenant_id, v_ap_bill2_id);
    RAISE EXCEPTION 'deleting issued AP bill should have failed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%draft%' THEN RAISE; END IF;
  END;

  -- Voiding via void_pp_store_ap_bill succeeds & restores ap_billable_qty
  PERFORM public.void_pp_store_ap_bill(v_tenant_id, v_ap_bill2_id);
  IF (SELECT b.status FROM money_kernel.bills b WHERE b.id = v_ap_bill2_id) IS DISTINCT FROM 'voided' THEN
    RAISE EXCEPTION 'expected status voided after void_pp_store_ap_bill';
  END IF;

  -- Idempotent second void call succeeds
  PERFORM public.void_pp_store_ap_bill(v_tenant_id, v_ap_bill2_id);

  -- =========================================================================
  -- 4. Cargo AP bill from shipment
  -- =========================================================================
  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    public._test_pp_parcel_id_for_batch(v_tenant_id, v_batch1_id),
    jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 4, 'item_condition', 'good'))
  );

  v_ship := public.create_pp_shipment(v_tenant_id, 'Cargo Bill Flight', v_cargo_group_id);
  v_ship_id := (v_ship ->> 'id')::bigint;
  PERFORM public.add_pp_shipment_lines(
    v_tenant_id, v_ship_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 4))
  );

  v_cargo_res := public.create_pp_cargo_bill_from_shipment(
    v_tenant_id, v_ship_id, 55, 'GBP', 'Flight freight', DATE '2026-12-20', 'CARGO-INV-55'
  );
  v_cargo_bill_id := (v_cargo_res ->> 'bill_id')::bigint;

  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_cargo_bill_id) <> 55 THEN
    RAISE EXCEPTION 'expected cargo AP bill total 55';
  END IF;
  IF (SELECT b.invoice_date FROM money_kernel.bills b WHERE b.id = v_cargo_bill_id) <> DATE '2026-12-20'
     OR (SELECT b.meta->>'cargo_invoice_no' FROM money_kernel.bills b WHERE b.id = v_cargo_bill_id) <> 'CARGO-INV-55' THEN
    RAISE EXCEPTION 'expected cargo AP bill date 2026-12-20 and cargo_invoice_no CARGO-INV-55';
  END IF;

  PERFORM public.update_pp_cargo_bill_draft(
    v_tenant_id, v_ship_id, 71, 'GBP', 'Updated freight', DATE '2026-12-21', 'CARGO-INV-71'
  );
  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_cargo_bill_id) <> 71 THEN
    RAISE EXCEPTION 'expected updated cargo AP bill total 71';
  END IF;
  IF (SELECT b.invoice_date FROM money_kernel.bills b WHERE b.id = v_cargo_bill_id) <> DATE '2026-12-21'
     OR (SELECT b.meta->>'cargo_invoice_no' FROM money_kernel.bills b WHERE b.id = v_cargo_bill_id) <> 'CARGO-INV-71' THEN
    RAISE EXCEPTION 'expected updated cargo AP bill date 2026-12-21 and cargo_invoice_no CARGO-INV-71';
  END IF;

  PERFORM public.delete_pp_cargo_bill_draft(v_tenant_id, v_ship_id);
  IF (SELECT s.cargo_bill_id FROM public.pp_shipment s WHERE s.id = v_ship_id) IS NOT NULL THEN
    RAISE EXCEPTION 'expected shipment.cargo_bill_id cleared after cargo bill draft delete';
  END IF;

  -- =========================================================================
  -- 5. Auto-draft AP bill Option A: separate per store host & requires web_purchase_price > 0
  -- =========================================================================
  DECLARE
    v_req2_id bigint;
    v_zara_shared_id bigint;
    v_asos_shared_id bigint;
    v_zara_draft_id bigint;
    v_asos_draft_id bigint;
  BEGIN
    PERFORM public._test_pp_auth_customer();
    v_req2_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
    v_zara_shared_id := (public.add_pp_order_line(v_tenant_id, v_req2_id, 'https://zara.com/uk/bag', 1, 'Bag') ->> 'id')::bigint;
    v_asos_shared_id := (public.add_pp_order_line(v_tenant_id, v_req2_id, 'https://asos.com/uk/shoes', 1, 'Shoes') ->> 'id')::bigint;
    PERFORM public.post_pp_purchase_request(v_tenant_id, v_req2_id);

    PERFORM public._test_pp_auth_staff();
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id, p_line_id => v_zara_shared_id, p_unit_price => 20,
      p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
      p_cart_qty => 1, p_currency_code => 'GBP',
      p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
    );
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id, p_line_id => v_asos_shared_id, p_unit_price => 30,
      p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
      p_cart_qty => 1, p_currency_code => 'GBP',
      p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
    );

    -- web_purchase_price = 0 should NOT auto-create a draft bill (Option A)
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_zara_shared_id,
      p_origin_order_number => 'SHARED-999', p_placed_qty => 1, p_payment_ref => 'CARD-9', p_web_purchase_price => 0
    );
    IF EXISTS (
      SELECT 1 FROM money_kernel.bills b
      WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.meta->>'pp_origin_order_number' = 'SHARED-999'
    ) THEN
      RAISE EXCEPTION 'expected no auto-draft AP bill when web_purchase_price = 0';
    END IF;

    -- Setting web_purchase_price > 0 on that batch creates the draft for zara.com
    UPDATE public.pp_purchase_batches
    SET web_purchase_price = 25
    WHERE tenant_id = v_tenant_id
      AND order_line_id = v_zara_shared_id
      AND deleted_at IS NULL;
    -- Same origin_order_number on asos.com creates a separate draft for asos.com
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_asos_shared_id,
      p_origin_order_number => 'SHARED-999', p_placed_qty => 1, p_payment_ref => 'CARD-9', p_web_purchase_price => 35
    );

    SELECT b.id INTO v_zara_draft_id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.status = 'draft'
      AND b.meta->>'pp_origin_order_number' = 'SHARED-999' AND b.meta->>'pp_store_host' = 'zara.com';
    SELECT b.id INTO v_asos_draft_id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.status = 'draft'
      AND b.meta->>'pp_origin_order_number' = 'SHARED-999' AND b.meta->>'pp_store_host' = 'asos.com';

    IF v_zara_draft_id IS NULL OR v_asos_draft_id IS NULL OR v_zara_draft_id = v_asos_draft_id THEN
      RAISE EXCEPTION 'expected two distinct draft AP bills for SHARED-999 across zara.com and asos.com';
    END IF;

    -- =========================================================================
    -- 5. AP bill currency enforcement (matches order line currency, NULL uses line currency, mixed refused)
    -- =========================================================================
    BEGIN
      PERFORM public.create_pp_ap_bill_from_lines(
        v_tenant_id, ARRAY[v_line1_id], 'BDT', 'Wrong ccy', NULL, NULL, 0, 0, 0, gen_random_uuid()
      );
      RAISE EXCEPTION 'expected create_pp_ap_bill_from_lines with mismatched currency BDT to fail';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM NOT ILIKE '%does not match order line currency%' THEN RAISE; END IF;
    END;

    v_ap_res2 := public.create_pp_ap_bill_from_lines(
      v_tenant_id, ARRAY[v_line1_id], NULL, 'Default to line ccy', NULL, NULL, 0, 0, 0, gen_random_uuid()
    );
    IF v_ap_res2->>'currency_code' IS DISTINCT FROM 'GBP' THEN
      RAISE EXCEPTION 'expected omitted currency to default to GBP, got %', v_ap_res2->>'currency_code';
    END IF;

    BEGIN
      PERFORM public.update_pp_ap_bill_draft(
        v_tenant_id, (v_ap_res2->>'bill_id')::bigint, ARRAY[v_line1_id], 'BDT',
        'Wrong update ccy', NULL, NULL, NULL, 0, 0, 0, gen_random_uuid()
      );
      RAISE EXCEPTION 'expected update_pp_ap_bill_draft with mismatched currency BDT to fail';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM NOT ILIKE '%does not match order line currency%' THEN RAISE; END IF;
    END;

    PERFORM public.update_pp_ap_bill_draft(
      v_tenant_id, (v_ap_res2->>'bill_id')::bigint, ARRAY[v_line1_id], NULL,
      'Omitted update ccy', NULL, NULL, NULL, 0, 0, 0, gen_random_uuid()
    );
    IF (SELECT b.currency_code FROM money_kernel.bills b WHERE b.id = (v_ap_res2->>'bill_id')::bigint) IS DISTINCT FROM 'GBP' THEN
      RAISE EXCEPTION 'expected update_pp_ap_bill_draft with NULL currency to keep GBP';
    END IF;

    PERFORM public.delete_pp_ap_bill_draft(v_tenant_id, (v_ap_res2->>'bill_id')::bigint);

    -- Mixed line currencies must be refused
    UPDATE public.pp_order_lines SET currency_code = 'USD' WHERE id = v_line2_id;
    UPDATE public.pp_purchase_batches SET currency_code = 'USD' WHERE order_line_id = v_line2_id AND deleted_at IS NULL;
    BEGIN
      PERFORM public.create_pp_ap_bill_from_lines(
        v_tenant_id, ARRAY[v_line1_id, v_line2_id], NULL, 'Mixed ccy', NULL, NULL, 0, 0, 0, gen_random_uuid()
      );
      RAISE EXCEPTION 'expected mixed currency lines in AP bill to fail';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM NOT ILIKE '%same currency_code%' THEN RAISE; END IF;
    END;
    UPDATE public.pp_order_lines SET currency_code = 'GBP' WHERE id = v_line2_id;
    UPDATE public.pp_purchase_batches SET currency_code = 'GBP' WHERE order_line_id = v_line2_id AND deleted_at IS NULL;

    -- =========================================================================
    -- 6. AP bill quantity cap (cannot exceed remaining ap_billable_qty)
    -- =========================================================================
    BEGIN
      PERFORM public.create_pp_ap_bill_from_lines(
        v_tenant_id, ARRAY[v_line1_id], 'GBP', 'Over-bill create',
        jsonb_build_object(v_line1_id::text, 99), NULL, 0, 0, 0, gen_random_uuid()
      );
      RAISE EXCEPTION 'expected create_pp_ap_bill_from_lines above ap_billable_qty to fail';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM NOT ILIKE '%exceeds ap_billable_qty%' THEN RAISE; END IF;
    END;

    v_ap_res2 := public.create_pp_ap_bill_from_lines(
      v_tenant_id, ARRAY[v_line1_id], 'GBP', 'Within cap',
      jsonb_build_object(v_line1_id::text, 2), NULL, 0, 0, 0, gen_random_uuid()
    );
    BEGIN
      PERFORM public.update_pp_ap_bill_draft(
        v_tenant_id, (v_ap_res2->>'bill_id')::bigint, ARRAY[v_line1_id], 'GBP',
        'Over-bill update', NULL, jsonb_build_object(v_line1_id::text, 99), NULL, 0, 0, 0, gen_random_uuid()
      );
      RAISE EXCEPTION 'expected update_pp_ap_bill_draft above ap_billable_qty to fail';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM NOT ILIKE '%exceeds ap_billable_qty%' THEN RAISE; END IF;
    END;

    PERFORM public.update_pp_ap_bill_draft(
      v_tenant_id, (v_ap_res2->>'bill_id')::bigint, ARRAY[v_line1_id], 'GBP',
      'Within cap update', NULL, jsonb_build_object(v_line1_id::text, 3), NULL, 0, 0, 0, gen_random_uuid()
    );
    PERFORM public.delete_pp_ap_bill_draft(v_tenant_id, (v_ap_res2->>'bill_id')::bigint);
  END;

  -- =========================================================================
  -- 7. Regression: Changing a batch's origin_order_number must re-sync/clean
  --    the OLD draft AP bill and NEVER double-bill the batch across two drafts
  --    (prevents the H&M batch #49 / Bill #8 + Bill #23 double-billing bug).
  -- =========================================================================
  DECLARE
    v_req3_id bigint;
    v_hm_a_id bigint;
    v_hm_b_id bigint;
    v_hm_solo_id bigint;
    v_hm_b_batch_id bigint;
    v_hm_solo_batch_id bigint;
    v_old_draft_id bigint;
    v_new_draft_id bigint;
    v_solo_old_draft_id bigint;
    v_solo_new_draft_id bigint;
    v_dup_cnt integer;
  BEGIN
    PERFORM public._test_pp_auth_customer();
    v_req3_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
    v_hm_a_id := (public.add_pp_order_line(v_tenant_id, v_req3_id, 'https://www2.hm.com/en_gb/product/a', 1, 'HM Tee A') ->> 'id')::bigint;
    v_hm_b_id := (public.add_pp_order_line(v_tenant_id, v_req3_id, 'https://www2.hm.com/en_gb/product/b', 1, 'HM Dress B') ->> 'id')::bigint;
    v_hm_solo_id := (public.add_pp_order_line(v_tenant_id, v_req3_id, 'https://www2.hm.com/en_gb/product/c', 1, 'HM Solo C') ->> 'id')::bigint;
    PERFORM public.post_pp_purchase_request(v_tenant_id, v_req3_id);

    PERFORM public._test_pp_auth_staff();
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id, p_line_id => v_hm_a_id, p_unit_price => 10,
      p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
      p_cart_qty => 1, p_currency_code => 'GBP',
      p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
    );
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id, p_line_id => v_hm_b_id, p_unit_price => 18,
      p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
      p_cart_qty => 1, p_currency_code => 'GBP',
      p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
    );
    PERFORM public.update_pp_order_line_staff(
      p_tenant_id => v_tenant_id, p_line_id => v_hm_solo_id, p_unit_price => 12,
      p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
      p_cart_qty => 1, p_currency_code => 'GBP',
      p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
    );

    -- Case 7a: Place A and B under the same origin_order_number 'HM-OLD' -> 1 draft (28 GBP)
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_hm_a_id,
      p_origin_order_number => 'HM-OLD', p_placed_qty => 1, p_payment_ref => 'CARD-HM', p_web_purchase_price => 10
    );
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_hm_b_id,
      p_origin_order_number => 'HM-OLD', p_placed_qty => 1, p_payment_ref => 'CARD-HM', p_web_purchase_price => 18
    );

    SELECT b.id INTO v_hm_b_batch_id
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = v_tenant_id AND b.order_line_id = v_hm_b_id AND b.deleted_at IS NULL
    LIMIT 1;

    SELECT b.id INTO v_old_draft_id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.status = 'draft'
      AND b.meta->>'pp_origin_order_number' = 'HM-OLD'
    LIMIT 1;

    IF v_old_draft_id IS NULL OR (SELECT total_amount FROM money_kernel.bills WHERE id = v_old_draft_id) <> 28 THEN
      RAISE EXCEPTION 'expected HM-OLD draft total 28 before move, got %', (SELECT total_amount FROM money_kernel.bills WHERE id = v_old_draft_id);
    END IF;

    -- Now fix B's origin_order_number to 'HM-NEW'
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_hm_b_id,
      p_origin_order_number => 'HM-NEW', p_placed_qty => 1, p_batch_id => v_hm_b_batch_id,
      p_payment_ref => 'CARD-HM', p_web_purchase_price => 18
    );

    -- Old draft HM-OLD must shrink to 10 GBP (only A) and must no longer reference B's batch
    IF (SELECT total_amount FROM money_kernel.bills WHERE id = v_old_draft_id) <> 10 THEN
      RAISE EXCEPTION 'expected HM-OLD draft to shrink to 10 after moving B to HM-NEW, got %',
        (SELECT total_amount FROM money_kernel.bills WHERE id = v_old_draft_id);
    END IF;

    -- New draft HM-NEW must exist with 18 GBP (only B)
    SELECT b.id INTO v_new_draft_id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.status = 'draft'
      AND b.meta->>'pp_origin_order_number' = 'HM-NEW'
    LIMIT 1;

    IF v_new_draft_id IS NULL OR (SELECT total_amount FROM money_kernel.bills WHERE id = v_new_draft_id) <> 18 THEN
      RAISE EXCEPTION 'expected HM-NEW draft total 18, got bill_id=% total=%',
        v_new_draft_id, (SELECT total_amount FROM money_kernel.bills WHERE id = v_new_draft_id);
    END IF;

    -- Batch B must appear on EXACTLY 1 non-voided AP bill line
    SELECT count(*) INTO v_dup_cnt
    FROM money_kernel.bill_lines bl
    JOIN money_kernel.bills b ON b.id = bl.bill_id AND b.tenant_id = bl.tenant_id
    WHERE bl.tenant_id = v_tenant_id
      AND b.kind = 'proxy_purchase_ap'
      AND b.status <> 'voided'
      AND bl.source_entity = 'public.pp_purchase_batches'
      AND bl.source_id = v_hm_b_batch_id::text;

    IF v_dup_cnt <> 1 THEN
      RAISE EXCEPTION 'expected moved batch % to appear on exactly 1 non-voided AP bill, found %', v_hm_b_batch_id, v_dup_cnt;
    END IF;

    -- Case 7b: Single-line draft 'HM-SOLO-OLD' moved to 'HM-SOLO-NEW' must remove the empty old draft
    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_hm_solo_id,
      p_origin_order_number => 'HM-SOLO-OLD', p_placed_qty => 1, p_payment_ref => 'CARD-HM', p_web_purchase_price => 12
    );

    SELECT b.id INTO v_hm_solo_batch_id
    FROM public.pp_purchase_batches b
    WHERE b.tenant_id = v_tenant_id AND b.order_line_id = v_hm_solo_id AND b.deleted_at IS NULL
    LIMIT 1;

    SELECT b.id INTO v_solo_old_draft_id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.status = 'draft'
      AND b.meta->>'pp_origin_order_number' = 'HM-SOLO-OLD'
    LIMIT 1;

    PERFORM public.upsert_pp_order_line_purchase_batch(
      p_tenant_id => v_tenant_id, p_order_line_id => v_hm_solo_id,
      p_origin_order_number => 'HM-SOLO-NEW', p_placed_qty => 1, p_batch_id => v_hm_solo_batch_id,
      p_payment_ref => 'CARD-HM', p_web_purchase_price => 12
    );

    IF EXISTS (
      SELECT 1 FROM money_kernel.bills b
      WHERE b.id = v_solo_old_draft_id AND b.status <> 'voided'
    ) THEN
      RAISE EXCEPTION 'expected empty HM-SOLO-OLD draft bill % to be deleted when its sole batch moved', v_solo_old_draft_id;
    END IF;

    SELECT b.id INTO v_solo_new_draft_id
    FROM money_kernel.bills b
    WHERE b.tenant_id = v_tenant_id AND b.kind = 'proxy_purchase_ap' AND b.status = 'draft'
      AND b.meta->>'pp_origin_order_number' = 'HM-SOLO-NEW'
    LIMIT 1;

    IF v_solo_new_draft_id IS NULL OR (SELECT total_amount FROM money_kernel.bills WHERE id = v_solo_new_draft_id) <> 12 THEN
      RAISE EXCEPTION 'expected HM-SOLO-NEW draft total 12, got bill_id=% total=%',
        v_solo_new_draft_id, (SELECT total_amount FROM money_kernel.bills WHERE id = v_solo_new_draft_id);
    END IF;

    -- Case 8: Duplicate manual create_pp_ap_bill_from_lines with fresh nonce on auto-drafted line must fail
    BEGIN
      PERFORM public.create_pp_ap_bill_from_lines(
        v_tenant_id, ARRAY[v_hm_a_id], 'GBP', 'Duplicate fresh nonce', NULL, NULL, 0, 0, 0, gen_random_uuid()
      );
      RAISE EXCEPTION 'expected duplicate AP bill creation with fresh nonce on auto-drafted line to fail';
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLERRM NOT ILIKE '%has no remaining billable quantity%' THEN RAISE; END IF;
    END;
  END;
END $$;

SELECT ok(true, 'AP billing, cargo AP bills, and void_pp_store_ap_bill invariants passed');

SELECT has_function('public', 'create_pp_ap_bill_from_lines', ARRAY['bigint', 'bigint[]', 'text', 'text', 'jsonb', 'jsonb', 'numeric', 'numeric', 'numeric', 'uuid']);
SELECT has_function('public', 'update_pp_ap_bill_draft', ARRAY['bigint', 'bigint', 'bigint[]', 'text', 'text', 'date', 'jsonb', 'jsonb', 'numeric', 'numeric', 'numeric', 'uuid']);
SELECT has_function('public', 'create_pp_cargo_bill_from_shipment', ARRAY['bigint', 'bigint', 'numeric', 'text', 'text', 'date', 'text']);
SELECT has_function('public', 'void_pp_store_ap_bill', ARRAY['bigint', 'bigint']);
SELECT has_function('public', '_pp_order_line_ap_billable_qty', ARRAY['bigint', 'bigint']);

SELECT finish();
ROLLBACK;
