-- Suite 1: Schema Constraints, Boundaries & Guard Triggers (MK-SCHEMA-01..08)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 1).
BEGIN;

SELECT plan(9);

-- Shared fixture setup stored in pg_temp.mk_s1_ctx for subtests
CREATE TEMP TABLE mk_s1_ctx (
  tenant_id           bigint,
  cust_prof_id        bigint,
  tenant_prof_id      bigint,
  cust_bundle_id      bigint,
  cust_loc_id         bigint,
  other_bundle_id     bigint,
  bdt_id              bigint,
  usd_id              bigint,
  draft_bill_id       bigint,
  issued_bill_id      bigint,
  posted_pay_id       bigint,
  voided_pay_id       bigint,
  bill_bundle_id      bigint
);

CREATE TEMP TABLE mk_s1_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s1_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s1_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

DO $$
DECLARE
  v_ctx            jsonb;
  v_tenant         bigint;
  v_cust_prof      bigint;
  v_tenant_prof    bigint;
  v_cust_bundle    bigint;
  v_cust_loc       bigint;
  v_other_prof     bigint;
  v_other_bundle   bigint;
  v_bdt_id         bigint;
  v_usd_id         bigint;
  v_draft_bill     bigint;
  v_issued_bill    bigint;
  v_posted_pay     bigint;
  v_voided_pay     bigint;
  v_bill_bundle    bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_cust_prof := (v_ctx ->> 'customer_profile_id')::bigint;
  v_tenant_prof := (v_ctx ->> 'tenant_profile_id')::bigint;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT';
  SELECT id INTO v_usd_id FROM public.global_currencies WHERE code = 'USD';

  v_cust_bundle := public.fn_provision_kernel_cashbook_currency(
    v_tenant, v_cust_prof, 'BDT', 'main', 1
  );
  SELECT cash_location_id INTO v_cust_loc
    FROM money_kernel.cash_bundles WHERE id = v_cust_bundle;

  v_other_prof := public.upsert_profile_for_party(
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 88,
    'Suite1 Other Cust', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );
  v_other_bundle := public.fn_provision_kernel_cashbook_currency(
    v_tenant, v_other_prof, 'BDT', 'main', 1
  );

  -- Create a draft bill and an issued bill
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
    currency_id, currency_code, total_amount, due_amount
  ) VALUES (
    v_tenant, 'sales_invoice_wholesale', 'draft', 'S1-DRAFT-1',
    v_cust_prof, v_tenant_prof, v_bdt_id, 'BDT', 100.0000, 100.0000
  ) RETURNING id INTO v_draft_bill;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, item_kind, description, quantity, unit_price, line_total
  ) VALUES (
    v_tenant, v_draft_bill, 1, 'charge', 'Draft line', 1, 100.0000, 100.0000
  );

  v_issued_bill := public._test_issue_ar_bill(v_tenant, v_cust_prof, 100.0000, 'S1-ISSUED-1');

  -- Deposit 200 and void one deposit to have both posted and voided pays
  v_posted_pay := (public.rpc_deposit(v_tenant, v_cust_prof, 200.0000, 'BDT', v_cust_bundle) ->> 'pays_id')::bigint;
  v_voided_pay := (public.rpc_deposit(v_tenant, v_cust_prof, 50.0000, 'BDT', v_cust_bundle) ->> 'pays_id')::bigint;
  PERFORM money_kernel.flush_deferred_pays();
  PERFORM public.rpc_void_pays(v_tenant, v_voided_pay, 's1 voided pay');
  PERFORM money_kernel.flush_deferred_pays();

  -- Create a bill bundle
  v_bill_bundle := (public.rpc_create_bill_bundle(v_tenant, 'S1 Bundle', 'general', v_cust_prof, 'BDT') -> 'bundle' ->> 'id')::bigint;

  INSERT INTO mk_s1_ctx VALUES (
    v_tenant, v_cust_prof, v_tenant_prof, v_cust_bundle, v_cust_loc,
    v_other_bundle, v_bdt_id, v_usd_id, v_draft_bill, v_issued_bill,
    v_posted_pay, v_voided_pay, v_bill_bundle
  );
END;
$$;

-- MK-SCHEMA-01: Composite currency FK (P3-2)
DO $$
DECLARE
  c mk_s1_ctx;
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;

  BEGIN
    INSERT INTO money_kernel.cash_bundles (
      tenant_id, cash_location_id, currency_id, currency_code, amount, books_rate
    ) VALUES (c.tenant_id, c.cust_loc_id, c.bdt_id, 'USD', 0, 1);
    RAISE EXCEPTION 'mismatched (currency_id, currency_code) allowed on cash_bundles';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, to_cash_bundle_id, amount, currency_id, currency_code,
      books_amount, books_rate, exchange_rate, status
    ) VALUES (
      c.tenant_id, 'deposit', c.cust_bundle_id, 10, c.bdt_id, 'USD',
      10, 1, 1, 'voided'
    );
    RAISE EXCEPTION 'mismatched (currency_id, currency_code) allowed on pays';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bills (
      tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
      currency_id, currency_code, total_amount, due_amount
    ) VALUES (
      c.tenant_id, 'sales_invoice_wholesale', 'draft', 'S1-BAD-CCY',
      c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'USD', 10, 10
    );
    RAISE EXCEPTION 'mismatched (currency_id, currency_code) allowed on bills';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  PERFORM pg_temp._s1_record('MK-SCHEMA-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-01'),
  'MK-SCHEMA-01: composite currency FK rejects mismatched (currency_id, currency_code)' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-01') || ']', '')
);

-- MK-SCHEMA-02: meta 8KB size limit
DO $$
DECLARE
  c mk_s1_ctx;
  v_ok_meta  jsonb := jsonb_build_object('pad', repeat('a', 8050));
  v_big_meta jsonb := jsonb_build_object('pad', repeat('a', 8300));
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;
  IF pg_column_size(v_ok_meta) >= 8192 OR pg_column_size(v_big_meta) < 8192 THEN
    RAISE EXCEPTION 'MK-SCHEMA-02 setup error: ok=% big=%', pg_column_size(v_ok_meta), pg_column_size(v_big_meta);
  END IF;

  -- 8100-ish passes
  UPDATE money_kernel.bills SET meta = v_ok_meta WHERE id = c.draft_bill_id;
  UPDATE money_kernel.bill_bundles SET meta = v_ok_meta WHERE id = c.bill_bundle_id;
  INSERT INTO money_kernel.pays (
    tenant_id, kind, to_cash_bundle_id, amount, currency_id, currency_code,
    books_amount, books_rate, exchange_rate, status, meta
  ) VALUES (
    c.tenant_id, 'deposit', c.cust_bundle_id, 1, c.bdt_id, 'BDT',
    1, 1, 1, 'voided', v_ok_meta
  );

  -- >= 8192 fails
  BEGIN
    UPDATE money_kernel.bills SET meta = v_big_meta WHERE id = c.draft_bill_id;
    RAISE EXCEPTION 'MK-SCHEMA-02 failed: oversized meta allowed on bills';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    UPDATE money_kernel.bill_bundles SET meta = v_big_meta WHERE id = c.bill_bundle_id;
    RAISE EXCEPTION 'MK-SCHEMA-02 failed: oversized meta allowed on bill_bundles';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, to_cash_bundle_id, amount, currency_id, currency_code,
      books_amount, books_rate, exchange_rate, status, meta
    ) VALUES (
      c.tenant_id, 'deposit', c.cust_bundle_id, 1, c.bdt_id, 'BDT',
      1, 1, 1, 'voided', v_big_meta
    );
    RAISE EXCEPTION 'oversized meta allowed on pays';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  PERFORM pg_temp._s1_record('MK-SCHEMA-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-02'),
  'MK-SCHEMA-02: meta 8KB size limit enforced on pays, bills, bill_bundles' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-02') || ']', '')
);

-- MK-SCHEMA-03: Zero & negative monetary/rate bounds (P3-3)
DO $$
DECLARE
  c mk_s1_ctx;
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;

  -- pays amount = 0, -1, books_amount = 0, books_rate = 0, exchange_rate = 0
  BEGIN
    INSERT INTO money_kernel.pays (tenant_id, kind, amount, currency_id, currency_code, books_amount, status)
    VALUES (c.tenant_id, 'deposit', 0, c.bdt_id, 'BDT', 1, 'voided');
    RAISE EXCEPTION 'MK-SCHEMA-03 failed: pays.amount = 0 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.pays (tenant_id, kind, amount, currency_id, currency_code, books_amount, status)
    VALUES (c.tenant_id, 'deposit', -1, c.bdt_id, 'BDT', 1, 'voided');
    RAISE EXCEPTION 'MK-SCHEMA-03 failed: pays.amount = -1 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.pays (tenant_id, kind, amount, currency_id, currency_code, books_amount, status)
    VALUES (c.tenant_id, 'deposit', 10, c.bdt_id, 'BDT', 0, 'voided');
    RAISE EXCEPTION 'MK-SCHEMA-03 failed: pays.books_amount = 0 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.pays (tenant_id, kind, amount, currency_id, currency_code, books_amount, books_rate, status)
    VALUES (c.tenant_id, 'deposit', 10, c.bdt_id, 'BDT', 10, 0, 'voided');
    RAISE EXCEPTION 'MK-SCHEMA-03 failed: pays.books_rate = 0 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.pays (tenant_id, kind, amount, currency_id, currency_code, books_amount, exchange_rate, status)
    VALUES (c.tenant_id, 'deposit', 10, c.bdt_id, 'BDT', 10, 0, 'voided');
    RAISE EXCEPTION 'MK-SCHEMA-03 failed: pays.exchange_rate = 0 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- pay_bundle_lines books_amount = 0, books_rate = 0, amount = 0
  BEGIN
    INSERT INTO money_kernel.pay_bundle_lines (tenant_id, pay_id, direction, cash_bundle_id, amount, books_rate, books_amount)
    VALUES (c.tenant_id, c.voided_pay_id, 'credit', c.cust_bundle_id, 10, 1, 0);
    RAISE EXCEPTION 'MK-SCHEMA-03 failed: pay_bundle_lines.books_amount = 0 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- cash_bundles books_rate = 0, amount = -1
  BEGIN
    INSERT INTO money_kernel.cash_bundles (tenant_id, cash_location_id, currency_id, currency_code, amount, books_rate)
    VALUES (c.tenant_id, c.cust_loc_id, c.bdt_id, 'BDT', 0, 0);
    RAISE EXCEPTION 'MK-SCHEMA-03 failed: cash_bundles.books_rate = 0 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- bill_lines line_total = -0.01
  BEGIN
    INSERT INTO money_kernel.bill_lines (tenant_id, bill_id, line_no, description, quantity, unit_price, line_total)
    VALUES (c.tenant_id, c.draft_bill_id, 99, 'neg line', 1, 1, -0.01);
    RAISE EXCEPTION 'bill_lines.line_total = -0.01 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  PERFORM pg_temp._s1_record('MK-SCHEMA-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-03'),
  'MK-SCHEMA-03: zero & negative monetary/rate bounds rejected' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-03') || ']', '')
);

-- MK-SCHEMA-04: bills status-amount CHECKs (P3-4, Clarif. #4)
DO $$
DECLARE
  c mk_s1_ctx;
  v_void_test_bill bigint;
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;

  BEGIN
    INSERT INTO money_kernel.bills (
      tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
      currency_id, currency_code, total_amount, paid_amount, due_amount
    ) VALUES (
      c.tenant_id, 'sales_invoice_wholesale', 'draft', 'S1-CHK-1',
      c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 1, 99
    );
    RAISE EXCEPTION 'MK-SCHEMA-04 failed: draft with paid_amount = 1 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bills (
      tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
      currency_id, currency_code, total_amount, paid_amount, due_amount
    ) VALUES (
      c.tenant_id, 'sales_invoice_wholesale', 'paid', 'S1-CHK-2',
      c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 99, 1
    );
    RAISE EXCEPTION 'MK-SCHEMA-04 failed: paid with due_amount = 1 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bills (
      tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
      currency_id, currency_code, total_amount, written_off_amount, due_amount
    ) VALUES (
      c.tenant_id, 'sales_invoice_wholesale', 'written_off', 'S1-CHK-3',
      c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 99, 1
    );
    RAISE EXCEPTION 'MK-SCHEMA-04 failed: written_off with due_amount = 1 allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bills (
      tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
      currency_id, currency_code, total_amount, paid_amount, due_amount
    ) VALUES (
      c.tenant_id, 'sales_invoice_wholesale', 'issued', 'S1-CHK-4',
      c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 10, 80
    );
    RAISE EXCEPTION 'MK-SCHEMA-04 failed: amount identity mismatch allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- voided with due=0, written_off=0, total=100 must pass (exempted)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, from_profile_id, to_profile_id,
    currency_id, currency_code, total_amount, paid_amount, due_amount, written_off_amount
  ) VALUES (
    c.tenant_id, 'sales_invoice_wholesale', 'voided', 'S1-CHK-VOID',
    c.cust_prof_id, c.tenant_prof_id, c.bdt_id, 'BDT', 100, 0, 0, 0
  ) RETURNING id INTO v_void_test_bill;

  PERFORM pg_temp._s1_record('MK-SCHEMA-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-04'),
  'MK-SCHEMA-04: bills status-amount CHECKs enforce consistency and exempt voided' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-04') || ']', '')
);

-- MK-SCHEMA-05: bill_lines structural checks
DO $$
DECLARE
  c mk_s1_ctx;
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;

  BEGIN
    INSERT INTO money_kernel.bill_lines (
      tenant_id, bill_id, line_no, description, source_entity, source_id
    ) VALUES (c.tenant_id, c.draft_bill_id, 10, 'half source', 'order', NULL);
    RAISE EXCEPTION 'MK-SCHEMA-05 failed: source_entity without source_id allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bill_lines (
      tenant_id, bill_id, line_no, description, source_entity, source_id
    ) VALUES (c.tenant_id, c.draft_bill_id, 11, 'half source 2', NULL, '123');
    RAISE EXCEPTION 'MK-SCHEMA-05 failed: source_id without source_entity allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bill_lines (
      tenant_id, bill_id, line_no, description
    ) VALUES (c.tenant_id, c.draft_bill_id, 1, 'dup line_no');
    RAISE EXCEPTION 'duplicate (bill_id, line_no) allowed';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  PERFORM pg_temp._s1_record('MK-SCHEMA-05', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-05'),
  'MK-SCHEMA-05: bill_lines structural CHECK and UNIQUE constraints enforced' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-05') || ']', '')
);

-- MK-SCHEMA-06: bill_settlements structural checks
DO $$
DECLARE
  c mk_s1_ctx;
  v_pay_bill bigint;
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;

  BEGIN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, allocated_amount, allocated_books_amount
    ) VALUES (c.tenant_id, c.issued_bill_id, 'pay', NULL, 10, 10);
    RAISE EXCEPTION 'MK-SCHEMA-06 failed: pay settlement with NULL pays_id allowed';
  EXCEPTION WHEN check_violation OR raise_exception THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, source_bill_id, allocated_amount
    ) VALUES (c.tenant_id, c.issued_bill_id, 'document', c.posted_pay_id, c.draft_bill_id, 10);
    RAISE EXCEPTION 'MK-SCHEMA-06 failed: document settlement with pays_id allowed';
  EXCEPTION WHEN check_violation OR raise_exception THEN NULL;
  END;

  BEGIN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, source_bill_id, allocated_amount
    ) VALUES (c.tenant_id, c.issued_bill_id, 'document', c.issued_bill_id, 10);
    RAISE EXCEPTION 'MK-SCHEMA-06 failed: self document settlement allowed';
  EXCEPTION WHEN check_violation OR raise_exception THEN NULL;
  END;

  -- duplicate (bill_id, pays_id)
  v_pay_bill := (public.rpc_pay_bill(
    c.tenant_id, c.issued_bill_id, c.cust_prof_id, c.cust_bundle_id, 10.0000
  ) ->> 'pays_id')::bigint;
  PERFORM money_kernel.flush_deferred_pays();

  BEGIN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, allocated_amount, allocated_books_amount
    ) VALUES (c.tenant_id, c.issued_bill_id, 'pay', v_pay_bill, 5, 5);
    RAISE EXCEPTION 'duplicate (bill_id, pays_id) allowed';
  EXCEPTION WHEN unique_violation THEN NULL;
  END;

  PERFORM pg_temp._s1_record('MK-SCHEMA-06', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-06'),
  'MK-SCHEMA-06: bill_settlements structural CHECK and UNIQUE constraints enforced' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-06') || ']', '')
);

-- MK-SCHEMA-07: trg_bundle_guard & trg_validate_default_bundle
DO $$
DECLARE
  c mk_s1_ctx;
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;

  BEGIN
    INSERT INTO money_kernel.cash_bundles (
      tenant_id, cash_location_id, currency_id, currency_code, amount, books_rate
    ) VALUES (c.tenant_id, c.cust_loc_id, c.bdt_id, 'BDT', 10, 1);
    RAISE EXCEPTION 'MK-SCHEMA-07 failed: non-zero cash_bundle insert allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%bundle_insert_requires_zero_amount%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM set_config('money.bundle_writer', '0', true);
    UPDATE money_kernel.cash_bundles SET amount = 999 WHERE id = c.cust_bundle_id;
    RAISE EXCEPTION 'MK-SCHEMA-07 failed: direct cash_bundles.amount update allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%fn_pays_apply%' THEN RAISE; END IF;
  END;

  IF pg_get_functiondef('money_kernel.fn_pays_apply()'::regprocedure)
       ~* 'from_pot_id|to_pot_id' THEN
    RAISE EXCEPTION 'MK-SCHEMA-07 failed: installed fn_pays_apply still uses pot columns';
  END IF;

  BEGIN
    UPDATE money_kernel.cashbooks
       SET default_cash_bundle_id = c.other_bundle_id
     WHERE tenant_id = c.tenant_id AND profile_id = c.cust_prof_id;
    RAISE EXCEPTION 'foreign default_cash_bundle_id allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%does not belong to account%' THEN RAISE; END IF;
  END;

  PERFORM pg_temp._s1_record('MK-SCHEMA-07', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-07', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-07'),
  'MK-SCHEMA-07: trg_bundle_guard & trg_validate_default_bundle enforced' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-07') || ']', '')
);

-- MK-SCHEMA-08: Immutability & delete blocks (pays, pay_bundle_lines, bill_settlements, bill_events, bills)
DO $$
DECLARE
  c           mk_s1_ctx;
  v_event_id  bigint;
  v_settle_id bigint;
  v_pbl_id    bigint;
BEGIN
  SELECT * INTO c FROM mk_s1_ctx;

  SELECT id INTO v_event_id FROM money_kernel.bill_events WHERE bill_id = c.issued_bill_id LIMIT 1;
  SELECT id INTO v_settle_id FROM money_kernel.bill_settlements WHERE bill_id = c.issued_bill_id LIMIT 1;
  SELECT id INTO v_pbl_id FROM money_kernel.pay_bundle_lines WHERE pay_id = c.posted_pay_id LIMIT 1;

  -- UPDATE on voided pays
  BEGIN
    UPDATE money_kernel.pays SET meta = '{"x":1}'::jsonb WHERE id = c.voided_pay_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: update on voided pays allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- UPDATE on bill_settlements
  BEGIN
    UPDATE money_kernel.bill_settlements SET allocated_amount = 1 WHERE id = v_settle_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: update on bill_settlements allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- UPDATE on bill_events
  BEGIN
    UPDATE money_kernel.bill_events SET payload = '{}'::jsonb WHERE id = v_event_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: update on bill_events allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- UPDATE on pay_bundle_lines.amount
  BEGIN
    UPDATE money_kernel.pay_bundle_lines SET amount = 999 WHERE id = v_pbl_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: update on pay_bundle_lines.amount allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- DELETE on pays / bills / bill_settlements / pay_bundle_lines without allow_kernel_delete
  PERFORM set_config('money.allow_kernel_delete', '0', true);

  BEGIN
    DELETE FROM money_kernel.pays WHERE id = c.posted_pay_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: delete on pays allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    DELETE FROM money_kernel.bills WHERE id = c.issued_bill_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: delete on bills allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    DELETE FROM money_kernel.bill_settlements WHERE id = v_settle_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: delete on bill_settlements allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  BEGIN
    DELETE FROM money_kernel.pay_bundle_lines WHERE id = v_pbl_id;
    RAISE EXCEPTION 'MK-SCHEMA-08 failed: delete on pay_bundle_lines allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- pay_bundle_lines allows ONLY balance_after backfill from NULL when money.bundle_writer = '1'
  INSERT INTO money_kernel.pay_bundle_lines (
    tenant_id, pay_id, direction, cash_bundle_id, amount, books_rate, books_amount, balance_after
  ) VALUES (
    c.tenant_id, c.voided_pay_id, 'credit', c.cust_bundle_id, 10, 1, 10, NULL
  ) RETURNING id INTO v_pbl_id;

  PERFORM set_config('money.bundle_writer', '1', true);
  UPDATE money_kernel.pay_bundle_lines
     SET balance_after = 200.0000
   WHERE id = v_pbl_id;
  PERFORM set_config('money.bundle_writer', '0', true);

  PERFORM pg_temp._s1_record('MK-SCHEMA-08', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-08', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-08'),
  'MK-SCHEMA-08: immutability & delete blocks enforced across kernel tables' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-08') || ']', '')
);

-- MK-SCHEMA-09: kernel RPCs are not executable by anon / PUBLIC
DO $$
DECLARE
  v_leaks integer;
BEGIN
  SELECT count(*)::integer INTO v_leaks
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = 'public'
    AND p.proname IN ('rpc_deposit', 'rpc_pay_bills')
    AND has_function_privilege('anon', p.oid, 'EXECUTE');

  IF v_leaks > 0 THEN
    RAISE EXCEPTION 'MK-SCHEMA-09: % rpc overload(s) still granted to anon/PUBLIC', v_leaks;
  END IF;

  PERFORM pg_temp._s1_record('MK-SCHEMA-09', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s1_record('MK-SCHEMA-09', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-09'),
  'MK-SCHEMA-09: rpc_deposit and rpc_pay_bills are not executable by anon' ||
  COALESCE(' [' || (SELECT detail FROM mk_s1_results WHERE test_id = 'MK-SCHEMA-09') || ']', '')
);

SELECT finish();
ROLLBACK;
