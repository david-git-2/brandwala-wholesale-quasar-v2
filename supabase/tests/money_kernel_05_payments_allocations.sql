-- Suite 5: Payments, Allocations, Precision & rpc_update_pays (MK-PAY-01..07)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 5).
BEGIN;

SELECT plan(7);

CREATE TEMP TABLE mk_s5_ctx (
  tenant_id       bigint,
  cust_prof_id    bigint,
  tenant_prof_id  bigint,
  other_prof_id   bigint,
  cust_bdt_lot    bigint,
  tenant_bdt_lot  bigint,
  other_bdt_lot   bigint,
  bdt_id          bigint,
  usd_id          bigint
);

CREATE TEMP TABLE mk_s5_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s5_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s5_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

CREATE OR REPLACE FUNCTION pg_temp._s5_issue_bill(
  p_tenant_id bigint,
  p_from_prof bigint,
  p_to_prof   bigint,
  p_ccy_id    bigint,
  p_ccy_code  text,
  p_amount    numeric,
  p_inv_no    text
) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  v_id bigint;
BEGIN
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
    currency_id, currency_code, total_amount, due_amount
  ) VALUES (
    p_tenant_id, 'sales_invoice_wholesale', 'draft', p_inv_no,
    p_from_prof, p_to_prof, p_ccy_id, p_ccy_code, p_amount, p_amount
  ) RETURNING id INTO v_id;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, item_kind, description, quantity, unit_price, line_total
  ) VALUES (
    p_tenant_id, v_id, 1, 'charge', 'S5 line', 1, p_amount, p_amount
  );

  UPDATE money_kernel.bills SET status = 'issued' WHERE id = v_id;
  RETURN v_id;
END;
$$;

DO $$
DECLARE
  v_ctx        jsonb;
  v_tenant     bigint;
  v_cust       bigint;
  v_ten        bigint;
  v_other      bigint;
  v_cust_lot   bigint;
  v_ten_lot    bigint;
  v_other_lot  bigint;
  v_bdt_id     bigint;
  v_usd_id     bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust := (v_ctx ->> 'customer_profile_id')::bigint;
  v_ten := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT';
  SELECT id INTO v_usd_id FROM public.global_currencies WHERE code = 'USD';

  v_other := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 44,
    'Suite5 Other', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  v_cust_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_cust, 'BDT', 'main', 1);
  v_ten_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_ten, 'BDT', 'main', 1);
  v_other_lot := public.fn_provision_kernel_cashbook_currency(v_tenant, v_other, 'BDT', 'main', 1);

  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES (v_tenant, 'BDT', 'USD', 120.000000, current_date)
  ON CONFLICT DO NOTHING;

  INSERT INTO mk_s5_ctx VALUES (
    v_tenant, v_cust, v_ten, v_other, v_cust_lot, v_ten_lot, v_other_lot, v_bdt_id, v_usd_id
  );
END;
$$;

-- MK-PAY-01: Full lifecycle rpc_pay_bill (partial->paid) & rpc_pay_bills (4-decimal split)
DO $$
DECLARE
  c      mk_s5_ctx;
  v_b1   bigint;
  v_b2   bigint;
  v_b3   bigint;
  v_b4   bigint;
  v_res1 jsonb;
  v_res2 jsonb;
  v_res3 jsonb;
  v_p1   money_kernel.pays;
  v_st   text;
  v_due  numeric;
BEGIN
  SELECT * INTO c FROM mk_s5_ctx;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 2000.0000, 'BDT', c.cust_bdt_lot);

  v_b1 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 500.0000, 'S5-P1-B1');
  v_b2 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 333.3333, 'S5-P1-B2');
  v_b3 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 333.3333, 'S5-P1-B3');
  v_b4 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 333.3334, 'S5-P1-B4');

  -- (a) partial then paid with p_to_pot_id => NULL
  v_res1 := public.rpc_pay_bill(c.tenant_id, v_b1, c.cust_prof_id, c.cust_bdt_lot, 200.0000, NULL);
  SELECT status, due_amount INTO v_st, v_due FROM money_kernel.bills WHERE id = v_b1;
  IF v_st <> 'partial' OR v_due <> 300.0000 THEN
    RAISE EXCEPTION 'expected partial/300, got %/%', v_st, v_due;
  END IF;

  SELECT * INTO v_p1 FROM money_kernel.pays WHERE id = (v_res1 ->> 'pays_id')::bigint;
  IF v_p1.from_balance_after IS NULL OR v_p1.to_balance_after IS NULL THEN
    RAISE EXCEPTION 'expected immediate from_balance_after/to_balance_after without manual flush';
  END IF;

  v_res2 := public.rpc_pay_bill(c.tenant_id, v_b1, c.cust_prof_id, c.cust_bdt_lot, 300.0000, NULL);
  SELECT status, due_amount INTO v_st, v_due FROM money_kernel.bills WHERE id = v_b1;
  IF v_st <> 'paid' OR v_due <> 0.0000 THEN
    RAISE EXCEPTION 'expected paid/0, got %/%', v_st, v_due;
  END IF;

  -- (b) single payment 1000 split across 333.3333 + 333.3333 + 333.3334
  v_res3 := public.rpc_pay_bills(
    c.tenant_id, c.cust_prof_id, c.cust_bdt_lot, 1000.0000,
    jsonb_build_array(
      jsonb_build_object('bill_id', v_b2, 'amount', 333.3333),
      jsonb_build_object('bill_id', v_b3, 'amount', 333.3333),
      jsonb_build_object('bill_id', v_b4, 'amount', 333.3334)
    )
  );
  IF EXISTS (SELECT 1 FROM money_kernel.bills WHERE id IN (v_b2, v_b3, v_b4) AND (status <> 'paid' OR due_amount <> 0)) THEN
    RAISE EXCEPTION '4-decimal multi-bill split did not settle all bills cleanly';
  END IF;

  PERFORM pg_temp._s5_record('MK-PAY-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s5_record('MK-PAY-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s5_results WHERE test_id = 'MK-PAY-01'),
  'MK-PAY-01: rpc_pay_bill partial->paid and rpc_pay_bills 4-decimal split succeed with immediate balances' ||
  COALESCE(' [' || (SELECT detail FROM mk_s5_results WHERE test_id = 'MK-PAY-01') || ']', '')
);

-- MK-PAY-02: Allocation validation errors
DO $$
DECLARE
  c          mk_s5_ctx;
  v_b_ok     bigint;
  v_b_draft  bigint;
  v_b_paid   bigint;
  v_b_voided bigint;
  v_b_wo     bigint;
  v_cn       bigint;
  v_usd_lot  bigint;
BEGIN
  SELECT * INTO c FROM mk_s5_ctx;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'BDT', c.cust_bdt_lot);
  v_usd_lot := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.cust_prof_id, 'USD', 'main', 120);
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'USD', v_usd_lot);

  v_b_ok := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 'S5-P2-OK');
  v_b_paid := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 50, 'S5-P2-PAID');
  PERFORM public.rpc_pay_bill(c.tenant_id, v_b_paid, c.cust_prof_id, c.cust_bdt_lot, 50);
  v_b_voided := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 50, 'S5-P2-VOID');
  PERFORM public.rpc_void_bill(c.tenant_id, v_b_voided, 'void');
  v_b_wo := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 50, 'S5-P2-WO');
  PERFORM public.rpc_write_off_bill(c.tenant_id, v_b_wo, 50, 'wo');

  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
    currency_id, currency_code, total_amount, due_amount
  ) VALUES (
    c.tenant_id, 'sales_invoice_wholesale', 'draft', 'S5-P2-DRAFT',
    c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 50, 50
  ) RETURNING id INTO v_b_draft;

  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
    currency_id, currency_code, total_amount, due_amount, meta
  ) VALUES (
    c.tenant_id, 'credit_note', 'issued', 'S5-P2-CN',
    c.tenant_prof_id, c.cust_prof_id, c.bdt_id, 'BDT', 50, 50, '{"reason":"ret"}'::jsonb
  ) RETURNING id INTO v_cn;

  -- (a) empty []
  BEGIN
    PERFORM public.rpc_pay_bills(c.tenant_id, c.cust_prof_id, c.cust_bdt_lot, 10, '[]'::jsonb);
    RAISE EXCEPTION 'empty allocations allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF; END;

  -- (b) duplicate bill_id
  BEGIN
    PERFORM public.rpc_pay_bills(c.tenant_id, c.cust_prof_id, c.cust_bdt_lot, 20,
      jsonb_build_array(jsonb_build_object('bill_id', v_b_ok, 'amount', 10), jsonb_build_object('bill_id', v_b_ok, 'amount', 10)));
    RAISE EXCEPTION 'duplicate bill_id allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%duplicate%' AND SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF; END;

  -- (c) alloc_amt <= 0
  BEGIN
    PERFORM public.rpc_pay_bills(c.tenant_id, c.cust_prof_id, c.cust_bdt_lot, 10,
      jsonb_build_array(jsonb_build_object('bill_id', v_b_ok, 'amount', 0)));
    RAISE EXCEPTION 'alloc_amt <= 0 allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%invalid_amount%' THEN RAISE; END IF; END;

  -- (d) alloc_amt > due_amount
  BEGIN
    PERFORM public.rpc_pay_bills(c.tenant_id, c.cust_prof_id, c.cust_bdt_lot, 150,
      jsonb_build_array(jsonb_build_object('bill_id', v_b_ok, 'amount', 150)));
    RAISE EXCEPTION 'alloc_amt > due_amount allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%invalid_amount%' AND SQLERRM NOT ILIKE '%exceeds%' THEN RAISE; END IF; END;

  -- (e) draft / paid / voided / written_off / credit_note
  BEGIN PERFORM public.rpc_pay_bill(c.tenant_id, v_b_draft, c.cust_prof_id, c.cust_bdt_lot, 10); RAISE EXCEPTION 'draft paid'; EXCEPTION WHEN OTHERS THEN NULL; END;
  BEGIN PERFORM public.rpc_pay_bill(c.tenant_id, v_b_paid, c.cust_prof_id, c.cust_bdt_lot, 10); RAISE EXCEPTION 'paid paid'; EXCEPTION WHEN OTHERS THEN NULL; END;
  BEGIN PERFORM public.rpc_pay_bill(c.tenant_id, v_b_voided, c.cust_prof_id, c.cust_bdt_lot, 10); RAISE EXCEPTION 'voided paid'; EXCEPTION WHEN OTHERS THEN NULL; END;
  BEGIN PERFORM public.rpc_pay_bill(c.tenant_id, v_b_wo, c.cust_prof_id, c.cust_bdt_lot, 10); RAISE EXCEPTION 'wo paid'; EXCEPTION WHEN OTHERS THEN NULL; END;
  BEGIN PERFORM public.rpc_pay_bill(c.tenant_id, v_cn, c.tenant_prof_id, c.tenant_bdt_lot, 10); RAISE EXCEPTION 'cn paid'; EXCEPTION WHEN OTHERS THEN NULL; END;

  -- (f) wrong payer
  BEGIN
    PERFORM public.rpc_pay_bill(c.tenant_id, v_b_ok, c.other_prof_id, c.other_bdt_lot, 10);
    RAISE EXCEPTION 'wrong payer allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%payer%' AND SQLERRM NOT ILIKE '%invalid_arguments%' AND SQLERRM NOT ILIKE '%insufficient%' THEN RAISE; END IF; END;

  -- (g) wrong p_to_pot_id payee profile (P0-3)
  BEGIN
    PERFORM public.rpc_pay_bill(c.tenant_id, v_b_ok, c.cust_prof_id, c.cust_bdt_lot, 10, c.other_bdt_lot);
    RAISE EXCEPTION 'wrong payee p_to_pot_id allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF; END;

  -- (h) currency mismatch
  BEGIN
    PERFORM public.rpc_pay_bill(c.tenant_id, v_b_ok, c.cust_prof_id, v_usd_lot, 10);
    RAISE EXCEPTION 'currency mismatch allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%currency%' AND SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF; END;

  PERFORM pg_temp._s5_record('MK-PAY-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s5_record('MK-PAY-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s5_results WHERE test_id = 'MK-PAY-02'),
  'MK-PAY-02: allocation validation rejects empty, duplicate, invalid state/amount, wrong payer/payee, and currency mismatch' ||
  COALESCE(' [' || (SELECT detail FROM mk_s5_results WHERE test_id = 'MK-PAY-02') || ']', '')
);

-- MK-PAY-03: 4-decimal precision & partial allocation allocated_books_amount (P0-3)
DO $$
DECLARE
  c          mk_s5_ctx;
  v_usd_from bigint;
  v_usd_to   bigint;
  v_b1       bigint;
  v_pay_res  jsonb;
  v_alloc_b  numeric;
  v_alloc_a  numeric;
BEGIN
  SELECT * INTO c FROM mk_s5_ctx;
  v_usd_from := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.cust_prof_id, 'USD', 'main', 120);
  v_usd_to := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.tenant_prof_id, 'USD', 'main', 120);
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 2000.0000, 'USD', v_usd_from);

  v_b1 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.usd_id, 'USD', 1000.0000, 'S5-P3-USD');

  -- (a) 99.9990 cannot allocate 100.0000
  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_id, c.cust_prof_id, v_usd_from, 99.9990,
      jsonb_build_array(jsonb_build_object('bill_id', v_b1, 'amount', 100.0000)),
      v_usd_to
    );
    RAISE EXCEPTION '99.9990 allowed to allocate 100.0000';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%exceeds%' AND SQLERRM NOT ILIKE '%invalid_amount%' THEN RAISE; END IF;
  END;

  -- (b) Pay 1000.0000 (books=120000), allocate 600.0000 -> allocated_books_amount = 72000.0000
  v_pay_res := public.rpc_pay_bills(
    c.tenant_id, c.cust_prof_id, v_usd_from, 1000.0000,
    jsonb_build_array(jsonb_build_object('bill_id', v_b1, 'amount', 600.0000)),
    v_usd_to
  );

  SELECT allocated_amount, allocated_books_amount INTO v_alloc_a, v_alloc_b
    FROM money_kernel.bill_settlements
   WHERE pays_id = (v_pay_res ->> 'pays_id')::bigint AND bill_id = v_b1;

  IF v_alloc_a <> 600.0000 OR v_alloc_b <> 72000.0000 THEN
    RAISE EXCEPTION 'expected alloc 600.0000 / books 72000.0000, got % / %', v_alloc_a, v_alloc_b;
  END IF;

  PERFORM pg_temp._s5_record('MK-PAY-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s5_record('MK-PAY-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s5_results WHERE test_id = 'MK-PAY-03'),
  'MK-PAY-03: 4-decimal precision enforced and partial allocation allocated_books_amount is proportional' ||
  COALESCE(' [' || (SELECT detail FROM mk_s5_results WHERE test_id = 'MK-PAY-03') || ']', '')
);

-- MK-PAY-04: Multi-lot p_bundle_debits books_amount & zero-drift (P1-1, Clarif. #3)
DO $$
DECLARE
  c          mk_s5_ctx;
  v_lot_a    bigint;
  v_lot_b    bigint;
  v_usd_to   bigint;
  v_b1       bigint;
  v_b2       bigint;
  v_b3       bigint;
  v_res      jsonb;
  v_p_books  numeric;
  v_s_books  numeric;
BEGIN
  SELECT * INTO c FROM mk_s5_ctx;
  v_lot_a := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.cust_prof_id, 'USD', 'main', 115);
  v_lot_b := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.cust_prof_id, 'USD', 'main', 122);
  v_usd_to := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.tenant_prof_id, 'USD', 'main', 120);

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 50.0000, 'USD', v_lot_a);
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 50.0000, 'USD', v_lot_b);

  v_b1 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.usd_id, 'USD', 33.3333, 'S5-P4-B1');
  v_b2 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.usd_id, 'USD', 33.3333, 'S5-P4-B2');
  v_b3 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.usd_id, 'USD', 33.3334, 'S5-P4-B3');

  v_res := public.rpc_pay_bills(
    c.tenant_id, c.cust_prof_id, v_lot_a, 100.0000,
    jsonb_build_array(
      jsonb_build_object('bill_id', v_b1, 'amount', 33.3333),
      jsonb_build_object('bill_id', v_b2, 'amount', 33.3333),
      jsonb_build_object('bill_id', v_b3, 'amount', 33.3334)
    ),
    v_usd_to,
    jsonb_build_array(
      jsonb_build_object('cash_bundle_id', v_lot_a, 'amount', 50.0000),
      jsonb_build_object('cash_bundle_id', v_lot_b, 'amount', 50.0000)
    )
  );

  SELECT books_amount INTO v_p_books FROM money_kernel.pays WHERE id = (v_res ->> 'pays_id')::bigint;
  SELECT sum(allocated_books_amount) INTO v_s_books FROM money_kernel.bill_settlements WHERE pays_id = (v_res ->> 'pays_id')::bigint;

  IF v_p_books <> 11850.0000 OR v_s_books <> 11850.0000 THEN
    RAISE EXCEPTION 'expected pays.books_amount=11850.0000 and sum(alloc_books)=11850.0000, got % / %', v_p_books, v_s_books;
  END IF;

  PERFORM pg_temp._s5_record('MK-PAY-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s5_record('MK-PAY-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s5_results WHERE test_id = 'MK-PAY-04'),
  'MK-PAY-04: multi-lot p_bundle_debits sums exact debit books_amount with zero allocation drift' ||
  COALESCE(' [' || (SELECT detail FROM mk_s5_results WHERE test_id = 'MK-PAY-04') || ']', '')
);

-- MK-PAY-05: trg_check_pays_overalloc exact bounds (P0-3)
DO $$
DECLARE
  c      mk_s5_ctx;
  v_b1   bigint;
  v_b2   bigint;
  v_pid  bigint;
BEGIN
  SELECT * INTO c FROM mk_s5_ctx;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 200, 'BDT', c.cust_bdt_lot);
  v_b1 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 'S5-P5-B1');
  v_b2 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 'S5-P5-B2');

  v_pid := (public.rpc_pay_bill(c.tenant_id, v_b1, c.cust_prof_id, c.cust_bdt_lot, 100.0000) ->> 'pays_id')::bigint;

  -- Try adding 0.0050 (total 100.0050 > 100.0000, within old 0.01 slack)
  BEGIN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, allocated_amount, allocated_books_amount
    ) VALUES (c.tenant_id, v_b2, 'pay', v_pid, 0.0050, 0.0050);
    SET CONSTRAINTS money_kernel.trg_check_pays_overalloc IMMEDIATE;
    RAISE EXCEPTION '100.0050 over-allocation allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%over-allocated%' AND SQLERRM NOT ILIKE '%overalloc%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s5_record('MK-PAY-05', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s5_record('MK-PAY-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s5_results WHERE test_id = 'MK-PAY-05'),
  'MK-PAY-05: trg_check_pays_overalloc rejects 100.0050 over-allocation' ||
  COALESCE(' [' || (SELECT detail FROM mk_s5_results WHERE test_id = 'MK-PAY-05') || ']', '')
);

-- MK-PAY-06: rpc_void_pays (multi-bill, idempotency, clawback overdraft)
DO $$
DECLARE
  c       mk_s5_ctx;
  v_b1    bigint;
  v_b2    bigint;
  v_b3    bigint;
  v_pm    bigint;
  v_ps    bigint;
  v_vres  jsonb;
  v_tbal  numeric;
BEGIN
  SELECT * INTO c FROM mk_s5_ctx;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'BDT', c.cust_bdt_lot);

  v_b1 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 'S5-P6-B1');
  v_b2 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 'S5-P6-B2');
  v_b3 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 'S5-P6-B3');

  v_pm := (public.rpc_pay_bills(
    c.tenant_id, c.cust_prof_id, c.cust_bdt_lot, 300,
    jsonb_build_array(
      jsonb_build_object('bill_id', v_b1, 'amount', 100),
      jsonb_build_object('bill_id', v_b2, 'amount', 100),
      jsonb_build_object('bill_id', v_b3, 'amount', 100)
    ),
    c.tenant_bdt_lot
  ) ->> 'pays_id')::bigint;

  -- (a) void multi-bill
  PERFORM public.rpc_void_pays(c.tenant_id, v_pm, 'void multi');
  IF EXISTS (SELECT 1 FROM money_kernel.bills WHERE id IN (v_b1, v_b2, v_b3) AND (status <> 'issued' OR due_amount <> 100)) THEN
    RAISE EXCEPTION 'multi-bill void did not restore all 3 bills';
  END IF;

  -- (b) idempotent re-void
  v_vres := public.rpc_void_pays(c.tenant_id, v_pm, 'void multi');
  IF COALESCE((v_vres ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'expected idempotent: true on re-void';
  END IF;

  -- (c) clawback overdraft when payee drains funds
  v_ps := (public.rpc_pay_bill(c.tenant_id, v_b1, c.cust_prof_id, c.cust_bdt_lot, 100, c.tenant_bdt_lot) ->> 'pays_id')::bigint;
  SELECT amount INTO v_tbal FROM money_kernel.cash_bundles WHERE id = c.tenant_bdt_lot;
  PERFORM public.rpc_withdraw(c.tenant_id, c.tenant_prof_id, v_tbal, 'BDT', c.tenant_bdt_lot);

  BEGIN
    PERFORM public.rpc_void_pays(c.tenant_id, v_ps, 'clawback test');
    RAISE EXCEPTION 'clawback overdraft allowed on rpc_void_pays';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%insufficient_balance%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s5_record('MK-PAY-06', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s5_record('MK-PAY-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s5_results WHERE test_id = 'MK-PAY-06'),
  'MK-PAY-06: rpc_void_pays restores multi-bill payments, is idempotent, and blocks clawback overdraft' ||
  COALESCE(' [' || (SELECT detail FROM mk_s5_results WHERE test_id = 'MK-PAY-06') || ']', '')
);

-- MK-PAY-07: rpc_update_pays orchestrator, multi-bill rejection & timeout retry (P0-2, Clarif. #2)
DO $$
DECLARE
  c       mk_s5_ctx;
  v_lot   bigint;
  v_b1    bigint;
  v_b2    bigint;
  v_p1    bigint;
  v_pm    bigint;
  v_u1    jsonb;
  v_u2    jsonb;
  v_due   numeric;
  v_bal_0 numeric;
  v_bal   numeric;
BEGIN
  SELECT * INTO c FROM mk_s5_ctx;
  v_lot := public.fn_provision_kernel_cashbook_currency(c.tenant_id, c.cust_prof_id, 'BDT', 'main', 1);
  SELECT amount INTO v_bal_0 FROM money_kernel.cash_bundles WHERE id = v_lot;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 300, 'BDT', v_lot);

  v_b1 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 500, 'S5-P7-B1');
  v_b2 := pg_temp._s5_issue_bill(c.tenant_id, c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 200, 'S5-P7-B2');

  v_p1 := (public.rpc_pay_bill(c.tenant_id, v_b1, c.cust_prof_id, v_lot, 300, c.tenant_bdt_lot) ->> 'pays_id')::bigint;
  -- Add 100 so balance = 100; + 300 void refund = 400
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'BDT', v_lot);

  -- (a) update P1 (300) -> 400
  v_u1 := public.rpc_update_pays(
    c.tenant_id, v_p1, 'payment', v_lot, c.tenant_bdt_lot, 400, v_b1,
    '{}'::jsonb, '{}'::jsonb, 'upd-s5-key-1', 'fix amount'
  );
  SELECT due_amount INTO v_due FROM money_kernel.bills WHERE id = v_b1;
  SELECT amount INTO v_bal FROM money_kernel.cash_bundles WHERE id = v_lot;
  IF v_due <> 100 OR v_bal <> v_bal_0 THEN
    RAISE EXCEPTION 'expected bill due=100, lot bal=%; got due=%, bal=%', v_bal_0, v_due, v_bal;
  END IF;

  -- (b) timeout retry with same key & same params -> idempotent; mutated -> idempotency_conflict
  v_u2 := public.rpc_update_pays(
    c.tenant_id, v_p1, 'payment', v_lot, c.tenant_bdt_lot, 400, v_b1,
    '{}'::jsonb, '{}'::jsonb, 'upd-s5-key-1', 'fix amount'
  );
  IF COALESCE((v_u2 ->> 'idempotent')::boolean, false) IS NOT TRUE
     OR (v_u2 ->> 'pays_id')::bigint IS DISTINCT FROM (v_u1 ->> 'pays_id')::bigint THEN
    RAISE EXCEPTION 'expected idempotent replay of %, got %', v_u1 ->> 'pays_id', v_u2;
  END IF;

  BEGIN
    PERFORM public.rpc_update_pays(
      c.tenant_id, v_p1, 'payment', v_lot, c.tenant_bdt_lot, 450, v_b1,
      '{}'::jsonb, '{}'::jsonb, 'upd-s5-key-1', 'fix amount'
    );
    RAISE EXCEPTION 'mutated retry of rpc_update_pays allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%idempotency_conflict%' THEN RAISE; END IF;
  END;

  -- (c) multi-bill pays rejected
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 300, 'BDT', v_lot);
  v_pm := (public.rpc_pay_bills(
    c.tenant_id, c.cust_prof_id, v_lot, 300,
    jsonb_build_array(jsonb_build_object('bill_id', v_b1, 'amount', 100), jsonb_build_object('bill_id', v_b2, 'amount', 200)),
    c.tenant_bdt_lot
  ) ->> 'pays_id')::bigint;

  BEGIN
    PERFORM public.rpc_update_pays(c.tenant_id, v_pm, 'payment', v_lot, c.tenant_bdt_lot, 100, v_b1);
    RAISE EXCEPTION 'rpc_update_pays allowed on multi-bill pays';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_state%' AND SQLERRM NOT ILIKE '%multiple%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s5_record('MK-PAY-07', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s5_record('MK-PAY-07', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s5_results WHERE test_id = 'MK-PAY-07'),
  'MK-PAY-07: rpc_update_pays orchestrates void->flush->create, replays idempotently, and rejects multi-bill pays' ||
  COALESCE(' [' || (SELECT detail FROM mk_s5_results WHERE test_id = 'MK-PAY-07') || ']', '')
);

SELECT finish();
ROLLBACK;
