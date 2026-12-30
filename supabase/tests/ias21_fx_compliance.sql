-- IAS 21 (IFRS) — Foreign Currency & FX Gain/Loss Compliance Test Suite
-- Covers: money_kernel_v2, proxy_purchase, bills_pays
-- Tests:
--   IAS21-01: Initial recognition booking_exchange_rate stamped on issue & immutable on payment/update
--   IAS21-02: Date-effective spot rate lookup (p_as_of_date ignores future-dated rates)
--   IAS21-03: Realized FX gain/loss on AP settlement (rate up = loss, rate down = gain)
--   IAS21-04: Realized FX gain/loss on AR settlement (rate up = gain, rate down = loss)
--   IAS21-05: Partial & multi-lot FX settlement, idempotent retry, and void reversal preserves booking rate
--   IAS21-06: Functional currency (BDT) settlement records zero FX gain/loss
--   IAS21-07: FX transfers (same-profile & P2P) preserve pays.books_rate & pay_bundle_lines books amounts
--   IAS21-08: Unrealized FX revaluation on open GBP AR/AP & cash bundles + realized FX summary RPC
--   IAS21-09: Rounding tolerances & zero-drift 3-way split allocation across GBP bills
--   IAS21-10: Legacy bills_pays._kernel_settlement_amounts_from_pay_alloc cross-currency guard
--   IAS21-11: books_exchange_rates RLS tenant isolation
--   IAS21-12: Credit note document settlement uses booking_exchange_rate & records IAS 21 FX columns
--   IAS21-13: Multi-lot AR collection auto-provisions payee bundle at weighted settlement rate
--   IAS21-14: Partially allocated foreign-currency payment records proportional books & realized FX

BEGIN;

SELECT plan(14);

CREATE TEMP TABLE ias21_ctx (
  tenant_id       bigint,
  other_tenant_id bigint,
  tenant_prof_id  bigint,
  supplier_prof   bigint,
  customer_prof   bigint,
  other_user_id   uuid,
  other_email     text
);

CREATE TEMP TABLE ias21_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._ias21_rec(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO ias21_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

-- Bootstrap isolated test tenant, profiles, currencies, and exchange rates
DO $$
DECLARE
  v_ctx         jsonb;
  v_tenant      bigint;
  v_ten_prof    bigint;
  v_cust_prof   bigint;
  v_supp_prof   bigint;
  v_other_ten   bigint;
  v_other_uid   uuid := gen_random_uuid();
  v_other_email text := 'ias21_other_' || replace(v_other_uid::text, '-', '') || '@example.test';
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_ten_prof := (v_ctx ->> 'tenant_profile_id')::bigint;
  v_cust_prof := (v_ctx ->> 'customer_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  -- Ensure GBP, USD, EUR exist and are active
  INSERT INTO public.global_currencies (code, name, country, symbol, is_active)
  VALUES
    ('GBP', 'British Pound', 'United Kingdom', '£', true),
    ('USD', 'US Dollar', 'United States', '$', true),
    ('EUR', 'Euro', 'European Union', '€', true)
  ON CONFLICT (code) DO UPDATE SET is_active = true;

  -- Supplier profile (cashbook disabled, typical AP vendor)
  v_supp_prof := public.upsert_profile_for_party(
    v_tenant, 'pp_supplier'::public.profile_party_type, v_tenant * 1000 + 701,
    'IAS21 UK Supplier', NULL, NULL, '+44', NULL, false, NULL, false, NULL
  );

  -- Seed historical, current, and future exchange rates for Tenant A
  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES
    (v_tenant, 'BDT', 'GBP', 150.000000, date '2026-12-01'),
    (v_tenant, 'BDT', 'GBP', 156.000000, date '2026-12-30'),
    (v_tenant, 'BDT', 'GBP', 175.000000, date '2027-01-15'),
    (v_tenant, 'BDT', 'USD', 120.000000, date '2026-12-01'),
    (v_tenant, 'BDT', 'EUR', 130.000000, date '2026-12-01')
  ON CONFLICT DO NOTHING;

  -- Create Tenant B + user for RLS isolation test
  INSERT INTO public.tenants (name, slug, is_active)
  VALUES ('IAS21 Other Tenant', 'ias21-other-' || replace(v_other_uid::text, '-', ''), true)
  RETURNING id INTO v_other_ten;

  INSERT INTO auth.users (id, email, aud, role, raw_app_meta_data, raw_user_meta_data)
  VALUES (
    v_other_uid, v_other_email, 'authenticated', 'authenticated',
    jsonb_build_object('tenant_id', v_other_ten), '{}'::jsonb
  );

  INSERT INTO public.memberships (tenant_id, email, role, is_active)
  VALUES (v_other_ten, v_other_email, 'owner'::public.app_role, true);

  INSERT INTO ias21_ctx VALUES (
    v_tenant, v_other_ten, v_ten_prof, v_supp_prof, v_cust_prof, v_other_uid, v_other_email
  );
END;
$$;

-- ============================================================================
-- IAS21-01: Initial recognition booking_exchange_rate stamped on issue & immutable
-- BUG-HUNT: rpc_issue_bill does not stamp booking_exchange_rate; rpc_pay_bills overwrites
--           meta->>'books_exchange_rate'; fn_bills_guard_financial_spine does not guard it.
-- ============================================================================
DO $$
DECLARE
  c           ias21_ctx;
  v_res       jsonb;
  v_bill_id   bigint;
  v_lot_gbp   bigint;
  v_meta      jsonb;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- Create GBP AP bill dated 2026-12-01 (spot rate = 150.000000) without explicit meta rate
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id,
    'kind', 'proxy_purchase_ap',
    'currency_code', 'GBP',
    'invoice_date', '2026-12-01',
    'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof,
    'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(
      jsonb_build_object('item_kind', 'charge', 'description', 'UK Goods', 'quantity', 1, 'unit_price', 100, 'line_total', 100)
    )
  ));
  v_bill_id := (v_res ->> 'bill_id')::bigint;

  SELECT meta INTO v_meta FROM money_kernel.bills WHERE id = v_bill_id;
  IF COALESCE((v_meta ->> 'booking_exchange_rate')::numeric, 0) <> 150.000000 THEN
    RAISE EXCEPTION 'expected booking_exchange_rate=150.000000 at issue (2026-12-01), got %', v_meta ->> 'booking_exchange_rate';
  END IF;

  -- Attempt to mutate booking_exchange_rate directly on issued bill -> must be rejected by immutability trigger
  BEGIN
    UPDATE money_kernel.bills
       SET meta = meta || jsonb_build_object('booking_exchange_rate', 999)
     WHERE id = v_bill_id;
    RAISE EXCEPTION 'direct mutation of booking_exchange_rate on issued bill was allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%booking_exchange_rate%' AND SQLERRM NOT ILIKE '%immutable%' THEN
      RAISE;
    END IF;
  END;

  -- Deposit GBP at 155 and pay £50 -> booking_exchange_rate MUST remain 150.000000
  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-01-dep', 155);
  v_lot_gbp := (v_res ->> 'cash_bundle_id')::bigint;

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_gbp, 50,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 50)),
    NULL, NULL, '{}'::jsonb, 'ias21-01-pay'
  );

  SELECT meta INTO v_meta FROM money_kernel.bills WHERE id = v_bill_id;
  IF COALESCE((v_meta ->> 'booking_exchange_rate')::numeric, 0) <> 150.000000 THEN
    RAISE EXCEPTION 'booking_exchange_rate was overwritten after payment: got %', v_meta ->> 'booking_exchange_rate';
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-01'),
  'IAS21-01: booking_exchange_rate is stamped at issue from invoice_date spot rate and remains immutable' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-01') || ']', '')
);

-- ============================================================================
-- IAS21-02: Date-effective spot rate lookup ignores future-dated rates
-- BUG-HUNT: fn_resolve_books_rate lacks p_as_of_date and picks future 2027-01-15 rate (175).
-- ============================================================================
DO $$
DECLARE
  c       ias21_ctx;
  v_r_dec1  numeric;
  v_r_dec30 numeric;
  v_r_jan15 numeric;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  v_r_dec1  := money_kernel.fn_resolve_books_rate(c.tenant_id, 'GBP', false, NULL, date '2026-12-01');
  v_r_dec30 := money_kernel.fn_resolve_books_rate(c.tenant_id, 'GBP', false, NULL, date '2026-12-30');
  v_r_jan15 := money_kernel.fn_resolve_books_rate(c.tenant_id, 'GBP', false, NULL, date '2027-01-15');

  IF v_r_dec1 <> 150.000000 THEN
    RAISE EXCEPTION 'expected rate 150 on 2026-12-01, got %', v_r_dec1;
  END IF;
  IF v_r_dec30 <> 156.000000 THEN
    RAISE EXCEPTION 'expected rate 156 on 2026-12-30, got %', v_r_dec30;
  END IF;
  IF v_r_jan15 <> 175.000000 THEN
    RAISE EXCEPTION 'expected rate 175 on 2027-01-15, got %', v_r_jan15;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-02'),
  'IAS21-02: fn_resolve_books_rate respects p_as_of_date and excludes future-dated FX rates' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-02') || ']', '')
);

-- ============================================================================
-- IAS21-03: Realized FX gain/loss on AP settlement (IAS 21.28)
-- BUG-HUNT: money_kernel.bill_settlements lacks booking_books_rate, settlement_books_rate,
--           and fx_realized_gain_loss_bdt.
-- ============================================================================
DO $$
DECLARE
  c           ias21_ctx;
  v_res       jsonb;
  v_ap_loss   bigint;
  v_ap_gain   bigint;
  v_lot_155   bigint;
  v_lot_145   bigint;
  v_s_loss    record;
  v_s_gain    record;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- AP Bill 1: £100 booked @150, paid @155 -> FX Loss of -500 BDT
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'AP Loss', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ap_loss := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-03-dep155', 155);
  v_lot_155 := (v_res ->> 'cash_bundle_id')::bigint;

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_155, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_ap_loss, 'amount', 100)),
    NULL, NULL, '{}'::jsonb, 'ias21-03-pay155'
  );

  SELECT booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s_loss
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_ap_loss AND settlement_kind = 'pay';

  IF v_s_loss.booking_books_rate <> 150 OR v_s_loss.settlement_books_rate <> 155
     OR v_s_loss.fx_realized_gain_loss_bdt <> -500 THEN
    RAISE EXCEPTION 'AP loss mismatch: book_rate=%, settle_rate=%, fx=% (expected 150, 155, -500)',
      v_s_loss.booking_books_rate, v_s_loss.settlement_books_rate, v_s_loss.fx_realized_gain_loss_bdt;
  END IF;

  -- AP Bill 2: £100 booked @150, paid @145 -> FX Gain of +500 BDT
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'AP Gain', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ap_gain := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-03-dep145', 145);
  v_lot_145 := (v_res ->> 'cash_bundle_id')::bigint;

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_145, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_ap_gain, 'amount', 100)),
    NULL, NULL, '{}'::jsonb, 'ias21-03-pay145'
  );

  SELECT booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s_gain
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_ap_gain AND settlement_kind = 'pay';

  IF v_s_gain.booking_books_rate <> 150 OR v_s_gain.settlement_books_rate <> 145
     OR v_s_gain.fx_realized_gain_loss_bdt <> 500 THEN
    RAISE EXCEPTION 'AP gain mismatch: book_rate=%, settle_rate=%, fx=% (expected 150, 145, +500)',
      v_s_gain.booking_books_rate, v_s_gain.settlement_books_rate, v_s_gain.fx_realized_gain_loss_bdt;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-03'),
  'IAS21-03: AP settlement records exact realized FX loss (-500) on rate rise and gain (+500) on rate drop' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-03') || ']', '')
);

-- ============================================================================
-- IAS21-04: Realized FX gain/loss on AR settlement (IAS 21.28)
-- ============================================================================
DO $$
DECLARE
  c           ias21_ctx;
  v_res       jsonb;
  v_ar_gain   bigint;
  v_ar_loss   bigint;
  v_cust_155  bigint;
  v_cust_145  bigint;
  v_s_gain    record;
  v_s_loss    record;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- AR Bill 1: Customer owes Tenant £100 booked @150, settled @155 -> FX Gain +500 BDT
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'manual_ar', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.customer_prof,
    'to_profile_id', c.tenant_prof_id, 'counterparty_profile_id', c.customer_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'AR Gain', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ar_gain := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_deposit(c.tenant_id, c.customer_prof, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-04-dep155', 155);
  v_cust_155 := (v_res ->> 'cash_bundle_id')::bigint;

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.customer_prof, v_cust_155, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_ar_gain, 'amount', 100)),
    NULL, NULL, '{}'::jsonb, 'ias21-04-pay155'
  );

  SELECT booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s_gain
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_ar_gain AND settlement_kind = 'pay';

  IF v_s_gain.booking_books_rate <> 150 OR v_s_gain.settlement_books_rate <> 155
     OR v_s_gain.fx_realized_gain_loss_bdt <> 500 THEN
    RAISE EXCEPTION 'AR gain mismatch: book_rate=%, settle_rate=%, fx=% (expected 150, 155, +500)',
      v_s_gain.booking_books_rate, v_s_gain.settlement_books_rate, v_s_gain.fx_realized_gain_loss_bdt;
  END IF;

  -- AR Bill 2: Customer owes Tenant £100 booked @150, settled @145 -> FX Loss -500 BDT
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'manual_ar', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.customer_prof,
    'to_profile_id', c.tenant_prof_id, 'counterparty_profile_id', c.customer_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'AR Loss', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ar_loss := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_deposit(c.tenant_id, c.customer_prof, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-04-dep145', 145);
  v_cust_145 := (v_res ->> 'cash_bundle_id')::bigint;

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.customer_prof, v_cust_145, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_ar_loss, 'amount', 100)),
    NULL, NULL, '{}'::jsonb, 'ias21-04-pay145'
  );

  SELECT booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s_loss
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_ar_loss AND settlement_kind = 'pay';

  IF v_s_loss.booking_books_rate <> 150 OR v_s_loss.settlement_books_rate <> 145
     OR v_s_loss.fx_realized_gain_loss_bdt <> -500 THEN
    RAISE EXCEPTION 'AR loss mismatch: book_rate=%, settle_rate=%, fx=% (expected 150, 145, -500)',
      v_s_loss.booking_books_rate, v_s_loss.settlement_books_rate, v_s_loss.fx_realized_gain_loss_bdt;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-04'),
  'IAS21-04: AR settlement records exact realized FX gain (+500) on rate rise and loss (-500) on rate drop' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-04') || ']', '')
);

-- ============================================================================
-- IAS21-05: Multi-lot FX settlement, idempotent retry, and void reversal
-- BUG-HUNT: Multi-lot books_amount rounding vs idempotency check; void leaves stale rate.
-- ============================================================================
DO $$
DECLARE
  c          ias21_ctx;
  v_res      jsonb;
  v_res2     jsonb;
  v_bill_id  bigint;
  v_lot_a    bigint;
  v_lot_b    bigint;
  v_pays_id  bigint;
  v_s        record;
  v_meta     jsonb;
  v_cnt      int;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Multi-lot AP', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_bill_id := (v_res ->> 'bill_id')::bigint;

  -- Lot A: £40 @ 152.000000 (= 6,080), Lot B: £60 @ 158.000000 (= 9,480) => total 15,560, weighted = 155.600000
  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 40, 'GBP', NULL, '{}'::jsonb, 'ias21-05-depA', 152);
  v_lot_a := (v_res ->> 'cash_bundle_id')::bigint;
  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 60, 'GBP', NULL, '{}'::jsonb, 'ias21-05-depB', 158);
  v_lot_b := (v_res ->> 'cash_bundle_id')::bigint;

  v_res := public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_a, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 100)),
    NULL,
    jsonb_build_array(
      jsonb_build_object('cash_bundle_id', v_lot_a, 'amount', 40),
      jsonb_build_object('cash_bundle_id', v_lot_b, 'amount', 60)
    ),
    '{}'::jsonb, 'ias21-05-multilot'
  );
  v_pays_id := (v_res ->> 'pays_id')::bigint;

  -- Idempotent retry must succeed
  v_res2 := public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_a, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 100)),
    NULL,
    jsonb_build_array(
      jsonb_build_object('cash_bundle_id', v_lot_a, 'amount', 40),
      jsonb_build_object('cash_bundle_id', v_lot_b, 'amount', 60)
    ),
    '{}'::jsonb, 'ias21-05-multilot'
  );
  IF COALESCE((v_res2 ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'expected idempotent=true on retry';
  END IF;

  SELECT allocated_books_amount, booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_bill_id AND pays_id = v_pays_id;

  IF v_s.allocated_books_amount <> 15560 OR v_s.booking_books_rate <> 150
     OR v_s.settlement_books_rate <> 155.6 OR v_s.fx_realized_gain_loss_bdt <> -560 THEN
    RAISE EXCEPTION 'multi-lot mismatch: books=%, book_rate=%, settle_rate=%, fx=%',
      v_s.allocated_books_amount, v_s.booking_books_rate, v_s.settlement_books_rate, v_s.fx_realized_gain_loss_bdt;
  END IF;

  -- Void payment -> settlement removed and booking_exchange_rate preserved at 150
  PERFORM public.rpc_void_pays(c.tenant_id, v_pays_id, 'IAS21 void test');

  SELECT count(*) INTO v_cnt FROM money_kernel.bill_settlements WHERE bill_id = v_bill_id;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'expected 0 settlements after void, got %', v_cnt;
  END IF;

  SELECT meta INTO v_meta FROM money_kernel.bills WHERE id = v_bill_id;
  IF COALESCE((v_meta ->> 'booking_exchange_rate')::numeric, 0) <> 150 THEN
    RAISE EXCEPTION 'booking_exchange_rate after void expected 150, got %', v_meta ->> 'booking_exchange_rate';
  END IF;
  IF COALESCE((v_meta ->> 'books_exchange_rate')::numeric, 0) <> 150 THEN
    RAISE EXCEPTION 'books_exchange_rate after void expected 150 (reverted from stale 155.6), got %', v_meta ->> 'books_exchange_rate';
  END IF;

  -- Partial void: two separate payments (£40 @152, £60 @158 -> weighted 155.6), void second -> reverts to 152
  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_a, 40,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 40)),
    NULL, NULL, '{}'::jsonb, 'ias21-05-part1'
  );
  v_res := public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_b, 60,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 60)),
    NULL, NULL, '{}'::jsonb, 'ias21-05-part2'
  );
  PERFORM public.rpc_void_pays(c.tenant_id, (v_res ->> 'pays_id')::bigint, 'IAS21 partial void test');

  SELECT meta INTO v_meta FROM money_kernel.bills WHERE id = v_bill_id;
  IF COALESCE((v_meta ->> 'booking_exchange_rate')::numeric, 0) <> 150 THEN
    RAISE EXCEPTION 'booking_exchange_rate after partial void expected 150, got %', v_meta ->> 'booking_exchange_rate';
  END IF;
  IF COALESCE((v_meta ->> 'books_exchange_rate')::numeric, 0) <> 152 THEN
    RAISE EXCEPTION 'books_exchange_rate after partial void expected 152, got %', v_meta ->> 'books_exchange_rate';
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-05', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-05'),
  'IAS21-05: multi-lot FX settlement computes weighted rate & FX loss (-560), retries idempotently, voids cleanly' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-05') || ']', '')
);

-- ============================================================================
-- IAS21-06: Functional currency (BDT) settlement records zero FX gain/loss
-- ============================================================================
DO $$
DECLARE
  c          ias21_ctx;
  v_res      jsonb;
  v_bill_id  bigint;
  v_bdt_lot  bigint;
  v_s        record;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'manual_ap', 'currency_code', 'BDT',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'BDT Bill', 'quantity', 1, 'unit_price', 5000, 'line_total', 5000))
  ));
  v_bill_id := (v_res ->> 'bill_id')::bigint;

  SELECT default_cash_bundle_id INTO v_bdt_lot FROM money_kernel.cashbooks WHERE profile_id = c.tenant_prof_id;
  PERFORM public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 5000, 'BDT', v_bdt_lot, '{}'::jsonb, 'ias21-06-dep');

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_bdt_lot, 5000,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill_id, 'amount', 5000)),
    NULL, NULL, '{}'::jsonb, 'ias21-06-pay'
  );

  SELECT booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_bill_id AND settlement_kind = 'pay';

  IF v_s.booking_books_rate <> 1 OR v_s.settlement_books_rate <> 1 OR v_s.fx_realized_gain_loss_bdt <> 0 THEN
    RAISE EXCEPTION 'BDT settlement expected rates=1, fx=0; got book=%, settle=%, fx=%',
      v_s.booking_books_rate, v_s.settlement_books_rate, v_s.fx_realized_gain_loss_bdt;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-06', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-06'),
  'IAS21-06: functional currency (BDT) settlement records booking_rate=1, settlement_rate=1, fx_gain_loss=0' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-06') || ']', '')
);

-- ============================================================================
-- IAS21-07: FX transfers preserve pays.books_rate & pay_bundle_lines books amounts
-- BUG-HUNT: rpc_transfer_same_profile & rpc_transfer_p2p omit books_rate (defaults to 1),
--           and fn_ensure_header_pay_bundle_lines uses v_pay.books_rate on credit leg.
-- ============================================================================
DO $$
DECLARE
  c          ias21_ctx;
  v_res      jsonb;
  v_gbp_lot  bigint;
  v_bdt_lot  bigint;
  v_eur_lot  bigint;
  v_pid      bigint;
  v_pay      money_kernel.pays;
  v_deb      money_kernel.pay_bundle_lines;
  v_crd      money_kernel.pay_bundle_lines;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  SELECT default_cash_bundle_id INTO v_bdt_lot FROM money_kernel.cashbooks WHERE profile_id = c.tenant_prof_id;
  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-07-dep-gbp', 150);
  v_gbp_lot := (v_res ->> 'cash_bundle_id')::bigint;

  -- Same-profile cross-currency transfer: 50 GBP (@150) -> BDT
  v_res := public.rpc_transfer_same_profile(c.tenant_id, v_gbp_lot, v_bdt_lot, 50, '{}'::jsonb, 'ias21-07-xfer1');
  v_pid := (v_res ->> 'pays_id')::bigint;

  SELECT * INTO v_pay FROM money_kernel.pays WHERE id = v_pid;
  SELECT * INTO v_deb FROM money_kernel.pay_bundle_lines WHERE pay_id = v_pid AND direction = 'debit';
  SELECT * INTO v_crd FROM money_kernel.pay_bundle_lines WHERE pay_id = v_pid AND direction = 'credit';

  IF v_pay.books_rate <> 150 THEN
    RAISE EXCEPTION 'same-profile transfer pays.books_rate expected 150, got %', v_pay.books_rate;
  END IF;
  IF v_deb.books_rate <> 150 OR v_deb.books_amount <> 7500 THEN
    RAISE EXCEPTION 'debit line expected rate=150, books=7500; got rate=%, books=%', v_deb.books_rate, v_deb.books_amount;
  END IF;
  IF v_crd.books_rate <> 1 OR v_crd.books_amount <> v_crd.amount THEN
    RAISE EXCEPTION 'BDT credit line expected rate=1, books=amount (%); got rate=%, books=%', v_crd.amount, v_crd.books_rate, v_crd.books_amount;
  END IF;

  -- P2P cross-currency transfer: 50 GBP (@150) -> Customer EUR (@130)
  v_res := public.rpc_provision_cashbook_currency(c.tenant_id, c.customer_prof, 'EUR', 'main', 130);
  v_eur_lot := (v_res ->> 'pot_id')::bigint;

  v_res := public.rpc_transfer_p2p(c.tenant_id, v_gbp_lot, v_eur_lot, 50, '{}'::jsonb, 'ias21-07-xfer2');
  v_pid := (v_res ->> 'pays_id')::bigint;

  SELECT * INTO v_pay FROM money_kernel.pays WHERE id = v_pid;
  SELECT * INTO v_deb FROM money_kernel.pay_bundle_lines WHERE pay_id = v_pid AND direction = 'debit';
  SELECT * INTO v_crd FROM money_kernel.pay_bundle_lines WHERE pay_id = v_pid AND direction = 'credit';

  IF v_pay.books_rate <> 150 THEN
    RAISE EXCEPTION 'P2P transfer pays.books_rate expected 150, got %', v_pay.books_rate;
  END IF;
  IF v_deb.books_rate <> 150 OR v_deb.books_amount <> 7500 THEN
    RAISE EXCEPTION 'P2P debit line expected rate=150, books=7500; got rate=%, books=%', v_deb.books_rate, v_deb.books_amount;
  END IF;
  IF v_crd.books_rate <> 130 OR v_crd.books_amount <> round(v_crd.amount * 130, 4) THEN
    RAISE EXCEPTION 'P2P EUR credit line expected rate=130, books=%; got rate=%, books=%',
      round(v_crd.amount * 130, 4), v_crd.books_rate, v_crd.books_amount;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-07', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-07', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-07'),
  'IAS21-07: same-profile and P2P FX transfers record exact pays.books_rate and debit/credit leg books amounts' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-07') || ']', '')
);

-- ============================================================================
-- IAS21-08: Unrealized FX revaluation on open GBP AR/AP & cash bundles + realized summary
-- BUG-HUNT: No IAS 21.23(a) unrealized FX revaluation RPC or realized FX summary RPC exists.
-- ============================================================================
DO $$
DECLARE
  c             ias21_ctx;
  v_res         jsonb;
  v_ap_open     bigint;
  v_ar_partial  bigint;
  v_future_ap   bigint;
  v_cust_lot    bigint;
  v_reval       jsonb;
  v_realized    jsonb;
  v_realized_empty jsonb;
  v_ap_row      jsonb;
  v_ar_row      jsonb;
  v_future_row  jsonb;
  v_ap_unr      numeric;
  v_ar_unr      numeric;
  v_exp_net     numeric;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- Open GBP AP bill: £100 booked @150 (2026-12-01), open at 2026-12-30 (closing rate = 156)
  -- Carrying = 15,000; Revalued = 15,600 => Unrealized FX Loss = -600.0000
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Open AP', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ap_open := (v_res ->> 'bill_id')::bigint;

  -- Future-dated GBP AP bill (2027-01-10): MUST be excluded from as_of_date = 2026-12-30 revaluation
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2027-01-10', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Future AP', 'quantity', 1, 'unit_price', 200, 'line_total', 200))
  ));
  v_future_ap := (v_res ->> 'bill_id')::bigint;

  -- Partially-paid GBP AR bill: £100 booked @150, £40 paid @152 => £60 open at closing rate 156
  -- Carrying open = 9,000; Revalued open = 9,360 => Unrealized FX Gain = +360.0000
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'manual_ar', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.customer_prof,
    'to_profile_id', c.tenant_prof_id, 'counterparty_profile_id', c.customer_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Partial AR', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ar_partial := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_deposit(c.tenant_id, c.customer_prof, 40, 'GBP', NULL, '{}'::jsonb, 'ias21-08-cdep', 152);
  v_cust_lot := (v_res ->> 'cash_bundle_id')::bigint;

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.customer_prof, v_cust_lot, 40,
    jsonb_build_array(jsonb_build_object('bill_id', v_ar_partial, 'amount', 40)),
    NULL, NULL, '{}'::jsonb, 'ias21-08-cpay'
  );

  -- Call unrealized revaluation as of 2026-12-30 (closing GBP rate = 156, ignoring 2027-01-15 rate 175)
  v_reval := public.rpc_fx_unrealized_revaluation(c.tenant_id, date '2026-12-30');

  SELECT elem INTO v_ap_row
    FROM jsonb_array_elements(v_reval -> 'open_bills') elem
   WHERE (elem ->> 'bill_id')::bigint = v_ap_open;

  SELECT elem INTO v_ar_row
    FROM jsonb_array_elements(v_reval -> 'open_bills') elem
   WHERE (elem ->> 'bill_id')::bigint = v_ar_partial;

  SELECT elem INTO v_future_row
    FROM jsonb_array_elements(v_reval -> 'open_bills') elem
   WHERE (elem ->> 'bill_id')::bigint = v_future_ap;

  IF v_ap_row IS NULL THEN
    RAISE EXCEPTION 'open AP bill % missing from rpc_fx_unrealized_revaluation', v_ap_open;
  END IF;
  IF v_ar_row IS NULL THEN
    RAISE EXCEPTION 'partial AR bill % missing from rpc_fx_unrealized_revaluation', v_ar_partial;
  END IF;
  IF v_future_row IS NOT NULL THEN
    RAISE EXCEPTION 'future-dated bill % (2027-01-10) erroneously included in 2026-12-30 revaluation', v_future_ap;
  END IF;

  v_ap_unr := (v_ap_row ->> 'unrealized_fx_gain_loss_bdt')::numeric;
  v_ar_unr := (v_ar_row ->> 'unrealized_fx_gain_loss_bdt')::numeric;

  IF v_ap_unr <> -600 THEN
    RAISE EXCEPTION 'open AP unrealized FX expected -600, got %', v_ap_unr;
  END IF;
  IF v_ar_unr <> 360 THEN
    RAISE EXCEPTION 'partial AR unrealized FX expected +360, got %', v_ar_unr;
  END IF;
  IF (v_ap_row ->> 'closing_rate')::numeric <> 156 THEN
    RAISE EXCEPTION 'expected closing_rate=156 on 2026-12-30, got %', v_ap_row ->> 'closing_rate';
  END IF;
  IF (v_reval ->> 'net_unrealized_fx_gain_loss_bdt')::numeric <>
     (v_reval ->> 'total_ar_unrealized_bdt')::numeric
     + (v_reval ->> 'total_ap_unrealized_bdt')::numeric
     + (v_reval ->> 'total_cash_unrealized_bdt')::numeric THEN
    RAISE EXCEPTION 'net_unrealized_fx_gain_loss_bdt does not equal AR + AP + Cash totals: %', v_reval;
  END IF;
  IF jsonb_array_length(v_reval -> 'open_cash_bundles') < 1 THEN
    RAISE EXCEPTION 'expected at least 1 open foreign cash bundle in revaluation payload';
  END IF;

  -- Check realized FX summary RPC reconciles exactly with posted bill_settlements and honors date filters
  v_realized := public.rpc_fx_realized_summary(c.tenant_id, date '2026-01-01', date '2027-12-31');
  SELECT COALESCE(SUM(bs.fx_realized_gain_loss_bdt), 0)
    INTO v_exp_net
    FROM money_kernel.bill_settlements bs
    JOIN money_kernel.pays p ON p.id = bs.pays_id AND p.tenant_id = bs.tenant_id
   WHERE bs.tenant_id = c.tenant_id
     AND bs.settlement_kind = 'pay'
     AND p.status = 'posted';

  IF (v_realized ->> 'net_realized_fx_gain_loss_bdt')::numeric <> v_exp_net THEN
    RAISE EXCEPTION 'rpc_fx_realized_summary net % <> actual posted settlements sum %',
      v_realized ->> 'net_realized_fx_gain_loss_bdt', v_exp_net;
  END IF;
  IF (v_realized ->> 'total_realized_gain_bdt')::numeric + (v_realized ->> 'total_realized_loss_bdt')::numeric <> v_exp_net THEN
    RAISE EXCEPTION 'rpc_fx_realized_summary gain + loss <> net: %', v_realized;
  END IF;

  v_realized_empty := public.rpc_fx_realized_summary(c.tenant_id, date '2020-01-01', date '2020-12-31');
  IF (v_realized_empty ->> 'settlement_count')::int <> 0 OR (v_realized_empty ->> 'net_realized_fx_gain_loss_bdt')::numeric <> 0 THEN
    RAISE EXCEPTION 'out-of-range realized summary expected 0, got %', v_realized_empty;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-08', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-08', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-08'),
  'IAS21-08: rpc_fx_unrealized_revaluation computes open GBP AP (-600) & partial AR (+360) at closing rate 156' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-08') || ']', '')
);

-- ============================================================================
-- IAS21-09: Rounding tolerances & zero-drift 3-way split allocation
-- ============================================================================
DO $$
DECLARE
  c             ias21_ctx;
  v_res         jsonb;
  v_b1          bigint;
  v_b2          bigint;
  v_b3          bigint;
  v_lot         bigint;
  v_pays_id     bigint;
  v_pay_books   numeric;
  v_sum_books   numeric;
  v_sum_fx      numeric;
  v_expected_fx numeric;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- Create 3 GBP AP bills booked @150: £33.3333, £33.3333, £33.3334 (total £100.0000)
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof, 'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Split 1', 'quantity', 1, 'unit_price', 33.3333, 'line_total', 33.3333))
  ));
  v_b1 := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof, 'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Split 2', 'quantity', 1, 'unit_price', 33.3333, 'line_total', 33.3333))
  ));
  v_b2 := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof, 'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Split 3', 'quantity', 1, 'unit_price', 33.3334, 'line_total', 33.3334))
  ));
  v_b3 := (v_res ->> 'bill_id')::bigint;

  -- Deposit £100 at 150.123456 => books_amount = 15012.3456
  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-09-dep', 150.123456);
  v_lot := (v_res ->> 'cash_bundle_id')::bigint;

  v_res := public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot, 100,
    jsonb_build_array(
      jsonb_build_object('bill_id', v_b1, 'amount', 33.3333),
      jsonb_build_object('bill_id', v_b2, 'amount', 33.3333),
      jsonb_build_object('bill_id', v_b3, 'amount', 33.3334)
    ),
    NULL, NULL, '{}'::jsonb, 'ias21-09-pay'
  );
  v_pays_id := (v_res ->> 'pays_id')::bigint;

  SELECT books_amount INTO v_pay_books FROM money_kernel.pays WHERE id = v_pays_id;
  SELECT SUM(allocated_books_amount), SUM(fx_realized_gain_loss_bdt)
    INTO v_sum_books, v_sum_fx
    FROM money_kernel.bill_settlements
   WHERE pays_id = v_pays_id;

  IF v_sum_books <> v_pay_books THEN
    RAISE EXCEPTION '3-way split rounding drift: sum(allocated_books_amount)=% <> pays.books_amount=%',
      v_sum_books, v_pay_books;
  END IF;

  -- Expected total FX = booking_bdt (15000.0000) - settlement_bdt (15012.3456) = -12.3456
  v_expected_fx := 15000.0000 - v_pay_books;
  IF ABS(v_sum_fx - v_expected_fx) > 0.0001 THEN
    RAISE EXCEPTION '3-way split FX sum % differs from expected % by more than 0.0001',
      v_sum_fx, v_expected_fx;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-09', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-09', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-09'),
  'IAS21-09: 3-way split allocation across GBP bills has zero books drift and FX reconciles within 0.0001' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-09') || ']', '')
);

-- ============================================================================
-- IAS21-10: Legacy bills_pays._kernel_settlement_amounts_from_pay_alloc cross-currency guard
-- BUG-HUNT: Uses p_pay.exchange_rate whenever settlement_currency_code <> BDT, even when
--           settlement_currency_code (USD) <> bill.txn_currency_code (GBP)!
-- ============================================================================
DO $$
DECLARE
  v_bill public.bills;
  v_pay  public.pays;
  v_out  record;
BEGIN
  v_bill.currency_code := 'BDT';
  v_bill.txn_currency_code := 'GBP';
  v_bill.books_exchange_rate := 150.000000;

  v_pay.id := 999999;
  v_pay.settlement_currency_code := 'USD';
  v_pay.exchange_rate := 120.000000;

  -- Settling 15,000 BDT against a GBP bill (@150) using a USD pay (@120):
  -- Must NOT divide 15,000 by USD rate 120 (= 125.00 GBP)! Must use bill's GBP rate 150 (= 100.00 GBP).
  SELECT * INTO v_out
    FROM public._kernel_settlement_amounts_from_pay_alloc(v_bill, v_pay, 15000.00);

  IF v_out.allocated_txn_amount <> 100.00 THEN
    RAISE EXCEPTION 'cross-currency pay divided by USD rate: expected allocated_txn_amount=100.00 GBP, got %',
      v_out.allocated_txn_amount;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-10', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-10', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-10'),
  'IAS21-10: legacy _kernel_settlement_amounts_from_pay_alloc ignores mismatched pay currency rate' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-10') || ']', '')
);

-- ============================================================================
-- IAS21-11: books_exchange_rates RLS tenant isolation
-- BUG-HUNT: books_exchange_rates_authenticated_policy has USING (true) WITH CHECK (true).
-- ============================================================================
DO $$
DECLARE
  c           ias21_ctx;
  v_cnt       int;
  v_updated   int;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- Switch to Tenant B authenticated user
  PERFORM set_config('role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  PERFORM set_config('request.jwt.claim.sub', c.other_user_id::text, true);
  PERFORM set_config('request.jwt.claim.email', c.other_email, true);
  PERFORM set_config('request.jwt.claim.tenant_id', c.other_tenant_id::text, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', c.other_user_id::text,
      'role', 'authenticated',
      'email', c.other_email,
      'tenant_id', c.other_tenant_id,
      'app_metadata', jsonb_build_object('tenant_id', c.other_tenant_id)
    )::text,
    true
  );

  SELECT count(*) INTO v_cnt
    FROM public.books_exchange_rates
   WHERE tenant_id = c.tenant_id;

  IF v_cnt > 0 THEN
    RAISE EXCEPTION 'Tenant B user can SELECT % rows of Tenant A books_exchange_rates', v_cnt;
  END IF;

  UPDATE public.books_exchange_rates
     SET rate = 1.000000
   WHERE tenant_id = c.tenant_id;
  GET DIAGNOSTICS v_updated = ROW_COUNT;
  IF v_updated > 0 THEN
    RAISE EXCEPTION 'Tenant B user mutated % rows of Tenant A books_exchange_rates', v_updated;
  END IF;

  BEGIN
    INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
    VALUES (c.tenant_id, 'BDT', 'JPY', 0.800000, date '2026-12-30');
    RAISE EXCEPTION 'Tenant B user inserted into Tenant A books_exchange_rates';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- expected RLS rejection
  END;

  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.role', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.email', '', true);
  PERFORM set_config('request.jwt.claim.tenant_id', '', true);
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_id);
  PERFORM pg_temp._ias21_rec('IAS21-11', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM set_config('role', 'postgres', true);
  PERFORM set_config('request.jwt.claim.role', '', true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('request.jwt.claim.email', '', true);
  PERFORM set_config('request.jwt.claim.tenant_id', '', true);
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_id);
  PERFORM pg_temp._ias21_rec('IAS21-11', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-11'),
  'IAS21-11: books_exchange_rates enforces tenant isolation under RLS (blocks cross-tenant read/write)' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-11') || ']', '')
);

-- ============================================================================
-- IAS21-12: Credit note document settlement uses booking_exchange_rate & records IAS 21 FX columns
-- ============================================================================
DO $$
DECLARE
  c           ias21_ctx;
  v_res       jsonb;
  v_ap_bill   bigint;
  v_lot_160   bigint;
  v_cn_same   bigint;
  v_cn_diff   bigint;
  v_s1        record;
  v_s2        record;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- GBP AP bill £100 dated 2026-12-01 (booked @150)
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'CN Target AP', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ap_bill := (v_res ->> 'bill_id')::bigint;

  -- Partially pay £40 @160 -> overwrites meta->>'books_exchange_rate' to 160 while booking_exchange_rate remains 150
  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 40, 'GBP', NULL, '{}'::jsonb, 'ias21-12-dep160', 160);
  v_lot_160 := (v_res ->> 'cash_bundle_id')::bigint;
  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_160, 40,
    jsonb_build_array(jsonb_build_object('bill_id', v_ap_bill, 'amount', 40)),
    NULL, NULL, '{}'::jsonb, 'ias21-12-pay40'
  );

  -- Supplier CN #1: £30 dated 2026-12-01 (spot @150) -> 0 FX delta, must NOT pick up overwritten 160
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'credit_note', 'parent_bill_id', v_ap_bill,
    'invoice_date', '2026-12-01', 'auto_issue', true,
    'meta', jsonb_build_object('reason', 'damaged goods'),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'CN Same Rate', 'quantity', 1, 'unit_price', 30, 'line_total', 30))
  ));
  v_cn_same := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_apply_document_settlement(c.tenant_id, v_cn_same, v_ap_bill, 30, 'ias21-12-cn1');
  SELECT allocated_books_amount, booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s1
    FROM money_kernel.bill_settlements
   WHERE id = (v_res ->> 'settlement_id')::bigint;

  IF v_s1.booking_books_rate <> 150 OR v_s1.settlement_books_rate <> 150
     OR v_s1.allocated_books_amount <> 4500 OR v_s1.fx_realized_gain_loss_bdt <> 0 THEN
    RAISE EXCEPTION 'CN same-rate mismatch: books=%, book_rate=%, settle_rate=%, fx=% (expected 4500, 150, 150, 0)',
      v_s1.allocated_books_amount, v_s1.booking_books_rate, v_s1.settlement_books_rate, v_s1.fx_realized_gain_loss_bdt;
  END IF;

  -- Supplier CN #2: £30 dated 2026-12-30 (spot @156) -> booking 4500 vs CN 4680 => AP FX delta = -180
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'credit_note', 'parent_bill_id', v_ap_bill,
    'invoice_date', '2026-12-30', 'auto_issue', true,
    'meta', jsonb_build_object('reason', 'later price adjustment'),
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'CN Diff Rate', 'quantity', 1, 'unit_price', 30, 'line_total', 30))
  ));
  v_cn_diff := (v_res ->> 'bill_id')::bigint;

  v_res := public.rpc_apply_document_settlement(c.tenant_id, v_cn_diff, v_ap_bill, 30, 'ias21-12-cn2');
  SELECT allocated_books_amount, booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s2
    FROM money_kernel.bill_settlements
   WHERE id = (v_res ->> 'settlement_id')::bigint;

  IF v_s2.booking_books_rate <> 150 OR v_s2.settlement_books_rate <> 156
     OR v_s2.allocated_books_amount <> 4680 OR v_s2.fx_realized_gain_loss_bdt <> -180 THEN
    RAISE EXCEPTION 'CN diff-rate mismatch: books=%, book_rate=%, settle_rate=%, fx=% (expected 4680, 150, 156, -180)',
      v_s2.allocated_books_amount, v_s2.booking_books_rate, v_s2.settlement_books_rate, v_s2.fx_realized_gain_loss_bdt;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-12', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-12', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-12'),
  'IAS21-12: credit note settlement uses immutable booking_exchange_rate and records IAS 21 FX columns' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-12') || ']', '')
);

-- ============================================================================
-- IAS21-13: Multi-lot AR collection auto-provisions payee bundle at weighted rate
-- ============================================================================
DO $$
DECLARE
  c           ias21_ctx;
  v_res       jsonb;
  v_ar_eur    bigint;
  v_lot_132   bigint;
  v_lot_138   bigint;
  v_to_bundle bigint;
  v_to_rate   numeric;
  v_s         record;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  -- EUR AR bill: €100 dated 2026-12-01 (booked @130)
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'manual_ar', 'currency_code', 'EUR',
    'invoice_date', '2026-12-01', 'from_profile_id', c.customer_prof,
    'to_profile_id', c.tenant_prof_id, 'counterparty_profile_id', c.customer_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'EUR AR Multi-lot', 'quantity', 1, 'unit_price', 100, 'line_total', 100))
  ));
  v_ar_eur := (v_res ->> 'bill_id')::bigint;

  -- Customer EUR lots: €40 @132 (= 5,280) + €60 @138 (= 8,280) => total 13,560, weighted = 135.600000
  v_res := public.rpc_deposit(c.tenant_id, c.customer_prof, 40, 'EUR', NULL, '{}'::jsonb, 'ias21-13-eur1', 132);
  v_lot_132 := (v_res ->> 'cash_bundle_id')::bigint;
  v_res := public.rpc_deposit(c.tenant_id, c.customer_prof, 60, 'EUR', NULL, '{}'::jsonb, 'ias21-13-eur2', 138);
  v_lot_138 := (v_res ->> 'cash_bundle_id')::bigint;

  v_res := public.rpc_pay_bills(
    c.tenant_id, c.customer_prof, v_lot_132, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_ar_eur, 'amount', 100)),
    NULL,
    jsonb_build_array(
      jsonb_build_object('cash_bundle_id', v_lot_132, 'amount', 40),
      jsonb_build_object('cash_bundle_id', v_lot_138, 'amount', 60)
    ),
    '{}'::jsonb, 'ias21-13-pay'
  );
  v_to_bundle := (v_res ->> 'to_cash_bundle_id')::bigint;

  SELECT books_rate INTO v_to_rate FROM money_kernel.cash_bundles WHERE id = v_to_bundle;
  IF v_to_rate <> 135.600000 THEN
    RAISE EXCEPTION 'auto-provisioned tenant EUR bundle expected weighted rate 135.6, got %', v_to_rate;
  END IF;

  SELECT booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_ar_eur AND settlement_kind = 'pay';

  IF v_s.booking_books_rate <> 130 OR v_s.settlement_books_rate <> 135.6
     OR v_s.fx_realized_gain_loss_bdt <> 560 THEN
    RAISE EXCEPTION 'multi-lot AR settlement mismatch: book=%, settle=%, fx=% (expected 130, 135.6, +560)',
      v_s.booking_books_rate, v_s.settlement_books_rate, v_s.fx_realized_gain_loss_bdt;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-13', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-13', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-13'),
  'IAS21-13: multi-lot AR collection auto-provisions tenant payee bundle at weighted rate (135.6) & records +560 FX gain' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-13') || ']', '')
);

-- ============================================================================
-- IAS21-14: Partially allocated FX payment records proportional books & realized FX
-- ============================================================================
DO $$
DECLARE
  c         ias21_ctx;
  v_res     jsonb;
  v_ap_bill bigint;
  v_lot_154 bigint;
  v_s       record;
BEGIN
  SELECT * INTO c FROM ias21_ctx;

  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_id, 'kind', 'proxy_purchase_ap', 'currency_code', 'GBP',
    'invoice_date', '2026-12-01', 'from_profile_id', c.tenant_prof_id,
    'to_profile_id', c.supplier_prof, 'counterparty_profile_id', c.supplier_prof,
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Partial Alloc AP', 'quantity', 1, 'unit_price', 60, 'line_total', 60))
  ));
  v_ap_bill := (v_res ->> 'bill_id')::bigint;

  -- Pay £100 @154 (= 15,400) but allocate only £60 -> proportional books = 9,240 vs booking 9,000 => FX Loss = -240
  v_res := public.rpc_deposit(c.tenant_id, c.tenant_prof_id, 100, 'GBP', NULL, '{}'::jsonb, 'ias21-14-dep154', 154);
  v_lot_154 := (v_res ->> 'cash_bundle_id')::bigint;

  PERFORM public.rpc_pay_bills(
    c.tenant_id, c.tenant_prof_id, v_lot_154, 100,
    jsonb_build_array(jsonb_build_object('bill_id', v_ap_bill, 'amount', 60)),
    NULL, NULL, '{}'::jsonb, 'ias21-14-pay'
  );

  SELECT allocated_books_amount, booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    INTO v_s
    FROM money_kernel.bill_settlements
   WHERE bill_id = v_ap_bill AND settlement_kind = 'pay';

  IF v_s.allocated_books_amount <> 9240 OR v_s.booking_books_rate <> 150
     OR v_s.settlement_books_rate <> 154 OR v_s.fx_realized_gain_loss_bdt <> -240 THEN
    RAISE EXCEPTION 'partial-alloc FX mismatch: books=%, book_rate=%, settle_rate=%, fx=% (expected 9240, 150, 154, -240)',
      v_s.allocated_books_amount, v_s.booking_books_rate, v_s.settlement_books_rate, v_s.fx_realized_gain_loss_bdt;
  END IF;

  PERFORM pg_temp._ias21_rec('IAS21-14', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._ias21_rec('IAS21-14', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM ias21_results WHERE test_id = 'IAS21-14'),
  'IAS21-14: partially allocated FX payment computes proportional books (9240) & exact realized FX loss (-240)' ||
  COALESCE(' [' || (SELECT detail FROM ias21_results WHERE test_id = 'IAS21-14') || ']', '')
);

SELECT * FROM finish();

ROLLBACK;
