-- Suite 4: Transfers, FX Rates & Reversals (MK-FX-01..09)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 4).
BEGIN;

SELECT plan(9);

CREATE TEMP TABLE mk_s4_ctx (
  tenant_id       bigint,
  cust_prof_id    bigint,
  tenant_prof_id  bigint,
  other_prof_id   bigint,
  bdt_id          bigint,
  usd_id          bigint,
  eur_id          bigint
);

CREATE TEMP TABLE mk_s4_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s4_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s4_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

DO $$
DECLARE
  v_ctx         jsonb;
  v_tenant      bigint;
  v_cust_prof   bigint;
  v_ten_prof    bigint;
  v_other_prof  bigint;
  v_bdt_id      bigint;
  v_usd_id      bigint;
  v_eur_id      bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_prof := (v_ctx ->> 'customer_profile_id')::bigint;
  v_ten_prof := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT';
  SELECT id INTO v_usd_id FROM public.global_currencies WHERE code = 'USD';
  SELECT id INTO v_eur_id FROM public.global_currencies WHERE code = 'EUR';
  IF v_eur_id IS NULL THEN
    INSERT INTO public.global_currencies (code, name, symbol, is_active)
    VALUES ('EUR', 'Euro', '€', true)
    ON CONFLICT (code) DO UPDATE SET is_active = true
    RETURNING id INTO v_eur_id;
  END IF;

  v_other_prof := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 88,
    'Suite4 Other Cust', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES
    (v_tenant, 'BDT', 'USD', 120.000000, current_date),
    (v_tenant, 'BDT', 'EUR', 130.000000, current_date)
  ON CONFLICT DO NOTHING;

  INSERT INTO mk_s4_ctx VALUES (
    v_tenant, v_cust_prof, v_ten_prof, v_other_prof, v_bdt_id, v_usd_id, v_eur_id
  );
END;
$$;

-- MK-FX-01: Same-profile & P2P transfers (same & cross currency)
DO $$
DECLARE
  c             mk_s4_ctx;
  v_main_bdt    bigint;
  v_courier_bdt bigint;
  v_usd_a       bigint;
  v_eur_b       bigint;
  v_res         jsonb;
  v_pid         bigint;
  v_ex_rate     numeric;
  v_to_amt      numeric;
  v_debit_amt   numeric;
  v_credit_amt  numeric;
  v_bal_main    numeric;
  v_bal_cour    numeric;
  v_bal_eur     numeric;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;

  SELECT cb.default_cash_bundle_id INTO v_main_bdt
    FROM money_kernel.cashbooks cb WHERE cb.profile_id = c.cust_prof_id;

  SELECT b.id INTO v_courier_bdt
    FROM money_kernel.cash_bundles b
    JOIN money_kernel.cash_locations loc ON loc.id = b.cash_location_id
    JOIN money_kernel.cashbooks cb ON cb.id = loc.cashbook_id
   WHERE cb.profile_id = c.cust_prof_id
     AND loc.location_code = 'courier_bdt'
     AND b.currency_code = 'BDT'
     AND b.closed_at IS NULL
   LIMIT 1;

  IF v_courier_bdt IS NULL THEN
    v_res := public.rpc_provision_cashbook_currency(c.tenant_id, c.cust_prof_id, 'BDT', 'courier_bdt', NULL);
    v_courier_bdt := (v_res ->> 'cash_bundle_id')::bigint;
  END IF;

  -- (a) BDT -> BDT same-profile ('main' -> 'courier_bdt')
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'BDT', v_main_bdt, '{}'::jsonb, 'fx01-dep-bdt');
  v_res := public.rpc_transfer_same_profile(c.tenant_id, v_main_bdt, v_courier_bdt, 200, '{}'::jsonb, 'fx01-bdt-bdt');
  v_pid := (v_res ->> 'pays_id')::bigint;

  SELECT amount INTO v_bal_main FROM money_kernel.cash_bundles WHERE id = v_main_bdt;
  SELECT amount INTO v_bal_cour FROM money_kernel.cash_bundles WHERE id = v_courier_bdt;
  IF v_bal_main <> 300 OR v_bal_cour <> 200 THEN
    RAISE EXCEPTION '(a) BDT->BDT expected main=300, courier=200; got main=%, courier=%', v_bal_main, v_bal_cour;
  END IF;

  -- (b) USD -> BDT same-profile (100 USD @ 120 -> 12,000 BDT)
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'USD', NULL, '{}'::jsonb, 'fx01-dep-usd1', 120);
  v_usd_a := (v_res ->> 'to_cash_bundle_id')::bigint;

  v_res := public.rpc_transfer_same_profile(c.tenant_id, v_usd_a, v_main_bdt, 100, '{}'::jsonb, 'fx01-usd-bdt');
  v_pid := (v_res ->> 'pays_id')::bigint;

  SELECT amount INTO v_bal_main FROM money_kernel.cash_bundles WHERE id = v_main_bdt;
  IF v_bal_main <> 12300 THEN
    RAISE EXCEPTION '(b) USD->BDT expected main=12300, got %', v_bal_main;
  END IF;

  SELECT amount INTO v_debit_amt FROM money_kernel.pay_bundle_lines WHERE pays_id = v_pid AND direction = 'debit';
  SELECT amount INTO v_credit_amt FROM money_kernel.pay_bundle_lines WHERE pays_id = v_pid AND direction = 'credit';
  IF v_debit_amt <> 100 OR v_credit_amt <> 12000 THEN
    RAISE EXCEPTION '(b) leg amounts expected debit=100, credit=12000; got debit=%, credit=%', v_debit_amt, v_credit_amt;
  END IF;

  -- (c) P2P Profile A -> Profile B (USD -> EUR via BDT pivot)
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'USD', v_usd_a, '{}'::jsonb, 'fx01-dep-usd2');
  v_res := public.rpc_provision_cashbook_currency(c.tenant_id, c.other_prof_id, 'EUR', 'main', NULL);
  v_eur_b := (v_res ->> 'cash_bundle_id')::bigint;

  v_ex_rate := money_kernel.fn_resolve_transfer_rate('USD', 'EUR', c.tenant_id);
  IF v_ex_rate <> round(120.0 / 130.0, 6) THEN
    RAISE EXCEPTION '(c) fn_resolve_transfer_rate expected %, got %', round(120.0 / 130.0, 6), v_ex_rate;
  END IF;

  v_res := public.rpc_transfer_p2p(c.tenant_id, v_usd_a, v_eur_b, 100, '{}'::jsonb, 'fx01-p2p-usd-eur');
  v_pid := (v_res ->> 'pays_id')::bigint;
  v_to_amt := round(100 * v_ex_rate, 4);

  SELECT amount INTO v_bal_eur FROM money_kernel.cash_bundles WHERE id = v_eur_b;
  IF v_bal_eur <> v_to_amt THEN
    RAISE EXCEPTION '(c) P2P EUR balance expected %, got %', v_to_amt, v_bal_eur;
  END IF;

  SELECT amount INTO v_debit_amt FROM money_kernel.pay_bundle_lines WHERE pays_id = v_pid AND direction = 'debit';
  SELECT amount INTO v_credit_amt FROM money_kernel.pay_bundle_lines WHERE pays_id = v_pid AND direction = 'credit';
  IF v_debit_amt <> 100 OR v_credit_amt <> v_to_amt THEN
    RAISE EXCEPTION '(c) P2P leg amounts expected debit=100, credit=%; got debit=%, credit=%', v_to_amt, v_debit_amt, v_credit_amt;
  END IF;

  PERFORM pg_temp._s4_record('MK-FX-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-01'),
  'MK-FX-01: same-profile and P2P transfers (same & cross currency) move exact balances and leg amounts' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-01') || ']', '')
);

-- MK-FX-02: rpc_transfer_same_profile cross-profile rejection
DO $$
DECLARE
  c        mk_s4_ctx;
  v_lot_a  bigint;
  v_lot_b  bigint;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;
  SELECT default_cash_bundle_id INTO v_lot_a FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;
  SELECT default_cash_bundle_id INTO v_lot_b FROM money_kernel.cashbooks WHERE profile_id = c.other_prof_id;

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'BDT', v_lot_a, '{}'::jsonb, 'fx02-dep');

  BEGIN
    PERFORM public.rpc_transfer_same_profile(c.tenant_id, v_lot_a, v_lot_b, 10, '{}'::jsonb, 'fx02-cross');
    RAISE EXCEPTION 'cross-profile same_profile transfer allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s4_record('MK-FX-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-02'),
  'MK-FX-02: rpc_transfer_same_profile rejects cross-profile bundles with invalid_arguments' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-02') || ']', '')
);

-- MK-FX-03: Self-transfer & insufficient balance
DO $$
DECLARE
  c        mk_s4_ctx;
  v_lot_a  bigint;
  v_lot_b  bigint;
  v_bal    numeric;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;
  SELECT default_cash_bundle_id INTO v_lot_a FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;
  SELECT default_cash_bundle_id INTO v_lot_b FROM money_kernel.cashbooks WHERE profile_id = c.other_prof_id;

  BEGIN
    PERFORM public.rpc_transfer_same_profile(c.tenant_id, v_lot_a, v_lot_a, 10);
    RAISE EXCEPTION 'same_profile self-transfer allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_transfer_p2p(c.tenant_id, v_lot_a, v_lot_a, 10);
    RAISE EXCEPTION 'p2p self-transfer allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  SELECT amount INTO v_bal FROM money_kernel.cash_bundles WHERE id = v_lot_a;
  BEGIN
    PERFORM public.rpc_transfer_p2p(c.tenant_id, v_lot_a, v_lot_b, v_bal + 1);
    RAISE EXCEPTION 'overdraft transfer allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%insufficient_balance%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s4_record('MK-FX-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-03'),
  'MK-FX-03: self-transfer rejected (invalid_arguments) and overdraft rejected (insufficient_balance)' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-03') || ']', '')
);

-- MK-FX-04: Differing books_rate transfer revaluation (D3, P1-1)
DO $$
DECLARE
  c          mk_s4_ctx;
  v_lot_a    bigint;
  v_lot_b    bigint;
  v_res      jsonb;
  v_pid      bigint;
  v_meta     jsonb;
  v_bal_b    numeric;
  v_sum_b    numeric;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;

  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'USD', NULL, '{}'::jsonb, 'fx04-lot-a', 115);
  v_lot_a := (v_res ->> 'to_cash_bundle_id')::bigint;

  v_res := public.rpc_provision_cashbook_currency(c.tenant_id, c.cust_prof_id, 'USD', 'courier_bdt', 122);
  v_lot_b := (v_res ->> 'cash_bundle_id')::bigint;

  v_res := public.rpc_transfer_same_profile(c.tenant_id, v_lot_a, v_lot_b, 100, '{}'::jsonb, 'fx04-reval');
  v_pid := (v_res ->> 'pays_id')::bigint;

  SELECT amount INTO v_bal_b FROM money_kernel.cash_bundles WHERE id = v_lot_b;
  IF v_bal_b <> 100 THEN
    RAISE EXCEPTION 'Lot B expected 100 USD, got %', v_bal_b;
  END IF;

  SELECT meta INTO v_meta FROM money_kernel.pays WHERE id = v_pid;
  IF NOT (v_meta ? 'fx_revaluation' OR v_meta ? 'revaluation_bdt' OR v_meta::text ILIKE '%700%') THEN
    RAISE EXCEPTION 'expected FX revaluation metadata (+700 BDT) in pays.meta, got %', v_meta;
  END IF;

  SELECT COALESCE(SUM(CASE WHEN l.direction = 'credit' THEN l.amount ELSE -l.amount END), 0)
    INTO v_sum_b
    FROM money_kernel.pay_bundle_lines l
    JOIN money_kernel.pays p ON p.id = l.pays_id
   WHERE l.cash_bundle_id = v_lot_b AND p.status = 'posted';
  IF v_sum_b <> v_bal_b THEN
    RAISE EXCEPTION 'conservation failed on Lot B: sum(lines)=%, bundle=%', v_sum_b, v_bal_b;
  END IF;

  PERFORM pg_temp._s4_record('MK-FX-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-04'),
  'MK-FX-04: differing books_rate transfer records FX revaluation and preserves bundle conservation' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-04') || ']', '')
);

-- MK-FX-05: fn_resolve_books_rate historical selection
DO $$
DECLARE
  c       mk_s4_ctx;
  v_rate  numeric;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;

  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES
    (c.tenant_id, 'BDT', 'GBP', 118.000000, date '2026-10-01'),
    (c.tenant_id, 'BDT', 'GBP', 120.000000, date '2026-11-01'),
    (c.tenant_id, 'BDT', 'GBP', 121.000000, date '2026-11-01'),
    (c.tenant_id, 'BDT', 'GBP', 115.000000, NULL);

  v_rate := money_kernel.fn_resolve_books_rate(c.tenant_id, 'GBP');
  IF v_rate <> 121 THEN
    RAISE EXCEPTION 'expected GBP rate 121, got %', v_rate;
  END IF;

  v_rate := money_kernel.fn_resolve_books_rate(c.tenant_id, 'BDT');
  IF v_rate <> 1 THEN
    RAISE EXCEPTION 'expected BDT rate 1, got %', v_rate;
  END IF;

  PERFORM pg_temp._s4_record('MK-FX-05', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-05'),
  'MK-FX-05: fn_resolve_books_rate selects rate_date DESC NULLS LAST, id DESC and returns 1 for BDT' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-05') || ']', '')
);

-- MK-FX-06: rpc_revert_pays (deposit, withdrawal, same- & cross-currency transfer)
DO $$
DECLARE
  c            mk_s4_ctx;
  v_bdt_a      bigint;
  v_bdt_b      bigint;
  v_usd_a      bigint;
  v_res        jsonb;
  v_dep_id     bigint;
  v_wd_id      bigint;
  v_t_same_id  bigint;
  v_t_fx_id    bigint;
  v_bal_a_pre  numeric;
  v_bal_b_pre  numeric;
  v_bal_usd_pre numeric;
  v_bal_a_post numeric;
  v_bal_b_post numeric;
  v_bal_usd_post numeric;
  v_meta       jsonb;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;
  SELECT default_cash_bundle_id INTO v_bdt_a FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;
  SELECT default_cash_bundle_id INTO v_bdt_b FROM money_kernel.cashbooks WHERE profile_id = c.other_prof_id;

  -- Seed known balances
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 1000, 'BDT', v_bdt_a, '{}'::jsonb, 'fx06-seed-bdt');
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'USD', NULL, '{}'::jsonb, 'fx06-seed-usd', 120);
  v_usd_a := (v_res ->> 'to_cash_bundle_id')::bigint;

  -- 1) Revert deposit
  SELECT amount INTO v_bal_a_pre FROM money_kernel.cash_bundles WHERE id = v_bdt_a;
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 250, 'BDT', v_bdt_a, '{}'::jsonb, 'fx06-dep');
  v_dep_id := (v_res ->> 'pays_id')::bigint;
  PERFORM public.rpc_revert_pays(c.tenant_id, v_dep_id, 'wrong deposit', 'fx06-rev-dep');
  SELECT amount INTO v_bal_a_post FROM money_kernel.cash_bundles WHERE id = v_bdt_a;
  IF v_bal_a_post <> v_bal_a_pre THEN
    RAISE EXCEPTION 'deposit revert expected %, got %', v_bal_a_pre, v_bal_a_post;
  END IF;

  -- 2) Revert withdrawal
  v_res := public.rpc_withdraw(c.tenant_id, c.cust_prof_id, 150, 'BDT', v_bdt_a, '{}'::jsonb, 'fx06-wd');
  v_wd_id := (v_res ->> 'pays_id')::bigint;
  PERFORM public.rpc_revert_pays(c.tenant_id, v_wd_id, 'wrong withdrawal', 'fx06-rev-wd');
  SELECT amount INTO v_bal_a_post FROM money_kernel.cash_bundles WHERE id = v_bdt_a;
  IF v_bal_a_post <> v_bal_a_pre THEN
    RAISE EXCEPTION 'withdrawal revert expected %, got %', v_bal_a_pre, v_bal_a_post;
  END IF;

  -- 3) Revert same-currency transfer
  SELECT amount INTO v_bal_b_pre FROM money_kernel.cash_bundles WHERE id = v_bdt_b;
  v_res := public.rpc_transfer_p2p(c.tenant_id, v_bdt_a, v_bdt_b, 300, '{}'::jsonb, 'fx06-tsame');
  v_t_same_id := (v_res ->> 'pays_id')::bigint;
  PERFORM public.rpc_revert_pays(c.tenant_id, v_t_same_id, 'wrong p2p', 'fx06-rev-tsame');
  SELECT amount INTO v_bal_a_post FROM money_kernel.cash_bundles WHERE id = v_bdt_a;
  SELECT amount INTO v_bal_b_post FROM money_kernel.cash_bundles WHERE id = v_bdt_b;
  IF v_bal_a_post <> v_bal_a_pre OR v_bal_b_post <> v_bal_b_pre THEN
    RAISE EXCEPTION 'same-ccy transfer revert mismatch: A=% (exp %), B=% (exp %)',
      v_bal_a_post, v_bal_a_pre, v_bal_b_post, v_bal_b_pre;
  END IF;

  -- 4) Revert cross-currency transfer (100 USD -> 12,000 BDT)
  SELECT amount INTO v_bal_usd_pre FROM money_kernel.cash_bundles WHERE id = v_usd_a;
  v_res := public.rpc_transfer_same_profile(c.tenant_id, v_usd_a, v_bdt_a, 100, '{}'::jsonb, 'fx06-tfx');
  v_t_fx_id := (v_res ->> 'pays_id')::bigint;
  PERFORM public.rpc_revert_pays(c.tenant_id, v_t_fx_id, 'wrong fx transfer', 'fx06-rev-tfx');

  SELECT amount INTO v_bal_a_post FROM money_kernel.cash_bundles WHERE id = v_bdt_a;
  SELECT amount INTO v_bal_usd_post FROM money_kernel.cash_bundles WHERE id = v_usd_a;
  IF v_bal_a_post <> v_bal_a_pre OR v_bal_usd_post <> v_bal_usd_pre THEN
    RAISE EXCEPTION 'cross-ccy transfer revert mismatch: BDT=% (exp %), USD=% (exp %)',
      v_bal_a_post, v_bal_a_pre, v_bal_usd_post, v_bal_usd_pre;
  END IF;

  SELECT meta INTO v_meta FROM money_kernel.pays WHERE id = v_t_fx_id;
  IF NOT (v_meta ? 'reverted_at' AND v_meta ? 'revert_reason' AND v_meta ? 'reversal_pays_id') THEN
    RAISE EXCEPTION 'expected reverted_at/revert_reason/reversal_pays_id in meta, got %', v_meta;
  END IF;

  PERFORM pg_temp._s4_record('MK-FX-06', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-06'),
  'MK-FX-06: rpc_revert_pays restores exact balances across deposit, withdrawal, same- & cross-ccy transfers' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-06') || ']', '')
);

-- MK-FX-07: rpc_revert_pays invalid targets & empty reason
DO $$
DECLARE
  c         mk_s4_ctx;
  v_bdt_a   bigint;
  v_bill_id bigint;
  v_res     jsonb;
  v_pay_id  bigint;
  v_dep_id  bigint;
  v_rev_id  bigint;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;
  SELECT default_cash_bundle_id INTO v_bdt_a FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 200, 'BDT', v_bdt_a, '{}'::jsonb, 'fx07-seed');
  v_bill_id := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);
  v_res := public.rpc_pay_bill(c.tenant_id, v_bill_id, c.cust_prof_id, v_bdt_a, 100);
  v_pay_id := (v_res ->> 'pays_id')::bigint;

  -- (a) kind = 'payment'
  BEGIN
    PERFORM public.rpc_revert_pays(c.tenant_id, v_pay_id, 'cannot revert payment');
    RAISE EXCEPTION 'allowed revert on payment';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' AND SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  -- (b) already voided pays
  PERFORM public.rpc_void_pays(c.tenant_id, v_pay_id, 'void for test');
  BEGIN
    PERFORM public.rpc_revert_pays(c.tenant_id, v_pay_id, 'revert voided');
    RAISE EXCEPTION 'allowed revert on voided pays';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  -- (c) empty/whitespace reason
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 50, 'BDT', v_bdt_a, '{}'::jsonb, 'fx07-dep');
  v_dep_id := (v_res ->> 'pays_id')::bigint;
  BEGIN
    PERFORM public.rpc_revert_pays(c.tenant_id, v_dep_id, '   ');
    RAISE EXCEPTION 'allowed empty reason';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (d) already reverted pays & (e) reversal pays itself
  v_res := public.rpc_revert_pays(c.tenant_id, v_dep_id, 'valid revert');
  v_rev_id := (v_res ->> 'reversal_pays_id')::bigint;

  BEGIN
    PERFORM public.rpc_revert_pays(c.tenant_id, v_dep_id, 're-revert');
    RAISE EXCEPTION 'allowed double revert';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_revert_pays(c.tenant_id, v_rev_id, 'revert reversal');
    RAISE EXCEPTION 'allowed reverting reversal';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' AND SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s4_record('MK-FX-07', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-07', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-07'),
  'MK-FX-07: rpc_revert_pays rejects payment, voided, empty reason, already-reverted, and reversal targets' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-07') || ']', '')
);

-- MK-FX-08: Double-reversal rpc_revert_pays + rpc_void_pays (P0-5)
DO $$
DECLARE
  c         mk_s4_ctx;
  v_bdt_a   bigint;
  v_res     jsonb;
  v_p1      bigint;
  v_r1      bigint;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;
  SELECT default_cash_bundle_id INTO v_bdt_a FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;

  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 80, 'BDT', v_bdt_a, '{}'::jsonb, 'fx08-dep');
  v_p1 := (v_res ->> 'pays_id')::bigint;
  v_res := public.rpc_revert_pays(c.tenant_id, v_p1, 'revert p1');
  v_r1 := (v_res ->> 'reversal_pays_id')::bigint;

  BEGIN
    PERFORM public.rpc_void_pays(c.tenant_id, v_p1, 'void reverted p1');
    RAISE EXCEPTION 'allowed rpc_void_pays on reverted P1';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_void_pays(c.tenant_id, v_r1, 'void reversal r1');
    RAISE EXCEPTION 'allowed rpc_void_pays on reversal R1';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s4_record('MK-FX-08', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-08', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-08'),
  'MK-FX-08: rpc_void_pays rejects both reverted original (P1) and reversal (R1) with invalid_state' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-08') || ']', '')
);

-- MK-FX-09: Tiny FX reversal division-by-zero guard (P2-5)
DO $$
DECLARE
  c         mk_s4_ctx;
  v_bdt_a   bigint;
  v_jpy_id  bigint;
  v_jpy_lot bigint;
  v_res     jsonb;
  v_pid     bigint;
BEGIN
  SELECT * INTO c FROM mk_s4_ctx;
  SELECT default_cash_bundle_id INTO v_bdt_a FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;

  SELECT id INTO v_jpy_id FROM public.global_currencies WHERE code = 'JPY';
  IF v_jpy_id IS NULL THEN
    INSERT INTO public.global_currencies (code, name, symbol, is_active)
    VALUES ('JPY', 'Japanese Yen', '¥', true)
    ON CONFLICT (code) DO UPDATE SET is_active = true
    RETURNING id INTO v_jpy_id;
  END IF;

  -- Rate such that 0.0001 * 0.0001 rounds to 0.0000
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 1, 'JPY', NULL, '{}'::jsonb, 'fx09-dep', 0.0001);
  v_jpy_lot := (v_res ->> 'to_cash_bundle_id')::bigint;

  INSERT INTO money_kernel.pays (
    tenant_id, kind, from_profile_id, to_profile_id,
    from_cash_bundle_id, to_cash_bundle_id,
    amount, currency_id, currency_code, books_amount, books_rate, exchange_rate,
    payment_date, status, refs, meta
  ) VALUES (
    c.tenant_id, 'transfer', c.cust_prof_id, c.cust_prof_id,
    v_jpy_lot, v_bdt_a,
    0.0001, v_jpy_id, 'JPY', 0.0001, 0.0001, 0.0001,
    current_date, 'posted', '{}'::jsonb, '{}'::jsonb
  ) RETURNING id INTO v_pid;

  BEGIN
    PERFORM public.rpc_revert_pays(c.tenant_id, v_pid, 'tiny fx reversal');
    RAISE EXCEPTION 'tiny fx reversal succeeded unexpectedly';
  EXCEPTION
    WHEN division_by_zero THEN
      RAISE EXCEPTION 'hit 22012 division_by_zero instead of invalid_amount/invalid_rate';
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%invalid_amount%' AND SQLERRM NOT ILIKE '%invalid_rate%' THEN
        RAISE;
      END IF;
  END;

  PERFORM pg_temp._s4_record('MK-FX-09', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s4_record('MK-FX-09', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s4_results WHERE test_id = 'MK-FX-09'),
  'MK-FX-09: tiny FX reversal fails cleanly with invalid_amount/invalid_rate, not division_by_zero' ||
  COALESCE(' [' || (SELECT detail FROM mk_s4_results WHERE test_id = 'MK-FX-09') || ']', '')
);

SELECT finish();
ROLLBACK;
