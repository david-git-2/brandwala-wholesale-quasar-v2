-- Phase 2: Shipments, cargo receiving, BD local warehouse, losses & cargo claims.

BEGIN;

SELECT plan(6);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant_id bigint;
  v_supp_group_id bigint;
  v_cargo_group_id bigint;

  v_req jsonb;
  v_req_id bigint;
  v_line1 jsonb;
  v_line1_id bigint;
  v_batch1_id bigint;

  v_ship1 jsonb;
  v_ship1_id bigint;
  v_ship2 jsonb;
  v_ship2_id bigint;
  v_sl1_id bigint;

  v_claim jsonb;
  v_claim_id bigint;
  v_loss jsonb;
  v_settled jsonb;
BEGIN
  v_ctx := public._test_pp_bootstrap();
  v_tenant_id := (v_ctx ->> 'tenant_id')::bigint;
  v_supp_group_id := (v_ctx ->> 'supplier_group_id')::bigint;
  v_cargo_group_id := (v_ctx ->> 'cargo_group_id')::bigint;

  -- Arrange: customer request with 1 line (needed_qty = 6), posted & batch placed
  PERFORM public._test_pp_auth_customer();
  v_req := public.create_pp_purchase_request_draft(v_tenant_id);
  v_req_id := (v_req ->> 'id')::bigint;
  v_line1 := public.add_pp_order_line(v_tenant_id, v_req_id, 'https://shop.example.com/ship-item', 6, 'Ship item');
  v_line1_id := (v_line1 ->> 'id')::bigint;
  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);

  PERFORM public._test_pp_auth_staff();
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_line_id => v_line1_id,
    p_unit_price => 20,
    p_pp_supplier_group_id => v_supp_group_id,
    p_placement_status => 'added_to_cart',
    p_cart_qty => 6,
    p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );

  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id,
    p_order_line_id => v_line1_id,
    p_origin_order_number => 'ORD-SHIP-1',
    p_placed_qty => 6,
    p_payment_ref => 'PAY-SHIP-1',
    p_web_purchase_price => 20
  );

  SELECT b.id INTO v_batch1_id
  FROM public.pp_purchase_batches b
  WHERE b.tenant_id = v_tenant_id AND b.order_line_id = v_line1_id AND b.deleted_at IS NULL
  LIMIT 1;

  -- Simulate 1 UK refund on batch -> allocatable cap drops from 6 to 5
  UPDATE public.pp_purchase_batches
  SET uk_refund_qty = 1
  WHERE id = v_batch1_id;

  IF public._pp_order_line_allocatable_qty(v_tenant_id, v_line1_id) <> 5 THEN
    RAISE EXCEPTION 'expected allocatable qty = 5, got %', public._pp_order_line_allocatable_qty(v_tenant_id, v_line1_id);
  END IF;

  -- =========================================================================
  -- 1. Shipment creation, allocation caps & draft-only guards
  -- =========================================================================
  -- Shipment 1 without cargo group (to test cargo claim guard later, then assign cargo group)
  v_ship1 := public.create_pp_shipment(v_tenant_id, 'Flight A', NULL);
  v_ship1_id := (v_ship1 ->> 'id')::bigint;

  v_ship2 := public.create_pp_shipment(v_tenant_id, 'Flight B (to delete)', v_cargo_group_id);
  v_ship2_id := (v_ship2 ->> 'id')::bigint;

  -- Allocating before UK parcel receiving must fail (only 0 UK warehouse qty available)
  BEGIN
    PERFORM public.add_pp_shipment_lines(
      v_tenant_id,
      v_ship1_id,
      jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 4))
    );
    RAISE EXCEPTION 'allocating before UK receive should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Receive 5 good on the batch's auto-created default origin parcel at UK warehouse
  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    (SELECT p.id FROM public.pp_origin_parcels p WHERE p.tenant_id = v_tenant_id AND p.purchase_batch_id = v_batch1_id LIMIT 1),
    jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 5, 'item_condition', 'good'))
  );

  -- Allocate 4 on Shipment 1
  PERFORM public.add_pp_shipment_lines(
    v_tenant_id,
    v_ship1_id,
    jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 4))
  );

  -- Trying to allocate 2 on Shipment 2 (4 + 2 = 6 > cap 5) must fail
  BEGIN
    PERFORM public.set_pp_shipment_line_qty(v_tenant_id, v_ship2_id, v_line1_id, 2);
    RAISE EXCEPTION 'exceeding allocatable qty across shipments should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Allocating 1 on Shipment 2 (4 + 1 = 5 <= 5) succeeds, then removing frees it
  PERFORM public.set_pp_shipment_line_qty(v_tenant_id, v_ship2_id, v_line1_id, 1);
  PERFORM public.remove_pp_shipment_line(v_tenant_id, v_ship2_id, v_line1_id);
  PERFORM public.delete_pp_shipment(v_tenant_id, v_ship2_id);

  -- Bump Shipment 1 to 5 (full remaining cap)
  PERFORM public.set_pp_shipment_line_qty(v_tenant_id, v_ship1_id, v_line1_id, 5);

  SELECT sl.id INTO v_sl1_id
  FROM public.pp_shipment_line sl
  WHERE sl.tenant_id = v_tenant_id AND sl.shipment_id = v_ship1_id AND sl.order_line_id = v_line1_id AND sl.deleted_at IS NULL;

  -- =========================================================================
  -- 2. Receiving pipeline & status-gated edits
  -- =========================================================================
  -- Editing cargo_received_qty while shipment is still draft must fail
  BEGIN
    PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship1_id, v_line1_id, 5, NULL, NULL);
    RAISE EXCEPTION 'cargo_received_qty edit in draft should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Advance Shipment 1 -> cargo_warehouse
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship1_id, NULL, 'cargo_warehouse', NULL, false, NULL);

  -- Once no longer draft, manifest qty edits & line removal are blocked
  BEGIN
    PERFORM public.set_pp_shipment_line_qty(v_tenant_id, v_ship1_id, v_line1_id, 3);
    RAISE EXCEPTION 'manifest qty edit in cargo_warehouse should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  BEGIN
    PERFORM public.remove_pp_shipment_line(v_tenant_id, v_ship1_id, v_line1_id);
    RAISE EXCEPTION 'remove_pp_shipment_line in cargo_warehouse should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Editing local_received_qty in cargo_warehouse must fail
  BEGIN
    PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship1_id, v_line1_id, NULL, 3, NULL);
    RAISE EXCEPTION 'local_received_qty edit in cargo_warehouse should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Receive 5 at cargo warehouse
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship1_id, v_line1_id, 5, NULL, NULL);

  -- Advance -> in_flight -> local_warehouse
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship1_id, NULL, 'in_flight', NULL, false, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship1_id, NULL, 'local_warehouse', NULL, false, NULL);

  -- local_received + local_damaged > cargo_received (4 + 2 = 6 > 5) must fail
  BEGIN
    PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship1_id, v_line1_id, NULL, 4, 2);
    RAISE EXCEPTION 'local + damaged > cargo_received should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Receive 4 good + 1 damaged at local warehouse
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship1_id, v_line1_id, NULL, 4, 1);

  -- Local warehouse qty = 5 - 0(lost) - 1(damaged) = 4
  IF public._pp_order_line_local_warehouse_qty(v_tenant_id, v_line1_id) <> 4 THEN
    RAISE EXCEPTION 'expected local_warehouse_qty = 4, got %', public._pp_order_line_local_warehouse_qty(v_tenant_id, v_line1_id);
  END IF;

  -- Placement recompute: 1(uk_refund) + 4(local) + 1(damaged) = 6 >= needed_qty(6) -> local_warehouse
  IF (SELECT l.placement_status FROM public.pp_order_lines l WHERE l.id = v_line1_id) IS DISTINCT FROM 'local_warehouse' THEN
    RAISE EXCEPTION 'expected order line placement_status = local_warehouse, got %',
      (SELECT l.placement_status FROM public.pp_order_lines l WHERE l.id = v_line1_id);
  END IF;

  -- =========================================================================
  -- 3. BD warehouse loss & cargo claims
  -- =========================================================================
  -- Record 1 BD warehouse loss (unpacked = 4 -> succeeds; local_warehouse_qty drops from 4 to 3)
  v_loss := public.record_pp_bd_warehouse_loss(v_tenant_id, v_sl1_id, 1);
  IF (v_loss ->> 'local_lost_qty')::numeric <> 1 OR (v_loss ->> 'liability_party') IS DISTINCT FROM 'brandwala' THEN
    RAISE EXCEPTION 'unexpected BD loss payload: %', v_loss;
  END IF;

  IF public._pp_order_line_local_warehouse_qty(v_tenant_id, v_line1_id) <> 3 THEN
    RAISE EXCEPTION 'expected local_warehouse_qty = 3 after BD loss, got %', public._pp_order_line_local_warehouse_qty(v_tenant_id, v_line1_id);
  END IF;

  -- Exceeding unpacked stock (1 + 4 > 4) must fail
  BEGIN
    PERFORM public.record_pp_bd_warehouse_loss(v_tenant_id, v_sl1_id, 4);
    RAISE EXCEPTION 'BD warehouse loss exceeding unpacked stock should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Cargo claim fails when shipment has no cargo company assigned
  BEGIN
    PERFORM public.create_pp_cargo_claim(v_tenant_id, v_sl1_id, 'local_damaged', 1, 500, 'BDT', 'Damaged in transit');
    RAISE EXCEPTION 'cargo claim without cargo company should have failed';
  EXCEPTION
    WHEN SQLSTATE '22023' THEN NULL;
  END;

  -- Assign cargo company, then create & settle cargo claim
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship1_id, NULL, NULL, v_cargo_group_id, false, 12.5);

  v_claim := public.create_pp_cargo_claim(v_tenant_id, v_sl1_id, 'local_damaged', 1, 500, 'BDT', 'Damaged in transit');
  v_claim_id := (v_claim ->> 'id')::bigint;

  IF (v_claim ->> 'status') IS DISTINCT FROM 'open' OR (v_claim ->> 'excess_debit_amount')::numeric <> 500 THEN
    RAISE EXCEPTION 'unexpected cargo claim payload: %', v_claim;
  END IF;

  v_settled := public.settle_pp_cargo_claim_debit(v_tenant_id, v_claim_id);
  IF (v_settled ->> 'status') IS DISTINCT FROM 'settled' OR (v_settled ->> 'excess_debit_amount')::numeric <> 0 THEN
    RAISE EXCEPTION 'expected settled cargo claim with 0 excess_debit_amount, got %', v_settled;
  END IF;

  -- Settling an already-settled claim must fail (P0002)
  BEGIN
    PERFORM public.settle_pp_cargo_claim_debit(v_tenant_id, v_claim_id);
    RAISE EXCEPTION 're-settling claim should have failed';
  EXCEPTION
    WHEN SQLSTATE 'P0002' THEN NULL;
  END;
END $$;

SELECT ok(true, 'Shipments, receiving, BD warehouse losses, and cargo claims invariants passed');

SELECT has_function('public', '_pp_order_line_allocatable_qty', ARRAY['bigint', 'bigint']);
SELECT has_function('public', 'set_pp_shipment_line_qty', ARRAY['bigint', 'bigint', 'bigint', 'numeric']);
SELECT has_function('public', 'set_pp_shipment_line_receive', ARRAY['bigint', 'bigint', 'bigint', 'numeric', 'numeric', 'numeric', 'numeric', 'numeric', 'text', 'numeric', 'numeric']);
SELECT has_function('public', 'record_pp_bd_warehouse_loss', ARRAY['bigint', 'bigint', 'numeric']);
SELECT has_function('public', 'create_pp_cargo_claim', ARRAY['bigint', 'bigint', 'text', 'numeric', 'numeric', 'text', 'text']);

SELECT finish();
ROLLBACK;
