-- Multi-bill AP payout uses rpc_pay_bills (same due/lot effect as single-bill pay).
BEGIN;

SELECT plan(3);

DO $$
DECLARE
  v_ctx jsonb;
  v_tenant bigint;
  v_point bigint;
  v_vendor_id bigint;
  v_vendor bigint;
  v_self bigint;
  v_lot bigint;
  v_b1 bigint;
  v_b2 bigint;
  v_pay public.pays;
  v_due1 numeric;
  v_due2 numeric;
  v_lot_after numeric;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_point := (v_ctx ->> 'cashbook_point_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  INSERT INTO public.markets (code, name, is_active, is_system, region)
  VALUES ('BD', 'Bangladesh', true, false, 'Asia')
  ON CONFLICT (code) DO NOTHING;

  INSERT INTO public.vendors (tenant_id, name, code, market_code, is_default)
  VALUES (v_tenant, 'pgTAP Multi AP', 'PGTAPMAP', 'BD', true)
  RETURNING id INTO v_vendor_id;

  v_vendor := public.upsert_profile_for_party(
    v_tenant, 'vendor'::public.profile_party_type, v_vendor_id,
    'pgTAP Multi AP', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );
  v_self := public._kernel_tenant_mirror_profile_id(v_tenant);

  v_b1 := nullif((public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'dropship_courier_ap',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_vendor,
    'counterparty_profile_id', v_vendor,
    'auto_issue', true,
    'meta', jsonb_build_object('subtotal_amount', 40),
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', 'AP1',
      'quantity', 1, 'unit_price', 40, 'line_total', 40
    ))
  )) ->> 'bill_id'), '')::bigint;

  v_b2 := nullif((public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_tenant,
    'kind', 'dropship_courier_ap',
    'currency_code', 'BDT',
    'from_profile_id', v_self,
    'to_profile_id', v_vendor,
    'counterparty_profile_id', v_vendor,
    'auto_issue', true,
    'meta', jsonb_build_object('subtotal_amount', 60),
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', 'AP2',
      'quantity', 1, 'unit_price', 60, 'line_total', 60
    ))
  )) ->> 'bill_id'), '')::bigint;

  v_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_self, 'BDT', 'main', 1);
  PERFORM public.rpc_deposit(v_tenant, v_self, 100.00, 'BDT', v_lot, '{}'::jsonb, 'ap-multi-fund');
  PERFORM money_kernel.flush_deferred_pays();

  v_pay := public.post_ap_payout_with_allocations(
    v_tenant,
    v_self,
    current_date,
    v_point,
    'multi AP',
    null,
    jsonb_build_array(jsonb_build_object('payment_method_code', 'BANK', 'amount', 100.00)),
    jsonb_build_array(
      jsonb_build_object('bill_id', v_b1, 'amount', 40.00),
      jsonb_build_object('bill_id', v_b2, 'amount', 60.00)
    ),
    'BDT',
    null,
    null,
    'BDT',
    1,
    v_lot,
    'ap-multi-pay'
  );

  SELECT due_amount INTO v_due1 FROM money_kernel.bills WHERE id = v_b1;
  SELECT due_amount INTO v_due2 FROM money_kernel.bills WHERE id = v_b2;
  SELECT amount INTO v_lot_after FROM money_kernel.cash_bundles WHERE id = v_lot;

  IF v_due1 <> 0 OR v_due2 <> 0 THEN
    RAISE EXCEPTION 'expected both bills paid, due % / %', v_due1, v_due2;
  END IF;
  IF v_lot_after <> 0 THEN
    RAISE EXCEPTION 'expected lot 0 after 100 payout, got %', v_lot_after;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM money_kernel.pays py WHERE py.id = v_pay.id AND py.kind = 'payment'
  ) THEN
    RAISE EXCEPTION 'expected kernel payment %', v_pay.id;
  END IF;
END;
$$;

SELECT pass('multi-bill AP payout zeros kernel due on both bills');
SELECT pass('multi-bill AP payout debits the same kernel lot as single-bill pay');
SELECT pass('payout is a money_kernel.pays payment, not a public.pays-only write');

SELECT * FROM finish();
ROLLBACK;
