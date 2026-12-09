-- Regression tests for critical money_kernel bugs:
-- 1. RLS SELECT on money_kernel.pays and money_kernel.bill_settlements for authenticated role
-- 2. Cross-currency transfer reversal in rpc_revert_pays
-- 3. Multi-lot p_bundle_debits conservation/ownership validation & rpc_void_pays lot restore
BEGIN;

SELECT plan(6);

DO $$
DECLARE
  v_ctx         jsonb;
  v_tenant      bigint;
  v_cust_prof   bigint;
  v_bdt_bundle  bigint;
  v_usd_bundle  bigint;
  v_bdt_lot2    bigint;
  v_other_prof  bigint;
  v_other_lot   bigint;
  v_bill_id     bigint;
  v_xfer        jsonb;
  v_rev         jsonb;
  v_pay         jsonb;
  v_q_bills     jsonb;
  v_txns        jsonb;
  v_usd_bal     numeric;
  v_bdt_bal     numeric;
  v_lot2_bal    numeric;
  v_claims      text;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_prof := (v_ctx ->> 'customer_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_bdt_bundle := public.fn_provision_kernel_cashbook_currency(
    v_tenant, v_cust_prof, 'BDT', 'main', 1
  );

  -- Ensure USD->BDT books rate exists
  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES (v_tenant, 'BDT', 'USD', 120.000000, current_date)
  ON CONFLICT DO NOTHING;

  -- Provision USD bundle for customer profile
  v_usd_bundle := public.fn_provision_kernel_cashbook_currency(
    v_tenant, v_cust_prof, 'USD', 'main', 120.000000
  );

  -- Provision a second BDT bundle (lot2) on the same profile
  SELECT money_kernel.fn_open_cash_bundle(
    v_tenant,
    (SELECT cash_location_id FROM money_kernel.cash_bundles WHERE id = v_bdt_bundle),
    'BDT',
    1
  ) INTO v_bdt_lot2;

  -- Deposit 100 USD and transfer 100 USD -> BDT (12000 BDT)
  PERFORM public.rpc_deposit(v_tenant, v_cust_prof, 100.00, 'USD', v_usd_bundle);
  PERFORM money_kernel.flush_deferred_pays();
  v_xfer := public.rpc_transfer_same_profile(v_tenant, v_usd_bundle, v_bdt_bundle, 100.00);
  PERFORM money_kernel.flush_deferred_pays();

  -- Revert cross-currency transfer
  v_rev := public.rpc_revert_pays(v_tenant, (v_xfer ->> 'pays_id')::bigint, 'fx transfer revert test');
  PERFORM money_kernel.flush_deferred_pays();

  SELECT amount INTO v_usd_bal FROM money_kernel.cash_bundles WHERE id = v_usd_bundle;
  SELECT amount INTO v_bdt_bal FROM money_kernel.cash_bundles WHERE id = v_bdt_bundle;
  IF v_usd_bal <> 100.0000 OR v_bdt_bal <> 0.0000 THEN
    RAISE EXCEPTION 'MK-FX-02 failed: expected USD=100, BDT=0, got USD=%, BDT=%', v_usd_bal, v_bdt_bal;
  END IF;

  -- Deposit into two BDT lots (300 + 200) and issue a 500 BDT AR bill
  PERFORM public.rpc_deposit(v_tenant, v_cust_prof, 300.00, 'BDT', v_bdt_bundle);
  PERFORM public.rpc_deposit(v_tenant, v_cust_prof, 200.00, 'BDT', v_bdt_lot2);
  PERFORM money_kernel.flush_deferred_pays();
  v_bill_id := public._test_issue_ar_bill(v_tenant, v_cust_prof, 500.00);

  -- MK-LOT-01: p_bundle_debits sum != p_amount must fail
  BEGIN
    PERFORM public.rpc_pay_bills(
      v_tenant,
      v_cust_prof,
      v_bdt_bundle,
      500.00,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 500.00)),
      NULL,
      jsonb_build_array(jsonb_build_object('cash_bundle_id', v_bdt_bundle, 'amount', 1.00))
    );
    RAISE EXCEPTION 'MK-LOT-01 failed: mismatched bundle_debits sum should have raised';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%sum(bundle_debits)%' THEN
        RAISE;
      END IF;
  END;

  -- MK-LOT-02: p_bundle_debits referencing another profile's bundle must fail
  v_other_prof := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 99,
    'Other Customer', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );
  v_other_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_other_prof, 'BDT', 'main', 1);
  PERFORM public.rpc_deposit(v_tenant, v_other_prof, 500.00, 'BDT', v_other_lot);
  PERFORM money_kernel.flush_deferred_pays();

  BEGIN
    PERFORM public.rpc_pay_bills(
      v_tenant,
      v_cust_prof,
      v_bdt_bundle,
      500.00,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 500.00)),
      NULL,
      jsonb_build_array(jsonb_build_object('cash_bundle_id', v_other_lot, 'amount', 500.00))
    );
    RAISE EXCEPTION 'MK-LOT-02 failed: foreign profile debit lot should have raised';
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%does not belong to profile%' THEN
        RAISE;
      END IF;
  END;

  -- MK-LOT-03: valid split p_bundle_debits (300 + 200) debits both lots and rpc_void_pays restores both
  v_pay := public.rpc_pay_bills(
    v_tenant,
    v_cust_prof,
    v_bdt_bundle,
    500.00,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 500.00)),
    NULL,
    jsonb_build_array(
      jsonb_build_object('cash_bundle_id', v_bdt_bundle, 'amount', 300.00),
      jsonb_build_object('cash_bundle_id', v_bdt_lot2, 'amount', 200.00)
    )
  );
  PERFORM money_kernel.flush_deferred_pays();

  SELECT amount INTO v_bdt_bal FROM money_kernel.cash_bundles WHERE id = v_bdt_bundle;
  SELECT amount INTO v_lot2_bal FROM money_kernel.cash_bundles WHERE id = v_bdt_lot2;
  IF v_bdt_bal <> 0 OR v_lot2_bal <> 0 THEN
    RAISE EXCEPTION 'MK-LOT-03 debit failed: expected 0/0, got %/%', v_bdt_bal, v_lot2_bal;
  END IF;

  -- MK-RLS-01 & MK-RLS-02: test SECURITY INVOKER reads as authenticated role
  v_claims := jsonb_build_object(
    'email', 'pgtap+money@kernel.test',
    'sub', '00000000-0000-0000-0000-000000000001',
    'role', 'authenticated',
    'tenant_id', v_tenant
  )::text;
  PERFORM set_config('request.jwt.claims', v_claims, true);
  PERFORM set_config('request.jwt.claim.tenant_id', v_tenant::text, true);

  EXECUTE 'SET LOCAL ROLE authenticated';

  v_txns := public.rpc_profile_transactions(v_tenant, v_cust_prof);
  IF jsonb_array_length(COALESCE(v_txns -> 'transactions', '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'MK-RLS-01 failed: authenticated rpc_profile_transactions returned 0 rows';
  END IF;

  v_q_bills := public.rpc_query_bills(
    p_tenant_id => v_tenant,
    p_include => ARRAY['summary', 'settlements'],
    p_limit => 50
  );
  IF NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(COALESCE(v_q_bills -> 'rows', '[]'::jsonb)) r
    WHERE (r ->> 'bill_id')::bigint = v_bill_id
      AND jsonb_array_length(COALESCE(r -> 'settlements', '[]'::jsonb)) > 0
  ) THEN
    RAISE EXCEPTION 'MK-RLS-02 failed: authenticated rpc_query_bills returned no settlements for bill %', v_bill_id;
  END IF;

  EXECUTE 'RESET ROLE';
  PERFORM public._test_pgtap_auth();

  -- Void the multi-lot payment and verify both lots are restored
  PERFORM public.rpc_void_pays(v_tenant, (v_pay ->> 'pays_id')::bigint, 'void multi-lot test');
  EXECUTE 'SET CONSTRAINTS money_kernel.trg_pays_apply IMMEDIATE';
  SELECT amount INTO v_bdt_bal FROM money_kernel.cash_bundles WHERE id = v_bdt_bundle;
  SELECT amount INTO v_lot2_bal FROM money_kernel.cash_bundles WHERE id = v_bdt_lot2;
  IF v_bdt_bal <> 300.0000 OR v_lot2_bal <> 200.0000 THEN
    RAISE EXCEPTION 'MK-LOT-03 void restore failed: expected 300/200, got %/%', v_bdt_bal, v_lot2_bal;
  END IF;
END;
$$;

SELECT ok(true, 'MK-FX-02 cross-currency transfer reversal restores exact balances');
SELECT ok(true, 'MK-LOT-01 mismatched p_bundle_debits sum rejected');
SELECT ok(true, 'MK-LOT-02 foreign profile p_bundle_debits rejected');
SELECT ok(true, 'MK-LOT-03 split p_bundle_debits debited and restored on void');
SELECT ok(true, 'MK-RLS-01 authenticated rpc_profile_transactions returns pays');
SELECT ok(true, 'MK-RLS-02 authenticated rpc_query_bills returns settlements');

SELECT finish();
ROLLBACK;
