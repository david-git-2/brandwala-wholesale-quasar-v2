-- Suite 8: Read RPCs, Pagination & Statements (MK-READ-01..04)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 8).
BEGIN;

SELECT plan(4);

CREATE TEMP TABLE mk_s8_ctx (
  tenant_id       bigint,
  cust_prof_id    bigint,
  tenant_prof_id  bigint,
  other_prof_id   bigint
);

CREATE TEMP TABLE mk_s8_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s8_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s8_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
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
    v_tenant, 'customer'::public.profile_party_type, v_tenant * 1000 + 95,
    'Suite8 Other Cust', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );

  INSERT INTO public.books_exchange_rates (tenant_id, base_currency_code, quote_currency_code, rate, rate_date)
  VALUES (v_tenant, 'BDT', 'USD', 120.000000, current_date)
  ON CONFLICT DO NOTHING;

  INSERT INTO mk_s8_ctx VALUES (v_tenant, v_cust_prof, v_ten_prof, v_other_prof);
END;
$$;

-- MK-READ-01: rpc_get_bill includes
DO $$
DECLARE
  c          mk_s8_ctx;
  v_b1       bigint;
  v_cust_bdt bigint;
  v_res_all  jsonb;
  v_res_min  jsonb;
BEGIN
  SELECT * INTO c FROM mk_s8_ctx;
  SELECT default_cash_bundle_id INTO v_cust_bdt FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'BDT', v_cust_bdt, '{}'::jsonb, 'read01-dep');

  v_b1 := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 300);
  PERFORM public.rpc_pay_bill(c.tenant_id, v_b1, c.cust_prof_id, v_cust_bdt, 150);

  v_res_all := public.rpc_get_bill(
    c.tenant_id, v_b1, ARRAY['lines', 'settlements', 'events', 'meta_expanded']
  );
  IF NOT (v_res_all ? 'lines' AND v_res_all ? 'settlements' AND v_res_all ? 'events' AND v_res_all ? 'meta_expanded') THEN
    RAISE EXCEPTION 'expected all 4 include keys, got %', v_res_all;
  END IF;
  IF jsonb_array_length(v_res_all -> 'lines') < 1 OR jsonb_array_length(v_res_all -> 'settlements') < 1 THEN
    RAISE EXCEPTION 'expected non-empty lines and settlements';
  END IF;

  v_res_min := public.rpc_get_bill(c.tenant_id, v_b1, ARRAY['lines']);
  IF NOT (v_res_min ? 'lines') THEN
    RAISE EXCEPTION 'expected lines in minimal include';
  END IF;
  IF (v_res_min ? 'settlements' OR v_res_min ? 'events' OR v_res_min ? 'meta_expanded') THEN
    RAISE EXCEPTION 'extraneous keys returned for {lines}-only include: %', v_res_min;
  END IF;

  PERFORM pg_temp._s8_record('MK-READ-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s8_record('MK-READ-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s8_results WHERE test_id = 'MK-READ-01'),
  'MK-READ-01: rpc_get_bill returns exact requested include payloads without extraneous keys' ||
  COALESCE(' [' || (SELECT detail FROM mk_s8_results WHERE test_id = 'MK-READ-01') || ']', '')
);

-- MK-READ-02: rpc_query_bills filters, keyset pagination & group_by
DO $$
DECLARE
  c            mk_s8_ctx;
  v_cust_bdt   bigint;
  v_i          int;
  v_bid        bigint;
  v_void_ids   bigint[] := '{}';
  v_paid_ids   bigint[] := '{}';
  v_all_ids    bigint[] := '{}';
  v_distinct   int;
  v_cursor     jsonb := NULL;
  v_page       jsonb;
  v_pages      int := 0;
  v_rows       jsonb;
  v_row        jsonb;
  v_cnt        int;
  v_grp_sum    int;
  v_t0         timestamptz;
BEGIN
  SELECT * INTO c FROM mk_s8_ctx;
  SELECT default_cash_bundle_id INTO v_cust_bdt FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 5000, 'BDT', v_cust_bdt, '{}'::jsonb, 'read02-dep');

  -- Already 1 bill from MK-READ-01; seed 59 more to reach 60 bills total
  FOR v_i IN 1..59 LOOP
    IF v_i <= 5 THEN
      -- 5 voided bills
      v_bid := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 100);
      PERFORM public.rpc_void_bill(c.tenant_id, v_bid, 'seed void');
      v_void_ids := array_append(v_void_ids, v_bid);
    ELSIF v_i <= 15 THEN
      -- 10 paid bills on other_prof_id
      v_bid := public._test_issue_ar_bill(c.tenant_id, c.other_prof_id, 100);
      v_paid_ids := array_append(v_paid_ids, v_bid);
    ELSIF v_i <= 25 THEN
      -- 10 draft bills
      v_page := public.rpc_create_bill(jsonb_build_object(
        'tenant_id', c.tenant_id,
        'kind', 'sales_invoice_wholesale',
        'currency_code', 'BDT',
        'from_profile_id', c.cust_prof_id,
        'to_profile_id', c.tenant_prof_id,
        'counterparty_profile_id', c.cust_prof_id,
        'auto_issue', false,
        'meta', jsonb_build_object('delivery_kind', 'take', 'subtotal_amount', 75),
        'lines', jsonb_build_array(jsonb_build_object(
          'item_kind', 'charge', 'description', 'draft', 'quantity', 1, 'unit_price', 75, 'line_total', 75
        ))
      ));
    ELSE
      -- 34 issued open bills
      v_bid := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 50 + v_i);
    END IF;
  END LOOP;

  -- (a) Keyset pagination (limit=20) across all 3 pages (include_voided=true -> 60 bills)
  LOOP
    v_pages := v_pages + 1;
    v_page := public.rpc_query_bills(
      p_tenant_id => c.tenant_id,
      p_include_voided => true,
      p_limit => 20,
      p_cursor => v_cursor
    );
    v_rows := v_page -> 'rows';
    FOR v_row IN SELECT * FROM jsonb_array_elements(v_rows) LOOP
      v_all_ids := array_append(v_all_ids, (v_row ->> 'bill_id')::bigint);
    END LOOP;
    v_cursor := v_page -> 'next_cursor';
    EXIT WHEN v_cursor IS NULL OR v_cursor = 'null'::jsonb OR NOT COALESCE((v_page ->> 'has_more')::boolean, false);
    IF v_pages > 10 THEN RAISE EXCEPTION 'pagination loop exceeded 10 pages'; END IF;
  END LOOP;

  SELECT count(DISTINCT x) INTO v_distinct FROM unnest(v_all_ids) AS x;
  IF cardinality(v_all_ids) <> 60 OR v_distinct <> 60 THEN
    RAISE EXCEPTION '(a) expected 60 distinct bills across 3 pages, got total=%, distinct=%',
      cardinality(v_all_ids), v_distinct;
  END IF;

  -- (b) limit=100 with nested includes rejected (> 50)
  BEGIN
    PERFORM public.rpc_query_bills(
      p_tenant_id => c.tenant_id,
      p_include => ARRAY['lines'],
      p_limit => 100
    );
    RAISE EXCEPTION '(b) allowed limit=100 with lines include';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%invalid_arguments%' THEN RAISE; END IF;
  END;

  -- (c) include_voided=false (55) vs true (60), has_due=true, changed_since
  v_page := public.rpc_query_bills(p_tenant_id => c.tenant_id, p_include_voided => false, p_limit => 100);
  IF jsonb_array_length(v_page -> 'rows') <> 55 THEN
    RAISE EXCEPTION '(c) include_voided=false expected 55 rows, got %', jsonb_array_length(v_page -> 'rows');
  END IF;

  v_page := public.rpc_query_bills(p_tenant_id => c.tenant_id, p_has_due => true, p_limit => 100);
  IF jsonb_array_length(v_page -> 'rows') < 40 THEN
    RAISE EXCEPTION '(c) has_due=true returned too few rows: %', jsonb_array_length(v_page -> 'rows');
  END IF;

  v_t0 := now() - interval '1 hour';
  v_page := public.rpc_query_bills(p_tenant_id => c.tenant_id, p_changed_since => v_t0, p_include_voided => true, p_limit => 100);
  IF jsonb_array_length(v_page -> 'rows') <> 60 THEN
    RAISE EXCEPTION '(c) changed_since expected 60 rows, got %', jsonb_array_length(v_page -> 'rows');
  END IF;

  -- (d) p_group_by: kind, status, counterparty, month
  FOREACH v_row IN ARRAY ARRAY['"kind"'::jsonb, '"status"'::jsonb, '"counterparty"'::jsonb, '"month"'::jsonb] LOOP
    v_page := public.rpc_query_bills(
      p_tenant_id => c.tenant_id,
      p_include_voided => false,
      p_group_by => v_row #>> '{}'
    );
    SELECT COALESCE(SUM((g ->> 'count')::int), 0) INTO v_grp_sum
      FROM jsonb_array_elements(v_page -> 'groups') g;
    IF v_grp_sum <> 55 THEN
      RAISE EXCEPTION '(d) group_by % expected sum(count)=55, got %', v_row #>> '{}', v_grp_sum;
    END IF;
  END LOOP;

  PERFORM pg_temp._s8_record('MK-READ-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s8_record('MK-READ-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s8_results WHERE test_id = 'MK-READ-02'),
  'MK-READ-02: rpc_query_bills keyset pagination, include limit guard, filters, and group_by all accurate' ||
  COALESCE(' [' || (SELECT detail FROM mk_s8_results WHERE test_id = 'MK-READ-02') || ']', '')
);

-- MK-READ-03: rpc_profile_transactions multi-currency, multi-lot & tie pagination (P2-4)
DO $$
DECLARE
  c             mk_s8_ctx;
  v_l1          bigint;
  v_l2          bigint;
  v_l3_usd      bigint;
  v_bill        bigint;
  v_res         jsonb;
  v_void_pid    bigint;
  v_p_tie1      bigint;
  v_p_tie2      bigint;
  v_tie_ts      timestamptz := now() + interval '1 second';
  v_cursor      jsonb := NULL;
  v_page        jsonb;
  v_tx          jsonb;
  v_pages       int := 0;
  v_seen_keys   text[] := '{}';
  v_key         text;
  v_distinct    int;
  v_persisted   numeric;
BEGIN
  SELECT * INTO c FROM mk_s8_ctx;
  SELECT default_cash_bundle_id INTO v_l1 FROM money_kernel.cashbooks WHERE profile_id = c.cust_prof_id;

  SELECT b.id INTO v_l2
    FROM money_kernel.cash_bundles b
    JOIN money_kernel.cash_locations loc ON loc.id = b.cash_location_id
    JOIN money_kernel.cashbooks cb ON cb.id = loc.cashbook_id
   WHERE cb.profile_id = c.cust_prof_id
     AND loc.location_code = 'courier_bdt'
     AND b.currency_code = 'BDT'
     AND b.closed_at IS NULL
   LIMIT 1;
  IF v_l2 IS NULL THEN
    v_res := public.rpc_provision_cashbook_currency(c.tenant_id, c.cust_prof_id, 'BDT', 'courier_bdt', NULL);
    v_l2 := (v_res ->> 'pot_id')::bigint;
  END IF;

  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 500, 'BDT', v_l1, '{}'::jsonb, 'r03-d1');
  PERFORM public.rpc_deposit(c.tenant_id, c.cust_prof_id, 200, 'BDT', v_l2, '{}'::jsonb, 'r03-d2');
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 100, 'USD', NULL, '{}'::jsonb, 'r03-usd', 120);
  v_l3_usd := (v_res ->> 'cash_bundle_id')::bigint;

  -- Split p_bundle_debits payment
  v_bill := public._test_issue_ar_bill(c.tenant_id, c.cust_prof_id, 300);
  PERFORM public.rpc_pay_bills(
    c.tenant_id,
    c.cust_prof_id,
    v_l1,
    300,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 300)),
    NULL,
    jsonb_build_array(
      jsonb_build_object('cash_bundle_id', v_l1, 'amount', 200),
      jsonb_build_object('cash_bundle_id', v_l2, 'amount', 100)
    ),
    '{}'::jsonb,
    'r03-split'
  );

  -- FX transfer
  PERFORM public.rpc_transfer_same_profile(c.tenant_id, v_l3_usd, v_l1, 50, '{}'::jsonb, 'r03-fx');

  -- Voided pays
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 75, 'BDT', v_l1, '{}'::jsonb, 'r03-void');
  v_void_pid := (v_res ->> 'pays_id')::bigint;
  PERFORM public.rpc_void_pays(c.tenant_id, v_void_pid, 'voided tx');

  -- 2 pays with identical created_at for tie-breaker pagination
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 10, 'BDT', v_l1, '{}'::jsonb, 'r03-tie1');
  v_p_tie1 := (v_res ->> 'pays_id')::bigint;
  v_res := public.rpc_deposit(c.tenant_id, c.cust_prof_id, 20, 'BDT', v_l1, '{}'::jsonb, 'r03-tie2');
  v_p_tie2 := (v_res ->> 'pays_id')::bigint;

  IF (SELECT created_at FROM money_kernel.pays WHERE id = v_p_tie1)
     IS DISTINCT FROM (SELECT created_at FROM money_kernel.pays WHERE id = v_p_tie2) THEN
    RAISE EXCEPTION 'expected identical created_at within same tx';
  END IF;

  -- Paginate with limit=2 across all legs
  LOOP
    v_pages := v_pages + 1;
    v_page := public.rpc_profile_transactions(
      p_tenant_id => c.tenant_id,
      p_profile_id => c.cust_prof_id,
      p_include_voided => false,
      p_limit => 2,
      p_cursor => v_cursor
    );

    -- Verify by_currency separates BDT and USD
    IF NOT EXISTS (
      SELECT 1 FROM jsonb_array_elements(v_page -> 'balances' -> 'by_currency') b
      WHERE b ->> 'currency' = 'USD' AND (b ->> 'balance')::numeric = 50
    ) THEN
      RAISE EXCEPTION 'expected USD balance 50 in by_currency, got %', v_page -> 'balances' -> 'by_currency';
    END IF;

    FOR v_tx IN SELECT * FROM jsonb_array_elements(v_page -> 'transactions') LOOP
      IF (v_tx ->> 'pays_id')::bigint = v_void_pid THEN
        RAISE EXCEPTION 'voided pays % leaked into include_voided=false', v_void_pid;
      END IF;

      -- Check persisted pay_bundle_lines.balance_after matches when non-null
      SELECT l.balance_after INTO v_persisted
        FROM money_kernel.pay_bundle_lines l
       WHERE l.pay_id = (v_tx ->> 'pays_id')::bigint
         AND l.cash_bundle_id = (v_tx ->> 'pot_id')::bigint
         AND l.direction = CASE WHEN v_tx ->> 'direction' = 'in' THEN 'credit' ELSE 'debit' END
       LIMIT 1;
      IF v_persisted IS NOT NULL AND (v_tx ->> 'balance_after')::numeric <> v_persisted THEN
        RAISE EXCEPTION 'balance_after mismatch for pays %: rpc=%, persisted=%',
          v_tx ->> 'pays_id', v_tx ->> 'balance_after', v_persisted;
      END IF;

      v_key := (v_tx ->> 'pays_id') || ':' || (v_tx ->> 'direction') || ':' || (v_tx ->> 'pot_id');
      v_seen_keys := array_append(v_seen_keys, v_key);
    END LOOP;

    v_cursor := v_page -> 'next_cursor';
    EXIT WHEN v_cursor IS NULL OR v_cursor = 'null'::jsonb;
    IF v_pages > 50 THEN RAISE EXCEPTION 'pagination exceeded 50 pages'; END IF;
  END LOOP;

  SELECT count(DISTINCT x) INTO v_distinct FROM unnest(v_seen_keys) AS x;
  IF cardinality(v_seen_keys) <> v_distinct OR cardinality(v_seen_keys) < 6 THEN
    RAISE EXCEPTION 'duplicate or missing legs across tie-breaker pagination: total=%, distinct=%',
      cardinality(v_seen_keys), v_distinct;
  END IF;

  PERFORM pg_temp._s8_record('MK-READ-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s8_record('MK-READ-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s8_results WHERE test_id = 'MK-READ-03'),
  'MK-READ-03: rpc_profile_transactions multi-currency, multi-lot, void exclusion, and tie pagination accurate' ||
  COALESCE(' [' || (SELECT detail FROM mk_s8_results WHERE test_id = 'MK-READ-03') || ']', '')
);

-- MK-READ-04: rpc_get_pot_balance & rpc_get_pot_balances & rpc_list_profile_cashbook_bundles
DO $$
DECLARE
  c          mk_s8_ctx;
  v_l1       bigint;
  v_l2       bigint;
  v_l3       bigint;
  v_res      jsonb;
  v_rows     jsonb;
  v_bundles  jsonb;
BEGIN
  SELECT * INTO c FROM mk_s8_ctx;
  SELECT default_cash_bundle_id INTO v_l1 FROM money_kernel.cashbooks WHERE profile_id = c.other_prof_id;

  SELECT b.id INTO v_l2
    FROM money_kernel.cash_bundles b
    JOIN money_kernel.cash_locations loc ON loc.id = b.cash_location_id
    JOIN money_kernel.cashbooks cb ON cb.id = loc.cashbook_id
   WHERE cb.profile_id = c.other_prof_id
     AND loc.location_code = 'courier_bdt'
     AND b.currency_code = 'BDT'
     AND b.closed_at IS NULL
   LIMIT 1;
  IF v_l2 IS NULL THEN
    v_res := public.rpc_provision_cashbook_currency(c.tenant_id, c.other_prof_id, 'BDT', 'courier_bdt', NULL);
    v_l2 := (v_res ->> 'pot_id')::bigint;
  END IF;

  v_res := public.rpc_provision_cashbook_currency(c.tenant_id, c.other_prof_id, 'USD', 'main', NULL);
  v_l3 := (v_res ->> 'pot_id')::bigint;

  PERFORM public.rpc_deposit(c.tenant_id, c.other_prof_id, 100, 'BDT', v_l1, '{}'::jsonb, 'r04-l1');
  PERFORM public.rpc_deposit(c.tenant_id, c.other_prof_id, 200, 'BDT', v_l2, '{}'::jsonb, 'r04-l2');
  PERFORM public.rpc_close_cash_bundle(c.tenant_id, c.other_prof_id, v_l3, '{}'::jsonb, 'close-l3');

  v_res := public.rpc_get_pot_balance(c.tenant_id, NULL, 'profile', c.other_prof_id, 'BDT');
  IF (v_res ->> 'pot_id')::bigint <> v_l1 OR (v_res ->> 'amount')::numeric <> 100 THEN
    RAISE EXCEPTION 'rpc_get_pot_balance expected default L1 (%) with 100, got %', v_l1, v_res;
  END IF;

  v_res := public.rpc_get_pot_balances(c.tenant_id, 'profile', ARRAY[c.other_prof_id], NULL);
  v_rows := v_res -> 'rows';
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_rows) r WHERE (r ->> 'pot_id')::bigint = v_l1)
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_rows) r WHERE (r ->> 'pot_id')::bigint = v_l2)
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_rows) r WHERE (r ->> 'pot_id')::bigint = v_l3) THEN
    RAISE EXCEPTION 'rpc_get_pot_balances should include L1+L2 and exclude closed L3: %', v_rows;
  END IF;

  v_bundles := public.rpc_list_profile_cashbook_bundles(c.tenant_id, c.other_prof_id) -> 'bundles';
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_bundles) r WHERE (r ->> 'bundle_id')::bigint = v_l1)
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_bundles) r WHERE (r ->> 'bundle_id')::bigint = v_l2)
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_bundles) r WHERE (r ->> 'bundle_id')::bigint = v_l3) THEN
    RAISE EXCEPTION 'rpc_list_profile_cashbook_bundles should include L1+L2 and exclude closed L3: %', v_bundles;
  END IF;

  PERFORM pg_temp._s8_record('MK-READ-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s8_record('MK-READ-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s8_results WHERE test_id = 'MK-READ-04'),
  'MK-READ-04: rpc_get_pot_balance prioritizes default L1 and list RPCs return open L1+L2 excluding closed L3' ||
  COALESCE(' [' || (SELECT detail FROM mk_s8_results WHERE test_id = 'MK-READ-04') || ']', '')
);

SELECT finish();
ROLLBACK;
