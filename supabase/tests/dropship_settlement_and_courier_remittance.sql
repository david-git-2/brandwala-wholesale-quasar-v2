-- Phase 4 pgTAP Suite: Dropship Settlement, Courier Remittance, B2B Invoice, Discount Review & Gifts
-- Covers:
--   1. add_dropship_order_gift_item & remove_dropship_order_gift_item
--   2. finalize_dropship_resell_discount_review
--   3. issue_dropship_tenant_b2b_invoice
--   4. save_dropship_settlement_draft & save_dropship_management_list_settlement
--   5. mark_dropship_order_returned_from_settlement
--   6. record_dropship_courier_bank_transfer
--   7. transfer_dropship_reseller_profit
--   8. create_or_update_courier_remittance_batch & process_courier_bulk_remittance_batch
--   9. get_courier_unremitted_financial_summary

BEGIN;

SELECT plan(42);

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

CREATE TEMP TABLE pg_temp.ds_ctx (
  tenant_id bigint,
  other_tenant_id bigint,
  shop_id bigint,
  customer_group_id bigint,
  other_cg_id bigint,
  merchant_profile_id bigint,
  courier_id uuid,
  product_id bigint,
  stock_id bigint,
  cust_stock_id bigint,
  other_cust_stock_id bigint,
  bdt_id bigint,
  order_gift_id bigint,
  order_gift_non_gift_item_id bigint,
  order_discount_id bigint,
  order_discount_item1_id bigint,
  order_discount_item2_id bigint,
  order_discount_item3_id bigint,
  order_settle_id bigint,
  order_return_id bigint,
  order_return_item_id bigint,
  order_zero_profit_id bigint,
  order_batch_id bigint,
  gift_stock_item_id bigint,
  gift_cust_item_id bigint,
  batch_id bigint
);

GRANT SELECT, UPDATE ON pg_temp.ds_ctx TO PUBLIC;

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_self bigint;
  v_other_tenant bigint;
  v_merchant bigint;
  v_point bigint;
  v_golden_order bigint;
  v_bdt bigint;
  v_shop_id bigint;
  v_cg_id bigint;
  v_other_cg_id bigint;
  v_courier_id uuid;
  v_product_id bigint;
  v_loc_id bigint;
  v_grade_id bigint;
  v_ship_id bigint;
  v_ship_item_id bigint;
  v_stock_id bigint;
  v_held_stock_id bigint;
  v_held_settle_id bigint;
  v_held_batch_id bigint;
  v_settle_item bigint;
  v_batch_item bigint;
  v_cust_stock_id bigint;
  v_other_cust_stock_id bigint;
  v_order_gift bigint;
  v_non_gift_item bigint;
  v_order_disc bigint;
  v_disc_item1 bigint;
  v_disc_item2 bigint;
  v_disc_item3 bigint;
  v_order_settle bigint;
  v_order_return bigint;
  v_ret_item bigint;
  v_order_zero bigint;
  v_order_batch bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_ctx := public._test_bootstrap_dropship_golden_a(v_ctx);

  INSERT INTO auth.users (
    id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  ) VALUES (
    '00000000-0000-0000-0000-000000000001'::uuid,
    '00000000-0000-0000-0000-000000000000'::uuid,
    'authenticated', 'authenticated', 'pgtap+money@kernel.test', 'x', now(),
    '{"provider":"email"}'::jsonb, '{"email_verified":true}'::jsonb, now(), now()
  ) ON CONFLICT (id) DO NOTHING;
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_self := (v_ctx ->> 'tenant_profile_id')::bigint;
  v_merchant := (v_ctx ->> 'dropship_merchant_profile_id')::bigint;
  v_point := (v_ctx ->> 'cashbook_point_id')::bigint;
  v_golden_order := (v_ctx ->> 'dropship_order_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);
  PERFORM public._test_fund_cashbook_pot(v_tenant, v_point, 20000.00, 'BDT');
  PERFORM public.fn_provision_kernel_cashbook_currency(v_tenant, v_self, 'BDT', 'main', 1);

  v_bdt := public._test_ensure_global_currency('BDT', 'Bangladesh Taka', '৳');
  SELECT id INTO v_shop_id FROM public.shops WHERE tenant_id = v_tenant AND shop_type = 'dropship' LIMIT 1;
  SELECT courier_service_id, customer_group_id INTO v_courier_id, v_cg_id FROM public.shop_orders WHERE id = v_golden_order;
  IF v_cg_id IS NULL THEN
    SELECT customer_group_id INTO v_cg_id FROM public.profiles WHERE id = v_merchant;
  END IF;
  IF v_cg_id IS NULL THEN
    INSERT INTO public.customer_groups (tenant_id, name, is_active)
    VALUES (v_tenant, 'DS Primary CG', true)
    RETURNING id INTO v_cg_id;
    UPDATE public.profiles SET customer_group_id = v_cg_id WHERE id = v_merchant;
  END IF;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tenant, 'DS Other Reseller CG', true)
  RETURNING id INTO v_other_cg_id;

  -- Second tenant + outsider staff
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('DS Outsider Tenant', 'ds-outsider-' || substr(md5(random()::text), 1, 8), true)
  RETURNING id INTO v_other_tenant;

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_other_tenant, 'outsider@ds-phase4.test', 'staff', true);

  SELECT id INTO v_product_id FROM public.products WHERE tenant_id = v_tenant LIMIT 1;
  v_loc_id := public.default_returns_stock_location_id(v_tenant);
  v_grade_id := public.default_stock_grade_tag_id();

  INSERT INTO public.global_shipments (tenant_id, name, status, stock_ready)
  VALUES (v_tenant, 'DS Phase4 Ship', 'received', true)
  RETURNING id INTO v_ship_id;

  INSERT INTO public.global_shipment_items (shipment_id, product_id, name, ordered_quantity)
  VALUES (v_ship_id, v_product_id, 'DS Phase4 Item', 50)
  RETURNING id INTO v_ship_item_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, availability, location_id, grade_tag_id)
  VALUES (v_tenant, v_ship_item_id, 40, 'sellable', v_loc_id, v_grade_id)
  RETURNING id INTO v_stock_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, availability, location_id, grade_tag_id)
  VALUES (v_tenant, v_ship_item_id, 2, 'held', v_loc_id, v_grade_id)
  RETURNING id INTO v_held_stock_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, availability, location_id, grade_tag_id)
  VALUES (v_tenant, v_ship_item_id, 2, 'held', v_loc_id, v_grade_id)
  RETURNING id INTO v_held_settle_id;

  INSERT INTO public.global_stocks (tenant_id, shipment_item_id, quantity, availability, location_id, grade_tag_id)
  VALUES (v_tenant, v_ship_item_id, 2, 'held', v_loc_id, v_grade_id)
  RETURNING id INTO v_held_batch_id;

  -- Customer stocks for gift tests
  INSERT INTO public.shop_customer_stocks (tenant_id, shop_id, customer_group_id, product_id, quantity_on_hand)
  VALUES (v_tenant, v_shop_id, v_cg_id, v_product_id, 5)
  RETURNING id INTO v_cust_stock_id;

  INSERT INTO public.shop_customer_stocks (tenant_id, shop_id, customer_group_id, product_id, quantity_on_hand)
  VALUES (v_tenant, v_shop_id, v_other_cg_id, v_product_id, 5)
  RETURNING id INTO v_other_cust_stock_id;

  -- Order 1: processing order for gift item tests
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, customer_group_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    courier_service_id, courier_name
  ) VALUES (
    v_tenant, v_shop_id, 'P4-GIFT-' || substr(md5(random()::text), 1, 6), 'Gift Order',
    'dropship', 'checkout_fixed', 'processing', v_merchant, v_cg_id, 'pgtap+money@kernel.test', 'recipient',
    1200.00, 80.00, 0.00, v_courier_id, 'pgTAP Courier'
  ) RETURNING id INTO v_order_gift;

  INSERT INTO public.shop_order_items (
    order_id, product_id, global_stock_id, name, quantity, confirmed_quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id, cost_price_amount, cost_price_currency_id
  ) VALUES (
    v_order_gift, v_product_id, v_stock_id, 'Base Item', 1, 1,
    800.00, v_bdt, 1200.00, v_bdt, 800.00, v_bdt, 500.00, v_bdt
  ) RETURNING id INTO v_non_gift_item;

  -- Order 2: resell_discount_requested order with 3 items
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, customer_group_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    courier_service_id, courier_name
  ) VALUES (
    v_tenant, v_shop_id, 'P4-DISC-' || substr(md5(random()::text), 1, 6), 'Discount Review Order',
    'dropship', 'checkout_fixed', 'resell_discount_requested', v_merchant, v_cg_id, 'pgtap+money@kernel.test', 'recipient',
    3000.00, 80.00, 0.00, v_courier_id, 'pgTAP Courier'
  ) RETURNING id INTO v_order_disc;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    unit_minimum_sell_price_amount,
    customer_sell_price_amount, customer_sell_price_currency_id,
    requested_resell_discount_price_amount, requested_resell_discount_price_currency_id,
    resell_discount_request_reason, resell_discount_requested_at
  ) VALUES (
    v_order_disc, v_product_id, 'Disc Item 1', 2,
    800.00, v_bdt, 700.00,
    1000.00, v_bdt, 900.00, v_bdt, 'Loyal buyer', now()
  ) RETURNING id INTO v_disc_item1;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    unit_minimum_sell_price_amount,
    customer_sell_price_amount, customer_sell_price_currency_id,
    requested_resell_discount_price_amount, requested_resell_discount_price_currency_id,
    resell_discount_request_reason, resell_discount_requested_at
  ) VALUES (
    v_order_disc, v_product_id, 'Disc Item 2', 1,
    800.00, v_bdt, 950.00,
    900.00, v_bdt, 850.00, v_bdt, 'Floor test', now()
  ) RETURNING id INTO v_disc_item2;

  INSERT INTO public.shop_order_items (
    order_id, product_id, name, quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    unit_minimum_sell_price_amount,
    customer_sell_price_amount, customer_sell_price_currency_id,
    requested_resell_discount_price_amount, requested_resell_discount_price_currency_id,
    resell_discount_request_reason, resell_discount_requested_at
  ) VALUES (
    v_order_disc, v_product_id, 'Disc Item 3', 1,
    800.00, v_bdt, 700.00,
    1100.00, v_bdt, 950.00, v_bdt, 'Custom test', now()
  ) RETURNING id INTO v_disc_item3;

  -- Order 3: delivered order for B2B invoice, settlement draft, list settlement, bank transfer, profit transfer
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, customer_group_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    courier_service_id, courier_name,
    recipient_name, recipient_phone, shipping_address
  ) VALUES (
    v_tenant, v_shop_id, 'P4-SETTLE-' || substr(md5(random()::text), 1, 6), 'Settlement Order',
    'dropship', 'checkout_fixed', 'delivered', v_merchant, v_cg_id, 'pgtap+money@kernel.test', 'recipient',
    2000.00, 80.00, 20.00, v_courier_id, 'pgTAP Courier',
    'Settle Recipient', '+8801700000033', 'House 12, Dhanmondi, Dhaka'
  ) RETURNING id INTO v_order_settle;

  INSERT INTO public.shop_order_items (
    order_id, product_id, global_stock_id, name, quantity, confirmed_quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id,
    cost_price_amount, cost_price_currency_id
  ) VALUES (
    v_order_settle, v_product_id, v_stock_id, 'Settle Item', 2, 2,
    700.00, v_bdt, 1000.00, v_bdt, 700.00, v_bdt, 500.00, v_bdt
  ) RETURNING id INTO v_settle_item;

  INSERT INTO public.shop_order_item_stock_picks (
    tenant_id, order_id, order_item_id, global_stock_id, shipment_item_id, shipment_id, quantity, held_stock_id
  ) VALUES (
    v_tenant, v_order_settle, v_settle_item, v_stock_id, v_ship_item_id, v_ship_id, 2, v_held_settle_id
  );

  PERFORM public.upsert_dropship_courier_ar_bill(v_order_settle, true);

  -- Order 4: shipped order with stock pick for mark_dropship_order_returned_from_settlement
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, customer_group_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    courier_service_id, courier_name
  ) VALUES (
    v_tenant, v_shop_id, 'P4-RET-' || substr(md5(random()::text), 1, 6), 'Return From Settlement Order',
    'dropship', 'checkout_fixed', 'shipped', v_merchant, v_cg_id, 'pgtap+money@kernel.test', 'recipient',
    1500.00, 80.00, 0.00, v_courier_id, 'pgTAP Courier'
  ) RETURNING id INTO v_order_return;

  INSERT INTO public.shop_order_items (
    order_id, product_id, global_stock_id, name, quantity, confirmed_quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id,
    cost_price_amount, cost_price_currency_id
  ) VALUES (
    v_order_return, v_product_id, v_stock_id, 'Return Item', 2, 2,
    600.00, v_bdt, 750.00, v_bdt, 600.00, v_bdt, 400.00, v_bdt
  ) RETURNING id INTO v_ret_item;

  INSERT INTO public.shop_order_item_stock_picks (
    tenant_id, order_id, order_item_id, global_stock_id, shipment_item_id, shipment_id, quantity, held_stock_id
  ) VALUES (
    v_tenant, v_order_return, v_ret_item, v_stock_id, v_ship_item_id, v_ship_id, 2, v_held_stock_id
  );

  -- Order 5: payment_received order with zero reseller profit for transfer_dropship_reseller_profit skip path
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, customer_group_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    courier_service_id, courier_name, courier_remittance_ref
  ) VALUES (
    v_tenant, v_shop_id, 'P4-ZERO-' || substr(md5(random()::text), 1, 6), 'Zero Profit Order',
    'dropship', 'checkout_fixed', 'payment_received', v_merchant, v_cg_id, 'pgtap+money@kernel.test', 'recipient',
    700.00, 80.00, 0.00, v_courier_id, 'pgTAP Courier', 'REM-ZERO-1'
  ) RETURNING id INTO v_order_zero;

  INSERT INTO public.shop_order_items (
    order_id, product_id, global_stock_id, name, quantity, confirmed_quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id,
    cost_price_amount, cost_price_currency_id
  ) VALUES (
    v_order_zero, v_product_id, v_stock_id, 'Zero Profit Item', 1, 1,
    700.00, v_bdt, 700.00, v_bdt, 700.00, v_bdt, 500.00, v_bdt
  );

  -- Order 6: delivered order for bulk remittance batch processing
  INSERT INTO public.shop_orders (
    tenant_id, shop_id, order_no, name, shop_type_snapshot, order_mode_snapshot,
    status, profile_id, customer_group_id, created_by_email, collection_source,
    cod_collect_amount, delivery_charge_amount, cod_charge_amount,
    courier_service_id, courier_name,
    recipient_name, recipient_phone, shipping_address
  ) VALUES (
    v_tenant, v_shop_id, 'P4-BATCH-' || substr(md5(random()::text), 1, 6), 'Bulk Batch Order',
    'dropship', 'checkout_fixed', 'delivered', v_merchant, v_cg_id, 'pgtap+money@kernel.test', 'recipient',
    1800.00, 80.00, 20.00, v_courier_id, 'pgTAP Courier',
    'Batch Recipient', '+8801700000066', 'Road 7, Banani, Dhaka'
  ) RETURNING id INTO v_order_batch;

  INSERT INTO public.shop_order_items (
    order_id, product_id, global_stock_id, name, quantity, confirmed_quantity,
    unit_sell_price_amount, unit_sell_price_currency_id,
    customer_sell_price_amount, customer_sell_price_currency_id,
    final_price_amount, final_price_currency_id,
    cost_price_amount, cost_price_currency_id
  ) VALUES (
    v_order_batch, v_product_id, v_stock_id, 'Batch Item', 2, 2,
    600.00, v_bdt, 900.00, v_bdt, 600.00, v_bdt, 450.00, v_bdt
  ) RETURNING id INTO v_batch_item;

  INSERT INTO public.shop_order_item_stock_picks (
    tenant_id, order_id, order_item_id, global_stock_id, shipment_item_id, shipment_id, quantity, held_stock_id
  ) VALUES (
    v_tenant, v_order_batch, v_batch_item, v_stock_id, v_ship_item_id, v_ship_id, 2, v_held_batch_id
  );

  INSERT INTO pg_temp.ds_ctx VALUES (
    v_tenant, v_other_tenant, v_shop_id, v_cg_id, v_other_cg_id, v_merchant, v_courier_id,
    v_product_id, v_stock_id, v_cust_stock_id, v_other_cust_stock_id, v_bdt,
    v_order_gift, v_non_gift_item,
    v_order_disc, v_disc_item1, v_disc_item2, v_disc_item3,
    v_order_settle, v_order_return, v_ret_item, v_order_zero, v_order_batch,
    NULL, NULL, NULL
  );
END;
$$;

-- =========================================================================
-- Section 1: add_dropship_order_gift_item & remove_dropship_order_gift_item
-- =========================================================================

-- 1. Outsider denied adding gift
SELECT pg_temp.set_auth('outsider@ds-phase4.test');
SELECT is(
  (public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    (SELECT product_id FROM pg_temp.ds_ctx),
    1, 'stock', 0, NULL, 'manual', NULL
  )->>'error'),
  'access denied',
  'add_dropship_order_gift_item denies cross-tenant outsider'
);

-- Switch back to primary tenant staff
SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 2. Validation: non-positive qty
SELECT is(
  (public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    (SELECT product_id FROM pg_temp.ds_ctx),
    0, 'stock', 0, NULL, 'manual', NULL
  )->>'error'),
  'quantity must be positive',
  'add_dropship_order_gift_item rejects non-positive quantity'
);

-- 3. Validation: invalid gift_source
SELECT is(
  (public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    (SELECT product_id FROM pg_temp.ds_ctx),
    1, 'invalid_src', 0, NULL, 'manual', NULL
  )->>'error'),
  'invalid gift_source',
  'add_dropship_order_gift_item rejects invalid gift_source'
);

-- 4. Validation: stock gift with cost > 0 requires gift_cost_charged_to
SELECT is(
  (public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    (SELECT product_id FROM pg_temp.ds_ctx),
    1, 'stock', 50, NULL, 'manual', NULL
  )->>'error'),
  'gift_cost_charged_to required when cost > 0',
  'add_dropship_order_gift_item requires gift_cost_charged_to when cost > 0'
);

-- 5. Validation: wrong reseller customer_stock rejected
SELECT is(
  (public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    NULL,
    1, 'customer_stock', 0, NULL, 'manual',
    (SELECT other_cust_stock_id FROM pg_temp.ds_ctx)
  )->>'error'),
  'customer stock does not belong to this order reseller',
  'add_dropship_order_gift_item rejects customer stock belonging to another reseller'
);

-- 6. Validation: insufficient customer_stock rejected
SELECT is(
  (public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    NULL,
    99, 'customer_stock', 0, NULL, 'manual',
    (SELECT cust_stock_id FROM pg_temp.ds_ctx)
  )->>'error'),
  'insufficient customer stock for this product',
  'add_dropship_order_gift_item rejects quantity exceeding customer stock'
);

-- 7. Validation: non-processing status rejected
SELECT is(
  (public.add_dropship_order_gift_item(
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    (SELECT product_id FROM pg_temp.ds_ctx),
    1, 'stock', 0, NULL, 'manual', NULL
  )->>'error'),
  'gifts can only be added while processing',
  'add_dropship_order_gift_item rejects non-processing order'
);

-- 8. Happy path: add stock gift charged to reseller
DO $$
DECLARE
  v_res jsonb;
BEGIN
  v_res := public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    (SELECT product_id FROM pg_temp.ds_ctx),
    2, 'stock', 75, 'reseller', 'manual', NULL
  );
  UPDATE pg_temp.ds_ctx SET gift_stock_item_id = (v_res->>'order_item_id')::bigint;
END;
$$;

SELECT ok(
  (SELECT gift_stock_item_id IS NOT NULL FROM pg_temp.ds_ctx),
  'add_dropship_order_gift_item adds stock gift charged to reseller'
);

-- 9. Happy path: add customer_stock gift decrements quantity_on_hand (5 -> 3)
DO $$
DECLARE
  v_res jsonb;
BEGIN
  v_res := public.add_dropship_order_gift_item(
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    NULL,
    2, 'customer_stock', 0, NULL, 'manual',
    (SELECT cust_stock_id FROM pg_temp.ds_ctx)
  );
  UPDATE pg_temp.ds_ctx SET gift_cust_item_id = (v_res->>'order_item_id')::bigint;
END;
$$;

SELECT is(
  (SELECT quantity_on_hand FROM public.shop_customer_stocks WHERE id = (SELECT cust_stock_id FROM pg_temp.ds_ctx)),
  3,
  'add_dropship_order_gift_item decrements customer_stock quantity_on_hand'
);

-- 10. remove_dropship_order_gift_item rejects non-gift line
SELECT is(
  (public.remove_dropship_order_gift_item((SELECT order_gift_non_gift_item_id FROM pg_temp.ds_ctx))->>'error'),
  'not a gift line',
  'remove_dropship_order_gift_item rejects non-gift order line'
);

-- 11. remove_dropship_order_gift_item denies cross-tenant outsider
SELECT pg_temp.set_auth('outsider@ds-phase4.test');
SELECT is(
  (public.remove_dropship_order_gift_item((SELECT gift_cust_item_id FROM pg_temp.ds_ctx))->>'error'),
  'access denied',
  'remove_dropship_order_gift_item denies cross-tenant outsider'
);

-- 12. remove_dropship_order_gift_item restores customer_stock quantity_on_hand (3 -> 5) and deletes gift lines
SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);
SELECT is(
  (public.remove_dropship_order_gift_item((SELECT gift_cust_item_id FROM pg_temp.ds_ctx))->>'success')::boolean,
  true,
  'remove_dropship_order_gift_item succeeds for customer_stock gift'
);
SELECT is(
  (SELECT quantity_on_hand FROM public.shop_customer_stocks WHERE id = (SELECT cust_stock_id FROM pg_temp.ds_ctx)),
  5,
  'remove_dropship_order_gift_item restores customer_stock quantity_on_hand'
);
SELECT is(
  (public.remove_dropship_order_gift_item((SELECT gift_stock_item_id FROM pg_temp.ds_ctx))->>'success')::boolean,
  true,
  'remove_dropship_order_gift_item succeeds for stock gift'
);

-- =========================================================================
-- Section 2: finalize_dropship_resell_discount_review
-- =========================================================================

-- 15. Outsider denied
SELECT pg_temp.set_auth('outsider@ds-phase4.test');
SELECT throws_ok(
  format(
    'SELECT public.finalize_dropship_resell_discount_review(%s, %s, ''[]''::jsonb)',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_id FROM pg_temp.ds_ctx)
  ),
  NULL,
  'access denied',
  'finalize_dropship_resell_discount_review denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 16. Missing resolution for a requested line rejected
SELECT throws_ok(
  format(
    'SELECT public.finalize_dropship_resell_discount_review(%s, %s, jsonb_build_array(jsonb_build_object(''order_item_id'', %s, ''resolution'', ''use_requested'')))',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_item1_id FROM pg_temp.ds_ctx)
  ),
  NULL,
  'every line with a discount request must have a resolution',
  'finalize_dropship_resell_discount_review rejects partial resolutions'
);

-- 17. Price floor violation when use_listed is below unit_minimum_sell_price_amount
SELECT throws_ok(
  format(
    'SELECT public.finalize_dropship_resell_discount_review(%s, %s, jsonb_build_array(jsonb_build_object(''order_item_id'', %s, ''resolution'', ''use_requested''), jsonb_build_object(''order_item_id'', %s, ''resolution'', ''use_listed''), jsonb_build_object(''order_item_id'', %s, ''resolution'', ''custom'', ''approved_resell_amount'', 980)))',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_item1_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_item2_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_item3_id FROM pg_temp.ds_ctx)
  ),
  NULL,
  NULL,
  'finalize_dropship_resell_discount_review enforces price floor on use_listed'
);

-- 18. Happy path: resolve all 3 lines (use_requested, custom, custom), clears request & transitions to confirmed
SELECT lives_ok(
  format(
    'SELECT public.finalize_dropship_resell_discount_review(%s, %s, jsonb_build_array(jsonb_build_object(''order_item_id'', %s, ''resolution'', ''use_requested''), jsonb_build_object(''order_item_id'', %s, ''resolution'', ''custom'', ''approved_resell_amount'', 960), jsonb_build_object(''order_item_id'', %s, ''resolution'', ''custom'', ''approved_resell_amount'', 980)))',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_item1_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_item2_id FROM pg_temp.ds_ctx),
    (SELECT order_discount_item3_id FROM pg_temp.ds_ctx)
  ),
  'finalize_dropship_resell_discount_review succeeds when all lines are resolved'
);

SELECT is(
  (SELECT status::text FROM public.shop_orders WHERE id = (SELECT order_discount_id FROM pg_temp.ds_ctx)),
  'confirmed',
  'finalize_dropship_resell_discount_review transitions order status to confirmed'
);

SELECT is(
  (SELECT count(*)::int FROM public.shop_order_items WHERE order_id = (SELECT order_discount_id FROM pg_temp.ds_ctx) AND requested_resell_discount_price_amount IS NOT NULL),
  0,
  'finalize_dropship_resell_discount_review clears requested_resell_discount_price_amount on all items'
);

-- =========================================================================
-- Section 3: issue_dropship_tenant_b2b_invoice
-- =========================================================================

-- 21. Outsider denied
SELECT pg_temp.set_auth('outsider@ds-phase4.test');
SELECT is(
  (public.issue_dropship_tenant_b2b_invoice(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    false
  )->>'error'),
  'access denied',
  'issue_dropship_tenant_b2b_invoice denies cross-tenant outsider'
);

SELECT pg_temp.set_auth('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid);

-- 22. Invalid status (processing) rejected
SELECT is(
  (public.issue_dropship_tenant_b2b_invoice(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    true
  )->>'success')::boolean,
  false,
  'issue_dropship_tenant_b2b_invoice rejects order in processing status'
);

-- 23. Draft creation (p_as_draft = true)
SELECT is(
  (public.issue_dropship_tenant_b2b_invoice(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    true
  )->'invoice'->>'invoice_status'),
  'draft',
  'issue_dropship_tenant_b2b_invoice(p_as_draft=true) creates draft invoice'
);

-- 24. Post/issue existing draft (p_as_draft = false)
SELECT is(
  (public.issue_dropship_tenant_b2b_invoice(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    false
  )->'invoice'->>'invoice_status'),
  'issued',
  'issue_dropship_tenant_b2b_invoice(p_as_draft=false) issues linked draft invoice'
);

-- 25. Idempotent re-call returns already_issued = true, created = false
SELECT is(
  (public.issue_dropship_tenant_b2b_invoice(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    false
  )->>'already_issued')::boolean,
  true,
  'issue_dropship_tenant_b2b_invoice is idempotent when already issued'
);

-- =========================================================================
-- Section 4: save_dropship_settlement_draft & save_dropship_management_list_settlement
-- =========================================================================

-- 26. save_dropship_settlement_draft creates draft + charge lines
SELECT is(
  (public.save_dropship_settlement_draft(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    jsonb_build_object(
      'collected_cod_amount', 2000,
      'discount_company_pay', 0,
      'charge_lines', jsonb_build_array(
        jsonb_build_object('charge_type', 'delivery', 'amount', 80, 'payer', 'merchant'),
        jsonb_build_object('charge_type', 'cod', 'amount', 20, 'payer', 'merchant')
      )
    )
  )->>'success')::boolean,
  true,
  'save_dropship_settlement_draft creates settlement draft with charge lines'
);

-- 27. save_dropship_management_list_settlement rejects non-delivered order
SELECT is(
  (public.save_dropship_management_list_settlement(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_gift_id FROM pg_temp.ds_ctx),
    jsonb_build_object('collected_cod_amount', 1200, 'delivery_charge_amount', 80, 'cod_charge_amount', 10)
  )->>'success')::boolean,
  false,
  'save_dropship_management_list_settlement rejects non-delivered order'
);

-- 28. save_dropship_management_list_settlement succeeds on delivered order (order_batch_id has no issued bill yet)
SELECT is(
  (public.save_dropship_management_list_settlement(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_batch_id FROM pg_temp.ds_ctx),
    jsonb_build_object('collected_cod_amount', 1800, 'delivery_charge_amount', 80, 'cod_charge_amount', 20)
  )->>'success')::boolean,
  true,
  'save_dropship_management_list_settlement updates delivered order settlement and syncs bills'
);

-- =========================================================================
-- Section 5: record_dropship_courier_bank_transfer & transfer_dropship_reseller_profit
-- =========================================================================

-- 29. transfer_dropship_reseller_profit rejects before courier remittance
SELECT throws_ok(
  format(
    'SELECT public.transfer_dropship_reseller_profit(%s, %s, ''{}''::jsonb)',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx)
  ),
  NULL,
  NULL,
  'transfer_dropship_reseller_profit rejects before courier remittance is recorded'
);

-- 30. record_dropship_courier_bank_transfer rejects net_amount exceeding collected COD
SELECT throws_ok(
  format(
    'SELECT public.record_dropship_courier_bank_transfer(%s, %s, jsonb_build_object(''remittance_ref'', ''REM-BAD'', ''net_amount'', 2500))',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx)
  ),
  NULL,
  NULL,
  'record_dropship_courier_bank_transfer rejects net_amount exceeding collected COD'
);

-- 31. record_dropship_courier_bank_transfer succeeds on delivered order
SELECT is(
  (public.record_dropship_courier_bank_transfer(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    jsonb_build_object('remittance_ref', 'REM-P4-001', 'bank_trx_id', 'TRX-P4-001', 'net_amount', 1885)
  )->>'success')::boolean,
  true,
  'record_dropship_courier_bank_transfer records courier remittance and stamps remittance_at'
);

-- 32. record_dropship_courier_bank_transfer idempotent second call
SELECT is(
  (public.record_dropship_courier_bank_transfer(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    jsonb_build_object('remittance_ref', 'REM-P4-001', 'bank_trx_id', 'TRX-P4-001', 'net_amount', 1885)
  )->>'already_recorded')::boolean,
  true,
  'record_dropship_courier_bank_transfer is idempotent on repeat call'
);

-- 33. transfer_dropship_reseller_profit credits profit and transitions order to reseller_paid
SELECT is(
  (public.transfer_dropship_reseller_profit(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    '{}'::jsonb
  )->>'status'),
  'reseller_paid',
  'transfer_dropship_reseller_profit credits reseller profit and sets status reseller_paid'
);

-- 34. transfer_dropship_reseller_profit idempotent second call
SELECT is(
  (public.transfer_dropship_reseller_profit(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx),
    '{}'::jsonb
  )->>'already_recorded')::boolean,
  true,
  'transfer_dropship_reseller_profit is idempotent on repeat call'
);

-- 35. Confirmed settlement cannot be edited via save_dropship_settlement_draft
SELECT throws_ok(
  format(
    'SELECT public.save_dropship_settlement_draft(%s, %s, jsonb_build_object(''collected_cod_amount'', 1900, ''charge_lines'', ''[]''::jsonb))',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_settle_id FROM pg_temp.ds_ctx)
  ),
  NULL,
  'settlement is confirmed and cannot be edited',
  'save_dropship_settlement_draft rejects editing confirmed settlement'
);

-- 36. transfer_dropship_reseller_profit skips when reseller_profit <= 0
DO $$
BEGIN
  PERFORM public.save_dropship_settlement_draft(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_zero_profit_id FROM pg_temp.ds_ctx),
    jsonb_build_object('collected_cod_amount', 700, 'charge_lines', '[]'::jsonb)
  );
END;
$$;

SELECT is(
  (public.transfer_dropship_reseller_profit(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_zero_profit_id FROM pg_temp.ds_ctx),
    '{}'::jsonb
  )->>'skipped')::boolean,
  true,
  'transfer_dropship_reseller_profit returns skipped=true when reseller_profit <= 0'
);

-- =========================================================================
-- Section 6: mark_dropship_order_returned_from_settlement
-- =========================================================================

-- 37. Rejects empty return_items
SELECT throws_ok(
  format(
    'SELECT public.mark_dropship_order_returned_from_settlement(%s, %s, jsonb_build_object(''return_items'', ''[]''::jsonb))',
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_return_id FROM pg_temp.ds_ctx)
  ),
  NULL,
  'at least one return line with quantity > 0 is required',
  'mark_dropship_order_returned_from_settlement rejects empty return_items'
);

-- 38. Happy path: marks shipped order as returned from settlement
SELECT is(
  (public.mark_dropship_order_returned_from_settlement(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_return_id FROM pg_temp.ds_ctx),
    jsonb_build_object(
      'collected_cod_amount', 0,
      'return_ref', 'RET-P4-001',
      'return_reason_note', 'Customer unreachable',
      'deduct_from_middle_man', false,
      'charge_lines', jsonb_build_array(
        jsonb_build_object('charge_type', 'return', 'amount', 60, 'payer', 'company')
      ),
      'return_items', jsonb_build_array(
        jsonb_build_object(
          'order_item_id', (SELECT order_return_item_id FROM pg_temp.ds_ctx),
          'returned_qty', 2,
          'disposition', 'good'
        )
      )
    )
  )->>'status'),
  'returned',
  'mark_dropship_order_returned_from_settlement transitions shipped order to returned'
);

-- =========================================================================
-- Section 7: create_or_update_courier_remittance_batch & process_courier_bulk_remittance_batch
-- =========================================================================

-- Issue B2B invoice on order_batch_id so it is ready for bulk remittance processing
DO $$
BEGIN
  PERFORM public.issue_dropship_tenant_b2b_invoice(
    (SELECT tenant_id FROM pg_temp.ds_ctx),
    (SELECT order_batch_id FROM pg_temp.ds_ctx),
    false
  );
END;
$$;

-- 39. create_or_update_courier_remittance_batch creates draft batch with matched item
DO $$
DECLARE
  v_res jsonb;
BEGIN
  v_res := public.create_or_update_courier_remittance_batch(
    p_batch_id => NULL,
    p_tenant_id => (SELECT tenant_id FROM pg_temp.ds_ctx),
    p_courier_service_id => (SELECT courier_id FROM pg_temp.ds_ctx),
    p_batch_no => 'BATCH-P4-001',
    p_bank_trx_id => 'BANK-TRX-P4-001',
    p_payment_date => current_date,
    p_gross_cod_amount => 1800.00,
    p_courier_charges_amount => 100.00,
    p_net_deposited_amount => 1700.00,
    p_note => 'Initial draft batch',
    p_items => jsonb_build_array(
      jsonb_build_object(
        'shop_order_id', (SELECT order_batch_id FROM pg_temp.ds_ctx),
        'cod_collected_amount', 1800.00,
        'courier_charge_amount', 100.00,
        'net_remitted_amount', 1700.00
      ),
      jsonb_build_object(
        'shop_order_id', 999999999,
        'cod_collected_amount', 500.00,
        'courier_charge_amount', 50.00,
        'net_remitted_amount', 450.00
      )
    )
  );
  UPDATE pg_temp.ds_ctx SET batch_id = (v_res->>'batch_id')::bigint;
END;
$$;

SELECT is(
  (SELECT count(*)::int FROM public.courier_remittance_items WHERE batch_id = (SELECT batch_id FROM pg_temp.ds_ctx) AND status = 'unmatched'),
  1,
  'create_or_update_courier_remittance_batch flags unknown order as unmatched'
);

-- 40. Update draft batch resyncs items and computes zero variance
SELECT is(
  (public.create_or_update_courier_remittance_batch(
    p_batch_id => (SELECT batch_id FROM pg_temp.ds_ctx),
    p_tenant_id => (SELECT tenant_id FROM pg_temp.ds_ctx),
    p_courier_service_id => (SELECT courier_id FROM pg_temp.ds_ctx),
    p_batch_no => 'BATCH-P4-001',
    p_bank_trx_id => 'BANK-TRX-P4-001',
    p_payment_date => current_date,
    p_gross_cod_amount => 1800.00,
    p_courier_charges_amount => 100.00,
    p_net_deposited_amount => 1700.00,
    p_note => 'Resynced draft batch',
    p_items => jsonb_build_array(
      jsonb_build_object(
        'shop_order_id', (SELECT order_batch_id FROM pg_temp.ds_ctx),
        'cod_collected_amount', 1800.00,
        'courier_charge_amount', 100.00,
        'net_remitted_amount', 1700.00
      )
    )
  )->>'variance_amount')::numeric,
  0.00::numeric,
  'create_or_update_courier_remittance_batch updates draft batch and recalculates variance'
);

-- 41. BUG-HUNT: process_courier_bulk_remittance_batch updates public.bills view directly (paid_amount is non-updatable)
SELECT is(
  (public.process_courier_bulk_remittance_batch((SELECT batch_id FROM pg_temp.ds_ctx))->>'status'),
  'posted',
  'BUG-HUNT: process_courier_bulk_remittance_batch should post batch and settle delivered order'
);

-- =========================================================================
-- Section 8: get_courier_unremitted_financial_summary
-- =========================================================================

-- 42. BUG-HUNT: get_courier_unremitted_financial_summary references dropped public.billing_profile_wallet_ledger
SELECT lives_ok(
  format(
    'SELECT * FROM public.get_courier_unremitted_financial_summary(%s)',
    (SELECT tenant_id FROM pg_temp.ds_ctx)
  ),
  'BUG-HUNT: get_courier_unremitted_financial_summary should return unremitted COD totals without referencing dropped billing_profile_wallet_ledger'
);

SELECT * FROM finish();
ROLLBACK;
