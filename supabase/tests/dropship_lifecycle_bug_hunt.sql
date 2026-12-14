-- Bug-hunt pgTAP test suite: Dropship Lifecycle
-- Covers: Courier pickup handoff, partial/full return finalization,
-- COD settlement reconciliation, and dropshipper commission/payout calculations.
BEGIN;

SELECT plan(26);

-- Isolated helper to switch auth context cleanly
CREATE OR REPLACE FUNCTION pg_temp.set_auth(p_email text, p_sub uuid DEFAULT gen_random_uuid())
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_sub::text,
      'email', p_email,
      'role', 'authenticated'
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_sub::text, true);
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.set_anon()
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config('role', 'anon', true);
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.email', '', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.safe_remit(
  p_order_id bigint,
  p_net_amount numeric,
  p_remittance_ref text,
  p_bank_trx_id text,
  p_payment_date date,
  p_method text,
  p_note text,
  p_courier_charge numeric,
  p_cashbook_point_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
BEGIN
  RETURN public.record_dropship_courier_remittance(
    p_order_id => p_order_id,
    p_net_amount => p_net_amount,
    p_remittance_ref => p_remittance_ref,
    p_bank_trx_id => p_bank_trx_id,
    p_payment_date => p_payment_date,
    p_method => p_method,
    p_note => p_note,
    p_courier_charge => p_courier_charge,
    p_cashbook_point_id => p_cashbook_point_id,
    p_delivery_charge => NULL::numeric,
    p_cod_charge => NULL::numeric
  );
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('success', false, 'error', SQLERRM);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.safe_commission_payout(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_amount numeric,
  p_note text,
  p_ref text,
  p_method text,
  p_cashbook_point_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
DECLARE
  v_pay public.pays;
BEGIN
  v_pay := public._kernel_post_commission_payout(
    p_tenant_id, p_profile_id, current_date, p_amount,
    p_note, p_ref, p_method, p_cashbook_point_id
  );
  RETURN jsonb_build_object('success', true, 'pay_id', v_pay.id, 'source', v_pay.source);
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('success', false, 'error', SQLERRM);
END;
$$;

CREATE OR REPLACE FUNCTION pg_temp.safe_finalize_return(
  p_order_id bigint,
  p_items jsonb,
  p_actual_return_charge numeric,
  p_deduct_from_middle_man boolean,
  p_override_reason text,
  p_return_ref text
) RETURNS jsonb
LANGUAGE plpgsql
AS $$
BEGIN
  RETURN public.finalize_dropship_return(
    p_order_id, p_items, p_actual_return_charge,
    p_deduct_from_middle_man, p_override_reason, p_return_ref
  );
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('success', false, 'error', SQLERRM);
END;
$$;

CREATE TEMP TABLE pg_temp.ctx (
  tenant_id bigint,
  other_tenant_id bigint,
  shop_id bigint,
  merchant_profile_id bigint,
  courier_id uuid,
  cashbook_point_id bigint,
  product_id bigint,
  stock_id bigint,
  order1_id bigint,
  order2_id bigint,
  order3_id bigint,
  order4_id bigint,
  order1_item_id bigint,
  order2_item_id bigint
);

GRANT SELECT ON pg_temp.ctx TO PUBLIC;

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_other_tenant bigint;
  v_bdt bigint;
  v_shop_id bigint;
  v_merchant bigint;
  v_courier_id uuid;
  v_point bigint;
  v_product_id bigint;
  v_shipment_id bigint;
  v_shipment_item_id bigint;
  v_stock_id bigint;
  v_held_stock_id bigint;
  v_order1 bigint;
  v_order2 bigint;
  v_order3 bigint;
  v_order4 bigint;
  v_item1 bigint;
  v_item2 bigint;
  v_loc_id bigint;
  v_grade_id bigint;
BEGIN
  -- Bootstrap primary tenant + golden A order (ready_for_pickup -> shipped)
  v_ctx := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_dropship_golden_a(v_ctx);
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_merchant := (v_ctx ->> 'dropship_merchant_profile_id')::bigint;
  v_point := (v_ctx ->> 'cashbook_point_id')::bigint;
  v_order1 := (v_ctx ->> 'dropship_order_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  PERFORM public._test_fund_cashbook_pot(v_tenant, v_point, 10000.00, 'BDT');

  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  SELECT id INTO v_shop_id FROM public.shops WHERE tenant_id = v_tenant AND shop_type = 'dropship' LIMIT 1;
  SELECT courier_service_id INTO v_courier_id FROM public.shop_orders WHERE id = v_order1;
  SELECT id INTO v_item1 FROM public.shop_order_items WHERE order_id = v_order1 LIMIT 1;

  -- Create a second tenant + outsider user for cross-tenant security tests
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('Outsider Tenant', 'outsider-' || substr(md5(random()::text), 1, 8), true)
  RETURNING id INTO v_other_tenant;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_other_tenant, 'outsider@evil.test', 'staff', true);

  -- Create a ready_for_pickup order (order2) with 2 units + stock pick for handoff & partial return tests
  SELECT id INTO v_product_id FROM public.products WHERE tenant_id = v_tenant LIMIT 1;
  v_loc_id := public.default_returns_stock_location_id(v_tenant);
  v_grade_id := public.default_stock_grade_tag_id();

  INSERT INTO public.global_shipments (tenant_id, name, status, stock_ready)
  VALUES (v_tenant, 'pgTAP Ship', 'received', true)
  RETURNING id INTO v_shipment_id;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, ordered_quantity)
  VALUES (v_shipment_id, v_product_id, 'Test Item 2', 20)
  RETURNING id INTO v_shipment_item_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, availability, location_id, grade_tag_id)
  VALUES (v_tenant, v_shipment_item_id, 20, 'sellable', v_loc_id, v_grade_id)
  RETURNING id INTO v_stock_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, availability, location_id, grade_tag_id)
  VALUES (v_tenant, v_shipment_item_id, 2, 'held', v_loc_id, v_grade_id)
  RETURNING id INTO v_held_stock_id;

  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    sender_name, pickup_phone, pickup_address,
    recipient_name, recipient_phone, shipping_address, delivery_zone,
    courier_service_id, courier_name
  )
  VALUES (
    v_tenant, v_shop_id, 'PGT-DS-2-' || substr(md5(random()::text), 1, 6), 'DS Order 2',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum,
    'ready_for_pickup'::public.shop_order_status, v_merchant, 'pgtap+money@kernel.test', 'recipient'::public.collection_source_type,
    2200.00, 80.00, 0.00,
    'Sender Co', '01700000001', 'Dhaka Hub',
    'Receiver Two', '01800000002', 'Mirpur Dhaka', 'inside_dhaka',
    v_courier_id, 'pgTAP Courier'
  )
  RETURNING id INTO v_order2;

  INSERT INTO public.shop_order_items (
    order_id, product_id, global_stock_id, name, quantity, confirmed_quantity,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id, cost_price_amount, cost_price_currency_id
  )
  VALUES (
    v_order2, v_product_id, v_stock_id, 'Test Item 2', 2, 2,
    1100.00, v_bdt, 750.00, v_bdt, 500.00, v_bdt
  )
  RETURNING id INTO v_item2;

  INSERT INTO public.shop_order_item_stock_picks (
    tenant_id, order_id, order_item_id, global_stock_id, shipment_item_id, shipment_id, quantity, held_stock_id
  )
  VALUES (
    v_tenant, v_order2, v_item2, v_stock_id, v_shipment_item_id, v_shipment_id, 2, v_held_stock_id
  );

  -- Create a third order (order3) in 'processing' for consignment & status tests
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    sender_name, pickup_phone, pickup_address,
    recipient_name, recipient_phone, shipping_address, delivery_zone,
    courier_service_id, courier_name
  )
  VALUES (
    v_tenant, v_shop_id, 'PGT-DS-3-' || substr(md5(random()::text), 1, 6), 'DS Order 3',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum,
    'processing'::public.shop_order_status, v_merchant, 'pgtap+money@kernel.test', 'recipient'::public.collection_source_type,
    1000.00, 80.00, 0.00,
    'Sender Co', '01700000001', 'Dhaka Hub',
    'Receiver Three', '01800000003', 'Banani Dhaka', 'inside_dhaka',
    v_courier_id, 'pgTAP Courier'
  )
  RETURNING id INTO v_order3;

  -- Create a fourth order (order4) in 'delivered' with global_invoice_id for remittance validation tests
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    sender_name, pickup_phone, pickup_address,
    recipient_name, recipient_phone, shipping_address, delivery_zone,
    courier_service_id, courier_name, global_invoice_id
  )
  VALUES (
    v_tenant, v_shop_id, 'PGT-DS-4-' || substr(md5(random()::text), 1, 6), 'DS Order 4',
    'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum,
    'delivered'::public.shop_order_status, v_merchant, 'pgtap+money@kernel.test', 'recipient'::public.collection_source_type,
    2200.00, 80.00, 0.00,
    'Sender Co', '01700000001', 'Dhaka Hub',
    'Receiver Four', '01800000004', 'Gulshan Dhaka', 'inside_dhaka',
    v_courier_id, 'pgTAP Courier', (SELECT global_invoice_id FROM public.shop_orders WHERE id = v_order1)
  )
  RETURNING id INTO v_order4;

  INSERT INTO pg_temp.ctx VALUES (
    v_tenant, v_other_tenant, v_shop_id, v_merchant, v_courier_id,
    v_point, v_product_id, v_stock_id, v_order1, v_order2, v_order3, v_order4, v_item1, v_item2
  );
END $$;

-- ============================================================
-- SECTION 1: Happy-path Lifecycle
-- ============================================================

-- 1. Courier pickup handoff: ship_dropship_order_and_issue_merchant_bill on order2
SELECT ok(
  (
    SELECT (res->>'success')::boolean
       AND (res->>'new_status') = 'shipped'
       AND (res->'courier_ap'->>'bill_id') IS NOT NULL
    FROM (
      SELECT public.ship_dropship_order_and_issue_merchant_bill(c.tenant_id, c.order2_id) AS res
      FROM pg_temp.ctx c
    ) t
  ),
  '1. Happy path: ship_dropship_order_and_issue_merchant_bill transitions ready_for_pickup -> shipped and creates merchant AR & courier AP'
);

-- 2. Delivery: mark_dropship_order_delivered on order2
SELECT is(
  (
    SELECT d_res->>'error'
    FROM pg_temp.ctx c,
    LATERAL (
      SELECT public.mark_dropship_order_delivered(c.tenant_id, c.order2_id, '{"collected_cod_amount": 2200.00, "charge_lines": []}'::jsonb) AS d_res
    ) d
  ),
  NULL,
  '2. Happy path: mark_dropship_order_delivered sets delivered status and COD receivable'
);

-- 3. BUG-HUNT: COD settlement reconciliation via record_dropship_courier_remittance on order2
SELECT is(
  (
    SELECT r->>'error'
    FROM pg_temp.ctx c,
    LATERAL (
      SELECT pg_temp.safe_remit(
        c.order2_id, 2200.00, 'REMIT-BH-2', 'TRX-BH-2', current_date,
        'bank_transfer', 'COD settlement', 80.00, c.cashbook_point_id
      ) AS r
    ) rem
  ),
  NULL,
  '3. -- BUG-HUNT: record_dropship_courier_remittance must reconcile COD without failing on view bills'
);

-- Capture idempotency retry immediately while order2 is in payment_received (asserted in Test 24)
CREATE TEMP TABLE pg_temp.test24_res AS
SELECT pg_temp.safe_remit(
  c.order2_id, 2200.00, 'REMIT-BH-2', NULL, current_date, 'cash', NULL, 80.00, c.cashbook_point_id
) AS r
FROM pg_temp.ctx c;
GRANT SELECT ON pg_temp.test24_res TO PUBLIC;

-- 4. BUG-HUNT: Dropshipper commission/payout calculation via _kernel_post_commission_payout (owner role)
-- 4. BUG-HUNT: Dropshipper commission/payout calculation via _kernel_post_commission_payout (owner role)
CREATE TEMP TABLE pg_temp.test4_res (res jsonb);
DO $$
DECLARE
  v_c pg_temp.ctx%rowtype;
BEGIN
  SELECT * INTO v_c FROM pg_temp.ctx LIMIT 1;
  INSERT INTO pg_temp.test4_res VALUES (
    pg_temp.safe_commission_payout(
      v_c.tenant_id, v_c.merchant_profile_id, 700.00,
      'Payout 1', 'PO-BH-1', 'bank_transfer', v_c.cashbook_point_id
    )
  );
END $$;

SELECT ok(
  (
    SELECT COALESCE((r.res->>'success')::boolean, false)
       AND (r.res->>'source') = 'commission'
       AND (SELECT payout_settlement_status FROM public.shop_orders WHERE id = c.order2_id) = 'paid'
    FROM pg_temp.test4_res r, pg_temp.ctx c
  ),
  '4. -- BUG-HUNT: _kernel_post_commission_payout must allow tenant owner role and mark order2 payout_settlement_status = paid'
);

-- 5. Full return finalization on order1 (with idempotency check)
DO $$
DECLARE
  v_c pg_temp.ctx%rowtype;
BEGIN
  SELECT * INTO v_c FROM pg_temp.ctx LIMIT 1;
  PERFORM public.record_ledger_transaction(
    p_tenant_id => public.resolve_books_tenant_id(v_c.tenant_id),
    p_operating_tenant_id => v_c.tenant_id,
    p_entity_type => 'customer',
    p_entity_id => v_c.merchant_profile_id,
    p_type => 'credit',
    p_amount => 100.00,
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'manual_adjustment',
    p_source_id => 'SEED-RET-FEE-' || v_c.order1_id::text,
    p_metadata => jsonb_build_object('section', 'payout_earned', 'transaction_type', 'manual_adjustment')
  );
END $$;
SELECT ok(
  (
    SELECT (r1->>'success')::boolean
       AND (r1->>'status') = 'returned'
       AND (r1->>'return_sub_state') = 'return_finalized'
       AND (r2->>'idempotent')::boolean = true
    FROM pg_temp.ctx c,
    LATERAL (
      SELECT public.finalize_dropship_return(
        c.order1_id,
        jsonb_build_array(jsonb_build_object('order_item_id', c.order1_item_id, 'returned_qty', 1, 'condition', 'perfect')),
        50.00, true, 'Customer refused', 'RET-BH-FULL-1'
      ) AS r1
    ) f1,
    LATERAL (
      SELECT public.finalize_dropship_return(
        c.order1_id,
        jsonb_build_array(jsonb_build_object('order_item_id', c.order1_item_id, 'returned_qty', 1, 'condition', 'perfect')),
        50.00, true, 'Customer refused', 'RET-BH-FULL-1'
      ) AS r2
    ) f2
  ),
  '5. Happy path: finalize_dropship_return finalizes full return and is idempotent on retry'
);

-- ============================================================
-- SECTION 2: Cross-Tenant & Anon Security Tests
-- ============================================================

-- 6. BUG-HUNT: advance_dropship_order_status missing is_tenant_staff check
SELECT pg_temp.set_auth('outsider@evil.test');
SELECT ok(
  (
    SELECT NOT COALESCE((public.advance_dropship_order_status(c.order3_id, 'cancelled'::public.shop_order_status)->>'success')::boolean, false)
    FROM pg_temp.ctx c
  ),
  '6. -- BUG-HUNT: advance_dropship_order_status must deny cross-tenant authenticated user'
);

-- 7. BUG-HUNT: preview_dropship_courier_payin_settlement missing is_tenant_staff check
SELECT ok(
  (
    SELECT NOT COALESCE((public.preview_dropship_courier_payin_settlement(c.order2_id, 80.00, 0.00, 2120.00)->>'success')::boolean, false)
    FROM pg_temp.ctx c
  ),
  '7. -- BUG-HUNT: preview_dropship_courier_payin_settlement must deny cross-tenant authenticated user'
);

-- 8. update_dropship_consignment denies cross-tenant user
SELECT throws_ok(
  format('SELECT public.update_dropship_consignment(%s, 1500.00)', (SELECT order3_id FROM pg_temp.ctx)),
  'P0001',
  'access denied',
  '8. Security: update_dropship_consignment denies cross-tenant user'
);

-- 9. ship_dropship_order_and_issue_merchant_bill denies cross-tenant user
SELECT ok(
  (
    SELECT NOT COALESCE((public.ship_dropship_order_and_issue_merchant_bill(c.tenant_id, c.order3_id)->>'success')::boolean, false)
    FROM pg_temp.ctx c
  ),
  '9. Security: ship_dropship_order_and_issue_merchant_bill denies cross-tenant user'
);

-- 10. mark_dropship_order_delivered denies cross-tenant user
SELECT throws_ok(
  format('SELECT public.mark_dropship_order_delivered(%s, %s, ''{}''::jsonb)', (SELECT tenant_id FROM pg_temp.ctx), (SELECT order2_id FROM pg_temp.ctx)),
  'P0001',
  'access denied',
  '10. Security: mark_dropship_order_delivered denies cross-tenant user'
);

-- 11. advance_dropship_order_status denies anon role
SELECT pg_temp.set_anon();
SELECT ok(
  (
    SELECT NOT COALESCE((public.advance_dropship_order_status(c.order3_id, 'cancelled'::public.shop_order_status)->>'success')::boolean, false)
    FROM pg_temp.ctx c
  ),
  '11. Security: advance_dropship_order_status denies anon role'
);
SELECT pg_temp.set_auth('outsider@evil.test');

-- 12. record_dropship_courier_remittance denies cross-tenant user (tested on unremitted order4)
SELECT throws_like(
  format(
    'SELECT public.record_dropship_courier_remittance(%s, 2120.00, ''EVIL-REF'', NULL, current_date, ''cash'', NULL, 80.00, %s, 80.00, 0.00)',
    (SELECT order4_id FROM pg_temp.ctx),
    (SELECT cashbook_point_id FROM pg_temp.ctx)
  ),
  '%Permission denied%',
  '12. Security: record_dropship_courier_remittance denies cross-tenant user'
);

-- 13. finalize_dropship_return denies cross-tenant user
SELECT throws_like(
  format(
    'SELECT public.finalize_dropship_return(%s, ''[]''::jsonb, 0.00, true, NULL, ''EVIL-RET'')',
    (SELECT order2_id FROM pg_temp.ctx)
  ),
  '%Permission denied%',
  '13. Security: finalize_dropship_return denies cross-tenant user'
);

-- 14. _kernel_post_commission_payout denies cross-tenant user
SELECT throws_like(
  format(
    'SELECT * FROM public._kernel_post_commission_payout(%s, %s, current_date, 100.00, NULL, NULL, ''cash'', %s)',
    (SELECT tenant_id FROM pg_temp.ctx),
    (SELECT merchant_profile_id FROM pg_temp.ctx),
    (SELECT cashbook_point_id FROM pg_temp.ctx)
  ),
  '%Permission denied%',
  '14. Security: _kernel_post_commission_payout denies cross-tenant user'
);

-- 15. get_dropship_finance_hub_data denies cross-tenant user
SELECT throws_ok(
  format('SELECT public.get_dropship_finance_hub_data(%s)', (SELECT tenant_id FROM pg_temp.ctx)),
  'P0001',
  'access denied',
  '15. Security: get_dropship_finance_hub_data denies cross-tenant user'
);

-- Restore authorized tenant staff context
SELECT pg_temp.set_auth('pgtap+money@kernel.test');

-- ============================================================
-- SECTION 3: State-Transition & Input Validation Bugs
-- ============================================================

-- 16. COD validation (tested on unremitted order4): record_dropship_courier_remittance rejects net + charge > COD collect
SELECT throws_like(
  format(
    'SELECT public.record_dropship_courier_remittance(%s, 5000.00, ''REMIT-OVER'', NULL, current_date, ''cash'', NULL, 80.00, %s, 80.00, 0.00)',
    (SELECT order4_id FROM pg_temp.ctx),
    (SELECT cashbook_point_id FROM pg_temp.ctx)
  ),
  '%exceeds COD collect%',
  '16. Data integrity: record_dropship_courier_remittance rejects net + charge exceeding COD collect'
);

-- 17. record_dropship_courier_remittance rejects non-positive net_amount
SELECT throws_like(
  format(
    'SELECT public.record_dropship_courier_remittance(%s, 0.00, ''REMIT-ZERO'', NULL, current_date, ''cash'', NULL, 0.00, %s, 0.00, 0.00)',
    (SELECT order4_id FROM pg_temp.ctx),
    (SELECT cashbook_point_id FROM pg_temp.ctx)
  ),
  '%Net remittance amount must be positive%',
  '17. Data integrity: record_dropship_courier_remittance rejects zero/negative net amount'
);

-- 18. BUG-HUNT: advance_dropship_order_status must NOT allow cancelling an already delivered order
SELECT ok(
  (
    SELECT NOT COALESCE((public.advance_dropship_order_status(c.order2_id, 'cancelled'::public.shop_order_status)->>'success')::boolean, false)
    FROM pg_temp.ctx c
  ),
  '18. -- BUG-HUNT: advance_dropship_order_status must reject cancelling an already delivered order'
);

-- 19. BUG-HUNT: update_dropship_consignment must reject negative cod_collect_amount
SELECT throws_like(
  format('SELECT public.update_dropship_consignment(%s, -500.00)', (SELECT order3_id FROM pg_temp.ctx)),
  '%',
  '19. -- BUG-HUNT: update_dropship_consignment must reject negative cod_collect_amount'
);

-- ============================================================
-- SECTION 4: Partial Return & Return Validation Bugs
-- ============================================================

-- 20. BUG-HUNT: Partial return (1 of 2 units on order2) must allow returning the 2nd unit later
DO $$
DECLARE
  v_c pg_temp.ctx%rowtype;
BEGIN
  SELECT * INTO v_c FROM pg_temp.ctx LIMIT 1;
  PERFORM public.record_ledger_transaction(
    p_tenant_id => public.resolve_books_tenant_id(v_c.tenant_id),
    p_operating_tenant_id => v_c.tenant_id,
    p_entity_type => 'customer',
    p_entity_id => v_c.merchant_profile_id,
    p_type => 'credit',
    p_amount => 750.00,
    p_currency_code => 'BDT',
    p_exchange_rate => 1.000000,
    p_source_type => 'manual_adjustment',
    p_source_id => 'SEED-PARTIAL-RET-' || v_c.order2_id::text,
    p_metadata => jsonb_build_object('section', 'payout_earned', 'transaction_type', 'manual_adjustment')
  );
END $$;

SELECT is(
  (
    SELECT COALESCE(r1->>'error', r2->>'error')
    FROM pg_temp.ctx c,
    LATERAL (
      SELECT pg_temp.safe_finalize_return(
        c.order2_id,
        jsonb_build_array(jsonb_build_object('order_item_id', c.order2_item_id, 'returned_qty', 1, 'condition', 'perfect')),
        20.00, true, 'Partial 1 of 2', 'RET-BH-PART-1'
      ) AS r1
    ) p1,
    LATERAL (
      SELECT pg_temp.safe_finalize_return(
        c.order2_id,
        jsonb_build_array(jsonb_build_object('order_item_id', c.order2_item_id, 'returned_qty', 1, 'condition', 'damaged')),
        20.00, true, 'Partial 2 of 2', 'RET-BH-PART-2'
      ) AS r2
    ) p2
  ),
  NULL,
  '20. -- BUG-HUNT: finalize_dropship_return partial return (1 of 2) must not mark return_finalized prematurely or block 2nd unit return'
);

-- 21. BUG-HUNT: finalize_dropship_return must reject negative p_actual_return_charge
SELECT throws_like(
  format(
    'SELECT public.finalize_dropship_return(%s, ''[]''::jsonb, -100.00, true, NULL, ''RET-NEG-FEE'')',
    (SELECT order3_id FROM pg_temp.ctx)
  ),
  '%',
  '21. -- BUG-HUNT: finalize_dropship_return must reject negative p_actual_return_charge'
);

-- 22. finalize_dropship_return rejects returning more than net delivered qty
SELECT throws_like(
  format(
    'SELECT public.finalize_dropship_return(%s, jsonb_build_array(jsonb_build_object(''order_item_id'', %s, ''returned_qty'', 99)), 0.00, true, NULL, ''RET-OVER-QTY'')',
    (SELECT order3_id FROM pg_temp.ctx),
    (SELECT order1_item_id FROM pg_temp.ctx)
  ),
  '%',
  '22. Data integrity: finalize_dropship_return rejects item not on order / over-quantity'
);

-- 23. finalize_dropship_return rejects duplicate return_ref on a different order
SELECT throws_like(
  format(
    'SELECT public.finalize_dropship_return(%s, ''[]''::jsonb, 0.00, true, NULL, ''RET-BH-FULL-1'')',
    (SELECT order3_id FROM pg_temp.ctx)
  ),
  '%Duplicate return reference%',
  '23. Data integrity: finalize_dropship_return rejects duplicate return_ref used on another order'
);

-- 24. record_dropship_courier_remittance idempotency on already-remitted order2
SELECT ok(
  (
    SELECT COALESCE((r->>'success')::boolean, false) AND COALESCE((r->>'already_recorded')::boolean, false)
    FROM pg_temp.test24_res
  ),
  '24. Idempotency: record_dropship_courier_remittance returns already_recorded=true on repeat call'
);

-- ============================================================
-- SECTION 6: Dropshipper Commission / Payout Bugs
-- ============================================================

-- 25. BUG-HUNT: _kernel_post_commission_payout must reject payout exceeding earned payout_earned balance
SELECT throws_like(
  format(
    'SELECT * FROM public._kernel_post_commission_payout(%s, %s, current_date, 999999.00, ''Over-payout'', ''PO-OVER'', ''bank_transfer'', %s)',
    (SELECT tenant_id FROM pg_temp.ctx),
    (SELECT merchant_profile_id FROM pg_temp.ctx),
    (SELECT cashbook_point_id FROM pg_temp.ctx)
  ),
  '%',
  '25. -- BUG-HUNT: _kernel_post_commission_payout must reject payout exceeding earned payout_earned balance'
);

-- 26. BUG-HUNT: Two partial payouts FIFO must track already-paid portion on partial order
CREATE TEMP TABLE pg_temp.fifo_orders (id bigint);
DO $$
DECLARE
  v_c pg_temp.ctx%rowtype;
  v_oid bigint;
  v_n int;
  v_inv bigint;
BEGIN
  SELECT * INTO v_c FROM pg_temp.ctx LIMIT 1;
  UPDATE public.shop_orders
  SET payout_settlement_status = 'paid',
      payout_settled_amount = coalesce(payout_settled_amount, 0)
  WHERE tenant_id = v_c.tenant_id
    AND profile_id = v_c.merchant_profile_id
    AND shop_type_snapshot = 'dropship'
    AND coalesce(payout_settlement_status, 'unpaid') IN ('unpaid', 'partial');

  SELECT global_invoice_id INTO v_inv FROM public.shop_orders WHERE id = v_c.order1_id;
  FOR v_n IN 1..2 LOOP
    INSERT INTO public.shop_orders (
      tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
      status, profile_id, created_by_email, collection_source, global_invoice_id,
      payout_settlement_status, courier_service_id
    )
    VALUES (
      v_c.tenant_id, v_c.shop_id, 'PGT-FIFO-' || v_n, 'FIFO ' || v_n,
      'dropship'::public.shop_type_enum, 'checkout_fixed'::public.shop_order_mode_enum,
      'payment_received'::public.shop_order_status, v_c.merchant_profile_id,
      'pgtap+money@kernel.test', 'recipient'::public.collection_source_type,
      v_inv, 'unpaid', v_c.courier_id
    )
    RETURNING id INTO v_oid;

    INSERT INTO pg_temp.fifo_orders VALUES (v_oid);

    PERFORM public.record_ledger_transaction(
      p_tenant_id => public.resolve_books_tenant_id(v_c.tenant_id),
      p_operating_tenant_id => v_c.tenant_id,
      p_entity_type => 'customer',
      p_entity_id => v_c.merchant_profile_id,
      p_type => 'credit',
      p_amount => 100.00,
      p_currency_code => 'BDT',
      p_exchange_rate => 1.000000,
      p_source_type => 'shop_order',
      p_source_id => v_oid::text,
      p_metadata => jsonb_build_object('section', 'payout_earned', 'transaction_type', 'dropship_profit')
    );
  END LOOP;
END $$;

CREATE TEMP TABLE pg_temp.test26_res (p1 jsonb, p2 jsonb);
DO $$
DECLARE
  v_c pg_temp.ctx%rowtype;
  v_p1 jsonb;
  v_p2 jsonb;
BEGIN
  SELECT * INTO v_c FROM pg_temp.ctx LIMIT 1;
  v_p1 := pg_temp.safe_commission_payout(v_c.tenant_id, v_c.merchant_profile_id, 60.00, 'Part 1', 'PO-P1', 'cash', v_c.cashbook_point_id);
  v_p2 := pg_temp.safe_commission_payout(v_c.tenant_id, v_c.merchant_profile_id, 140.00, 'Part 2', 'PO-P2', 'cash', v_c.cashbook_point_id);
  INSERT INTO pg_temp.test26_res VALUES (v_p1, v_p2);
END $$;

SELECT ok(
  (
    SELECT COALESCE((r.p1->>'success')::boolean, false)
       AND COALESCE((r.p2->>'success')::boolean, false)
       AND (SELECT payout_settlement_status FROM public.shop_orders WHERE id = (SELECT min(id) FROM pg_temp.fifo_orders)) = 'paid'
       AND (SELECT payout_settlement_status FROM public.shop_orders WHERE id = (SELECT max(id) FROM pg_temp.fifo_orders)) = 'paid'
    FROM pg_temp.test26_res r
  ),
  '26. -- BUG-HUNT: Two partial payouts (60 + 140) across two 100-BDT orders must mark both orders paid via FIFO'
);

SELECT * FROM finish();

ROLLBACK;
