-- Suite 9: Idempotency, Timezones & Deferred Commit (MK-IDEM-01..02, MK-DATE-01, MK-DEFER-01)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 9).
BEGIN;

SELECT plan(4);

CREATE TEMP TABLE mk_s9_ctx (
  tenant_a     bigint,
  tenant_b     bigint,
  cust_a       bigint,
  ten_a        bigint,
  cust_b       bigint,
  lot_a1       bigint,
  lot_a2       bigint,
  lot_b1       bigint,
  bdt_id       bigint
);

CREATE TEMP TABLE mk_s9_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s9_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s9_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

DO $$
DECLARE
  v_ctx_a  jsonb;
  v_ctx_b  jsonb;
  v_ta     bigint;
  v_tb     bigint;
  v_ca     bigint;
  v_ta_p   bigint;
  v_cb     bigint;
  v_la1    bigint;
  v_la2    bigint;
  v_lb1    bigint;
  v_bdt    bigint;
BEGIN
  v_ctx_a := public._test_money_kernel_bootstrap();
  v_ta := (v_ctx_a ->> 'tenant_id')::bigint;
  v_ca := (v_ctx_a ->> 'customer_profile_id')::bigint;
  v_ta_p := (v_ctx_a ->> 'tenant_profile_id')::bigint;

  v_ctx_b := public._test_money_kernel_bootstrap();
  v_tb := (v_ctx_b ->> 'tenant_id')::bigint;
  v_cb := (v_ctx_b ->> 'customer_profile_id')::bigint;

  SELECT id INTO v_bdt FROM public.global_currencies WHERE code = 'BDT';

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_ta);
  v_la1 := public.fn_provision_kernel_cashbook_currency(v_ta, v_ca, 'BDT', 'main', 1);
  v_la2 := public.fn_provision_kernel_cashbook_currency(v_ta, v_ta_p, 'BDT', 'main', 1);

  PERFORM public._test_set_workspace_tenant(v_tb);
  v_lb1 := public.fn_provision_kernel_cashbook_currency(v_tb, v_cb, 'BDT', 'main', 1);

  PERFORM public._test_set_workspace_tenant(v_ta);
  INSERT INTO mk_s9_ctx VALUES (v_ta, v_tb, v_ca, v_ta_p, v_cb, v_la1, v_la2, v_lb1, v_bdt);
END;
$$;

-- MK-IDEM-01: Canonical request_hash across all write RPCs (P1-5)
DO $$
DECLARE
  c        mk_s9_ctx;
  v_res    jsonb;
  v_rep    jsonb;
  v_bill1  bigint;
  v_bill2  bigint;
  v_cn     bigint;
  v_dep_id bigint;
BEGIN
  SELECT * INTO c FROM mk_s9_ctx;

  -- 1. rpc_deposit (including ' bdt ' vs 'BDT' normalization & mutated params)
  v_res := public.rpc_deposit(c.tenant_a, c.cust_a, 500, 'BDT', c.lot_a1, '{}'::jsonb, 'idem-dep-1', NULL, 'main');
  v_dep_id := (v_res ->> 'pays_id')::bigint;
  v_rep := public.rpc_deposit(c.tenant_a, c.cust_a, 500, ' bdt ', c.lot_a1, '{}'::jsonb, 'idem-dep-1', NULL, 'main');
  IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE OR (v_rep ->> 'balance_after') IS NULL THEN
    RAISE EXCEPTION 'rpc_deposit replay failed: %', v_rep;
  END IF;
  BEGIN
    PERFORM public.rpc_deposit(c.tenant_a, c.cust_a, 501, 'BDT', c.lot_a1, '{}'::jsonb, 'idem-dep-1', NULL, 'main');
    RAISE EXCEPTION 'rpc_deposit mutated amount allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%idempotency_conflict%' THEN RAISE; END IF; END;
  BEGIN
    PERFORM public.rpc_deposit(c.tenant_a, c.ten_a, 500, 'BDT', c.lot_a1, '{}'::jsonb, 'idem-dep-1', NULL, 'main');
    RAISE EXCEPTION 'rpc_deposit mutated profile_id allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%idempotency_conflict%' THEN RAISE; END IF; END;

  -- 2. rpc_withdraw
  v_res := public.rpc_withdraw(c.tenant_a, c.cust_a, 50, 'BDT', c.lot_a1, '{}'::jsonb, 'idem-wd-1');
  v_rep := public.rpc_withdraw(c.tenant_a, c.cust_a, 50, ' bdt ', c.lot_a1, '{}'::jsonb, 'idem-wd-1');
  IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'rpc_withdraw replay failed';
  END IF;
  BEGIN
    PERFORM public.rpc_withdraw(c.tenant_a, c.cust_a, 60, 'BDT', c.lot_a1, '{}'::jsonb, 'idem-wd-1');
    RAISE EXCEPTION 'rpc_withdraw mutated amount allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%idempotency_conflict%' THEN RAISE; END IF; END;

  -- 3. rpc_transfer_same_profile (create second bundle on cust_a)
  DECLARE v_lot_a1_b bigint;
  BEGIN
    v_lot_a1_b := money_kernel.fn_open_cash_bundle(
      c.tenant_a, (SELECT cash_location_id FROM money_kernel.cash_bundles WHERE id = c.lot_a1), 'BDT', 1
    );
    v_res := public.rpc_transfer_same_profile(c.tenant_a, c.lot_a1, v_lot_a1_b, 20, '{}'::jsonb, 'idem-xsp-1');
    v_rep := public.rpc_transfer_same_profile(c.tenant_a, c.lot_a1, v_lot_a1_b, 20, '{}'::jsonb, 'idem-xsp-1');
    IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
      RAISE EXCEPTION 'rpc_transfer_same_profile replay failed';
    END IF;
    BEGIN
      PERFORM public.rpc_transfer_same_profile(c.tenant_a, c.lot_a1, v_lot_a1_b, 25, '{}'::jsonb, 'idem-xsp-1');
      RAISE EXCEPTION 'rpc_transfer_same_profile mutated amount allowed';
    EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%idempotency_conflict%' THEN RAISE; END IF; END;
  END;

  -- 4. rpc_transfer_p2p
  v_res := public.rpc_transfer_p2p(c.tenant_a, c.lot_a1, c.lot_a2, 30, '{}'::jsonb, 'idem-xp2p-1');
  v_rep := public.rpc_transfer_p2p(c.tenant_a, c.lot_a1, c.lot_a2, 30, '{}'::jsonb, 'idem-xp2p-1');
  IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'rpc_transfer_p2p replay failed';
  END IF;
  BEGIN
    PERFORM public.rpc_transfer_p2p(c.tenant_a, c.lot_a1, c.lot_a2, 35, '{}'::jsonb, 'idem-xp2p-1');
    RAISE EXCEPTION 'rpc_transfer_p2p mutated amount allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%idempotency_conflict%' THEN RAISE; END IF; END;

  -- 5. rpc_create_bill
  v_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_a, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_a, 'to_profile_id', c.ten_a,
    'currency_code', 'BDT', 'idempotency_key', 'idem-bill-1', 'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('description', 'x', 'quantity', 1, 'unit_price', 200))
  ));
  v_bill1 := (v_res ->> 'bill_id')::bigint;
  v_rep := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_a, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_a, 'to_profile_id', c.ten_a,
    'currency_code', 'BDT', 'idempotency_key', 'idem-bill-1', 'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('description', 'x', 'quantity', 1, 'unit_price', 200))
  ));
  IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'rpc_create_bill replay failed';
  END IF;

  -- 6. rpc_pay_bills
  v_res := public.rpc_pay_bills(
    c.tenant_a, c.cust_a, c.lot_a1, 50,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill1, 'amount', 50)),
    c.lot_a2, NULL, '{}'::jsonb, 'idem-pay-1'
  );
  v_rep := public.rpc_pay_bills(
    c.tenant_a, c.cust_a, c.lot_a1, 50,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill1, 'amount', 50)),
    c.lot_a2, NULL, '{}'::jsonb, 'idem-pay-1'
  );
  IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'rpc_pay_bills replay failed';
  END IF;
  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_a, c.cust_a, c.lot_a1, 60,
      jsonb_build_array(jsonb_build_object('bill_id', v_bill1, 'amount', 60)),
      c.lot_a2, NULL, '{}'::jsonb, 'idem-pay-1'
    );
    RAISE EXCEPTION 'rpc_pay_bills mutated amount allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%idempotency_conflict%' THEN RAISE; END IF; END;

  -- 7. rpc_apply_document_settlement
  v_cn := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_a, 'kind', 'credit_note',
    'parent_bill_id', v_bill1,
    'from_profile_id', c.ten_a, 'to_profile_id', c.cust_a,
    'currency_code', 'BDT', 'auto_issue', true,
    'meta', jsonb_build_object('reason', 'ret'),
    'lines', jsonb_build_array(jsonb_build_object('description', 'cn', 'quantity', 1, 'unit_price', 40))
  )) ->> 'bill_id')::bigint;
  v_res := public.rpc_apply_document_settlement(c.tenant_a, v_cn, v_bill1, 20, 'idem-doc-1');
  v_rep := public.rpc_apply_document_settlement(c.tenant_a, v_cn, v_bill1, 20, 'idem-doc-1');
  IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'rpc_apply_document_settlement replay failed';
  END IF;

  -- 8. rpc_revert_pays (use a fresh 100 deposit so lot_a1 has sufficient balance)
  v_dep_id := (public.rpc_deposit(c.tenant_a, c.cust_a, 100, 'BDT', c.lot_a1) ->> 'pays_id')::bigint;
  v_res := public.rpc_revert_pays(c.tenant_a, v_dep_id, 'rev test', 'idem-rev-1');
  v_rep := public.rpc_revert_pays(c.tenant_a, v_dep_id, 'rev test', 'idem-rev-1');
  IF COALESCE((v_rep ->> 'idempotent')::boolean, false) IS NOT TRUE THEN
    RAISE EXCEPTION 'rpc_revert_pays replay failed';
  END IF;

  PERFORM pg_temp._s9_record('MK-IDEM-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s9_record('MK-IDEM-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s9_results WHERE test_id = 'MK-IDEM-01'),
  'MK-IDEM-01: canonical idempotency replays cleanly and rejects mutated params across write RPCs' ||
  COALESCE(' [' || (SELECT detail FROM mk_s9_results WHERE test_id = 'MK-IDEM-01') || ']', '')
);

-- MK-IDEM-02: Cross-tenant idempotency_key isolation
DO $$
DECLARE
  c    mk_s9_ctx;
  v_r1 jsonb;
  v_r2 jsonb;
BEGIN
  SELECT * INTO c FROM mk_s9_ctx;

  PERFORM public._test_set_workspace_tenant(c.tenant_a);
  v_r1 := public.rpc_deposit(c.tenant_a, c.cust_a, 100, 'BDT', c.lot_a1, '{}'::jsonb, 'shared-key-1');
  PERFORM public._test_set_workspace_tenant(c.tenant_b);
  v_r2 := public.rpc_deposit(c.tenant_b, c.cust_b, 200, 'BDT', c.lot_b1, '{}'::jsonb, 'shared-key-1');
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  IF (v_r1 ->> 'pays_id')::bigint = (v_r2 ->> 'pays_id')::bigint THEN
    RAISE EXCEPTION 'expected distinct pays_id across tenants';
  END IF;

  PERFORM pg_temp._s9_record('MK-IDEM-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s9_record('MK-IDEM-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s9_results WHERE test_id = 'MK-IDEM-02'),
  'MK-IDEM-02: same idempotency_key succeeds independently across distinct tenants' ||
  COALESCE(' [' || (SELECT detail FROM mk_s9_results WHERE test_id = 'MK-IDEM-02') || ']', '')
);

-- MK-DATE-01: Tenant-local fn_tenant_payment_date (P2-3)
DO $$
DECLARE
  c          mk_s9_ctx;
  v_local_dt date;
  v_dep_dt   date;
  v_bill_dt  date;
  v_dep_res  jsonb;
  v_bill_res jsonb;
  v_fn_src   text;
BEGIN
  SELECT * INTO c FROM mk_s9_ctx;

  v_local_dt := money_kernel.fn_tenant_payment_date(c.tenant_a);

  -- Verify RPCs use fn_tenant_payment_date(p_tenant_id) rather than UTC CURRENT_DATE
  SELECT prosrc INTO v_fn_src FROM pg_proc WHERE oid = 'public.rpc_deposit(bigint,bigint,numeric,text,bigint,jsonb,text,numeric,text)'::regprocedure;
  IF v_fn_src NOT ILIKE '%fn_tenant_payment_date%' THEN
    RAISE EXCEPTION 'rpc_deposit still uses CURRENT_DATE instead of fn_tenant_payment_date';
  END IF;

  v_dep_res := public.rpc_deposit(c.tenant_a, c.cust_a, 25, 'BDT', c.lot_a1);
  SELECT payment_date INTO v_dep_dt FROM money_kernel.pays WHERE id = (v_dep_res ->> 'pays_id')::bigint;

  v_bill_res := public.rpc_create_bill(jsonb_build_object(
    'tenant_id', c.tenant_a, 'kind', 'sales_invoice_wholesale',
    'from_profile_id', c.cust_a, 'to_profile_id', c.ten_a,
    'currency_code', 'BDT',
    'lines', jsonb_build_array(jsonb_build_object('description', 'd', 'quantity', 1, 'unit_price', 10))
  ));
  SELECT invoice_date INTO v_bill_dt FROM money_kernel.bills WHERE id = (v_bill_res ->> 'bill_id')::bigint;

  IF v_dep_dt IS DISTINCT FROM v_local_dt OR v_bill_dt IS DISTINCT FROM v_local_dt THEN
    RAISE EXCEPTION 'expected tenant_date %, got pay=% bill=%', v_local_dt, v_dep_dt, v_bill_dt;
  END IF;

  PERFORM pg_temp._s9_record('MK-DATE-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s9_record('MK-DATE-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s9_results WHERE test_id = 'MK-DATE-01'),
  'MK-DATE-01: write RPCs use fn_tenant_payment_date(p_tenant_id) instead of UTC CURRENT_DATE' ||
  COALESCE(' [' || (SELECT detail FROM mk_s9_results WHERE test_id = 'MK-DATE-01') || ']', '')
);

-- MK-DEFER-01: Natural deferred trigger firing (trg_pays_apply & trg_check_pays_overalloc)
DO $$
DECLARE
  c        mk_s9_ctx;
  v_pid    bigint;
  v_bal_0  numeric;
  v_bal_1  numeric;
  v_pbl    numeric;
  v_b1     bigint;
BEGIN
  SELECT * INTO c FROM mk_s9_ctx;

  SELECT amount INTO v_bal_0 FROM money_kernel.cash_bundles WHERE id = c.lot_a1;

  -- Valid deferred insert without manual flush_deferred_pays()
  INSERT INTO money_kernel.pays (
    tenant_id, kind, to_profile_id, to_cash_bundle_id,
    amount, currency_id, currency_code, books_amount, books_rate, exchange_rate, status
  ) VALUES (
    c.tenant_a, 'deposit', c.cust_a, c.lot_a1,
    75.0000, c.bdt_id, 'BDT', 75.0000, 1, 1, 'posted'
  ) RETURNING id INTO v_pid;

  PERFORM money_kernel.fn_insert_pay_bundle_line(
    c.tenant_a, v_pid, 'credit', c.lot_a1, 75.0000, 1, 75.0000
  );

  SET CONSTRAINTS money_kernel.trg_pays_apply IMMEDIATE;
  SET CONSTRAINTS money_kernel.trg_pays_apply DEFERRED;

  SELECT amount INTO v_bal_1 FROM money_kernel.cash_bundles WHERE id = c.lot_a1;
  SELECT balance_after INTO v_pbl FROM money_kernel.pay_bundle_lines WHERE pay_id = v_pid LIMIT 1;

  IF v_bal_1 <> v_bal_0 + 75.0000 OR v_pbl <> v_bal_1 THEN
    RAISE EXCEPTION 'deferred trg_pays_apply failed: bal0=% bal1=% pbl=%', v_bal_0, v_bal_1, v_pbl;
  END IF;

  -- Over-allocated bill_settlements rejected when trg_check_pays_overalloc fires
  v_b1 := public._test_issue_ar_bill(c.tenant_a, c.cust_a, 100, 'S9-DEFER-B1');
  DECLARE v_b2 bigint;
  BEGIN
    v_b2 := public._test_issue_ar_bill(c.tenant_a, c.cust_a, 100, 'S9-DEFER-B2');
    v_pid := (public.rpc_pay_bill(c.tenant_a, v_b1, c.cust_a, c.lot_a1, 50, c.lot_a2) ->> 'pays_id')::bigint;
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, allocated_amount, allocated_books_amount
    ) VALUES (c.tenant_a, v_b2, 'pay', v_pid, 1, 1);
    SET CONSTRAINTS money_kernel.trg_check_pays_overalloc IMMEDIATE;
    RAISE EXCEPTION 'deferred trg_check_pays_overalloc did not fire';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%over-allocated%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s9_record('MK-DEFER-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s9_record('MK-DEFER-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s9_results WHERE test_id = 'MK-DEFER-01'),
  'MK-DEFER-01: deferred trg_pays_apply updates balances/balance_after and trg_check_pays_overalloc rejects overallocation' ||
  COALESCE(' [' || (SELECT detail FROM mk_s9_results WHERE test_id = 'MK-DEFER-01') || ']', '')
);

SELECT finish();
ROLLBACK;
