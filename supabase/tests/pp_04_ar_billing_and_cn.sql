-- Phase 3b: AR billing, draft self-exclusion, delivery, voiding, credit notes & AR cargo bills.

BEGIN;

SELECT plan(6);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_cust_group_id bigint;
  v_cust2_group_id bigint;
  v_supp_group_id bigint;

  v_req1_id bigint;
  v_req2_id bigint;
  v_line1_id bigint;
  v_line2_id bigint;
  v_line_other_cust_id bigint;
  v_batch1_id bigint;
  v_batch2_id bigint;

  v_ship_id bigint;

  v_ar_res jsonb;
  v_ar_bill_id bigint;
  v_ar_total numeric;
  v_cn_res jsonb;
  v_cn_bill_id bigint;
  v_ar_cargo_res jsonb;
  v_ar_cargo_id bigint;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  PERFORM public._test_set_workspace_tenant(v_tenant_id);
  v_cust_group_id := (v_ctx ->> 'customer_group_id')::bigint;
  v_supp_group_id := (v_ctx ->> 'supplier_group_id')::bigint;

  PERFORM public._test_pp_auth_staff();
  v_cust2_group_id := (public.create_pp_people_group(v_tenant_id, 'Second Customer', 'customer', 8) ->> 'id')::bigint;

  -- Arrange: Customer 1 request (2 lines from same store & order)
  PERFORM public._test_pp_auth_customer();
  v_req1_id := (public.create_pp_purchase_request_draft(v_tenant_id) ->> 'id')::bigint;
  v_line1_id := (public.add_pp_order_line(v_tenant_id, v_req1_id, 'https://hm.com/uk/jeans', 4, 'Jeans') ->> 'id')::bigint;
  v_line2_id := (public.add_pp_order_line(v_tenant_id, v_req1_id, 'https://hm.com/uk/socks', 2, 'Socks') ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req1_id);

  -- Customer 2 request
  PERFORM public._test_pp_auth_staff();
  v_req2_id := (public.create_pp_purchase_request_staff(v_tenant_id, v_cust2_group_id) ->> 'id')::bigint;
  v_line_other_cust_id := (public.add_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_request_id => v_req2_id, p_url => 'https://hm.com/uk/belt',
    p_needed_qty => 1, p_unit_price => 10, p_pp_supplier_group_id => v_supp_group_id
  ) ->> 'id')::bigint;

  -- Place & receive Customer 1 lines through UK -> Flight -> Local Warehouse
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line1_id, p_unit_price => 20,
    p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 4, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id, p_line_id => v_line2_id, p_unit_price => 10,
    p_pp_supplier_group_id => v_supp_group_id, p_placement_status => 'added_to_cart',
    p_cart_qty => 2, p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );

  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line1_id,
    p_origin_order_number => 'HM-500', p_placed_qty => 4, p_payment_ref => 'PAY-HM', p_web_purchase_price => 18
  );
  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id, p_order_line_id => v_line2_id,
    p_origin_order_number => 'HM-500', p_placed_qty => 2, p_payment_ref => 'PAY-HM', p_web_purchase_price => 9
  );

  SELECT b.id INTO v_batch1_id FROM public.pp_purchase_batches b WHERE b.order_line_id = v_line1_id AND b.deleted_at IS NULL LIMIT 1;
  SELECT b.id INTO v_batch2_id FROM public.pp_purchase_batches b WHERE b.order_line_id = v_line2_id AND b.deleted_at IS NULL LIMIT 1;

  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    public._test_pp_parcel_id_for_batch(v_tenant_id, v_batch1_id),
    jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 4, 'item_condition', 'good'))
  );
  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    public._test_pp_parcel_id_for_batch(v_tenant_id, v_batch2_id),
    jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch2_id, 'received_qty', 2, 'item_condition', 'good'))
  );

  -- Cannot AR-bill before local warehouse arrival
  BEGIN
    PERFORM public.create_pp_ar_bill_from_lines(
      v_tenant_id, ARRAY[v_line1_id], 10, 150, 'Too early', NULL, 0, 0, 0, false, NULL, gen_random_uuid()
    );
    RAISE EXCEPTION 'AR bill before local warehouse should have failed';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%local warehouse%' THEN RAISE; END IF;
  END;

  v_ship_id := (public.create_pp_shipment(v_tenant_id, 'AR Flight', NULL) ->> 'id')::bigint;
  PERFORM public.add_pp_shipment_lines(
    v_tenant_id, v_ship_id,
    jsonb_build_array(
      jsonb_build_object('order_line_id', v_line1_id, 'qty', 4),
      jsonb_build_object('order_line_id', v_line2_id, 'qty', 2)
    )
  );
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'cargo_warehouse', NULL, false, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line1_id, 4, NULL, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line2_id, 2, NULL, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'in_flight', NULL, false, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_id, NULL, 'local_warehouse', NULL, false, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line1_id, NULL, 4, 0);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_id, v_line2_id, NULL, 2, 0);

  -- =========================================================================
  -- 1. Create AR bill draft: profit = 10%, FX = 150 BDT/GBP
  --    Line 1: 20 * 1.10 * 150 = 3300 BDT/unit. Qty 3 -> 9900 BDT.
  -- =========================================================================
  v_ar_res := public.create_pp_ar_bill_from_lines(
    v_tenant_id,
    ARRAY[v_line1_id],
    10,
    150,
    'AR draft 1',
    jsonb_build_object(v_line1_id::text, 3),
    0, 0, 0, false, NULL,
    gen_random_uuid()
  );
  v_ar_bill_id := (v_ar_res ->> 'bill_id')::bigint;

  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ar_bill_id) <> 9900 THEN
    RAISE EXCEPTION 'expected AR draft total 9900, got %', (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ar_bill_id);
  END IF;

  -- Remaining AR billable qty on line 1 = 4 - 3 = 1
  IF public._pp_order_line_ar_billable_qty(v_tenant_id, v_line1_id) <> 1 THEN
    RAISE EXCEPTION 'expected ar_billable_qty = 1, got %', public._pp_order_line_ar_billable_qty(v_tenant_id, v_line1_id);
  END IF;

  -- =========================================================================
  -- 2. update_pp_ar_bill_draft (unambiguous after overload drop) & self-exclusion
  --    Update line 1 qty from 3 -> 4 and add line 2 qty 2 + shipping fee 2 GBP (no profit = 300 BDT)
  --    Total = (4 * 3300) + (2 * 1650) + 300 = 13200 + 3300 + 300 = 16800 BDT
  -- =========================================================================
  PERFORM public.update_pp_ar_bill_draft(
    v_tenant_id,
    v_ar_bill_id,
    ARRAY[v_line1_id, v_line2_id],
    10,
    150,
    'AR draft updated',
    current_date,
    jsonb_build_object(v_line1_id::text, 4, v_line2_id::text, 2),
    2, 0, 0, false, NULL
  );

  v_ar_total := (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ar_bill_id);
  IF v_ar_total <> 16800 THEN
    RAISE EXCEPTION 'expected updated AR draft total 16800, got %', v_ar_total;
  END IF;

  -- Issue & void AR bill -> restores ar_billable_qty back to 4
  PERFORM public.rpc_issue_bill(v_tenant_id, v_ar_bill_id);
  PERFORM public.void_pp_ar_bill(v_tenant_id, v_ar_bill_id, 'Test void');
  IF (SELECT b.status FROM money_kernel.bills b WHERE b.id = v_ar_bill_id) IS DISTINCT FROM 'voided' THEN
    RAISE EXCEPTION 'expected AR bill status voided';
  END IF;
  IF public._pp_order_line_ar_billable_qty(v_tenant_id, v_line1_id) <> 4 THEN
    RAISE EXCEPTION 'expected ar_billable_qty restored to 4 after void, got %', public._pp_order_line_ar_billable_qty(v_tenant_id, v_line1_id);
  END IF;

  -- =========================================================================
  -- 3. Re-create AR bill, issue, mark delivered & create AR Credit Note
  -- =========================================================================
  v_ar_res := public.create_pp_ar_bill_from_lines(
    v_tenant_id, ARRAY[v_line1_id], 10, 150, 'Final AR', jsonb_build_object(v_line1_id::text, 4),
    0, 0, 0, false, NULL, gen_random_uuid()
  );
  v_ar_bill_id := (v_ar_res ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant_id, v_ar_bill_id);

  PERFORM public.mark_pp_ar_bill_delivered(v_tenant_id, v_ar_bill_id);
  IF (SELECT l.delivered_qty FROM public.pp_order_lines l WHERE l.id = v_line1_id) <> 4
     OR (SELECT l.placement_status FROM public.pp_order_lines l WHERE l.id = v_line1_id) IS DISTINCT FROM 'delivered' THEN
    RAISE EXCEPTION 'expected line 1 delivered_qty=4 and placement_status=delivered';
  END IF;

  -- Issue AR Credit Note for 1 unit (3300 BDT) applied to parent AR bill
  v_cn_res := public.create_pp_ar_credit_note(
    v_tenant_id,
    v_ar_bill_id,
    NULL,
    jsonb_build_object(
      (SELECT bl.id::text FROM money_kernel.bill_lines bl WHERE bl.bill_id = v_ar_bill_id AND bl.source_entity = 'public.pp_shipment_line' LIMIT 1),
      1
    ),
    'Partial return CN',
    true,
    gen_random_uuid()
  );
  v_cn_bill_id := (v_cn_res ->> 'bill_id')::bigint;
  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_cn_bill_id) <> 3300 THEN
    RAISE EXCEPTION 'expected AR CN total 3300, got %', (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_cn_bill_id);
  END IF;

  -- =========================================================================
  -- 4. AR Cargo Bill (weight * rate * FX)
  --    2.5 kg * 8 GBP/kg * 150 BDT/GBP = 3000 BDT
  -- =========================================================================
  v_ar_cargo_res := public.create_pp_ar_cargo_bill(
    v_tenant_id, v_cust_group_id, 2.5, 8, 'GBP', 150, 'Air freight AR', current_date, NULL
  );
  v_ar_cargo_id := (v_ar_cargo_res ->> 'bill_id')::bigint;
  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ar_cargo_id) <> 3000 THEN
    RAISE EXCEPTION 'expected AR cargo bill total 3000, got %', (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = v_ar_cargo_id);
  END IF;

  -- =========================================================================
  -- 5. AR profit_pct defaults from pp_people_group.profit_rate when NULL
  -- =========================================================================
  PERFORM public.update_pp_people_group_profit_rate(v_tenant_id, v_cust_group_id, 8);
  v_ar_res := public.create_pp_ar_bill_from_lines(
    v_tenant_id, ARRAY[v_line2_id], NULL, 150, 'Default profit AR', jsonb_build_object(v_line2_id::text, 2),
    0, 0, 0, false, NULL, gen_random_uuid()
  );
  IF ((SELECT b.meta->>'profit_pct' FROM money_kernel.bills b WHERE b.id = (v_ar_res ->> 'bill_id')::bigint))::numeric <> 8 THEN
    RAISE EXCEPTION 'expected default profit_pct 8 from customer group';
  END IF;
  PERFORM public.delete_pp_ar_bill_draft(v_tenant_id, (v_ar_res ->> 'bill_id')::bigint);

  -- =========================================================================
  -- 6. AR bill requires positive books_exchange_rate for non-BDT lines, allows NULL for BDT
  -- =========================================================================
  BEGIN
    PERFORM public.create_pp_ar_bill_from_lines(
      v_tenant_id, ARRAY[v_line2_id], 10, NULL, 'Missing FX on GBP',
      jsonb_build_object(v_line2_id::text, 1), 0, 0, 0, false, NULL, gen_random_uuid()
    );
    RAISE EXCEPTION 'expected create_pp_ar_bill_from_lines with NULL FX on GBP line to fail';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%books_exchange_rate is required%' THEN RAISE; END IF;
  END;

  UPDATE public.pp_order_lines SET currency_code = 'BDT', unit_price = 100 WHERE id = v_line2_id;
  v_ar_res := public.create_pp_ar_bill_from_lines(
    v_tenant_id, ARRAY[v_line2_id], 0, NULL, 'BDT line with NULL FX',
    jsonb_build_object(v_line2_id::text, 1), 0, 0, 0, false, NULL, gen_random_uuid()
  );
  IF (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = (v_ar_res ->> 'bill_id')::bigint) <> 100 THEN
    RAISE EXCEPTION 'expected BDT line with NULL FX to bill 100, got %',
      (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = (v_ar_res ->> 'bill_id')::bigint);
  END IF;
  PERFORM public.delete_pp_ar_bill_draft(v_tenant_id, (v_ar_res ->> 'bill_id')::bigint);
END $$;

SELECT ok(true, 'AR billing, draft self-exclusion, delivery, voiding, CN & AR cargo bill invariants passed');

SELECT has_function('public', 'create_pp_ar_bill_from_lines', ARRAY['bigint', 'bigint[]', 'numeric', 'numeric', 'text', 'jsonb', 'numeric', 'numeric', 'numeric', 'boolean', 'jsonb', 'uuid']);
SELECT has_function('public', 'update_pp_ar_bill_draft', ARRAY['bigint', 'bigint', 'bigint[]', 'numeric', 'numeric', 'text', 'date', 'jsonb', 'numeric', 'numeric', 'numeric', 'boolean', 'jsonb', 'uuid']);
SELECT has_function('public', 'mark_pp_ar_bill_delivered', ARRAY['bigint', 'bigint']);
SELECT has_function('public', 'void_pp_ar_bill', ARRAY['bigint', 'bigint', 'text']);
SELECT has_function('public', 'create_pp_ar_credit_note', ARRAY['bigint', 'bigint', 'numeric', 'jsonb', 'text', 'boolean', 'uuid']);

SELECT finish();
ROLLBACK;
