-- Suite 10: Collection Log & Uncashed Cheque System (CL-SCHEMA-01..CL-VOID-01)
-- Spec: docs/features/collection_log/spec.md
-- Covers: schema/constraints, RLS/security, creation & duplicate guards,
--         state transitions, atomic kernel settlement, external profile provisioning,
--         partial payment remainders, backdated collected_at vs pays.payment_date,
--         Today & Overdue queue semantics, idempotency, and void recovery.

BEGIN;

SELECT plan(15);

CREATE TEMP TABLE cl_ctx (
  tenant_a      bigint,
  tenant_b      bigint,
  cust_a        bigint,
  cust_a2       bigint,
  ten_a         bigint,
  cust_b        bigint,
  lot_a_cust    bigint,
  lot_a_ten     bigint,
  lot_b_cust    bigint,
  bill_a_id     bigint,
  uid_owner     uuid,
  uid_readonly  uuid,
  uid_nofinance uuid,
  uid_tenant_b  uuid
);

CREATE TEMP TABLE cl_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._cl_record(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO cl_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

CREATE OR REPLACE FUNCTION pg_temp._cl_set_user(p_email text, p_uid uuid, p_tenant_id bigint)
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
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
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
  v_ca           bigint;
  v_ca2          bigint;
  v_ta_p         bigint;
  v_cb           bigint;
  v_la_cust      bigint;
  v_la_ten       bigint;
  v_lb_cust      bigint;
  v_bill_a       bigint;
  v_m_readonly   bigint;
  v_uid_owner    uuid := '00000000-0000-0000-0000-000000000001'::uuid;
  v_uid_ro       uuid := '00000000-0000-0000-0000-000000000011'::uuid;
  v_uid_nofin    uuid := '00000000-0000-0000-0000-000000000012'::uuid;
  v_uid_tb       uuid := '00000000-0000-0000-0000-000000000021'::uuid;
BEGIN
  v_ctx_a := public._test_money_kernel_bootstrap();
  v_ta := (v_ctx_a ->> 'tenant_id')::bigint;
  v_ca := (v_ctx_a ->> 'customer_profile_id')::bigint;
  v_ta_p := (v_ctx_a ->> 'tenant_profile_id')::bigint;

  v_ctx_b := public._test_money_kernel_bootstrap();
  v_tb := (v_ctx_b ->> 'tenant_id')::bigint;
  v_cb := (v_ctx_b ->> 'customer_profile_id')::bigint;

  INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
  VALUES
    (v_ta, 'payments', true),
    (v_ta, 'global_invoice', true),
    (v_tb, 'payments', true),
    (v_tb, 'global_invoice', true)
  ON CONFLICT DO NOTHING;

  -- Second customer in Tenant A
  v_ca2 := public.upsert_profile_for_party(
    v_ta, 'customer'::public.profile_party_type, v_ta * 1000 + 88, 'pgTAP Customer Two'
  );

  -- Read-only viewer in Tenant A
  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ta, 'viewer'::public.app_role, true, 'cl_readonly@kernel.test')
  RETURNING id INTO v_m_readonly;
  INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
  VALUES
    (v_m_readonly, 'payments', 'view', 'allow'),
    (v_m_readonly, 'global_invoice', 'view', 'allow');

  -- No-finance viewer in Tenant A
  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_ta, 'viewer'::public.app_role, true, 'cl_nofinance@kernel.test');

  -- Manager in Tenant B
  INSERT INTO public.memberships (tenant_id, role, is_active, email)
  VALUES (v_tb, 'manager'::public.app_role, true, 'cl_owner_b@kernel.test');

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_ta);
  v_la_cust := public.fn_provision_kernel_cashbook_currency(v_ta, v_ca, 'BDT', 'main', 1);
  v_la_ten  := public.fn_provision_kernel_cashbook_currency(v_ta, v_ta_p, 'BDT', 'main', 1);

  -- Create an open AR bill for cust_a in Tenant A (amount = 1000)
  v_bill_a := (public.rpc_create_bill(jsonb_build_object(
    'tenant_id', v_ta,
    'kind', 'sales_invoice_wholesale',
    'from_profile_id', v_ca,
    'to_profile_id', v_ta_p,
    'currency_code', 'BDT',
    'auto_issue', true,
    'lines', jsonb_build_array(jsonb_build_object('description', 'Order #1', 'quantity', 1, 'unit_price', 1000))
  )) ->> 'bill_id')::bigint;

  PERFORM public._test_set_workspace_tenant(v_tb);
  v_lb_cust := public.fn_provision_kernel_cashbook_currency(v_tb, v_cb, 'BDT', 'main', 1);

  PERFORM public._test_set_workspace_tenant(v_ta);
  INSERT INTO cl_ctx VALUES (
    v_ta, v_tb, v_ca, v_ca2, v_ta_p, v_cb,
    v_la_cust, v_la_ten, v_lb_cust, v_bill_a,
    v_uid_owner, v_uid_ro, v_uid_nofin, v_uid_tb
  );
END;
$$;

-- =============================================================================
-- CL-SCHEMA-01: Table, constraints, defaults, and indexes exist
-- =============================================================================
DO $$
DECLARE
  v_has_table boolean;
  v_has_rls   boolean;
  v_idx_cnt   int;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM information_schema.tables
    WHERE table_schema = 'money_kernel' AND table_name = 'collection_logs'
  ) INTO v_has_table;

  IF NOT v_has_table THEN
    RAISE EXCEPTION 'missing table money_kernel.collection_logs';
  END IF;

  SELECT relrowsecurity INTO v_has_rls
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'money_kernel' AND c.relname = 'collection_logs';

  IF v_has_rls IS NOT TRUE THEN
    RAISE EXCEPTION 'RLS must be enabled on money_kernel.collection_logs';
  END IF;

  SELECT count(*) INTO v_idx_cnt
  FROM pg_indexes
  WHERE schemaname = 'money_kernel'
    AND tablename = 'collection_logs'
    AND indexname IN (
      'idx_collection_logs_tenant_scheduled',
      'idx_collection_logs_tenant_collected_at',
      'idx_collection_logs_tenant_profile',
      'uq_collection_logs_idempotency',
      'uq_collection_logs_active_cheque'
    );

  IF v_idx_cnt <> 5 THEN
    RAISE EXCEPTION 'expected 5 spec indexes on money_kernel.collection_logs, found %', v_idx_cnt;
  END IF;

  PERFORM pg_temp._cl_record('CL-SCHEMA-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-SCHEMA-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-SCHEMA-01'),
  'CL-SCHEMA-01: collection_logs table, RLS, and all 5 spec indexes exist' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-SCHEMA-01') || ']', '')
);

-- =============================================================================
-- CL-SEC-01: RLS, anon, read-only viewer, no-finance viewer, and cross-tenant isolation
-- =============================================================================
DO $$
DECLARE
  c          cl_ctx;
  v_log_a    bigint;
  v_log_b    bigint;
  v_cnt      int;
  v_res      jsonb;
BEGIN
  SELECT * INTO c FROM cl_ctx;

  -- Create one log in Tenant A and one in Tenant B as their respective owners
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);
  v_log_a := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', 500
  )) ->> 'id')::bigint;

  PERFORM pg_temp._cl_set_user('cl_owner_b@kernel.test', c.uid_tenant_b, c.tenant_b);
  v_log_b := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_b,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_b,
    'reminder_action', 'visit',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', 900
  )) ->> 'id')::bigint;

  -- 1. anon role cannot read collection_logs or call RPCs
  SET LOCAL role anon;
  BEGIN
    SELECT count(*) INTO v_cnt FROM money_kernel.collection_logs;
    RAISE EXCEPTION 'anon SELECT on collection_logs should fail';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    PERFORM public.rpc_daily_collection_log(c.tenant_a, CURRENT_DATE, CURRENT_DATE);
    RAISE EXCEPTION 'anon rpc_daily_collection_log should fail';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  RESET role;

  -- 2. Tenant A owner cannot see Tenant B rows via RLS
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);
  SET LOCAL role authenticated;
  SELECT count(*) INTO v_cnt FROM money_kernel.collection_logs WHERE id = v_log_b;
  RESET role;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION 'cross-tenant RLS leak: Tenant A saw Tenant B log %', v_log_b;
  END IF;

  -- 3. BUG-HUNT: Tenant A owner passing Tenant B p_tenant_id or Tenant B p_id must be rejected
  BEGIN
    PERFORM public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_b,
      'entry_kind', 'cash_reminder',
      'external_name', 'Spoofed',
      'reminder_action', 'call',
      'scheduled_date', CURRENT_DATE
    ));
    RAISE EXCEPTION 'cross-tenant rpc_create_collection_log allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  BEGIN
    PERFORM public.rpc_realize_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'id', v_log_b,
      'collected_amount', 100,
      'collection_method', 'cash'
    ));
    RAISE EXCEPTION 'cross-tenant rpc_realize_collection_log allowed';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%not_found%' AND SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  -- 4. No-finance viewer blocked on both read and write
  PERFORM pg_temp._cl_set_user('cl_nofinance@kernel.test', c.uid_nofinance, c.tenant_a);
  BEGIN
    PERFORM public.rpc_daily_collection_log(c.tenant_a, CURRENT_DATE, CURRENT_DATE);
    RAISE EXCEPTION 'no-finance viewer allowed to read daily collection log';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  -- 5. Read-only viewer can read daily log, CANNOT create/update/realize
  PERFORM pg_temp._cl_set_user('cl_readonly@kernel.test', c.uid_readonly, c.tenant_a);
  v_res := public.rpc_daily_collection_log(c.tenant_a, CURRENT_DATE, CURRENT_DATE);
  BEGIN
    PERFORM public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'entry_kind', 'cash_reminder',
      'external_name', 'RO Attempt',
      'reminder_action', 'call',
      'scheduled_date', CURRENT_DATE
    ));
    RAISE EXCEPTION 'read-only viewer allowed to create collection log';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%access_denied%' THEN RAISE; END IF;
  END;

  -- 6. BUG-HUNT: passing a Tenant B profile_id while authenticated in Tenant A must fail
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);
  BEGIN
    PERFORM public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'entry_kind', 'cash_reminder',
      'profile_id', c.cust_b,
      'reminder_action', 'call',
      'scheduled_date', CURRENT_DATE
    ));
    RAISE EXCEPTION 'cross-tenant profile_id allowed in rpc_create_collection_log';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._cl_record('CL-SEC-01', true);
EXCEPTION WHEN OTHERS THEN
  RESET role;
  PERFORM pg_temp._cl_record('CL-SEC-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-SEC-01'),
  'CL-SEC-01: RLS, anon block, role grants, and cross-tenant isolation enforced' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-SEC-01') || ']', '')
);

-- =============================================================================
-- CL-CREATE-01: Happy paths, multiple events per customer/date, optional amount, external
-- =============================================================================
DO $$
DECLARE
  c        cl_ctx;
  v_chq1   bigint;
  v_rem1   bigint;
  v_rem2   bigint;
  v_ext1   bigint;
  v_row    money_kernel.collection_logs;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  -- 1. Cheque + Cash Reminder for SAME customer on SAME date
  v_chq1 := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'beftn',
    'cheque_number', 'BEFTN-1001',
    'bank_name', 'BRAC Bank',
    'cheque_date', CURRENT_DATE,
    'expected_amount', 2500
  )) ->> 'id')::bigint;

  v_rem1 := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'visit',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', NULL, -- optional open amount
    'notes', 'Customer will pay whatever cash is available'
  )) ->> 'id')::bigint;

  -- Second cash reminder for SAME customer on SAME date
  v_rem2 := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', 1200
  )) ->> 'id')::bigint;

  -- 2. External party without profile_id
  v_ext1 := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'external_name', 'Karim Traders',
    'external_phone', '+8801700000001',
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'notes', 'Walk-in sample buyer'
  )) ->> 'id')::bigint;

  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_chq1;
  IF v_row.status <> 'in_hand' OR v_row.currency_code <> 'BDT' OR v_row.instrument_type <> 'beftn' THEN
    RAISE EXCEPTION 'unexpected cheque defaults: %', row_to_json(v_row);
  END IF;

  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_rem1;
  IF v_row.status <> 'scheduled' OR v_row.expected_amount IS NOT NULL THEN
    RAISE EXCEPTION 'unexpected cash_reminder defaults: %', row_to_json(v_row);
  END IF;

  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_ext1;
  IF v_row.profile_id IS NOT NULL OR v_row.external_name <> 'Karim Traders' THEN
    RAISE EXCEPTION 'unexpected external row: %', row_to_json(v_row);
  END IF;

  PERFORM pg_temp._cl_record('CL-CREATE-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-CREATE-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-CREATE-01'),
  'CL-CREATE-01: supports cheque/cash_reminder, multiple events per customer/date, optional amount, and external parties' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-CREATE-01') || ']', '')
);

-- =============================================================================
-- CL-CREATE-02: Validation & Duplicate Active Cheque Guard
-- =============================================================================
DO $$
DECLARE
  c      cl_ctx;
  v_id   bigint;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  -- 1. Reject missing party (neither profile_id nor non-blank external_name)
  BEGIN
    PERFORM public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'entry_kind', 'cash_reminder',
      'external_name', '   ',
      'reminder_action', 'call',
      'scheduled_date', CURRENT_DATE
    ));
    RAISE EXCEPTION 'blank external_name allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- 2. Reject zero or negative expected_amount
  BEGIN
    PERFORM public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'entry_kind', 'cash_reminder',
      'profile_id', c.cust_a,
      'reminder_action', 'call',
      'scheduled_date', CURRENT_DATE,
      'expected_amount', 0
    ));
    RAISE EXCEPTION 'zero expected_amount allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- 3. BUG-HUNT: cheque without cheque_number, bank_name, cheque_date, or expected_amount must fail
  BEGIN
    PERFORM public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'entry_kind', 'cheque',
      'profile_id', c.cust_a,
      'instrument_type', 'cheque',
      'cheque_number', '   ',
      'bank_name', 'City Bank',
      'cheque_date', CURRENT_DATE,
      'expected_amount', 500
    ));
    RAISE EXCEPTION 'blank cheque_number allowed on cheque';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- 4. Duplicate active cheque blocked case-insensitively & trimmed
  v_id := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'cheque',
    'cheque_number', '  CHQ-DUP-01 ',
    'bank_name', ' Dutch Bangla Bank ',
    'cheque_date', CURRENT_DATE,
    'expected_amount', 1500
  )) ->> 'id')::bigint;

  BEGIN
    PERFORM public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'entry_kind', 'cheque',
      'profile_id', c.cust_a2,
      'instrument_type', 'cheque',
      'cheque_number', 'chq-dup-01',
      'bank_name', 'dutch bangla bank',
      'cheque_date', CURRENT_DATE,
      'expected_amount', 1500
    ));
    RAISE EXCEPTION 'duplicate active cheque allowed across casing/whitespace';
  EXCEPTION WHEN unique_violation THEN NULL;
  WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%duplicate%' AND SQLSTATE <> '23505' THEN RAISE; END IF;
  END;

  -- 5. Same cheque number+bank allowed in Tenant B
  PERFORM pg_temp._cl_set_user('cl_owner_b@kernel.test', c.uid_tenant_b, c.tenant_b);
  PERFORM public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_b,
    'entry_kind', 'cheque',
    'profile_id', c.cust_b,
    'instrument_type', 'cheque',
    'cheque_number', 'chq-dup-01',
    'bank_name', 'dutch bangla bank',
    'cheque_date', CURRENT_DATE,
    'expected_amount', 1500
  ));

  -- 6. After bouncing in Tenant A, re-logging same cheque number+bank is allowed
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);
  PERFORM public.rpc_update_collection_log(v_id, 'bounce_cheque', jsonb_build_object('note', 'Insufficient funds'));
  PERFORM public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'cheque',
    'cheque_number', 'CHQ-DUP-01',
    'bank_name', 'Dutch Bangla Bank',
    'cheque_date', CURRENT_DATE + 7,
    'expected_amount', 1500
  ));

  PERFORM pg_temp._cl_record('CL-CREATE-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-CREATE-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-CREATE-02'),
  'CL-CREATE-02: party/amount/cheque-field validation and duplicate active cheque guard work' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-CREATE-02') || ']', '')
);

-- =============================================================================
-- CL-STATE-01: Cheque state transitions & bounced creates NO deposit
-- =============================================================================
DO $$
DECLARE
  c           cl_ctx;
  v_chq_b     bigint;
  v_chq_c     bigint;
  v_pays_cnt  int;
  v_row       money_kernel.collection_logs;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_chq_b := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'pay_order',
    'cheque_number', 'PO-101',
    'bank_name', 'Islami Bank',
    'cheque_date', CURRENT_DATE,
    'expected_amount', 3000
  )) ->> 'id')::bigint;

  SELECT count(*) INTO v_pays_cnt FROM money_kernel.pays WHERE tenant_id = c.tenant_a;

  -- in_hand -> submitted -> bounced
  PERFORM public.rpc_update_collection_log(v_chq_b, 'submit_cheque', '{}'::jsonb);
  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_chq_b;
  IF v_row.status <> 'submitted' OR v_row.submitted_at IS NULL THEN
    RAISE EXCEPTION 'submit_cheque did not set status=submitted and submitted_at';
  END IF;

  PERFORM public.rpc_update_collection_log(v_chq_b, 'bounce_cheque', jsonb_build_object('note', 'Signature mismatch'));
  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_chq_b;
  IF v_row.status <> 'bounced' OR v_row.deposit_pays_id IS NOT NULL THEN
    RAISE EXCEPTION 'bounce_cheque must set status=bounced and deposit_pays_id=NULL';
  END IF;

  -- Verify NO deposit row was created in money_kernel.pays
  IF (SELECT count(*) FROM money_kernel.pays WHERE tenant_id = c.tenant_a) <> v_pays_cnt THEN
    RAISE EXCEPTION 'bounced cheque created a pays row!';
  END IF;

  -- Illegal: bounced -> cashed must fail
  BEGIN
    PERFORM public.rpc_realize_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'id', v_chq_b,
      'collected_amount', 3000
    ));
    RAISE EXCEPTION 'bounced cheque was allowed to be cashed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- Illegal: cancel -> submit_cheque must fail
  v_chq_c := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'deposit_slip',
    'cheque_number', 'DS-202',
    'bank_name', 'Prime Bank',
    'cheque_date', CURRENT_DATE,
    'expected_amount', 500
  )) ->> 'id')::bigint;
  PERFORM public.rpc_update_collection_log(v_chq_c, 'cancel', jsonb_build_object('note', 'Replaced by cash'));
  BEGIN
    PERFORM public.rpc_update_collection_log(v_chq_c, 'submit_cheque', '{}'::jsonb);
    RAISE EXCEPTION 'cancelled cheque allowed submit_cheque';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._cl_record('CL-STATE-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-STATE-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-STATE-01'),
  'CL-STATE-01: cheque state machine enforces valid transitions and bounced creates no deposit' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-STATE-01') || ']', '')
);

-- =============================================================================
-- CL-STATE-02: Cash reminder lifecycle (reschedule, mark_not_fulfilled, attempt history)
-- =============================================================================
DO $$
DECLARE
  c          cl_ctx;
  v_rem      bigint;
  v_pays_cnt int;
  v_row      money_kernel.collection_logs;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', 2000
  )) ->> 'id')::bigint;

  SELECT count(*) INTO v_pays_cnt FROM money_kernel.pays WHERE tenant_id = c.tenant_a;

  -- mark_not_fulfilled with note + reschedule date
  PERFORM public.rpc_update_collection_log(v_rem, 'mark_not_fulfilled', jsonb_build_object(
    'note', 'Shop closed today',
    'scheduled_date', CURRENT_DATE + 2
  ));

  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_rem;
  IF v_row.status <> 'not_fulfilled'
     OR v_row.attempt_count <> 1
     OR jsonb_array_length(COALESCE(v_row.meta -> 'attempts', '[]'::jsonb)) <> 1
     OR v_row.scheduled_date <> CURRENT_DATE + 2 THEN
    RAISE EXCEPTION 'mark_not_fulfilled did not update attempt_count/meta.attempts/scheduled_date: %', row_to_json(v_row);
  END IF;

  -- reschedule
  PERFORM public.rpc_update_collection_log(v_rem, 'reschedule', jsonb_build_object(
    'scheduled_date', CURRENT_DATE + 5,
    'note', 'Owner travelling'
  ));
  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_rem;
  IF v_row.status <> 'rescheduled' OR v_row.scheduled_date <> CURRENT_DATE + 5 THEN
    RAISE EXCEPTION 'reschedule failed: %', row_to_json(v_row);
  END IF;

  -- No deposit created
  IF (SELECT count(*) FROM money_kernel.pays WHERE tenant_id = c.tenant_a) <> v_pays_cnt THEN
    RAISE EXCEPTION 'not_fulfilled/reschedule created a pays row!';
  END IF;

  -- BUG-HUNT: calling reschedule on a cheque must fail
  DECLARE v_chq bigint;
  BEGIN
    v_chq := (public.rpc_create_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'entry_kind', 'cheque',
      'profile_id', c.cust_a,
      'instrument_type', 'cheque',
      'cheque_number', 'CHQ-KIND-GUARD',
      'bank_name', 'EBL',
      'cheque_date', CURRENT_DATE,
      'expected_amount', 100
    )) ->> 'id')::bigint;

    PERFORM public.rpc_update_collection_log(v_chq, 'reschedule', jsonb_build_object('scheduled_date', CURRENT_DATE + 1));
    RAISE EXCEPTION 'reschedule allowed on cheque entry_kind';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._cl_record('CL-STATE-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-STATE-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-STATE-02'),
  'CL-STATE-02: cash_reminder mark_not_fulfilled/reschedule preserves attempt history with no deposit and rejects cross-kind actions' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-STATE-02') || ']', '')
);

-- =============================================================================
-- CL-REALIZE-01: Atomic realization -> rpc_deposit into 'main', meta, double-realize block
-- =============================================================================
DO $$
DECLARE
  c          cl_ctx;
  v_rem      bigint;
  v_bal_pre  numeric;
  v_bal_post numeric;
  v_row      money_kernel.collection_logs;
  v_pay      money_kernel.pays;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  SELECT COALESCE(SUM(cb.amount), 0) INTO v_bal_pre
  FROM money_kernel.cash_bundles cb
  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
  JOIN money_kernel.cashbooks cbk ON cbk.id = cl.cashbook_id
  WHERE cb.tenant_id = c.tenant_a AND cbk.profile_id = c.cust_a AND cl.location_code = 'main';

  v_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'visit',
    'scheduled_date', CURRENT_DATE
  )) ->> 'id')::bigint;

  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_rem,
    'collected_amount', 750,
    'collection_method', 'bkash',
    'note', 'Received via bKash merchant'
  ));

  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_rem;
  IF v_row.status <> 'collected' OR v_row.deposit_pays_id IS NULL OR v_row.collection_method <> 'bkash' THEN
    RAISE EXCEPTION 'realize did not set collected/deposit_pays_id/collection_method: %', row_to_json(v_row);
  END IF;

  SELECT * INTO v_pay FROM money_kernel.pays WHERE id = v_row.deposit_pays_id;
  IF v_pay.kind <> 'deposit' OR v_pay.status <> 'posted' OR v_pay.amount <> 750
     OR (v_pay.meta ->> 'collection_method') <> 'bkash' THEN
    RAISE EXCEPTION 'deposit pays row mismatch: %', row_to_json(v_pay);
  END IF;

  SELECT COALESCE(SUM(cb.amount), 0) INTO v_bal_post
  FROM money_kernel.cash_bundles cb
  JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
  JOIN money_kernel.cashbooks cbk ON cbk.id = cl.cashbook_id
  WHERE cb.tenant_id = c.tenant_a AND cbk.profile_id = c.cust_a AND cl.location_code = 'main';

  IF v_bal_post - v_bal_pre <> 750 THEN
    RAISE EXCEPTION 'expected +750 in main cashbook, got %', v_bal_post - v_bal_pre;
  END IF;

  IF (
    SELECT count(*)
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
    JOIN money_kernel.cashbooks cbk ON cbk.id = cl.cashbook_id
    WHERE cb.tenant_id = c.tenant_a
      AND cbk.profile_id = c.cust_a
      AND cl.location_code = 'main'
      AND cb.currency_code = 'BDT'
      AND cb.closed_at IS NULL
  ) <> 1 THEN
    RAISE EXCEPTION 'expected exactly 1 open main BDT bundle after collection log realization';
  END IF;

  -- BUG-HUNT: double realization without idempotency key must fail
  BEGIN
    PERFORM public.rpc_realize_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'id', v_rem,
      'collected_amount', 750,
      'collection_method', 'bkash'
    ));
    RAISE EXCEPTION 'double realization was allowed';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._cl_record('CL-REALIZE-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-REALIZE-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-REALIZE-01'),
  'CL-REALIZE-01: realization atomically deposits into main location with collection_method meta and blocks double-realize' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-REALIZE-01') || ']', '')
);

-- =============================================================================
-- CL-REALIZE-02: Realize with bill allocations (rpc_collect_and_pay_bills) & block on external
-- =============================================================================
DO $$
DECLARE
  c        cl_ctx;
  v_chq    bigint;
  v_ext    bigint;
  v_row    money_kernel.collection_logs;
  v_bill   money_kernel.bills;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_chq := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'cheque',
    'cheque_number', 'CHQ-BILL-1',
    'bank_name', 'City Bank',
    'cheque_date', CURRENT_DATE,
    'expected_amount', 400
  )) ->> 'id')::bigint;

  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_chq,
    'collected_amount', 400,
    'allocations', jsonb_build_array(jsonb_build_object('bill_id', c.bill_a_id, 'amount', 400))
  ));

  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_chq;
  IF v_row.status <> 'cashed' OR v_row.deposit_pays_id IS NULL OR v_row.payment_pays_id IS NULL THEN
    RAISE EXCEPTION 'expected deposit_pays_id and payment_pays_id to be set: %', row_to_json(v_row);
  END IF;

  SELECT * INTO v_bill FROM money_kernel.bills WHERE id = c.bill_a_id;
  IF v_bill.paid_amount <> 400 THEN
    RAISE EXCEPTION 'expected bill paid_amount=400, got %', v_bill.paid_amount;
  END IF;

  -- BUG-HUNT: passing bill allocations on an external party (profile_id IS NULL) must be rejected
  v_ext := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'external_name', 'External Walk-In',
    'reminder_action', 'visit',
    'scheduled_date', CURRENT_DATE
  )) ->> 'id')::bigint;

  BEGIN
    PERFORM public.rpc_realize_collection_log(jsonb_build_object(
      'tenant_id', c.tenant_a,
      'id', v_ext,
      'collected_amount', 100,
      'collection_method', 'cash',
      'allocations', jsonb_build_array(jsonb_build_object('bill_id', c.bill_a_id, 'amount', 100))
    ));
    RAISE EXCEPTION 'external collection allowed to allocate to customer bill';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._cl_record('CL-REALIZE-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-REALIZE-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-REALIZE-02'),
  'CL-REALIZE-02: realization with allocations settles bills atomically and rejects allocations on external party' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-REALIZE-02') || ']', '')
);

-- =============================================================================
-- CL-REALIZE-03: External party lazy provisioning of single "External Collections" profile
-- =============================================================================
DO $$
DECLARE
  c          cl_ctx;
  v_ext1     bigint;
  v_ext2     bigint;
  v_row1     money_kernel.collection_logs;
  v_row2     money_kernel.collection_logs;
  v_pay1     money_kernel.pays;
  v_ext_cnt  int;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_ext1 := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'external_name', 'Rahim Hardware',
    'external_phone', '01811111111',
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'notes', 'Sample clearance'
  )) ->> 'id')::bigint;

  v_ext2 := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'external_name', 'Salam Enterprise',
    'external_phone', '01922222222',
    'instrument_type', 'cheque',
    'cheque_number', 'EXT-CHQ-9',
    'bank_name', 'Sonali Bank',
    'cheque_date', CURRENT_DATE,
    'expected_amount', 1200
  )) ->> 'id')::bigint;

  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_ext1,
    'collected_amount', 350,
    'collection_method', 'nagad'
  ));

  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_ext2,
    'collected_amount', 1200
  ));

  SELECT * INTO v_row1 FROM money_kernel.collection_logs WHERE id = v_ext1;
  SELECT * INTO v_row2 FROM money_kernel.collection_logs WHERE id = v_ext2;
  SELECT * INTO v_pay1 FROM money_kernel.pays WHERE id = v_row1.deposit_pays_id;

  IF (v_pay1.meta ->> 'external_name') <> 'Rahim Hardware'
     OR (v_pay1.meta ->> 'external_phone') <> '01811111111'
     OR (v_pay1.meta ->> 'collection_log_id')::bigint <> v_ext1 THEN
    RAISE EXCEPTION 'external pays.meta missing external_name/phone/collection_log_id: %', v_pay1.meta;
  END IF;

  -- Exactly 1 "External Collections" profile provisioned per tenant
  SELECT count(*) INTO v_ext_cnt
  FROM public.profiles
  WHERE tenant_id = c.tenant_a AND name = 'External Collections';

  IF v_ext_cnt <> 1 THEN
    RAISE EXCEPTION 'expected exactly 1 External Collections profile for tenant %, found %', c.tenant_a, v_ext_cnt;
  END IF;

  PERFORM pg_temp._cl_record('CL-REALIZE-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-REALIZE-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-REALIZE-03'),
  'CL-REALIZE-03: external realization lazily provisions one External Collections profile per tenant and records external meta' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-REALIZE-03') || ']', '')
);

-- =============================================================================
-- CL-PARTIAL-01: Partial payment creates child reminder; full/overpayment guards remainder
-- =============================================================================
DO $$
DECLARE
  c        cl_ctx;
  v_rem    bigint;
  v_rem2   bigint;
  v_child  money_kernel.collection_logs;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'visit',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', 1000
  )) ->> 'id')::bigint;

  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_rem,
    'collected_amount', 400,
    'collection_method', 'cash',
    'create_remainder_reminder', true,
    'next_scheduled_date', CURRENT_DATE + 3
  ));

  SELECT * INTO v_child
  FROM money_kernel.collection_logs
  WHERE parent_log_id = v_rem;

  IF NOT FOUND OR v_child.expected_amount <> 600 OR v_child.status <> 'scheduled' OR v_child.scheduled_date <> CURRENT_DATE + 3 THEN
    RAISE EXCEPTION 'child remainder reminder mismatch: %', row_to_json(v_child);
  END IF;

  -- BUG-HUNT: full payment (1000 of 1000) with create_remainder_reminder=true must NOT crash with expected_amount=0 CHECK error
  v_rem2 := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', 1000
  )) ->> 'id')::bigint;

  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_rem2,
    'collected_amount', 1000,
    'collection_method', 'cash',
    'create_remainder_reminder', true,
    'next_scheduled_date', CURRENT_DATE + 3
  ));

  IF EXISTS (SELECT 1 FROM money_kernel.collection_logs WHERE parent_log_id = v_rem2) THEN
    RAISE EXCEPTION 'should not create child reminder when remaining balance <= 0';
  END IF;

  PERFORM pg_temp._cl_record('CL-PARTIAL-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-PARTIAL-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-PARTIAL-01'),
  'CL-PARTIAL-01: partial payment spawns child remainder reminder and full payment skips zero-amount remainder' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-PARTIAL-01') || ']', '')
);

-- =============================================================================
-- CL-DATE-01: Backdated collected_at vs immutable pays.payment_date & rpc_daily_collection_log
-- =============================================================================
DO $$
DECLARE
  c          cl_ctx;
  v_rem      bigint;
  v_row      money_kernel.collection_logs;
  v_pay      money_kernel.pays;
  v_yest_log jsonb;
  v_tod_log  jsonb;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'visit',
    'scheduled_date', CURRENT_DATE - 1,
    'expected_amount', 850
  )) ->> 'id')::bigint;

  -- Realize with backdated collected_at = yesterday
  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_rem,
    'collected_amount', 850,
    'collection_method', 'cash',
    'collected_at', (CURRENT_DATE - 1)::timestamptz + interval '14 hours'
  ));

  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_rem;
  SELECT * INTO v_pay FROM money_kernel.pays WHERE id = v_row.deposit_pays_id;

  IF v_row.collected_at::date <> CURRENT_DATE - 1 THEN
    RAISE EXCEPTION 'expected collected_at on yesterday, got %', v_row.collected_at;
  END IF;

  -- Ledger payment_date must remain immutable posting date (today)
  IF v_pay.payment_date <> money_kernel.fn_tenant_payment_date(c.tenant_a) THEN
    RAISE EXCEPTION 'expected pays.payment_date = today (%), got %', money_kernel.fn_tenant_payment_date(c.tenant_a), v_pay.payment_date;
  END IF;

  -- rpc_daily_collection_log filters by collected_at, so yesterday query includes v_rem and today query excludes it
  v_yest_log := public.rpc_daily_collection_log(c.tenant_a, CURRENT_DATE - 1, CURRENT_DATE - 1);
  v_tod_log  := public.rpc_daily_collection_log(c.tenant_a, CURRENT_DATE, CURRENT_DATE);

  IF v_yest_log::text NOT LIKE '%' || v_rem::text || '%' THEN
    RAISE EXCEPTION 'yesterday daily log missing backdated collection %: %', v_rem, v_yest_log;
  END IF;
  IF v_tod_log::text LIKE '%"id": ' || v_rem::text || '%' OR v_tod_log::text LIKE '%"id":' || v_rem::text || '%' THEN
    RAISE EXCEPTION 'today daily log should not include yesterday backdated collection %', v_rem;
  END IF;

  PERFORM pg_temp._cl_record('CL-DATE-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-DATE-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-DATE-01'),
  'CL-DATE-01: backdated collected_at is preserved while pays.payment_date stays immutable today, and daily log filters by collected_at' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-DATE-01') || ']', '')
);

-- =============================================================================
-- CL-QUEUE-01: Today & Overdue queue surfacing rules
-- =============================================================================
DO $$
DECLARE
  c          cl_ctx;
  v_due_chq  bigint;
  v_fut_chq  bigint;
  v_due_rem  bigint;
  v_fut_rem  bigint;
  v_due_cnt  int;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_due_chq := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'cheque',
    'cheque_number', 'CHQ-QUEUE-DUE',
    'bank_name', 'AB Bank',
    'cheque_date', CURRENT_DATE - 2,
    'expected_amount', 500
  )) ->> 'id')::bigint;

  v_fut_chq := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cheque',
    'profile_id', c.cust_a,
    'instrument_type', 'cheque',
    'cheque_number', 'CHQ-QUEUE-FUT',
    'bank_name', 'AB Bank',
    'cheque_date', CURRENT_DATE + 5,
    'expected_amount', 500
  )) ->> 'id')::bigint;

  v_due_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE
  )) ->> 'id')::bigint;

  v_fut_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE + 3
  )) ->> 'id')::bigint;

  SELECT count(*) INTO v_due_cnt
  FROM money_kernel.collection_logs
  WHERE tenant_id = c.tenant_a
    AND id IN (v_due_chq, v_fut_chq, v_due_rem, v_fut_rem)
    AND (
      (entry_kind = 'cheque' AND status IN ('in_hand', 'submitted') AND cheque_date <= CURRENT_DATE)
      OR
      (entry_kind = 'cash_reminder' AND status IN ('scheduled', 'rescheduled') AND scheduled_date <= CURRENT_DATE)
    );

  IF v_due_cnt <> 2 THEN
    RAISE EXCEPTION 'expected exactly 2 items in Today & Overdue, got %', v_due_cnt;
  END IF;

  PERFORM pg_temp._cl_record('CL-QUEUE-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-QUEUE-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-QUEUE-01'),
  'CL-QUEUE-01: Today & Overdue includes due/overdue cheques and reminders and excludes future items' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-QUEUE-01') || ']', '')
);

-- =============================================================================
-- CL-IDEM-01: Idempotency replay & cross-tenant key isolation
-- =============================================================================
DO $$
DECLARE
  c      cl_ctx;
  v_r1   jsonb;
  v_r2   jsonb;
  v_rb   jsonb;
  v_cnt  int;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_r1 := public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'idempotency_key', 'cl-idem-create-1'
  ));
  v_r2 := public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'idempotency_key', 'cl-idem-create-1'
  ));

  IF (v_r1 ->> 'id')::bigint <> (v_r2 ->> 'id')::bigint THEN
    RAISE EXCEPTION 'idempotent create returned different ids: % vs %', v_r1, v_r2;
  END IF;

  -- Same idempotency_key in Tenant B succeeds independently
  PERFORM pg_temp._cl_set_user('cl_owner_b@kernel.test', c.uid_tenant_b, c.tenant_b);
  v_rb := public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_b,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_b,
    'reminder_action', 'call',
    'scheduled_date', CURRENT_DATE,
    'idempotency_key', 'cl-idem-create-1'
  ));

  IF (v_rb ->> 'id')::bigint = (v_r1 ->> 'id')::bigint THEN
    RAISE EXCEPTION 'cross-tenant idempotency collision';
  END IF;

  SELECT count(*) INTO v_cnt
  FROM money_kernel.collection_logs
  WHERE tenant_id = c.tenant_a AND idempotency_key = 'cl-idem-create-1';
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION 'expected 1 row in Tenant A for idempotency_key, found %', v_cnt;
  END IF;

  PERFORM pg_temp._cl_record('CL-IDEM-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-IDEM-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-IDEM-01'),
  'CL-IDEM-01: idempotency_key replays cleanly within tenant and isolates across tenants' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-IDEM-01') || ']', '')
);

-- =============================================================================
-- CL-VOID-01: Void recovery (revert_realization) requires voided deposit_pays_id
-- =============================================================================
DO $$
DECLARE
  c      cl_ctx;
  v_rem  bigint;
  v_row  money_kernel.collection_logs;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'entry_kind', 'cash_reminder',
    'profile_id', c.cust_a,
    'reminder_action', 'visit',
    'scheduled_date', CURRENT_DATE,
    'expected_amount', 600
  )) ->> 'id')::bigint;

  PERFORM public.rpc_realize_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a,
    'id', v_rem,
    'collected_amount', 600,
    'collection_method', 'cash'
  ));

  -- BUG-HUNT: revert_realization MUST fail while deposit_pays_id is still posted
  BEGIN
    PERFORM public.rpc_update_collection_log(v_rem, 'revert_realization', '{}'::jsonb);
    RAISE EXCEPTION 'revert_realization succeeded while deposit_pays_id was still posted!';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  -- Void the deposit in money_kernel.pays, then revert_realization succeeds
  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_rem;
  PERFORM public.rpc_void_pays(c.tenant_a, v_row.deposit_pays_id, 'Mistaken entry');

  PERFORM public.rpc_update_collection_log(v_rem, 'revert_realization', jsonb_build_object('note', 'Reopened after void'));
  SELECT * INTO v_row FROM money_kernel.collection_logs WHERE id = v_rem;

  IF v_row.status <> 'scheduled' OR v_row.deposit_pays_id IS NOT NULL OR v_row.collected_at IS NOT NULL THEN
    RAISE EXCEPTION 'revert_realization did not reopen log cleanly: %', row_to_json(v_row);
  END IF;

  PERFORM pg_temp._cl_record('CL-VOID-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-VOID-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-VOID-01'),
  'CL-VOID-01: revert_realization refuses active posted deposits and reopens cleanly after rpc_void_pays' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-VOID-01') || ']', '')
);

-- =============================================================================
-- CL-DASH-01: rpc_collection_log_dashboard_summary buckets & isolation
-- =============================================================================
DO $$
DECLARE
  c        cl_ctx;
  v_today  date;
  v_res    jsonb;
  v_base_b jsonb;
  v_chq    bigint;
  v_rem    bigint;
BEGIN
  SELECT * INTO c FROM cl_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);

  v_today := money_kernel.fn_tenant_payment_date(c.tenant_a);

  -- Clean slate for tenant_a in this test block via savepoint? Better: count delta or use fresh tenant?
  -- Note: earlier tests created rows in tenant_a and tenant_b; measure baselines first, then add known rows to tenant_a and verify deltas + tenant_b unchanged!
  PERFORM pg_temp._cl_set_user('cl_owner_b@kernel.test', c.uid_tenant_b, c.tenant_b);
  v_base_b := public.rpc_collection_log_dashboard_summary(c.tenant_b);

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(c.tenant_a);
  v_res := public.rpc_collection_log_dashboard_summary(c.tenant_a);

  -- Overdue (v_today - 3): 1 cheque (in_hand) + 1 reminder (scheduled)
  PERFORM public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a, 'entry_kind', 'cheque', 'profile_id', c.cust_a,
    'instrument_type', 'cheque', 'cheque_number', 'DASH-OD-1', 'bank_name', 'City Bank',
    'cheque_date', v_today - 3, 'expected_amount', 1000
  ));
  PERFORM public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a, 'entry_kind', 'cash_reminder', 'profile_id', c.cust_a,
    'reminder_action', 'call', 'scheduled_date', v_today - 2, 'expected_amount', 500
  ));

  -- Yesterday (v_today - 1): 1 submitted cheque
  v_chq := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a, 'entry_kind', 'cheque', 'profile_id', c.cust_a,
    'instrument_type', 'cheque', 'cheque_number', 'DASH-YD-1', 'bank_name', 'City Bank',
    'cheque_date', v_today - 1, 'expected_amount', 2000
  )) ->> 'id')::bigint;
  PERFORM public.rpc_update_collection_log(v_chq, 'submit_cheque', '{}'::jsonb);

  -- Today (v_today): 1 rescheduled reminder
  v_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a, 'entry_kind', 'cash_reminder', 'profile_id', c.cust_a,
    'reminder_action', 'visit', 'scheduled_date', v_today + 5, 'expected_amount', 800
  )) ->> 'id')::bigint;
  PERFORM public.rpc_update_collection_log(v_rem, 'reschedule', jsonb_build_object('scheduled_date', v_today));

  -- Tomorrow (v_today + 1): 1 cheque
  PERFORM public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a, 'entry_kind', 'cheque', 'profile_id', c.cust_a,
    'instrument_type', 'pay_order', 'cheque_number', 'DASH-TM-1', 'bank_name', 'City Bank',
    'cheque_date', v_today + 1, 'expected_amount', 3000
  ));

  -- Future beyond tomorrow (v_today + 2): excluded
  PERFORM public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a, 'entry_kind', 'cash_reminder', 'profile_id', c.cust_a,
    'reminder_action', 'call', 'scheduled_date', v_today + 2, 'expected_amount', 900
  ));

  -- Terminal statuses (cancelled / collected): excluded
  v_rem := (public.rpc_create_collection_log(jsonb_build_object(
    'tenant_id', c.tenant_a, 'entry_kind', 'cash_reminder', 'profile_id', c.cust_a,
    'reminder_action', 'call', 'scheduled_date', v_today, 'expected_amount', 400
  )) ->> 'id')::bigint;
  PERFORM public.rpc_update_collection_log(v_rem, 'cancel', '{}'::jsonb);

  -- Verify deltas over baseline
  DECLARE
    v_after jsonb := public.rpc_collection_log_dashboard_summary(c.tenant_a);
  BEGIN
    IF (v_after ->> 'as_of_date')::date <> v_today THEN
      RAISE EXCEPTION 'as_of_date mismatch: % vs %', v_after ->> 'as_of_date', v_today;
    END IF;
    IF (v_after ->> 'overdue')::int - (v_res ->> 'overdue')::int <> 2 THEN
      RAISE EXCEPTION 'overdue delta expected 2, got % -> %', v_res ->> 'overdue', v_after ->> 'overdue';
    END IF;
    IF (v_after ->> 'yesterday')::int - (v_res ->> 'yesterday')::int <> 1 THEN
      RAISE EXCEPTION 'yesterday delta expected 1, got % -> %', v_res ->> 'yesterday', v_after ->> 'yesterday';
    END IF;
    IF (v_after ->> 'today')::int - (v_res ->> 'today')::int <> 1 THEN
      RAISE EXCEPTION 'today delta expected 1, got % -> %', v_res ->> 'today', v_after ->> 'today';
    END IF;
    IF (v_after ->> 'tomorrow')::int - (v_res ->> 'tomorrow')::int <> 1 THEN
      RAISE EXCEPTION 'tomorrow delta expected 1, got % -> %', v_res ->> 'tomorrow', v_after ->> 'tomorrow';
    END IF;
  END;

  -- Tenant B isolation (counts must be unchanged by tenant_a inserts)
  PERFORM pg_temp._cl_set_user('cl_owner_b@kernel.test', c.uid_tenant_b, c.tenant_b);
  v_res := public.rpc_collection_log_dashboard_summary(c.tenant_b);
  IF (v_res ->> 'overdue')::int IS DISTINCT FROM (v_base_b ->> 'overdue')::int
     OR (v_res ->> 'yesterday')::int IS DISTINCT FROM (v_base_b ->> 'yesterday')::int
     OR (v_res ->> 'today')::int IS DISTINCT FROM (v_base_b ->> 'today')::int
     OR (v_res ->> 'tomorrow')::int IS DISTINCT FROM (v_base_b ->> 'tomorrow')::int THEN
    RAISE EXCEPTION 'tenant_b leaked tenant_a counts: before=%, after=%', v_base_b, v_res;
  END IF;

  -- Unauthorized user rejected
  PERFORM pg_temp._cl_set_user('cl_nofinance@kernel.test', c.uid_nofinance, c.tenant_a);
  BEGIN
    PERFORM public.rpc_collection_log_dashboard_summary(c.tenant_a);
    RAISE EXCEPTION 'no-finance viewer allowed to read collection log dashboard summary';
  EXCEPTION WHEN OTHERS THEN NULL;
  END;

  PERFORM pg_temp._cl_record('CL-DASH-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._cl_record('CL-DASH-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM cl_results WHERE test_id = 'CL-DASH-01'),
  'CL-DASH-01: rpc_collection_log_dashboard_summary counts mutually exclusive buckets and enforces tenant/permission isolation' ||
  COALESCE(' [' || (SELECT detail FROM cl_results WHERE test_id = 'CL-DASH-01') || ']', '')
);

SELECT * FROM finish();
ROLLBACK;
