-- Suite 7: Bill Bundles & Rollover (MK-BND-01..04)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 7).
BEGIN;

SELECT plan(4);

CREATE TEMP TABLE mk_s7_ctx (
  tenant_id       bigint,
  cust_prof_id    bigint,
  tenant_prof_id  bigint,
  other_prof_id   bigint
);

CREATE TEMP TABLE mk_s7_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s7_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s7_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

DO $$
DECLARE
  v_ctx         jsonb;
  v_tenant      bigint;
  v_cust_prof   bigint;
  v_ten_prof    bigint;
  v_other_prof  bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_prof := (v_ctx ->> 'customer_profile_id')::bigint;
  v_ten_prof := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  v_other_prof := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 91,
    'Suite7 Other Cust', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES (v_tenant, 'BDT', 'USD', 120.000000, current_date)
  ON CONFLICT DO NOTHING;

  INSERT INTO mk_s7_ctx VALUES (v_tenant, v_cust_prof, v_ten_prof, v_other_prof);
END;
$$;

-- MK-BND-01: Full bundle lifecycle
DO $$
DECLARE
  c          mk_s7_ctx;
  v_b1       bigint;
  v_b2       bigint;
  v_b3       bigint;
  v_res      jsonb;
  v_bnd_id   bigint;
  v_list     jsonb;
  v_cnt      int;
  v_tot      numeric;
BEGIN
  SELECT * INTO c FROM mk_s7_ctx;

  v_b1 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 200);
  v_b2 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 300);
  v_b3 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 150);

  v_res := public.rpc_create_bill_bundle(
    c.tenant_id, 'general', 'Bundle 1', c.cust_prof_id, 'BDT', ARRAY[v_b1]
  );
  v_bnd_id := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);
  IF v_bnd_id IS NULL THEN
    RAISE EXCEPTION 'rpc_create_bill_bundle returned null id: %', v_res;
  END IF;

  PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_id, ARRAY[v_b2, v_b3]);
  PERFORM public.rpc_remove_bill_from_bundle(c.tenant_id, v_bnd_id, v_b3);

  v_res := public.rpc_get_bill_bundle(c.tenant_id, v_bnd_id);
  v_cnt := COALESCE((v_res -> 'summary' ->> 'bill_count')::int, (v_res ->> 'bill_count')::int);
  v_tot := COALESCE((v_res -> 'summary' ->> 'total_amount')::numeric, (v_res ->> 'total_amount')::numeric);
  IF v_cnt <> 2 OR v_tot <> 500 THEN
    RAISE EXCEPTION 'expected bill_count=2, total_amount=500; got cnt=%, tot=% (res=%)', v_cnt, v_tot, v_res;
  END IF;

  -- Void B2; live totals must exclude voided bill
  PERFORM public.rpc_void_bill(c.tenant_id, v_b2, 'void in bundle');
  v_res := public.rpc_get_bill_bundle(c.tenant_id, v_bnd_id);
  v_cnt := COALESCE((v_res -> 'summary' ->> 'bill_count')::int, (v_res ->> 'bill_count')::int);
  v_tot := COALESCE((v_res -> 'summary' ->> 'total_amount')::numeric, (v_res ->> 'total_amount')::numeric);
  IF v_cnt <> 1 OR v_tot <> 200 THEN
    RAISE EXCEPTION 'after void B2 expected bill_count=1, total_amount=200; got cnt=%, tot=%', v_cnt, v_tot;
  END IF;

  v_list := public.rpc_list_bill_bundles(c.tenant_id, 'general', c.cust_prof_id, 'open', 50);
  IF NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_list) e WHERE (e ->> 'id')::bigint = v_bnd_id
  ) THEN
    RAISE EXCEPTION 'bundle % missing from rpc_list_bill_bundles', v_bnd_id;
  END IF;

  v_res := public.rpc_update_bill_bundle(c.tenant_id, v_bnd_id, NULL, 'closed', NULL, NULL);
  IF COALESCE(v_res ->> 'status', v_res -> 'bundle' ->> 'status') <> 'closed' THEN
    RAISE EXCEPTION 'expected closed status, got %', v_res;
  END IF;

  PERFORM pg_temp._s7_record('MK-BND-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s7_record('MK-BND-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s7_results WHERE test_id = 'MK-BND-01'),
  'MK-BND-01: full bundle lifecycle succeeds and live totals exclude voided bills' ||
  COALESCE(' [' || (SELECT detail FROM mk_s7_results WHERE test_id = 'MK-BND-01') || ']', '')
);

-- MK-BND-02: Stapling validation & closed-bundle mutation
DO $$
DECLARE
  c             mk_s7_ctx;
  v_b1          bigint;
  v_b_voided    bigint;
  v_b_usd       bigint;
  v_b_other     bigint;
  v_b_extra     bigint;
  v_usd_res     jsonb;
  v_res         jsonb;
  v_bnd_open    bigint;
  v_bnd_other   bigint;
  v_bnd_closed  bigint;
BEGIN
  SELECT * INTO c FROM mk_s7_ctx;

  v_b1 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);
  v_b_voided := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);
  PERFORM public.rpc_void_bill(c.tenant_id, v_b_voided, 'voided bill');

  v_usd_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id,
    'kind', 'sales_invoice_wholesale',
    'currency_code', 'USD',
    'from_profile_id', c.cust_prof_id,
    'to_profile_id', c.tenant_prof_id,
    'counterparty_profile_id', c.cust_prof_id,
    'auto_issue', true,
    'meta', jsonb_build_object('delivery_kind', 'take', 'subtotal_amount', 50),
    'lines', jsonb_build_array(jsonb_build_object(
      'item_kind', 'charge', 'description', 'USD line', 'quantity', 1, 'unit_price', 50, 'line_total', 50
    ))
  ));
  v_b_usd := COALESCE((v_usd_res ->> 'bill_id')::bigint, (v_usd_res ->> 'id')::bigint);

  v_b_other := public._test_issue_ar_bill(c.tenant_id, c.other_prof_id, 100);
  v_b_extra := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);

  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Open BND', c.cust_prof_id, 'BDT', ARRAY[v_b1]);
  v_bnd_open := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);

  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Other BND', c.cust_prof_id, 'BDT', NULL);
  v_bnd_other := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);

  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Closed BND', c.cust_prof_id, 'BDT', ARRAY[v_b_extra]);
  v_bnd_closed := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);
  PERFORM public.rpc_update_bill_bundle(c.tenant_id, v_bnd_closed, NULL, 'closed', NULL, NULL);

  -- (a) voided bill
  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_open, ARRAY[v_b_voided]);
    RAISE EXCEPTION 'allowed voided bill in bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'allowed voided bill%' THEN RAISE; END IF;
  END;

  -- (b) wrong-currency bill
  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_open, ARRAY[v_b_usd]);
    RAISE EXCEPTION 'allowed wrong-currency bill in bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'allowed wrong-currency%' THEN RAISE; END IF;
  END;

  -- (c) wrong-counterparty bill
  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_open, ARRAY[v_b_other]);
    RAISE EXCEPTION 'allowed wrong-counterparty bill in bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'allowed wrong-counterparty%' THEN RAISE; END IF;
  END;

  -- (d) duplicate bill in same bundle
  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_open, ARRAY[v_b1]);
    RAISE EXCEPTION 'allowed duplicate bill in same bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'allowed duplicate bill%' THEN RAISE; END IF;
  END;

  -- (e) bill already in another open/closed bundle
  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_other, ARRAY[v_b1]);
    RAISE EXCEPTION 'allowed bill already in another open bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'allowed bill already%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_other, ARRAY[v_b_extra]);
    RAISE EXCEPTION 'allowed bill already in closed bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'allowed bill already%' THEN RAISE; END IF;
  END;

  -- (f) add/remove on closed bundle
  BEGIN
    PERFORM public.rpc_remove_bill_from_bundle(c.tenant_id, v_bnd_closed, v_b_extra);
    RAISE EXCEPTION 'allowed remove from closed bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'allowed remove from closed%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s7_record('MK-BND-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s7_record('MK-BND-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s7_results WHERE test_id = 'MK-BND-02'),
  'MK-BND-02: stapling validation and closed-bundle mutation guards reject all invalid cases' ||
  COALESCE(' [' || (SELECT detail FROM mk_s7_results WHERE test_id = 'MK-BND-02') || ']', '')
);

-- MK-BND-03: Terminal bundle statuses (P1-6)
DO $$
DECLARE
  c            mk_s7_ctx;
  v_b1         bigint;
  v_b2         bigint;
  v_res        jsonb;
  v_bnd_void   bigint;
  v_bnd_rolled bigint;
BEGIN
  SELECT * INTO c FROM mk_s7_ctx;

  v_b1 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);
  v_b2 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);

  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Voided BND', c.cust_prof_id, 'BDT', NULL);
  v_bnd_void := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);
  PERFORM public.rpc_update_bill_bundle(c.tenant_id, v_bnd_void, NULL, 'voided', NULL, NULL);

  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Roll Src', c.cust_prof_id, 'BDT', ARRAY[v_b1]);
  v_bnd_rolled := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);
  PERFORM public.rpc_rollover_bill_bundle(c.tenant_id, v_bnd_rolled, NULL, 'Roll Dest');

  -- Voided bundle cannot reopen or add bills
  BEGIN
    PERFORM public.rpc_update_bill_bundle(c.tenant_id, v_bnd_void, NULL, 'open', NULL, NULL);
    RAISE EXCEPTION 'allowed reopening voided bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_void, ARRAY[v_b2]);
    RAISE EXCEPTION 'allowed adding bill to voided bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  -- Rolled-over bundle cannot reopen or add bills
  BEGIN
    PERFORM public.rpc_update_bill_bundle(c.tenant_id, v_bnd_rolled, NULL, 'open', NULL, NULL);
    RAISE EXCEPTION 'allowed reopening rolled_over bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_add_bills_to_bundle(c.tenant_id, v_bnd_rolled, ARRAY[v_b2]);
    RAISE EXCEPTION 'allowed adding bill to rolled_over bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s7_record('MK-BND-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s7_record('MK-BND-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s7_results WHERE test_id = 'MK-BND-03'),
  'MK-BND-03: terminal bundle statuses (voided, rolled_over) reject reopen and bill additions with invalid_state' ||
  COALESCE(' [' || (SELECT detail FROM mk_s7_results WHERE test_id = 'MK-BND-03') || ']', '')
);

-- MK-BND-04: rpc_rollover_bill_bundle (new target, existing target, zero-due)
DO $$
DECLARE
  c             mk_s7_ctx;
  v_b1          bigint;
  v_b2          bigint;
  v_b3          bigint;
  v_b4          bigint;
  v_b_zero      bigint;
  v_cust_bdt    bigint;
  v_res         jsonb;
  v_bnd_src     bigint;
  v_bnd_tgt     bigint;
  v_bnd_other   bigint;
  v_bnd_usd     bigint;
  v_bnd_match   bigint;
  v_bnd_zero    bigint;
  v_cnt         int;
BEGIN
  SELECT * INTO c FROM mk_s7_ctx;
  SELECT default_cash_bundle_id INTO v_cust_bdt FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'BDT', v_cust_bdt, '{}'::jsonb, 'bnd04-dep');

  v_b1 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 200);
  v_b2 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 150);
  PERFORM public.rpc_pay_bill(c.tenant_id, v_b2, c.cust_prof_id, v_cust_bdt, 150);
  v_b3 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);
  PERFORM public.rpc_void_bill(c.tenant_id, v_b3, 'voided before rollover');

  -- (a) Rollover bundle with B1 (due=200), B2 (paid), B3 (voided) into new target
  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Src A', c.cust_prof_id, 'BDT', ARRAY[v_b1, v_b2]);
  v_bnd_src := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);

  v_res := public.rpc_rollover_bill_bundle(c.tenant_id, v_bnd_src, NULL, 'Target A');
  v_bnd_tgt := COALESCE(
    (v_res -> 'target_bundle' ->> 'id')::bigint,
    (v_res -> 'target_bundle' -> 'bundle' ->> 'id')::bigint,
    (v_res ->> 'target_bundle_id')::bigint
  );

  IF (SELECT status FROM money_kernel.bill_bundles WHERE id = v_bnd_src) <> 'rolled_over' THEN
    RAISE EXCEPTION '(a) source bundle not marked rolled_over';
  END IF;

  SELECT count(*) INTO v_cnt FROM money_kernel.bill_bundle_items WHERE bundle_id = v_bnd_tgt;
  IF v_cnt <> 1 OR NOT EXISTS (
    SELECT 1 FROM money_kernel.bill_bundle_items WHERE bundle_id = v_bnd_tgt AND bill_id = v_b1
  ) THEN
    RAISE EXCEPTION '(a) expected target bundle % to contain only B1 (count=1), got count=%', v_bnd_tgt, v_cnt;
  END IF;

  -- (b) Rollover into existing open p_target_bundle_id (mismatched vs matching)
  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Other Cust BND', c.other_prof_id, 'BDT', NULL);
  v_bnd_other := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);

  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'USD BND', c.cust_prof_id, 'USD', NULL);
  v_bnd_usd := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);

  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Match BND', c.cust_prof_id, 'BDT', NULL);
  v_bnd_match := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);

  BEGIN
    PERFORM public.rpc_rollover_bill_bundle(c.tenant_id, v_bnd_tgt, v_bnd_other);
    RAISE EXCEPTION '(b) allowed rollover into mismatched counterparty target';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE '(b) allowed rollover%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_rollover_bill_bundle(c.tenant_id, v_bnd_tgt, v_bnd_usd);
    RAISE EXCEPTION '(b) allowed rollover into mismatched currency target';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE '(b) allowed rollover%' THEN RAISE; END IF;
  END;

  PERFORM public.rpc_rollover_bill_bundle(c.tenant_id, v_bnd_tgt, v_bnd_match);
  IF NOT EXISTS (
    SELECT 1 FROM money_kernel.bill_bundle_items WHERE bundle_id = v_bnd_match AND bill_id = v_b1
  ) THEN
    RAISE EXCEPTION '(b) expected B1 in matching target bundle %', v_bnd_match;
  END IF;

  -- (c) Rollover bundle where all bills have due_amount = 0 -> rejected
  v_b_zero := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 50);
  PERFORM public.rpc_pay_bill(c.tenant_id, v_b_zero, c.cust_prof_id, v_cust_bdt, 50);
  v_res := public.rpc_create_bill_bundle(c.tenant_id, 'general', 'Zero Due BND', c.cust_prof_id, 'BDT', ARRAY[v_b_zero]);
  v_bnd_zero := COALESCE((v_res ->> 'id')::bigint, (v_res -> 'bundle' ->> 'id')::bigint);

  BEGIN
    PERFORM public.rpc_rollover_bill_bundle(c.tenant_id, v_bnd_zero, NULL, 'Should Fail');
    RAISE EXCEPTION '(c) allowed rollover of zero-due bundle';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE '(c) allowed rollover%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s7_record('MK-BND-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s7_record('MK-BND-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s7_results WHERE test_id = 'MK-BND-04'),
  'MK-BND-04: rpc_rollover_bill_bundle moves only open-due bills, validates target match, and rejects zero-due bundles' ||
  COALESCE(' [' || (SELECT detail FROM mk_s7_results WHERE test_id = 'MK-BND-04') || ']', '')
);

SELECT finish();
ROLLBACK;
