-- Customer Report v2 Bug-Hunt & TDD Suite
-- Covers:
--   1. Security: anon & cross-tenant isolation on customer report RPCs
--   2. Group 25 baseline: kernel payments (money_kernel.pays + bill_settlements) when public.pays is empty
--   3. Paid bills visibility in list_customer_report_section('bills') & voided bill exclusion
--   4. Multi-profile customer group aggregation & soft-deleted profile exclusion
--   5. Null optional fields (credit_limit, email, address, due_date)
--   6. Snapshot table (customer_report_snapshots) & recalculate_customer_report_snapshot idempotency

BEGIN;

SELECT plan(14);

CREATE TEMP TABLE cr_ctx (
  tenant_a         bigint,
  tenant_b         bigint,
  user_a           uuid,
  user_b           uuid,
  cg_a_id          bigint,
  cg_b_id          bigint,
  prof_a1          bigint,
  prof_a2          bigint,
  prof_a_deleted   bigint,
  prof_b           bigint,
  inv_paid_id      bigint,
  inv_partial_id   bigint,
  inv_void_id      bigint,
  pay_kernel_id    bigint,
  pay_void_id      bigint
);

GRANT SELECT ON cr_ctx TO authenticated, anon;

CREATE OR REPLACE FUNCTION pg_temp._cr_set_auth(
  p_uid uuid,
  p_email text,
  p_tenant_id bigint,
  p_role text DEFAULT 'authenticated'
) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('role', p_role, true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', p_uid::text,
      'email', p_email,
      'role', p_role,
      'tenant_id', p_tenant_id
    )::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_uid::text, true);
  PERFORM set_config('request.jwt.claim.role', p_role, true);
  PERFORM set_config('request.jwt.claim.tenant_id', coalesce(p_tenant_id::text, ''), true);
END;
$$;

DO $$
DECLARE
  v_ka jsonb;
  v_kb jsonb;
  v_ta bigint;
  v_tb bigint;
  v_ua uuid;
  v_ub uuid;
  v_cg_a bigint;
  v_cg_b bigint;
  v_p1 bigint;
  v_p2 bigint;
  v_p_del bigint;
  v_pb bigint;
  v_inv_paid bigint;
  v_inv_partial bigint;
  v_inv_void bigint;
  v_pay_k bigint;
  v_pay_v bigint;
  v_cb_from bigint;
  v_cb_to bigint;
BEGIN
  v_ka := public._test_money_kernel_bootstrap();
  v_kb := public._test_money_kernel_bootstrap();

  v_ta := (v_ka ->> 'tenant_id')::bigint;
  v_tb := (v_kb ->> 'tenant_id')::bigint;
  v_ua := coalesce((v_ka ->> 'user_id')::uuid, gen_random_uuid());
  v_ub := coalesce((v_kb ->> 'user_id')::uuid, gen_random_uuid());

  PERFORM public._test_enable_tenant_module(v_ta, 'reporting_treasury');
  PERFORM public._test_enable_tenant_module(v_ta, 'cashbook');
  PERFORM public._test_enable_tenant_module(v_tb, 'reporting_treasury');

  -- Customer group A with 2 active profiles + 1 soft-deleted profile
  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_ta, 'CR Test Group A', true)
  RETURNING id INTO v_cg_a;

  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_tb, 'CR Test Group B', true)
  RETURNING id INTO v_cg_b;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, customer_group_id)
  VALUES (v_ta, 'customer', v_cg_a, 'CR Cust A1', v_cg_a)
  RETURNING id INTO v_p1;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, customer_group_id)
  VALUES (v_ta, 'customer', v_cg_a + 100000, 'CR Cust A2', v_cg_a)
  RETURNING id INTO v_p2;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, customer_group_id, deleted_at)
  VALUES (v_ta, 'customer', v_cg_a + 200000, 'CR Cust Deleted', v_cg_a, now())
  RETURNING id INTO v_p_del;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, customer_group_id)
  VALUES (v_tb, 'customer', v_cg_b, 'CR Cust B', v_cg_b)
  RETURNING id INTO v_pb;

  -- 1. Paid wholesale bill (due_amount = 0, due_date = NULL) like Group 25
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, paid_amount, due_amount
  )
  VALUES (
    v_ta, 'sales_invoice_wholesale', 'issued', 'CR-INV-PAID', DATE '2026-12-18',
    v_p1, v_p1, 'BDT',
    10000.00, 0.00, 10000.00
  )
  RETURNING id INTO v_inv_paid;

  -- 2. Partial wholesale bill on 2nd profile in same group
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date, due_date,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, paid_amount, due_amount
  )
  VALUES (
    v_ta, 'sales_invoice_wholesale', 'issued', 'CR-INV-PART', DATE '2026-12-10', DATE '2026-12-15',
    v_p2, v_p2, 'BDT',
    5000.00, 0.00, 5000.00
  )
  RETURNING id INTO v_inv_partial;

  -- 3. Voided wholesale bill (must be excluded from totals and bills tab)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, paid_amount, due_amount
  )
  VALUES (
    v_ta, 'sales_invoice_wholesale', 'voided', 'CR-INV-VOID', DATE '2026-12-16',
    v_p1, v_p1, 'BDT',
    99999.00, 0.00, 0.00
  )
  RETURNING id INTO v_inv_void;

  -- 4. Historical bill on soft-deleted profile (must be excluded)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, paid_amount, due_amount
  )
  VALUES (
    v_ta, 'sales_invoice_wholesale', 'issued', 'CR-INV-DEL', DATE '2026-12-01',
    v_p_del, v_p_del, 'BDT',
    8888.00, 0.00, 8888.00
  );

  -- Kernel payment + settlement (no rows in legacy public.pays)
  SELECT id INTO v_cb_from FROM money_kernel.cash_bundles WHERE tenant_id = v_ta ORDER BY id ASC LIMIT 1;
  SELECT id INTO v_cb_to FROM money_kernel.cash_bundles WHERE tenant_id = v_ta ORDER BY id DESC LIMIT 1;

  INSERT INTO money_kernel.pays (
    tenant_id, kind, from_cash_bundle_id, to_cash_bundle_id,
    amount, currency_code, books_amount, books_rate, exchange_rate,
    payment_date, status, from_profile_id,
    meta
  )
  VALUES (
    v_ta, 'payment', v_cb_from, v_cb_to,
    12000.00, 'BDT', 12000.00, 1.0, 1.0,
    DATE '2026-12-18', 'posted', v_p1,
    '{"method_code": "cash", "source": "bill_pay"}'::jsonb
  )
  RETURNING id INTO v_pay_k;

  INSERT INTO money_kernel.bill_settlements (
    tenant_id, bill_id, settlement_kind, pays_id, allocated_amount, allocated_books_amount
  )
  VALUES
    (v_ta, v_inv_paid, 'pay', v_pay_k, 10000.00, 10000.00),
    (v_ta, v_inv_partial, 'pay', v_pay_k, 2000.00, 2000.00);

  -- Voided kernel payment (must be excluded)
  INSERT INTO money_kernel.pays (
    tenant_id, kind, from_cash_bundle_id, to_cash_bundle_id,
    amount, currency_code, books_amount, books_rate, exchange_rate,
    payment_date, status, voided_at, from_profile_id,
    meta
  )
  VALUES (
    v_ta, 'payment', v_cb_from, v_cb_to,
    7777.00, 'BDT', 7777.00, 1.0, 1.0,
    DATE '2026-12-18', 'posted', now(), v_p1,
    '{"method_code": "cash", "source": "bill_pay"}'::jsonb
  )
  RETURNING id INTO v_pay_v;

  INSERT INTO cr_ctx VALUES (
    v_ta, v_tb, v_ua, v_ub, v_cg_a, v_cg_b, v_p1, v_p2, v_p_del, v_pb,
    v_inv_paid, v_inv_partial, v_inv_void, v_pay_k, v_pay_v
  );
END;
$$;

-- 1. Security: anon role rejected
SELECT pg_temp._cr_set_auth('00000000-0000-0000-0000-000000000000'::uuid, 'anon@local', NULL, 'anon');
SELECT is(
  (public.get_customer_report_header((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx)) ->> 'success')::boolean,
  false,
  'anon role cannot read get_customer_report_header'
);

-- 2. Security: cross-tenant isolation
SELECT pg_temp._cr_set_auth((SELECT user_a FROM cr_ctx), 'pgtap+money@kernel.test', (SELECT tenant_a FROM cr_ctx));
SELECT is(
  (public.get_customer_report_header((SELECT tenant_a FROM cr_ctx), (SELECT cg_b_id FROM cr_ctx)) ->> 'success')::boolean,
  false,
  'Tenant A cannot read Tenant B customer group header'
);

-- 3. Multi-profile still_due & deleted profile exclusion
SELECT is(
  (public.get_customer_report_header((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx)) ->> 'still_due')::numeric,
  3000.00,
  'still_due sums active profiles (3000) and excludes soft-deleted profile (8888)'
);

-- 4. Total billed excludes voided bills & deleted profiles
SELECT is(
  (public.get_customer_report_header((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx)) ->> 'total_billed')::numeric,
  15000.00,
  'total_billed = 10000 paid + 5000 partial, excluding voided (99999) and deleted (8888)'
);

-- 5. BUG-HUNT: collected_cash must read money_kernel.bill_settlements + money_kernel.pays (not legacy public.pays)
SELECT is(
  (public.get_customer_report_header((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx)) ->> 'collected_cash')::numeric,
  12000.00,
  'collected_cash reads kernel settlements (12000) and excludes voided kernel payment (7777)'
);

-- 6. BUG-HUNT: list_customer_report_section('bills') must include paid bills (due_amount = 0) and exclude voided
SELECT is(
  jsonb_array_length(
    public.list_customer_report_section((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx), 'bills', 30, NULL) -> 'items'
  ),
  2,
  'bills section returns both paid and partial bills (excludes voided)'
);

-- 7. BUG-HUNT: list_customer_report_section('payments') must read money_kernel.pays and exclude voided
SELECT is(
  jsonb_array_length(
    public.list_customer_report_section((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx), 'payments', 30, NULL) -> 'items'
  ),
  1,
  'payments section returns posted kernel payment and excludes voided'
);

-- 8. list_customers_report returns Group A once (even with 2 active profiles)
SELECT is(
  (
    SELECT count(*)::int
    FROM jsonb_array_elements(
      public.list_customers_report((SELECT tenant_a FROM cr_ctx), 'CR Test Group A', 30, NULL) -> 'items'
    )
  ),
  1,
  'list_customers_report does not duplicate groups with multiple profiles'
);

-- 9. Null optional fields handled cleanly (credit_limit_amount NULL -> no error)
SELECT is(
  (public.get_customer_report_header((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx)) ->> 'success')::boolean,
  true,
  'get_customer_report_header succeeds when email, address, due_date, and credit_limit are NULL'
);

-- 10-14. BUG-HUNT (TDD): Snapshot table & recalculate RPC existence and behavior
SELECT has_table('public', 'customer_report_snapshots', 'customer_report_snapshots table exists');
SELECT has_function('public', 'recalculate_customer_report_snapshot', ARRAY['bigint', 'bigint'], 'recalculate_customer_report_snapshot(bigint, bigint) exists');

SELECT is(
  (public.recalculate_customer_report_snapshot((SELECT tenant_a FROM cr_ctx), (SELECT cg_a_id FROM cr_ctx)) ->> 'success')::boolean,
  true,
  'recalculate_customer_report_snapshot succeeds'
);

SELECT is(
  (SELECT collected_cash FROM public.customer_report_snapshots WHERE customer_group_id = (SELECT cg_a_id FROM cr_ctx)),
  12000.00::numeric(14,2),
  'snapshot stores collected_cash = 12000.00'
);

SELECT is(
  (SELECT is_stale FROM public.customer_report_snapshots WHERE customer_group_id = (SELECT cg_a_id FROM cr_ctx)),
  false,
  'snapshot is_stale is false after recalculation'
);

SELECT * FROM finish();
ROLLBACK;
