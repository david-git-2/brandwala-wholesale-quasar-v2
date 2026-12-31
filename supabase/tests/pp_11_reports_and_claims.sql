BEGIN;
SELECT plan(33);

CREATE TEMP TABLE _pp11_ctx (
  tenant_id bigint,
  other_tenant_id bigint,
  cust_group_id bigint,
  supp_group_id bigint,
  cargo_group_id bigint,
  req_id bigint,
  line1_id bigint,
  line2_id bigint,
  ap_bill_id bigint,
  ship_cancel_id bigint,
  ship_active_id bigint,
  ship_active_line_id bigint,
  cargo_bill1_id bigint,
  cargo_bill2_id bigint,
  ar_bill_id bigint,
  ar_cargo_bill_id bigint,
  claim_id bigint
);

DO $$
DECLARE
  v_boot jsonb;
  v_boot2 jsonb;
  v_tenant_id bigint;
  v_other_tenant_id bigint;
  v_cust_group_id bigint;
  v_supp_group_id bigint;
  v_cargo_group_id bigint;
  v_req jsonb;
  v_req_id bigint;
  v_instr_res jsonb;
  v_line1_id bigint;
  v_line2_id bigint;
  v_batch1_id bigint;
  v_batch2_id bigint;
  v_ap_bill_id bigint;
  v_ship_cancel_id bigint;
  v_ship_active_id bigint;
  v_sl_id bigint;
  v_cargo_bill1_id bigint;
  v_cargo_bill2_id bigint;
  v_ar_bill_id bigint;
  v_ar_cargo_bill_id bigint;
  v_claim_id bigint;
  v_other_ship_id bigint;
BEGIN
  v_boot := public._test_pp_bootstrap();
  v_tenant_id := (v_boot ->> 'tenant_id')::bigint;
  v_cust_group_id := (v_boot ->> 'customer_group_id')::bigint;
  v_supp_group_id := (v_boot ->> 'supplier_group_id')::bigint;
  v_cargo_group_id := (v_boot ->> 'cargo_group_id')::bigint;

  -- Create a second isolated tenant for cross-tenant negative tests
  ALTER TABLE public.tenants DISABLE TRIGGER USER;
  INSERT INTO public.tenants (name, slug, is_active, parent_id)
  VALUES ('pgTAP Other Tenant', 'pgtap-pp11-other-' || substr(md5(random()::text), 1, 8), true, NULL)
  RETURNING id INTO v_other_tenant_id;
  ALTER TABLE public.tenants ENABLE TRIGGER USER;

  -- 1. Customer creates draft purchase request and updates bucket instructions
  PERFORM public._test_pp_auth_customer();
  v_req := public.create_pp_purchase_request_draft(v_tenant_id);
  v_req_id := (v_req ->> 'id')::bigint;

  v_instr_res := public.update_pp_purchase_request_instructions(
    v_tenant_id,
    v_req_id,
    jsonb_build_array(
      jsonb_build_object('store', 'zara.com', 'description', 'First zara note'),
      jsonb_build_object('store', 'general', 'description', 'Pack carefully'),
      jsonb_build_object('store', 'zara.com', 'description', 'Latest zara note'),
      jsonb_build_object('store', 'asos.com', 'description', 'No hangers'),
      jsonb_build_object('store', 'BAD STORE!!', 'description', 'Should drop'),
      jsonb_build_object('store', 'empty.com', 'description', '   ')
    )
  );

  IF jsonb_array_length(v_instr_res -> 'bucket_instructions') <> 3 THEN
    RAISE EXCEPTION 'expected 3 normalized bucket instructions, got %', v_instr_res -> 'bucket_instructions';
  END IF;
  IF (v_instr_res -> 'bucket_instructions' -> 0 ->> 'store') <> 'general'
     OR (v_instr_res -> 'bucket_instructions' -> 1 ->> 'store') <> 'asos.com'
     OR (v_instr_res -> 'bucket_instructions' -> 2 ->> 'description') <> 'Latest zara note' THEN
    RAISE EXCEPTION 'unexpected bucket_instructions normalization: %', v_instr_res -> 'bucket_instructions';
  END IF;

  -- Add 2 order lines on the same store host
  v_line1_id := (public.add_pp_order_line(
    v_tenant_id, v_req_id, 'https://zara.com/item-1', 4, 'Size M'
  ) ->> 'id')::bigint;
  v_line2_id := (public.add_pp_order_line(
    v_tenant_id, v_req_id, 'https://zara.com/item-2', 2, 'Size L'
  ) ->> 'id')::bigint;

  PERFORM public.post_pp_purchase_request(v_tenant_id, v_req_id);

  -- 2. Staff places line 1 first -> auto-creates draft AP bill for (zara.com, ORD-PP11)
  PERFORM public._test_pp_auth_staff();
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_line_id => v_line1_id,
    p_unit_price => 10,
    p_pp_supplier_group_id => v_supp_group_id,
    p_placement_status => 'added_to_cart',
    p_cart_qty => 4,
    p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'pp_supplier_group_id', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.update_pp_order_line_staff(
    p_tenant_id => v_tenant_id,
    p_line_id => v_line2_id,
    p_unit_price => 20,
    p_placement_status => 'added_to_cart',
    p_cart_qty => 2,
    p_currency_code => 'GBP',
    p_patch_fields => ARRAY['unit_price', 'placement_status', 'cart_qty', 'currency_code']
  );
  PERFORM public.upsert_pp_order_line_purchase_batch(
    p_tenant_id => v_tenant_id,
    p_order_line_id => v_line1_id,
    p_origin_order_number => 'ORD-PP11',
    p_placed_qty => 4,
    p_payment_ref => 'CARD-PP11',
    p_web_purchase_price => 10
  );
  SELECT b.id INTO v_batch1_id
  FROM public.pp_purchase_batches b
  WHERE b.order_line_id = v_line1_id
  ORDER BY b.id DESC
  LIMIT 1;

  SELECT b.id INTO v_ap_bill_id
  FROM money_kernel.bills b
  WHERE b.tenant_id = v_tenant_id
    AND b.kind = 'proxy_purchase_ap'
    AND b.status = 'draft'
  ORDER BY b.id DESC
  LIMIT 1;

  IF v_ap_bill_id IS NULL THEN
    RAISE EXCEPTION 'expected auto-created draft AP bill for ORD-PP11';
  END IF;

  -- Add a purchase batch for line 2 on the same order, then detach line 2 from the draft AP bill
  -- and clear pp_supplier_group_id so sync_pp_ap_bill_draft_from_order must pull it in & backfill supplier
  UPDATE public.pp_order_lines
  SET pp_supplier_group_id = v_supp_group_id,
      origin_order_number = 'ORD-PP11',
      web_purchase_price = 20,
      placed_qty = 2
  WHERE id = v_line2_id;

  INSERT INTO public.pp_purchase_batches (
    tenant_id, order_line_id, pp_supplier_group_id, origin_order_number, placed_qty, web_purchase_price, payment_ref
  )
  VALUES (v_tenant_id, v_line2_id, v_supp_group_id, 'ORD-PP11', 2, 20, 'CARD-PP11');

  -- Detach line 2 from the AP bill and reset AP bill to line 1 only with preserved fees (5, 2, 1)
  UPDATE public.pp_order_lines
  SET bill_id = NULL,
      pp_supplier_group_id = NULL
  WHERE id = v_line2_id;

  PERFORM public.update_pp_ap_bill_draft(
    v_tenant_id, v_ap_bill_id, ARRAY[v_line1_id], 'GBP', 'AP with fees', current_date,
    NULL, NULL, 5, 2, 1
  );

  -- Receive line 1 at origin warehouse so we can ship it
  PERFORM public.receive_pp_origin_parcel(
    v_tenant_id,
    public._test_pp_parcel_id_for_batch(v_tenant_id, v_batch1_id),
    jsonb_build_array(jsonb_build_object('purchase_batch_id', v_batch1_id, 'received_qty', 4, 'item_condition', 'good'))
  );

  -- 3. Create a draft shipment that we will cancel cleanly
  v_ship_cancel_id := (public.create_pp_shipment(v_tenant_id, 'Flight To Cancel', v_cargo_group_id) ->> 'id')::bigint;
  PERFORM public.add_pp_shipment_lines(
    v_tenant_id, v_ship_cancel_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 2))
  );

  -- 4. Create an active shipment, receive locally, create Cargo AP bill 1, Cargo AP bill 2, AR bill, AR cargo bill, and claim
  v_ship_active_id := (public.create_pp_shipment(v_tenant_id, 'Flight Active PP11', v_cargo_group_id) ->> 'id')::bigint;
  PERFORM public.add_pp_shipment_lines(
    v_tenant_id, v_ship_active_id, jsonb_build_array(jsonb_build_object('order_line_id', v_line1_id, 'qty', 2))
  );
  SELECT sl.id INTO v_sl_id
  FROM public.pp_shipment_line sl
  WHERE sl.shipment_id = v_ship_active_id AND sl.deleted_at IS NULL
  LIMIT 1;

  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_active_id, NULL, 'cargo_warehouse', NULL, false, 5);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_active_id, v_line1_id, 2, NULL, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_active_id, NULL, 'in_flight', NULL, false, NULL);
  PERFORM public.update_pp_shipment(v_tenant_id, v_ship_active_id, NULL, 'local_warehouse', NULL, false, NULL);
  PERFORM public.set_pp_shipment_line_receive(v_tenant_id, v_ship_active_id, v_line1_id, NULL, 1, 1);

  -- Cargo AP Bill 1 (5000 BDT)
  v_cargo_bill1_id := (public.create_pp_cargo_bill_from_shipment(
    v_tenant_id, v_ship_active_id, 5000, 'BDT', 'Cargo AP 1', DATE '2026-06-15', 'CARGO-PP11-1'
  ) ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant_id, v_cargo_bill1_id);

  -- Second shipment + Cargo AP Bill 2 (3000 BDT) to absorb remaining claim excess
  v_other_ship_id := (public.create_pp_shipment(v_tenant_id, 'Flight Active 2', v_cargo_group_id) ->> 'id')::bigint;
  v_cargo_bill2_id := (public.create_pp_cargo_bill_from_shipment(
    v_tenant_id, v_other_ship_id, 3000, 'BDT', 'Cargo AP 2', DATE '2026-06-20', 'CARGO-PP11-2'
  ) ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant_id, v_cargo_bill2_id);

  -- Open Cargo Claim of 6500 BDT (exceeds Cargo AP Bill 1's 5000 by 1500)
  v_claim_id := (public.create_pp_cargo_claim(
    v_tenant_id, v_sl_id, 'local_damaged', 1, 6500, 'BDT', 'Damaged unit claim'
  ) ->> 'id')::bigint;

  -- AR Bill for customer (1 unit of line1 + shipping/tax extras)
  v_ar_bill_id := (public.create_pp_ar_bill_from_lines(
    v_tenant_id, ARRAY[v_line1_id], 10, 150, 'Customer AR PP11',
    jsonb_build_object(v_line1_id::text, 1), 100, 50, 0, false, NULL, gen_random_uuid()
  ) ->> 'bill_id')::bigint;
  PERFORM public.rpc_issue_bill(v_tenant_id, v_ar_bill_id);

  -- Draft AR Cargo Bill (will be updated by update_pp_ar_cargo_bill_draft)
  v_ar_cargo_bill_id := (public.create_pp_ar_cargo_bill(
    v_tenant_id, v_cust_group_id, 2, 10, 'GBP', 150, 'Initial AR cargo', DATE '2026-06-18', NULL
  ) ->> 'bill_id')::bigint;

  INSERT INTO _pp11_ctx VALUES (
    v_tenant_id, v_other_tenant_id, v_cust_group_id, v_supp_group_id, v_cargo_group_id,
    v_req_id, v_line1_id, v_line2_id, v_ap_bill_id,
    v_ship_cancel_id, v_ship_active_id, v_sl_id,
    v_cargo_bill1_id, v_cargo_bill2_id, v_ar_bill_id, v_ar_cargo_bill_id, v_claim_id
  );
END $$;

-- =========================================================================
-- Section 1: update_pp_purchase_request_instructions guards
-- =========================================================================
SELECT public._test_pp_auth_customer();
SELECT throws_ok(
  format(
    'SELECT public.update_pp_purchase_request_instructions(%s, %s, ''[{"store":"general","description":"late"}]''::jsonb)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT req_id FROM _pp11_ctx)
  ),
  '22023',
  'Only draft requests can be edited',
  'update_pp_purchase_request_instructions rejects non-draft request'
);

SELECT public._test_pp_auth_staff();
SELECT throws_ok(
  format(
    'SELECT public.update_pp_purchase_request_instructions(%s, %s, ''[]''::jsonb)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT req_id FROM _pp11_ctx)
  ),
  '42501',
  'Proxy customer membership required',
  'update_pp_purchase_request_instructions rejects non-customer staff caller'
);

-- =========================================================================
-- Section 2: sync_pp_ap_bill_draft_from_order
-- =========================================================================
SELECT lives_ok(
  format(
    'SELECT public.sync_pp_ap_bill_draft_from_order(%s, %s)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT ap_bill_id FROM _pp11_ctx)
  ),
  'sync_pp_ap_bill_draft_from_order pulls unbilled order line into draft AP bill'
);

SELECT is(
  (SELECT l.bill_id FROM public.pp_order_lines l WHERE l.id = (SELECT line2_id FROM _pp11_ctx)),
  (SELECT ap_bill_id FROM _pp11_ctx),
  'sync_pp_ap_bill_draft_from_order links unbilled line2 to draft AP bill'
);

SELECT is(
  (SELECT l.pp_supplier_group_id FROM public.pp_order_lines l WHERE l.id = (SELECT line2_id FROM _pp11_ctx)),
  (SELECT supp_group_id FROM _pp11_ctx),
  'sync_pp_ap_bill_draft_from_order backfills pp_supplier_group_id on line2'
);

-- Items: (4*10 + 2*20) = 80 + preserved fees (5 + 2 + 1) = 88
SELECT is(
  (SELECT b.total_amount FROM money_kernel.bills b WHERE b.id = (SELECT ap_bill_id FROM _pp11_ctx)),
  88::numeric,
  'sync_pp_ap_bill_draft_from_order recalculates total while preserving shipping/tax/other fees'
);

SELECT throws_ok(
  format(
    'SELECT public.sync_pp_ap_bill_draft_from_order(%s, %s)',
    (SELECT tenant_id FROM _pp11_ctx),
    999999999
  ),
  'P0002',
  NULL,
  'sync_pp_ap_bill_draft_from_order rejects missing AP bill'
);

-- Issue the AP bill and verify sync rejects non-draft
SELECT public.rpc_issue_bill((SELECT tenant_id FROM _pp11_ctx), (SELECT ap_bill_id FROM _pp11_ctx));
SELECT throws_ok(
  format(
    'SELECT public.sync_pp_ap_bill_draft_from_order(%s, %s)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT ap_bill_id FROM _pp11_ctx)
  ),
  'P0001',
  NULL,
  'sync_pp_ap_bill_draft_from_order rejects issued AP bill'
);

-- =========================================================================
-- Section 3: cancel_pp_shipment
-- =========================================================================
SELECT is(
  (public.cancel_pp_shipment((SELECT tenant_id FROM _pp11_ctx), (SELECT ship_cancel_id FROM _pp11_ctx)) ->> 'status'),
  'cancelled',
  'cancel_pp_shipment cancels a draft shipment cleanly'
);

SELECT throws_ok(
  format(
    'SELECT public.cancel_pp_shipment(%s, %s)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT ship_active_id FROM _pp11_ctx)
  ),
  '22023',
  NULL,
  'cancel_pp_shipment rejects shipment not in draft/cargo_warehouse status'
);

SELECT throws_ok(
  format(
    'SELECT public.cancel_pp_shipment(%s, %s)',
    (SELECT other_tenant_id FROM _pp11_ctx),
    (SELECT ship_cancel_id FROM _pp11_ctx)
  ),
  '42501',
  NULL,
  'cancel_pp_shipment rejects cross-tenant caller'
);

-- =========================================================================
-- Section 4: update_pp_ar_cargo_bill_draft
-- =========================================================================
-- 3.5 kg * 12 USD/kg * 120 BDT/USD = 5040 BDT
SELECT is(
  (public.update_pp_ar_cargo_bill_draft(
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT ar_cargo_bill_id FROM _pp11_ctx),
    3.5, 12, 'USD', 120, 'Updated AR cargo', DATE '2026-06-22'
  ) ->> 'total_amount')::numeric,
  5040::numeric,
  'update_pp_ar_cargo_bill_draft recomputes BDT total (weight * rate * fx)'
);

SELECT throws_ok(
  format(
    'SELECT public.update_pp_ar_cargo_bill_draft(%s, %s, 0, 12, ''USD'', 120)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT ar_cargo_bill_id FROM _pp11_ctx)
  ),
  'P0001',
  'invalid_arguments: weight_kg must be positive',
  'update_pp_ar_cargo_bill_draft rejects non-positive weight'
);

SELECT throws_ok(
  format(
    'SELECT public.update_pp_ar_cargo_bill_draft(%s, %s, 2, 12, ''USD'', 0)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT ar_cargo_bill_id FROM _pp11_ctx)
  ),
  'P0001',
  'invalid_arguments: books_exchange_rate must be positive',
  'update_pp_ar_cargo_bill_draft rejects non-positive FX rate for foreign currency'
);

-- Issue the AR cargo bill and verify draft update is rejected
SELECT public.rpc_issue_bill((SELECT tenant_id FROM _pp11_ctx), (SELECT ar_cargo_bill_id FROM _pp11_ctx));
SELECT throws_ok(
  format(
    'SELECT public.update_pp_ar_cargo_bill_draft(%s, %s, 4, 10, ''BDT'', 1)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT ar_cargo_bill_id FROM _pp11_ctx)
  ),
  'P0001',
  NULL,
  'update_pp_ar_cargo_bill_draft rejects issued AR cargo bill'
);

-- =========================================================================
-- Section 5: get_pp_cargo_company_debit_balance & apply_pp_cargo_claim_deduction
-- =========================================================================
SELECT is(
  public.get_pp_cargo_company_debit_balance(
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT cargo_group_id FROM _pp11_ctx)
  ),
  6500::numeric,
  'get_pp_cargo_company_debit_balance returns full open claim excess before deduction'
);

-- Apply 6500 claim against 5000 Cargo AP Bill 1 -> deducts 5000, leaves 1500 excess
SELECT is(
  (public.apply_pp_cargo_claim_deduction(
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT claim_id FROM _pp11_ctx),
    (SELECT cargo_bill1_id FROM _pp11_ctx)
  ) ->> 'deducted_amount')::numeric,
  5000::numeric,
  'apply_pp_cargo_claim_deduction deducts up to open payable of Cargo AP Bill 1'
);

SELECT is(
  (SELECT b.due_amount FROM money_kernel.bills b WHERE b.id = (SELECT cargo_bill1_id FROM _pp11_ctx)),
  0::numeric,
  'apply_pp_cargo_claim_deduction reduces Cargo AP Bill 1 due_amount to 0'
);

SELECT is(
  public.get_pp_cargo_company_debit_balance(
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT cargo_group_id FROM _pp11_ctx)
  ),
  1500::numeric,
  'get_pp_cargo_company_debit_balance reflects remaining 1500 excess after partial application'
);

-- Apply remaining 1500 against 3000 Cargo AP Bill 2 -> claim becomes applied, excess 0, bill2 due 1500
SELECT is(
  (public.apply_pp_cargo_claim_deduction(
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT claim_id FROM _pp11_ctx),
    (SELECT cargo_bill2_id FROM _pp11_ctx)
  ) ->> 'remaining_excess_debit')::numeric,
  0::numeric,
  'apply_pp_cargo_claim_deduction exhausts remaining claim excess on Cargo AP Bill 2'
);

SELECT is(
  (SELECT b.due_amount FROM money_kernel.bills b WHERE b.id = (SELECT cargo_bill2_id FROM _pp11_ctx)),
  1500::numeric,
  'Cargo AP Bill 2 due_amount reduced from 3000 to 1500'
);

SELECT is(
  public.get_pp_cargo_company_debit_balance(
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT cargo_group_id FROM _pp11_ctx)
  ),
  0::numeric,
  'get_pp_cargo_company_debit_balance returns 0 once claim is fully applied'
);

SELECT throws_ok(
  format(
    'SELECT public.apply_pp_cargo_claim_deduction(%s, %s, %s)',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT claim_id FROM _pp11_ctx),
    (SELECT cargo_bill2_id FROM _pp11_ctx)
  ),
  '22023',
  NULL,
  'apply_pp_cargo_claim_deduction rejects already-applied claim'
);

-- =========================================================================
-- Section 6: Cargo & Customer Report RPCs (list & detail)
-- =========================================================================
SELECT is(
  jsonb_array_length(
    public.get_pp_cargo_report_list((SELECT tenant_id FROM _pp11_ctx), 'month', '2026-06', NULL) -> 'rows'
  ),
  1,
  'get_pp_cargo_report_list returns 1 cargo partner row for tenant'
);

SELECT is(
  (public.get_pp_cargo_report_list((SELECT tenant_id FROM _pp11_ctx), 'year', NULL, 2026) -> 'rows' -> 0 ->> 'total_due')::numeric,
  1500::numeric,
  'get_pp_cargo_report_list reflects post-claim remaining cargo AP due (1500)'
);

SELECT is(
  jsonb_array_length(
    public.get_pp_cargo_report_detail(
      (SELECT tenant_id FROM _pp11_ctx),
      (SELECT cargo_group_id FROM _pp11_ctx),
      'BDT'
    ) -> 'bills'
  ),
  2,
  'get_pp_cargo_report_detail returns both BDT cargo AP bills for cargo partner'
);

SELECT throws_ok(
  format(
    'SELECT public.get_pp_cargo_report_list(%s)',
    (SELECT other_tenant_id FROM _pp11_ctx)
  ),
  '42501',
  NULL,
  'get_pp_cargo_report_list rejects unauthorized tenant'
);

SELECT is(
  jsonb_array_length(
    public.get_pp_customer_report_list((SELECT tenant_id FROM _pp11_ctx), 'month', '2026-06', NULL) -> 'rows'
  ),
  1,
  'get_pp_customer_report_list returns 1 customer row for tenant'
);

SELECT is(
  jsonb_array_length(
    public.get_pp_customer_report_detail(
      (SELECT tenant_id FROM _pp11_ctx),
      (SELECT cust_group_id FROM _pp11_ctx),
      'BDT'
    ) -> 'bills'
  ),
  2,
  'get_pp_customer_report_detail returns both BDT customer AR bills (items + cargo)'
);

SELECT throws_ok(
  format(
    'SELECT public.get_pp_customer_report_detail(%s, %s, NULL)',
    (SELECT other_tenant_id FROM _pp11_ctx),
    (SELECT cust_group_id FROM _pp11_ctx)
  ),
  '42501',
  NULL,
  'get_pp_customer_report_detail rejects unauthorized tenant'
);

-- =========================================================================
-- Section 7: Snapshot tables (refresh, staleness trigger, and RLS isolation)
-- =========================================================================
SELECT public.refresh_pp_billing_snapshots((SELECT tenant_id FROM _pp11_ctx));
SELECT public.get_pp_shipment_pnl_report(
  (SELECT tenant_id FROM _pp11_ctx),
  (SELECT ship_active_id FROM _pp11_ctx),
  true
);

SELECT ok(
  (SELECT count(*) FROM public.pp_report_ap_bill_snapshot WHERE tenant_id = (SELECT tenant_id FROM _pp11_ctx)) = 1
  AND (SELECT count(*) FROM public.pp_report_customer_snapshot WHERE tenant_id = (SELECT tenant_id FROM _pp11_ctx)) = 1
  AND (SELECT count(*) FROM public.pp_report_shipment_snapshot WHERE tenant_id = (SELECT tenant_id FROM _pp11_ctx) AND shipment_id = (SELECT ship_active_id FROM _pp11_ctx) AND is_stale = false) = 1,
  'refresh_pp_billing_snapshots and get_pp_shipment_pnl_report populate all 3 snapshot tables with is_stale = false'
);

-- Mutating pp_shipment triggers staleness on pp_report_shipment_snapshot
UPDATE public.pp_shipment
SET name = 'Flight Active PP11 Updated'
WHERE id = (SELECT ship_active_id FROM _pp11_ctx);

SELECT is(
  (SELECT is_stale FROM public.pp_report_shipment_snapshot WHERE tenant_id = (SELECT tenant_id FROM _pp11_ctx) AND shipment_id = (SELECT ship_active_id FROM _pp11_ctx)),
  true,
  'Mutating pp_shipment marks pp_report_shipment_snapshot.is_stale = true'
);

-- RLS: authenticated staff can SELECT own snapshot rows, but direct INSERT is blocked
GRANT SELECT ON _pp11_ctx TO authenticated;
SET LOCAL ROLE authenticated;
SELECT throws_ok(
  format(
    'INSERT INTO public.pp_report_customer_snapshot (tenant_id, pp_customer_group_id, customer_name) VALUES (%s, %s, ''Tamper'')',
    (SELECT tenant_id FROM _pp11_ctx),
    (SELECT cust_group_id FROM _pp11_ctx)
  ),
  '42501',
  NULL,
  'RLS blocks direct INSERT into pp_report_customer_snapshot by authenticated role'
);
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
