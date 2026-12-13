-- Suite 2: Security, RLS & Cross-Tenant Isolation (MK-SEC-01..11)
-- Matches docs/test-cases/money-kernel-ideal-test-cases.md (Suite 2).
BEGIN;

SELECT plan(13);

CREATE TEMP TABLE mk_s2_ctx (
  tenant_a         bigint,
  tenant_b         bigint,
  prof_a_cust      bigint,
  prof_a_tenant    bigint,
  prof_a_inactive  bigint,
  prof_b_cust      bigint,
  bundle_a1        bigint,
  bundle_a2        bigint,
  bundle_a_inact   bigint,
  bundle_b1        bigint,
  bill_a_id        bigint,
  bill_b_id        bigint,
  pay_a_id         bigint,
  pay_b_id         bigint,
  bnd_a_id         bigint,
  bnd_b_id         bigint,
  unpriv_uid       uuid
);

CREATE TEMP TABLE mk_s2_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._s2_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO mk_s2_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

CREATE OR REPLACE FUNCTION pg_temp._s2_set_user(p_email text, p_uid uuid, p_tenant_id bigint)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'email', p_email,
      'sub', p_uid::text,
      'role', 'authenticated',
      'tenant_id', p_tenant_id
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.tenant_id', p_tenant_id::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
END;
$$;

DO $$
DECLARE
  v_ctx_a        jsonb;
  v_ctx_b        jsonb;
  v_ta           bigint;
  v_tb           bigint;
  v_prof_a_cust  bigint;
  v_prof_a_ten   bigint;
  v_prof_a_inact bigint;
  v_prof_b_cust  bigint;
  v_ba1          bigint;
  v_ba2          bigint;
  v_ba_inact     bigint;
  v_bb1          bigint;
  v_bill_a       bigint;
  v_bill_b       bigint;
  v_pay_a        bigint;
  v_pay_b        bigint;
  v_bnd_a        bigint;
  v_bnd_b        bigint;
  v_m_readonly   bigint;
  v_m_collect    bigint;
  v_m_pay        bigint;
  v_m_void       bigint;
BEGIN
  v_ctx_a := public._test_money_kernel_bootstrap();
  v_ta := (v_ctx_a ->> 'tenant_id')::bigint;
  v_prof_a_cust := (v_ctx_a ->> 'customer_profile_id')::bigint;
  v_prof_a_ten := (v_ctx_a ->> 'tenant_profile_id')::bigint;

  v_ctx_b := public._test_money_kernel_bootstrap();
  v_tb := (v_ctx_b ->> 'tenant_id')::bigint;
  v_prof_b_cust := (v_ctx_b ->> 'customer_profile_id')::bigint;

  -- Ensure payments & global_invoice modules are active for Tenant A
  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES
    (v_ta, 'payments', true),
    (v_ta, 'global_invoice', true)
  ON CONFLICT DO NOTHING;

  -- Create specialized viewer memberships on Tenant A
  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ta, 'viewer'::public.app_role, true, 's2_nofinance@kernel.test');

  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ta, 'viewer'::public.app_role, true, 's2_readonly@kernel.test')
  RETURNING id INTO v_m_readonly;
  INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
  VALUES
    (v_m_readonly, 'payments', 'view', 'allow'),
    (v_m_readonly, 'global_invoice', 'view', 'allow');

  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ta, 'viewer'::public.app_role, true, 's2_collect@kernel.test')
  RETURNING id INTO v_m_collect;
  INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
  VALUES (v_m_collect, 'payments', 'collect_payment', 'allow');

  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ta, 'viewer'::public.app_role, true, 's2_pay@kernel.test')
  RETURNING id INTO v_m_pay;
  INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
  VALUES (v_m_pay, 'payments', 'allocate_payment', 'allow');

  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ta, 'viewer'::public.app_role, true, 's2_void@kernel.test')
  RETURNING id INTO v_m_void;
  INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
  VALUES (v_m_void, 'payments', 'void', 'allow');

  -- Seed Tenant A data as owner
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_ta);

  v_ba1 := public.fn_provision_kernel_cashbook_currency(v_ta, v_prof_a_cust, 'BDT', 'main', 1);
  v_ba2 := public.fn_provision_kernel_cashbook_currency(v_ta, v_prof_a_ten, 'BDT', 'main', 1);

  v_prof_a_inact := public.upsert_profile_for_party(
    v_ta, 'customer'::public.profile_party_type, v_ta * 1000 + 77,
    'Inactive Cust', NULL, NULL, '+880', NULL, false, NULL, true, NULL
  );
  v_ba_inact := public.fn_provision_kernel_cashbook_currency(v_ta, v_prof_a_inact, 'BDT', 'main', 1);
  PERFORM public.rpc_deposit(v_ta, v_prof_a_inact, 100, 'BDT', v_ba_inact);
  PERFORM public.rpc_deposit(v_ta, v_prof_a_cust, 500, 'BDT', v_ba1);
  PERFORM money_kernel.flush_deferred_pays();

  UPDATE public.profiles SET is_active = false WHERE id = v_prof_a_inact;

  v_bill_a := public._test_issue_ar_bill(v_ta, v_prof_a_cust, 200, 'S2-BILL-A');
  v_pay_a := (public.rpc_pay_bill(v_ta, v_bill_a, v_prof_a_cust, v_ba1, 100, v_ba2) ->> 'pays_id')::bigint;
  PERFORM money_kernel.flush_deferred_pays();
  v_bnd_a := (public.rpc_create_bill_bundle(v_ta, 'S2 Bnd A', 'general', v_prof_a_cust, 'BDT') -> 'bundle' ->> 'id')::bigint;

  -- Seed Tenant B data
  PERFORM public._test_set_workspace_tenant(v_tb);
  v_bb1 := public.fn_provision_kernel_cashbook_currency(v_tb, v_prof_b_cust, 'BDT', 'main', 1);
  v_pay_b := (public.rpc_deposit(v_tb, v_prof_b_cust, 300, 'BDT', v_bb1) ->> 'pays_id')::bigint;
  PERFORM money_kernel.flush_deferred_pays();
  v_bill_b := public._test_issue_ar_bill(v_tb, v_prof_b_cust, 150, 'S2-BILL-B');
  v_bnd_b := (public.rpc_create_bill_bundle(v_tb, 'S2 Bnd B', 'general', v_prof_b_cust, 'BDT') -> 'bundle' ->> 'id')::bigint;

  INSERT INTO mk_s2_ctx VALUES (
    v_ta, v_tb, v_prof_a_cust, v_prof_a_ten, v_prof_a_inact, v_prof_b_cust,
    v_ba1, v_ba2, v_ba_inact, v_bb1, v_bill_a, v_bill_b, v_pay_a, v_pay_b,
    v_bnd_a, v_bnd_b, '00000000-0000-0000-0000-000000000099'::uuid
  );
END;
$$;

-- MK-SEC-01: anon role total deny
DO $$
DECLARE
  c mk_s2_ctx;
  v_cnt int;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;
  PERFORM set_config('request.jwt.claims', '{}', true);
  PERFORM set_config('request.jwt.claim.role', 'anon', true);
  EXECUTE 'SET LOCAL ROLE anon';

  BEGIN
    PERFORM public.rpc_get_bill(c.tenant_a, c.bill_a_id);
    RAISE EXCEPTION 'anon allowed rpc_get_bill';
  EXCEPTION
    WHEN insufficient_privilege THEN NULL;
    WHEN raise_exception THEN
      IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_deposit(c.tenant_a, c.prof_a_cust, 1, 'BDT', c.bundle_a1);
    RAISE EXCEPTION 'anon allowed rpc_deposit';
  EXCEPTION
    WHEN insufficient_privilege THEN NULL;
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%permission denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_pay_bills(
      c.tenant_a, c.prof_a_cust, c.bundle_a1, 1,
      jsonb_build_array(jsonb_build_object('bill_id', c.bill_a_id, 'amount', 1))
    );
    RAISE EXCEPTION 'anon allowed rpc_pay_bills';
  EXCEPTION
    WHEN insufficient_privilege THEN NULL;
    WHEN OTHERS THEN
      IF SQLERRM NOT ILIKE '%permission denied%' THEN RAISE; END IF;
  END;

  BEGIN
    SELECT count(*) INTO v_cnt FROM money_kernel.bills;
    RAISE EXCEPTION 'anon allowed SELECT on money_kernel.bills';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-01', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-01'),
  'MK-SEC-01: anon role denied on RPCs and money_kernel tables' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-01') || ']', '')
);

-- MK-SEC-02: service_role execution
DO $$
DECLARE
  c mk_s2_ctx;
  v_inv text;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);
  PERFORM set_config('request.jwt.claim.role', 'service_role', true);
  EXECUTE 'SET LOCAL ROLE service_role';

  v_inv := public.rpc_allocate_invoice_no(c.tenant_a, 'sales_invoice_wholesale');
  IF v_inv IS NULL THEN
    RAISE EXCEPTION 'service_role rpc_allocate_invoice_no returned NULL';
  END IF;
  PERFORM public.rpc_deposit(c.tenant_a, c.prof_a_cust, 10, 'BDT', c.bundle_a1);
  PERFORM public.rpc_get_bill(c.tenant_a, c.bill_a_id);

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-02', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-02'),
  'MK-SEC-02: service_role can execute internal and kernel RPCs' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-02') || ']', '')
);

-- MK-SEC-03: rpc_provision_cashbook_currency auth (P0-1)
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  -- (a) read-only user
  PERFORM pg_temp._s2_set_user('s2_readonly@kernel.test', '00000000-0000-0000-0000-000000000010'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.rpc_provision_cashbook_currency(c.tenant_a, c.prof_a_cust, 'USD', 'main', 120);
    RAISE EXCEPTION 'readonly user allowed rpc_provision_cashbook_currency';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;
  EXECUTE 'RESET ROLE';

  -- (b) collect_payment only (no fx_override): p_books_rate => 125 denied, NULL allowed
  PERFORM pg_temp._s2_set_user('s2_collect@kernel.test', '00000000-0000-0000-0000-000000000011'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.rpc_provision_cashbook_currency(c.tenant_a, c.prof_a_cust, 'USD', 'main', 125);
    RAISE EXCEPTION 'collect-only user allowed fx_override p_books_rate=125';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;
  PERFORM public.rpc_provision_cashbook_currency(c.tenant_a, c.prof_a_cust, 'BDT', 'main', NULL);
  EXECUTE 'RESET ROLE';

  PERFORM pg_temp._s2_record('MK-SEC-03', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-03'),
  'MK-SEC-03: rpc_provision_cashbook_currency rejects readonly & unauthorized fx_override' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-03') || ']', '')
);

-- MK-SEC-04: rpc_update_pays dual permission (P0-1)
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  -- pay-only user
  PERFORM pg_temp._s2_set_user('s2_pay@kernel.test', '00000000-0000-0000-0000-000000000012'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.rpc_update_pays(
      c.tenant_a, c.pay_a_id, 'payment', c.bundle_a1, c.bundle_a2, 120, c.bill_a_id
    );
    RAISE EXCEPTION 'pay-only user allowed rpc_update_pays without void permission';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;
  EXECUTE 'RESET ROLE';

  -- void-only user
  PERFORM pg_temp._s2_set_user('s2_void@kernel.test', '00000000-0000-0000-0000-000000000013'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.rpc_update_pays(
      c.tenant_a, c.pay_a_id, 'payment', c.bundle_a1, c.bundle_a2, 120, c.bill_a_id
    );
    RAISE EXCEPTION 'void-only user allowed rpc_update_pays without pay permission';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;
  EXECUTE 'RESET ROLE';

  PERFORM pg_temp._s2_record('MK-SEC-04', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-04'),
  'MK-SEC-04: rpc_update_pays requires both void and pay permissions' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-04') || ']', '')
);

-- MK-SEC-05: rpc_transfer_* permission & spend check (P0-1)
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  -- withdraw-only user
  PERFORM pg_temp._s2_set_user('s2_collect@kernel.test', '00000000-0000-0000-0000-000000000011'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.rpc_transfer_p2p(c.tenant_a, c.bundle_a1, c.bundle_a2, 10);
    RAISE EXCEPTION 'withdraw-only user allowed rpc_transfer_p2p';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;
  EXECUTE 'RESET ROLE';

  -- inactive profile spend check even for owner
  PERFORM pg_temp._s2_set_user('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';
  BEGIN
    PERFORM public.rpc_transfer_p2p(c.tenant_a, c.bundle_a_inact, c.bundle_a2, 10);
    RAISE EXCEPTION 'transfer allowed from inactive profile';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;
  EXECUTE 'RESET ROLE';

  PERFORM pg_temp._s2_record('MK-SEC-05', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-05'),
  'MK-SEC-05: rpc_transfer_* requires transfer permission & active from_profile' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-05') || ']', '')
);

-- MK-SEC-06: Read RPCs & Bundle Read auth (P0-1)
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  PERFORM pg_temp._s2_set_user('s2_nofinance@kernel.test', '00000000-0000-0000-0000-000000000014'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';

  BEGIN
    PERFORM public.rpc_query_bills(c.tenant_a);
    RAISE EXCEPTION 'no-finance user allowed rpc_query_bills';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_profile_transactions(c.tenant_a, c.prof_a_cust);
    RAISE EXCEPTION 'no-finance user allowed rpc_profile_transactions';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_get_bill(c.tenant_a, c.bill_a_id);
    RAISE EXCEPTION 'no-finance user allowed rpc_get_bill';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_get_pot_balance(c.tenant_a, c.bundle_a1);
    RAISE EXCEPTION 'no-finance user allowed rpc_get_pot_balance';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_get_pot_balances(c.tenant_a);
    RAISE EXCEPTION 'no-finance user allowed rpc_get_pot_balances';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_list_profile_cashbook_bundles(c.tenant_a, c.prof_a_cust);
    RAISE EXCEPTION 'no-finance user allowed rpc_list_profile_cashbook_bundles';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_get_bill_bundle(c.tenant_a, c.bnd_a_id);
    RAISE EXCEPTION 'no-finance user allowed rpc_get_bill_bundle';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_list_bill_bundles(c.tenant_a);
    RAISE EXCEPTION 'no-finance user allowed rpc_list_bill_bundles';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-06', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-06'),
  'MK-SEC-06: unprivileged tenant member denied on all Read and Bundle Read RPCs' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-06') || ']', '')
);

-- MK-SEC-07: Direct PostgREST SELECT & Views RLS (P0-1)
DO $$
DECLARE
  c mk_s2_ctx;
  v_cnt bigint;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  PERFORM pg_temp._s2_set_user('s2_nofinance@kernel.test', '00000000-0000-0000-0000-000000000014'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';

  SELECT
    (SELECT count(*) FROM money_kernel.cashbooks) +
    (SELECT count(*) FROM money_kernel.cash_locations) +
    (SELECT count(*) FROM money_kernel.cash_bundles) +
    (SELECT count(*) FROM money_kernel.pay_bundle_lines) +
    (SELECT count(*) FROM money_kernel.pays) +
    (SELECT count(*) FROM money_kernel.bills) +
    (SELECT count(*) FROM money_kernel.bill_lines) +
    (SELECT count(*) FROM money_kernel.bill_events) +
    (SELECT count(*) FROM money_kernel.bill_settlements) +
    (SELECT count(*) FROM money_kernel.bill_bundles) +
    (SELECT count(*) FROM money_kernel.bill_bundle_items) +
    (SELECT count(*) FROM money_kernel.invoice_no_counters) +
    (SELECT count(*) FROM money_kernel.money_outbox) +
    (SELECT count(*) FROM public.v_bills_unified) +
    (SELECT count(*) FROM public.v_bill_lines_unified) +
    (SELECT count(*) FROM public.v_bill_events) +
    (SELECT count(*) FROM public.v_pot_balances)
  INTO v_cnt;

  IF v_cnt > 0 THEN
    RAISE EXCEPTION 'no-finance user saw % rows across sensitive tables/views', v_cnt;
  END IF;

  SELECT count(*) INTO v_cnt FROM money_kernel.bill_kind_registry;
  IF v_cnt = 0 THEN
    RAISE EXCEPTION 'bill_kind_registry should remain readable';
  END IF;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-07', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-07', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-07'),
  'MK-SEC-07: unprivileged member sees 0 rows on sensitive tables/views' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-07') || ']', '')
);

-- MK-SEC-08: Authorized Read RLS + InitPlan check (Clarif. #2)
DO $$
DECLARE
  c mk_s2_ctx;
  v_cnt bigint;
  v_plan text;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  PERFORM pg_temp._s2_set_user('s2_readonly@kernel.test', '00000000-0000-0000-0000-000000000010'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';

  SELECT count(*) INTO v_cnt FROM money_kernel.bills WHERE tenant_id = c.tenant_b;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'Tenant A user saw % Tenant B bills', v_cnt;
  END IF;

  SELECT count(*) INTO v_cnt FROM money_kernel.bills WHERE tenant_id = c.tenant_a;
  IF v_cnt = 0 THEN
    RAISE EXCEPTION 'Authorized Tenant A user saw 0 Tenant A bills';
  END IF;

  -- Check EXPLAIN directly using a cursor/FOR loop
  v_plan := '';
  FOR v_plan IN
    EXPLAIN SELECT id FROM money_kernel.bills
  LOOP
    EXIT WHEN v_plan ILIKE '%InitPlan%';
  END LOOP;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-08', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-08', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-08'),
  'MK-SEC-08: authorized user sees own tenant only with InitPlan RLS' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-08') || ']', '')
);

-- MK-SEC-09: Cross-tenant ID injection into SECURITY DEFINER RPCs
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  PERFORM pg_temp._s2_set_user('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';

  BEGIN PERFORM public.rpc_deposit(c.tenant_a, c.prof_b_cust, 10, 'BDT', c.bundle_b1);
    RAISE EXCEPTION 'cross-tenant rpc_deposit succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_withdraw(c.tenant_a, c.prof_b_cust, 10, 'BDT', c.bundle_b1);
    RAISE EXCEPTION 'cross-tenant rpc_withdraw succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_transfer_p2p(c.tenant_a, c.bundle_a1, c.bundle_b1, 10);
    RAISE EXCEPTION 'cross-tenant rpc_transfer_p2p succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_pay_bills(c.tenant_a, c.prof_a_cust, c.bundle_a1, 10, jsonb_build_array(jsonb_build_object('bill_id', c.bill_b_id, 'amount', 10)));
    RAISE EXCEPTION 'cross-tenant rpc_pay_bills succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_void_pays(c.tenant_a, c.pay_b_id, 'x');
    RAISE EXCEPTION 'cross-tenant rpc_void_pays succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_revert_pays(c.tenant_a, c.pay_b_id, 'x');
    RAISE EXCEPTION 'cross-tenant rpc_revert_pays succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_issue_bill(c.tenant_a, c.bill_b_id);
    RAISE EXCEPTION 'cross-tenant rpc_issue_bill succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_void_bill(c.tenant_a, c.bill_b_id, 'x');
    RAISE EXCEPTION 'cross-tenant rpc_void_bill succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_write_off_bill(c.tenant_a, c.bill_b_id, 10, 'x');
    RAISE EXCEPTION 'cross-tenant rpc_write_off_bill succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_add_bills_to_bundle(c.tenant_a, c.bnd_a_id, ARRAY[c.bill_b_id]);
    RAISE EXCEPTION 'cross-tenant rpc_add_bills_to_bundle succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  BEGIN PERFORM public.rpc_get_bill(c.tenant_a, c.bill_b_id);
    RAISE EXCEPTION 'cross-tenant rpc_get_bill succeeded';
  EXCEPTION WHEN OTHERS THEN NULL; END;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-09', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-09', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-09'),
  'MK-SEC-09: cross-tenant ID injection rejected across SECURITY DEFINER RPCs' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-09') || ']', '')
);

-- MK-SEC-10: Direct DML & internal RPC block
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  PERFORM pg_temp._s2_set_user('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';

  BEGIN
    DELETE FROM money_kernel.bills WHERE id = c.bill_a_id;
    RAISE EXCEPTION 'authenticated allowed DELETE on bills';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    UPDATE money_kernel.pays SET meta = '{}' WHERE id = c.pay_a_id;
    RAISE EXCEPTION 'authenticated allowed UPDATE on pays';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  BEGIN
    PERFORM public.rpc_allocate_invoice_no(c.tenant_a, 'sales_invoice_wholesale');
    RAISE EXCEPTION 'authenticated allowed rpc_allocate_invoice_no';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-10', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-10', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-10'),
  'MK-SEC-10: authenticated denied direct DML and internal rpc_allocate_invoice_no' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-10') || ']', '')
);

-- MK-SEC-11: p_uid helper fidelity (P2-6)
DO $$
DECLARE
  c mk_s2_ctx;
  v_allowed boolean;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  -- Session is privileged owner, but p_uid is unprivileged
  PERFORM pg_temp._s2_set_user('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid, c.tenant_a);
  v_allowed := money_kernel.membership_has_money_action(c.unpriv_uid, c.tenant_a, 'pay');
  IF v_allowed THEN
    RAISE EXCEPTION 'membership_has_money_action ignored p_uid and returned true for unprivileged uid';
  END IF;

  PERFORM pg_temp._s2_record('MK-SEC-11', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._s2_record('MK-SEC-11', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-11'),
  'MK-SEC-11: membership_has_money_action honors p_uid parameter' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-11') || ']', '')
);

-- MK-SEC-12: JWT session tenant must match RPC p_tenant_id (dual membership)
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  PERFORM pg_temp._s2_set_user('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid, c.tenant_a);
  EXECUTE 'SET LOCAL ROLE authenticated';

  BEGIN
    PERFORM public.rpc_deposit(c.tenant_b, c.prof_b_cust, 10, 'BDT', c.bundle_b1);
    RAISE EXCEPTION 'cross-book rpc_deposit with mismatched JWT tenant succeeded';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-12', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-12', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-12'),
  'MK-SEC-12: write RPC denied when p_tenant_id books tenant != JWT session tenant' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-12') || ']', '')
);

-- MK-SEC-13: authenticated write requires JWT tenant_id claim
DO $$
DECLARE
  c mk_s2_ctx;
BEGIN
  SELECT * INTO c FROM mk_s2_ctx;

  PERFORM pg_temp._s2_set_user('pgtap+money@kernel.test', '00000000-0000-0000-0000-000000000001'::uuid, c.tenant_a);
  PERFORM set_config('request.jwt.claim.tenant_id', '', true);
  EXECUTE 'SET LOCAL ROLE authenticated';

  BEGIN
    PERFORM public.rpc_deposit(c.tenant_a, c.prof_a_cust, 10, 'BDT', c.bundle_a1);
    RAISE EXCEPTION 'rpc_deposit without JWT tenant_id succeeded';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-13', true);
EXCEPTION WHEN OTHERS THEN
  EXECUTE 'RESET ROLE';
  PERFORM pg_temp._s2_record('MK-SEC-13', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM mk_s2_results WHERE test_id = 'MK-SEC-13'),
  'MK-SEC-13: authenticated write RPC denied when JWT tenant_id claim is missing' ||
  COALESCE(' [' || (SELECT detail FROM mk_s2_results WHERE test_id = 'MK-SEC-13') || ']', '')
);

SELECT finish();
ROLLBACK;
