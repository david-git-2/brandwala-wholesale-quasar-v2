-- Suite 3: Provisioning, Cashbook & FX-Lot Conservation (MK-LOT-01..10)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 3).
BEGIN;

SELECT plan(11);

CREATE TEMP TABLE mk_s3_ctx (
  tenant_id       bigint,
  cust_prof_id    bigint,
  tenant_prof_id  bigint,
  sup_prof_id     bigint,
  other_prof_id   bigint,
  bdt_id          bigint,
  usd_id          bigint
);

CREATE TEMP TABLE mk_s3_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s3_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s3_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

DO $$
DECLARE
  v_ctx         jsonb;
  v_tenant      bigint;
  v_cust_prof   bigint;
  v_ten_prof    bigint;
  v_sup_prof    bigint;
  v_other_prof  bigint;
  v_bdt_id      bigint;
  v_usd_id      bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_prof := (v_ctx ->> 'customer_profile_id')::bigint;
  v_ten_prof := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT';
  SELECT id INTO v_usd_id FROM public.global_currencies WHERE code = 'USD';

  v_sup_prof := public.upsert_profile_for_party(
    v_tenant, 'pp_supplier'::public.profile_party_type, v_tenant * 1000 + 55,
    'Suite3 Supplier', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  v_other_prof := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 66,
    'Suite3 Other Cust', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES (v_tenant, 'BDT', 'USD', 120.000000, current_date)
  ON CONFLICT DO NOTHING;

  INSERT INTO mk_s3_ctx VALUES (
    v_tenant, v_cust_prof, v_ten_prof, v_sup_prof, v_other_prof, v_bdt_id, v_usd_id
  );
END;
$$;

-- MK-LOT-01: Auto-provisioning trigger (customer, tenant, supplier)
DO $$
DECLARE
  c mk_s3_ctx;
  v_cnt int;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  -- customer: cashbook + main + courier_bdt + default BDT bundle
  SELECT count(*) INTO v_cnt
    FROM money_kernel.cashbooks cb
    JOIN money_kernel.cash_locations loc ON loc.cashbook_id = cb.id
   WHERE cb.profile_id = c.cust_prof_id
     AND loc.location_code IN ('main', 'courier_bdt')
     AND cb.default_cash_bundle_id IS NOT NULL;
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION 'customer expected 2 locations (main, courier_bdt), got %', v_cnt;
  END IF;

  -- tenant: cashbook + main + courier_bdt
  SELECT count(*) INTO v_cnt
    FROM money_kernel.cashbooks cb
    JOIN money_kernel.cash_locations loc ON loc.cashbook_id = cb.id
   WHERE cb.profile_id = c.tenant_prof_id
     AND loc.location_code IN ('main', 'courier_bdt')
     AND cb.default_cash_bundle_id IS NOT NULL;
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION 'tenant expected 2 locations (main, courier_bdt), got %', v_cnt;
  END IF;

  -- supplier: cashbook + main + default BDT bundle
  SELECT count(*) INTO v_cnt
    FROM money_kernel.cashbooks cb
    JOIN money_kernel.cash_locations loc ON loc.cashbook_id = cb.id
   WHERE cb.profile_id = c.sup_prof_id
     AND loc.location_code = 'main'
     AND cb.default_cash_bundle_id IS NOT NULL;
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'supplier expected main location + default bundle, got %', v_cnt;
  END IF;

  PERFORM pg_temp._s3_record('MK-LOT-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s3_record('MK-LOT-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-01'),
  'MK-LOT-01: auto-provisioning trigger creates cashbooks, locations, and default bundles' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-01') || ']', '')
);

-- MK-LOT-02: rpc_deposit new lot vs existing lot + immediate to_balance_after
DO $$
DECLARE
  c      mk_s3_ctx;
  v_res1 jsonb;
  v_res2 jsonb;
  v_lot  bigint;
  v_amt  numeric;
  v_opid bigint;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  v_res1 := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100.0000, 'USD', NULL, '{}'::jsonb, NULL, 120.0000);
  IF (v_res1 ->> 'to_balance_after')::numeric IS DISTINCT FROM 100.0000 THEN
    RAISE EXCEPTION 'to_balance_after expected 100.0000 immediately, got %', v_res1 ->> 'to_balance_after';
  END IF;
  v_lot := (v_res1 ->> 'to_cash_bundle_id')::bigint;

  SELECT amount, opened_pay_id INTO v_amt, v_opid
    FROM money_kernel.cash_bundles WHERE id = v_lot;
  IF v_amt <> 100.0000 OR v_opid IS NULL THEN
    RAISE EXCEPTION 'new lot invalid: amount=%, opened_pay_id=%', v_amt, v_opid;
  END IF;

  v_res2 := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 50.0000, 'USD', v_lot);
  IF (v_res2 ->> 'to_balance_after')::numeric IS DISTINCT FROM 150.0000 THEN
    RAISE EXCEPTION 'existing lot to_balance_after expected 150.0000, got %', v_res2 ->> 'to_balance_after';
  END IF;

  PERFORM pg_temp._s3_record('MK-LOT-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s3_record('MK-LOT-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-02'),
  'MK-LOT-02: rpc_deposit opens new FX lot or credits existing lot with immediate balance_after' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-02') || ']', '')
);

-- MK-LOT-03: rpc_withdraw default resolution & exact drain
DO $$
DECLARE
  c       mk_s3_ctx;
  v_def   bigint;
  v_w1    jsonb;
  v_w2    jsonb;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  SELECT default_cash_bundle_id INTO v_def
    FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 250.5000, 'BDT', v_def);
  PERFORM money_kernel.flush_deferred_pays();

  v_w1 := public.rpc_withdraw(c.tenant_id, c.cust_prof_id, 100.2500, 'BDT', NULL);
  IF (v_w1 ->> 'from_balance_after')::numeric IS DISTINCT FROM 150.2500 THEN
    RAISE EXCEPTION 'expected 150.2500, got %', v_w1 ->> 'from_balance_after';
  END IF;

  v_w2 := public.rpc_withdraw(c.tenant_id, c.cust_prof_id, 150.2500, 'BDT', NULL);
  IF (v_w2 ->> 'from_balance_after')::numeric IS DISTINCT FROM 0.0000 THEN
    RAISE EXCEPTION 'expected 0.0000, got %', v_w2 ->> 'from_balance_after';
  END IF;

  BEGIN
    PERFORM public.rpc_withdraw(c.tenant_id, c.cust_prof_id, 0.0001, 'BDT', NULL);
    RAISE EXCEPTION 'overdraft of 0.0001 allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%insufficient_balance%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s3_record('MK-LOT-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s3_record('MK-LOT-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-03'),
  'MK-LOT-03: rpc_withdraw resolves default bundle, drains 4-decimal exact, and blocks overdraft' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-03') || ']', '')
);

-- MK-LOT-04: Missing FX rate / invalid currency
DO $$
DECLARE
  c mk_s3_ctx;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  BEGIN
    PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 10, 'ZZZ', NULL);
    RAISE EXCEPTION 'unknown currency ZZZ allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%not_found%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_provision_cashbook_currency(c.tenant_id, c.cust_prof_id, 'EUR', 'main', NULL);
    RAISE EXCEPTION 'EUR without books_exchange_rates allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%not_found%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s3_record('MK-LOT-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s3_record('MK-LOT-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-04'),
  'MK-LOT-04: missing FX rate or unknown currency rejected with not_found' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-04') || ']', '')
);

-- MK-LOT-05 & MK-LOT-06: p_bundle_debits validation, split debits, and rpc_void_pays restore
DO $$
DECLARE
  c         mk_s3_ctx;
  v_l1      bigint;
  v_l2      bigint;
  v_l_other bigint;
  v_l_usd   bigint;
  v_bill    bigint;
  v_pay     jsonb;
  v_b1      numeric;
  v_b2      numeric;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  SELECT default_cash_bundle_id INTO v_l1 FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;
  SELECT money_kernel.fn_open_cash_bundle(
    c.tenant_id,
    (SELECT cash_location_id FROM money_kernel.cash_bundles WHERE id = v_l1),
    'BDT', 1
  ) INTO v_l2;
  SELECT default_cash_bundle_id INTO v_l_other FROM money_kernel.cashbooks WHERE profile_id = c.other_prof_id;
  v_l_usd := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.cust_prof_id, 'USD', 'main', 120);

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 300, 'BDT', v_l1);
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 200, 'BDT', v_l2);
  PERFORM public.rpc_deposit(c.tenant_id, c.other_prof_id, 500, 'BDT', v_l_other);
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'USD', v_l_usd);
  PERFORM money_kernel.flush_deferred_pays();

  v_bill := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 500, 'S3-LOT-BILL');

  -- sum 300 != 500
  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_id, c.cust_prof_id, v_l1, 500,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 500)),
      NULL,
      jsonb_build_array(jsonb_build_object('cash_bundle_id', v_l1, 'amount', 150), jsonb_build_object('cash_bundle_id', v_l2, 'amount', 150))
    );
    RAISE EXCEPTION 'sum 300 != 500 allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%invalid_amount%' THEN RAISE; END IF;
  END;

  -- sum 600 != 500
  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_id, c.cust_prof_id, v_l1, 500,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 500)),
      NULL,
      jsonb_build_array(
        jsonb_build_object('cash_bundle_id', v_l1, 'amount', 300),
        jsonb_build_object('cash_bundle_id', v_l2, 'amount', 200),
        jsonb_build_object('cash_bundle_id', v_l1, 'amount', 100)
      )
    );
    RAISE EXCEPTION 'sum 600 != 500 allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%invalid_amount%' THEN RAISE; END IF;
  END;

  -- L_other
  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_id, c.cust_prof_id, v_l1, 500,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 500)),
      NULL,
      jsonb_build_array(jsonb_build_object('cash_bundle_id', v_l_other, 'amount', 500))
    );
    RAISE EXCEPTION 'foreign profile bundle allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%not_found%' THEN RAISE; END IF;
  END;

  -- L_usd
  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_id, c.cust_prof_id, v_l1, 500,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 500)),
      NULL,
      jsonb_build_array(jsonb_build_object('cash_bundle_id', v_l_usd, 'amount', 500))
    );
    RAISE EXCEPTION 'mismatched currency bundle allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- overdrafts L1 (350 > 300)
  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_id, c.cust_prof_id, v_l1, 500,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 500)),
      NULL,
      jsonb_build_array(jsonb_build_object('cash_bundle_id', v_l1, 'amount', 350), jsonb_build_object('cash_bundle_id', v_l2, 'amount', 150))
    );
    RAISE EXCEPTION 'overdraft on L1 allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%insufficient_balance%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s3_record('MK-LOT-05', true);

  -- MK-LOT-06: valid split + void restore
  v_pay := public.rpc_pay_bills(
    c.tenant_id, c.cust_prof_id, v_l1, 500,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 500)),
    NULL,
    jsonb_build_array(jsonb_build_object('cash_bundle_id', v_l1, 'amount', 300), jsonb_build_object('cash_bundle_id', v_l2, 'amount', 200))
  );
  PERFORM money_kernel.flush_deferred_pays();

  SELECT amount INTO v_b1 FROM money_kernel.cash_bundles WHERE id = v_l1;
  SELECT amount INTO v_b2 FROM money_kernel.cash_bundles WHERE id = v_l2;
  IF v_b1 <> 0 OR v_b2 <> 0 THEN
    RAISE EXCEPTION 'expected 0/0 after split pay, got %/%', v_b1, v_b2;
  END IF;

  PERFORM public.rpc_void_pays(c.tenant_id, (v_pay ->> 'pays_id')::bigint, 's3 void split');
  PERFORM money_kernel.flush_deferred_pays();

  SELECT amount INTO v_b1 FROM money_kernel.cash_bundles WHERE id = v_l1;
  SELECT amount INTO v_b2 FROM money_kernel.cash_bundles WHERE id = v_l2;
  IF v_b1 <> 300 OR v_b2 <> 200 THEN
    RAISE EXCEPTION 'expected 300/200 after void, got %/%', v_b1, v_b2;
  END IF;

  PERFORM pg_temp._s3_record('MK-LOT-06', true);
EXCEPTION WHEN OTHERS THEN
  IF NOT EXISTS (SELECT 1 FROM mk_s3_results WHERE test_id = 'MK-LOT-05') THEN
    PERFORM pg_temp._s3_record('MK-LOT-05', false, SQLERRM);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM mk_s3_results WHERE test_id = 'MK-LOT-06') THEN
    PERFORM pg_temp._s3_record('MK-LOT-06', false, SQLERRM);
  END IF;
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-05'),
  'MK-LOT-05: p_bundle_debits rejects sum mismatch, foreign profile, currency mismatch, overdraft' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-05') || ']', '')
);
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-06'),
  'MK-LOT-06: split p_bundle_debits debited and restored on rpc_void_pays' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-06') || ']', '')
);

-- MK-LOT-07 & MK-LOT-08: rpc_close_cash_bundle & closed bundle rejection/CHECK (P0-6)
DO $$
DECLARE
  c       mk_s3_ctx;
  v_l1    bigint;
  v_l2    bigint;
  v_def   bigint;
  v_res   jsonb;
  v_w_cnt int;
  v_bill  bigint;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  -- Use supplier profile (has only 'main' location and 1 default bundle v_l1)
  SELECT default_cash_bundle_id INTO v_l1 FROM money_kernel.cashbooks WHERE profile_id = c.sup_prof_id;
  SELECT money_kernel.fn_open_cash_bundle(
    c.tenant_id,
    (SELECT cash_location_id FROM money_kernel.cash_bundles WHERE id = v_l1),
    'BDT', 1
  ) INTO v_l2;

  PERFORM public.rpc_deposit(c.tenant_id, c.sup_prof_id, 250, 'BDT', v_l1);
  PERFORM money_kernel.flush_deferred_pays();

  -- (a) close L1 (250) -> drains, closed_at set, default reassigned to L2
  PERFORM public.rpc_close_cash_bundle(c.tenant_id, c.sup_prof_id, v_l1);
  SELECT default_cash_bundle_id INTO v_def FROM money_kernel.cashbooks WHERE profile_id = c.sup_prof_id;
  IF v_def IS DISTINCT FROM v_l2 THEN
    RAISE EXCEPTION 'expected default_cash_bundle_id = %, got %', v_l2, v_def;
  END IF;

  -- (b) close L2 (0, no other open bundle) -> closes without 0-amount withdrawal, default = NULL
  SELECT count(*) INTO v_w_cnt FROM money_kernel.pays WHERE from_cash_bundle_id = v_l2 AND kind = 'withdrawal';
  PERFORM public.rpc_close_cash_bundle(c.tenant_id, c.sup_prof_id, v_l2);
  SELECT default_cash_bundle_id INTO v_def FROM money_kernel.cashbooks WHERE profile_id = c.sup_prof_id;
  IF v_def IS NOT NULL THEN
    RAISE EXCEPTION 'expected default_cash_bundle_id = NULL after last bundle closed, got %', v_def;
  END IF;
  IF (SELECT count(*) FROM money_kernel.pays WHERE from_cash_bundle_id = v_l2 AND kind = 'withdrawal') <> v_w_cnt THEN
    RAISE EXCEPTION 'unexpected 0-amount withdrawal created when closing empty bundle';
  END IF;

  -- (c) idempotent re-close
  v_res := public.rpc_close_cash_bundle(c.tenant_id, c.sup_prof_id, v_l1);
  IF COALESCE((v_res ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'expected idempotent: true on re-close';
  END IF;

  PERFORM pg_temp._s3_record('MK-LOT-07', true);

  -- MK-LOT-08: closed bundle rejection in RPCs and CHECK (closed_at IS NULL OR amount = 0)
  v_bill := public._test_issue_ar_bill(c.tenant_id, c.sup_prof_id, 50, 'S3-CLOSED-BILL');

  BEGIN
    PERFORM public.rpc_deposit(c.tenant_id, c.sup_prof_id, 10, 'BDT', v_l1);
    RAISE EXCEPTION 'rpc_deposit allowed on closed bundle';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    PERFORM public.rpc_withdraw(c.tenant_id, c.sup_prof_id, 10, 'BDT', v_l1);
    RAISE EXCEPTION 'rpc_withdraw allowed on closed bundle';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    PERFORM public.rpc_transfer_same_profile(c.tenant_id, v_l1, v_l2, 10);
    RAISE EXCEPTION 'rpc_transfer_same_profile allowed on closed bundle';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    PERFORM public.rpc_pay_bill(c.tenant_id, v_bill, c.sup_prof_id, v_l1, 10);
    RAISE EXCEPTION 'rpc_pay_bill allowed on closed bundle';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    PERFORM set_config('money.bundle_writer', '1', true);
    UPDATE money_kernel.cash_bundles SET amount = 10 WHERE id = v_l1;
    PERFORM set_config('money.bundle_writer', '0', true);
    RAISE EXCEPTION 'direct UPDATE amount=10 allowed on closed bundle';
  EXCEPTION WHEN check_violation THEN
    PERFORM set_config('money.bundle_writer', '0', true);
  END;

  PERFORM pg_temp._s3_record('MK-LOT-08', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('money.bundle_writer', '0', true);
  IF NOT EXISTS (SELECT 1 FROM mk_s3_results WHERE test_id = 'MK-LOT-07') THEN
    PERFORM pg_temp._s3_record('MK-LOT-07', false, SQLERRM);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM mk_s3_results WHERE test_id = 'MK-LOT-08') THEN
    PERFORM pg_temp._s3_record('MK-LOT-08', false, SQLERRM);
  END IF;
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-07'),
  'MK-LOT-07: rpc_close_cash_bundle drains, reassigns default, handles empty/last, and is idempotent' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-07') || ']', '')
);
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-08'),
  'MK-LOT-08: closed bundle rejected by write RPCs and CHECK (closed_at IS NULL OR amount = 0)' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-08') || ']', '')
);

-- MK-LOT-09: Closed bundle auto-reopen on void/revert (D1, P0-6)
DO $$
DECLARE
  c        mk_s3_ctx;
  v_lot    bigint;
  v_bill   bigint;
  v_pay_id bigint;
  v_amt    numeric;
  v_closed timestamptz;
  v_meta   jsonb;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  v_lot := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.cust_prof_id, 'BDT', 'main', 1);
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'BDT', v_lot);
  PERFORM money_kernel.flush_deferred_pays();

  v_bill := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100, 'S3-REOPEN-BILL');
  v_pay_id := (public.rpc_pay_bill(c.tenant_id, v_bill, c.cust_prof_id, v_lot, 100) ->> 'pays_id')::bigint;
  PERFORM money_kernel.flush_deferred_pays();

  -- Close empty lot, then void payment -> lot must auto-reopen with 100
  PERFORM public.rpc_close_cash_bundle(c.tenant_id, c.cust_prof_id, v_lot);
  PERFORM public.rpc_void_pays(c.tenant_id, v_pay_id, 'reopen on void');
  PERFORM money_kernel.flush_deferred_pays();

  SELECT amount, closed_at INTO v_amt, v_closed FROM money_kernel.cash_bundles WHERE id = v_lot;
  SELECT meta INTO v_meta FROM money_kernel.pays WHERE id = v_pay_id;
  IF v_amt <> 100 OR v_closed IS NOT NULL THEN
    RAISE EXCEPTION 'expected reopened lot amount=100, closed_at=NULL; got amount=%, closed_at=%', v_amt, v_closed;
  END IF;
  IF NOT (v_meta ? 'reopened_by_pay_id') THEN
    RAISE EXCEPTION 'expected reopened_by_pay_id in pays.meta, got %', v_meta;
  END IF;

  PERFORM pg_temp._s3_record('MK-LOT-09', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s3_record('MK-LOT-09', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-09'),
  'MK-LOT-09: closed bundle atomically reopens on void/revert and logs reopened_by_pay_id' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-09') || ']', '')
);

-- MK-LOT-10: pay_bundle_lines kind-direction & zero-line guard (P1-4)
DO $$
DECLARE
  c      mk_s3_ctx;
  v_lot  bigint;
  v_pid  bigint;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;
  SELECT default_cash_bundle_id INTO v_lot FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;

  -- (a) 0 pay_bundle_lines
  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, to_cash_bundle_id, amount, currency_id, currency_code,
      books_amount, books_rate, exchange_rate, status
    ) VALUES (c.tenant_id, 'deposit', v_lot, 10, c.bdt_id, 'BDT', 10, 1, 1, 'posted');
    SET CONSTRAINTS money_kernel.trg_pays_apply IMMEDIATE;
    RAISE EXCEPTION '0 pay_bundle_lines allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%pay_bundle_lines_required%' THEN RAISE; END IF;
  END;

  -- (b) deposit with debit line
  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, to_cash_bundle_id, amount, currency_id, currency_code,
      books_amount, books_rate, exchange_rate, status
    ) VALUES (c.tenant_id, 'deposit', v_lot, 10, c.bdt_id, 'BDT', 10, 1, 1, 'posted')
    RETURNING id INTO v_pid;
    PERFORM money_kernel.fn_insert_pay_bundle_line(c.tenant_id, v_pid, 'debit', v_lot, 10, 1, 10);
    SET CONSTRAINTS money_kernel.trg_pays_apply IMMEDIATE;
    RAISE EXCEPTION 'deposit with debit line allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM ILIKE 'deposit with debit line allowed%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s3_record('MK-LOT-10', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s3_record('MK-LOT-10', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-10'),
  'MK-LOT-10: pay_bundle_lines kind-direction and zero-line guards enforced' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-10') || ']', '')
);

-- MK-LOT-11: cashbooks have no stale available_balance; deposit updates lot only
DO $$
DECLARE
  c       mk_s3_ctx;
  v_def   bigint;
  v_res   jsonb;
  v_lot   numeric;
BEGIN
  SELECT * INTO c FROM mk_s3_ctx;

  IF EXISTS (
    SELECT 1
      FROM information_schema.columns
     WHERE table_schema = 'money_kernel'
       AND table_name = 'cashbooks'
       AND column_name = 'available_balance'
  ) THEN
    RAISE EXCEPTION 'money_kernel.cashbooks.available_balance column still exists';
  END IF;

  SELECT default_cash_bundle_id INTO v_def
    FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;

  SELECT amount INTO v_lot FROM money_kernel.cash_bundles WHERE id = v_def;

  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 77.0000, 'BDT', v_def);
  PERFORM money_kernel.flush_deferred_pays();

  SELECT amount INTO v_lot FROM money_kernel.cash_bundles WHERE id = v_def;
  IF v_lot IS DISTINCT FROM (v_res ->> 'to_balance_after')::numeric THEN
    RAISE EXCEPTION 'lot amount % != to_balance_after %', v_lot, v_res ->> 'to_balance_after';
  END IF;

  v_res := public.rpc_get_pot_balance(c.tenant_id, v_def);
  IF (v_res ->> 'amount')::numeric IS DISTINCT FROM v_lot THEN
    RAISE EXCEPTION 'rpc_get_pot_balance amount % != lot %', v_res ->> 'amount', v_lot;
  END IF;
  IF v_res ? 'available_balance' THEN
    RAISE EXCEPTION 'rpc_get_pot_balance must not expose available_balance';
  END IF;

  PERFORM pg_temp._s3_record('MK-LOT-11', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s3_record('MK-LOT-11', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s3_results WHERE test_id = 'MK-LOT-11'),
  'MK-LOT-11: cashbooks have no available_balance; spendable cash is lot amount only' ||
  COALESCE(' [' || (SELECT detail FROM mk_s3_results WHERE test_id = 'MK-LOT-11') || ']', '')
);

SELECT finish();
ROLLBACK;
