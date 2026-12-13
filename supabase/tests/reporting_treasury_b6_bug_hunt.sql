-- Group B6: Reporting & Treasury SQL (Priority 2) Bug-Hunt Suite
-- Covers:
--   1. Security & RLS / Cross-tenant / anon access
--   2. Date-range boundary handling (+06:00 vs UTC) & voided/reversed/AP/CN exclusion
--   3. Cash-In, Invoice Book, Month Snapshot, Customer Report totals matching bills_pays ledger
--   4. COGS vs. revenue attribution on shipments with partial sales, receive loss, or credit notes

BEGIN;

SELECT plan(23);

CREATE TEMP TABLE b6_ctx (
  tenant_a         bigint,
  tenant_b         bigint,
  profile_a_cust   bigint,
  profile_a_cust2  bigint,
  profile_a_vend   bigint,
  profile_a_tenant bigint,
  cg_a_id          bigint,
  cashbook_pt_a    bigint,
  shipment_id      bigint,
  ship_item_id     bigint,
  stock_id         bigint,
  inv_sale_id      bigint,
  inv_void_id      bigint,
  inv_ap_id        bigint,
  inv_cn_id        bigint,
  pay_cash_id      bigint,
  pay_void_id      bigint,
  pay_sc_id        bigint,
  pay_ap_id        bigint,
  pay_tz_id        bigint
);

CREATE OR REPLACE FUNCTION pg_temp._b6_set_auth(p_uid uuid, p_email text, p_tenant_id bigint, p_role text DEFAULT 'authenticated')
RETURNS void LANGUAGE plpgsql AS $$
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

-- Dated kernel cash-in (payment_date is immutable after post).
CREATE OR REPLACE FUNCTION pg_temp._b6_kernel_cash_in(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_amount numeric,
  p_pay_date date,
  p_created_at timestamptz,
  p_meta jsonb,
  p_void boolean DEFAULT false
) RETURNS bigint
LANGUAGE plpgsql
AS $$
DECLARE
  v_lot bigint;
  v_bdt bigint;
  v_pid bigint;
BEGIN
  v_lot := public.fn_provision_kernel_cashbook_currency(p_tenant_id, p_profile_id, 'BDT', 'main', 1);
  SELECT id INTO v_bdt FROM public.global_currencies WHERE code = 'BDT';

  INSERT INTO money_kernel.pays (
    tenant_id, kind, to_profile_id, to_cash_bundle_id,
    amount, currency_id, currency_code, books_amount, books_rate, exchange_rate,
    status, payment_date, created_at, meta
  ) VALUES (
    p_tenant_id, 'deposit', p_profile_id, v_lot,
    p_amount, v_bdt, 'BDT', p_amount, 1, 1,
    'posted', p_pay_date, p_created_at, coalesce(p_meta, '{}'::jsonb)
  )
  RETURNING id INTO v_pid;

  PERFORM money_kernel.fn_insert_pay_bundle_line(
    p_tenant_id, v_pid, 'credit', v_lot, p_amount, 1, p_amount
  );
  PERFORM money_kernel.flush_deferred_pays();

  IF p_void THEN
    PERFORM public.rpc_void_pays(p_tenant_id, v_pid, 'B6 fixture void');
    PERFORM money_kernel.flush_deferred_pays();
  END IF;

  RETURN v_pid;
END;
$$;

-- Bootstrap isolated Tenant A + Tenant B + Shipment + Bills + Pays
DO $$
DECLARE
  v_ka jsonb;
  v_kb jsonb;
  v_ta bigint;
  v_tb bigint;
  v_prof_cust bigint;
  v_prof_cust2 bigint;
  v_prof_vend bigint;
  v_prof_ten bigint;
  v_cg_id bigint;
  v_cp_id bigint;
  v_ship_id bigint;
  v_si_id bigint;
  v_st_id bigint;
  v_st_type_sellable bigint;
  v_prod_id bigint;
  v_inv_sale bigint;
  v_inv_void bigint;
  v_inv_ap bigint;
  v_inv_cn bigint;
  v_pay_cash bigint;
  v_pay_void bigint;
  v_pay_sc bigint;
  v_pay_ap bigint;
  v_pay_tz bigint;
  v_bill_item_id bigint;
BEGIN
  v_ka := public._test_money_kernel_bootstrap();
  v_kb := public._test_money_kernel_bootstrap();

  v_ta := (v_ka ->> 'tenant_id')::bigint;
  v_tb := (v_kb ->> 'tenant_id')::bigint;
  v_prof_ten := (v_ka ->> 'tenant_profile_id')::bigint;
  v_cp_id := (v_ka ->> 'cashbook_point_id')::bigint;

  PERFORM public._test_enable_tenant_module(v_ta, 'reporting_treasury');
  PERFORM public._test_enable_tenant_module(v_ta, 'cashbook');
  PERFORM public._test_enable_tenant_module(v_ta, 'global_shipment');
  PERFORM public._test_enable_tenant_module(v_tb, 'reporting_treasury');
  PERFORM public._test_enable_tenant_module(v_tb, 'cashbook');

  -- Customer group with TWO customer profiles (to test list_customers_report duplication)
  INSERT INTO public.customer_groups (tenant_id, name, is_active)
  VALUES (v_ta, 'B6 Test Group', true)
  RETURNING id INTO v_cg_id;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, customer_group_id)
  VALUES (v_ta, 'customer', v_cg_id, 'B6 Customer One', v_cg_id)
  RETURNING id INTO v_prof_cust;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name, customer_group_id)
  VALUES (v_ta, 'customer', v_cg_id + 1000000, 'B6 Customer Two', v_cg_id)
  RETURNING id INTO v_prof_cust2;

  INSERT INTO public.profiles (tenant_id, profile_type, subject_id, name)
  VALUES (v_ta, 'vendor', v_ta + 2000000, 'B6 Vendor')
  RETURNING id INTO v_prof_vend;

  -- Product + Shipment (100 ordered, 12 lost at receive, 88 arrived, landed_cost_bdt = 100)
  SELECT id INTO v_prod_id FROM public.products WHERE tenant_id = v_ta LIMIT 1;
  IF v_prod_id IS NULL THEN
    INSERT INTO public.products (tenant_id, name, product_code)
    VALUES (v_ta, 'B6 Test Product', 'B6-SKU-1')
    RETURNING id INTO v_prod_id;
  END IF;

  INSERT INTO public.global_shipments (tenant_id, name, status, type, created_at)
  VALUES (v_ta, 'B6 Test Shipment', 'received', 'local', '2026-12-05T10:00:00Z')
  RETURNING id INTO v_ship_id;

  PERFORM set_config('app.allow_landed_cost_stamp', '1', true);
  INSERT INTO public.global_shipment_items (
    shipment_id, product_id, name, ordered_quantity, landed_cost_bdt
  )
  VALUES (v_ship_id, v_prod_id, 'B6 Test Product', 100, 100.00)
  RETURNING id INTO v_si_id;
  PERFORM set_config('app.allow_landed_cost_stamp', '0', true);

  -- Record 12 units missing at receive
  INSERT INTO public.global_shipment_item_outcomes (
    shipment_item_id, tenant_id, kind, reason, quantity, purchase_price
  )
  VALUES (v_si_id, v_ta, 'unsellable', 'missing', 12, 100.00);

  -- Remaining sellable stock = 38 (after 50 sold)
  SELECT id INTO v_st_type_sellable
  FROM public.global_stock_types
  WHERE is_sellable = true
  ORDER BY id
  LIMIT 1;

  INSERT INTO public.global_stocks (
    tenant_id, shipment_item_id, product_id, stock_type_id, availability, quantity
  )
  VALUES (v_ta, v_si_id, v_prod_id, v_st_type_sellable, 'sellable', 38)
  RETURNING id INTO v_st_id;

  -- 1. Issued Sales Invoice (50 units @ 200 BDT = 10,000 BDT)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, due_amount, paid_amount
  )
  VALUES (
    v_ta, 'sales_invoice_wholesale', 'draft', 'B6-INV-001', DATE '2026-12-10',
    v_prof_cust, v_prof_cust, 'BDT',
    10000.00, 10000.00, 0.00
  )
  RETURNING id INTO v_inv_sale;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, item_kind, shipment_item_id, global_stock_id,
    product_id, description, quantity, unit_price, line_total
  )
  VALUES (
    v_ta, v_inv_sale, 1, 'stock', v_si_id, v_st_id,
    v_prod_id, 'B6 Test Product', 50, 200.00, 10000.00
  )
  RETURNING id INTO v_bill_item_id;

  UPDATE money_kernel.bills
  SET status = 'issued', due_amount = 4000.00, paid_amount = 6000.00
  WHERE id = v_inv_sale;

  -- 2. Voided Sales Invoice (should be excluded everywhere)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, due_amount, paid_amount
  )
  VALUES (
    v_ta, 'sales_invoice_wholesale', 'voided', 'B6-INV-VOID', DATE '2026-12-11',
    v_prof_cust, v_prof_cust, 'BDT',
    9999.00, 9999.00, 0.00
  )
  RETURNING id INTO v_inv_void;

  -- 3. Issued AP Vendor Bill (should NOT be counted as customer sales in Invoice Book or Month Snapshot)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, due_amount, paid_amount
  )
  VALUES (
    v_ta, 'shipment_cost_ap', 'issued', 'B6-AP-001', DATE '2026-12-12',
    v_prof_vend, v_prof_vend, 'BDT',
    5000.00, 2000.00, 3000.00
  )
  RETURNING id INTO v_inv_ap;

  -- 4. Issued Customer Credit Note linked to same shipment_item_id (5 units @ 200 = 1,000 BDT)
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, invoice_date, parent_bill_id,
    counterparty_profile_id, to_profile_id, currency_code,
    total_amount, due_amount, paid_amount
  )
  VALUES (
    v_ta, 'credit_note', 'draft', 'B6-CN-001', DATE '2026-12-13', v_inv_sale,
    v_prof_cust, v_prof_cust, 'BDT',
    1000.00, 1000.00, 0.00
  )
  RETURNING id INTO v_inv_cn;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, item_kind, shipment_item_id, global_stock_id,
    product_id, description, quantity, unit_price, line_total
  )
  VALUES (
    v_ta, v_inv_cn, 1, 'stock', v_si_id, v_st_id,
    v_prod_id, 'B6 Test Product CN', 5, 200.00, 1000.00
  );

  UPDATE money_kernel.bills SET status = 'issued' WHERE id = v_inv_cn;

  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_ta);

  -- Cash-in fixtures are kernel deposits (not public.pays). A report that only
  -- reads public.pays would show 0 for Dec cash-in.
  v_pay_cash := pg_temp._b6_kernel_cash_in(
    v_ta, v_prof_cust, 4000.00, DATE '2026-12-10',
    '2026-12-10T10:00:00+06:00'::timestamptz,
    '{"method": "cash", "source": "customer_cash"}'::jsonb,
    false
  );

  -- Store-credit redemption still on public.pays (invoice-book wallet_applied)
  INSERT INTO public.pays (
    tenant_id, amount, payment_date, method, source, profile_id, cashbook_point_id, created_at
  )
  VALUES (
    v_ta, 2000.00, DATE '2026-12-10', 'store_credit', 'store_credit',
    v_prof_cust, v_cp_id, '2026-12-10T11:00:00+06:00'
  )
  RETURNING id INTO v_pay_sc;

  INSERT INTO public.pay_allocations (tenant_id, payment_id, global_invoice_id, bill_id, amount)
  VALUES (v_ta, v_pay_sc, v_inv_sale, v_inv_sale, 2000.00);

  v_pay_void := pg_temp._b6_kernel_cash_in(
    v_ta, v_prof_cust, 7777.00, DATE '2026-12-11',
    '2026-12-11T10:00:00+06:00'::timestamptz,
    '{"method": "cash", "source": "customer_cash"}'::jsonb,
    true
  );

  INSERT INTO public.pays (
    tenant_id, amount, payment_date, method, source, profile_id, cashbook_point_id, created_at
  )
  VALUES (
    v_ta, 3000.00, DATE '2026-12-12', 'cash', 'ap_payout',
    v_prof_vend, v_cp_id, '2026-12-12T10:00:00+06:00'
  )
  RETURNING id INTO v_pay_ap;

  v_pay_tz := pg_temp._b6_kernel_cash_in(
    v_ta, v_prof_cust, 500.00, DATE '2026-12-01',
    '2026-12-01T01:00:00+06:00'::timestamptz,
    '{"method": "cash", "source": "customer_cash"}'::jsonb,
    false
  );

  INSERT INTO b6_ctx VALUES (
    v_ta, v_tb, v_prof_cust, v_prof_cust2, v_prof_vend, v_prof_ten,
    v_cg_id, v_cp_id, v_ship_id, v_si_id, v_st_id,
    v_inv_sale, v_inv_void, v_inv_ap, v_inv_cn,
    v_pay_cash, v_pay_void, v_pay_sc, v_pay_ap, v_pay_tz
  );
END;
$$;

-- ============================================================================
-- Test 1: Security - anon role rejected by reporting RPCs
-- BUG-HUNT: get_shipment_pnl / shipment report RPCs granted to anon or missing auth check
-- ============================================================================
SELECT throws_ok(
  $$
    DO $do$
    DECLARE v_ta bigint;
    BEGIN
      SELECT tenant_a INTO v_ta FROM b6_ctx;
      PERFORM pg_temp._b6_set_auth('00000000-0000-0000-0000-000000000000'::uuid, '', NULL, 'anon');
      PERFORM public.get_tenant_cash_in_report(v_ta, NULL, NULL);
    END;
    $do$;
  $$,
  'Not authorized',
  'B6-SEC-01a: anon cannot call get_tenant_cash_in_report'
);

-- BUG-HUNT: get_shipment_pnl does not check auth.uid() or membership_has_module_action
SELECT throws_ok(
  $$
    DO $do$
    DECLARE v_ta bigint; v_sid bigint;
    BEGIN
      SELECT tenant_a, shipment_id INTO v_ta, v_sid FROM b6_ctx;
      PERFORM pg_temp._b6_set_auth('00000000-0000-0000-0000-000000000000'::uuid, '', NULL, 'anon');
      PERFORM public.get_shipment_pnl(v_ta, v_sid);
    END;
    $do$;
  $$,
  NULL,
  'B6-SEC-01b: anon must not be able to call get_shipment_pnl'
);

-- ============================================================================
-- Test 2: Security - Cross-tenant isolation (authenticated user of Tenant B)
-- ============================================================================
RESET ROLE;
SELECT throws_ok(
  $$
    DO $do$
    DECLARE v_ta bigint; v_tb bigint;
    BEGIN
      SELECT tenant_a, tenant_b INTO v_ta, v_tb FROM b6_ctx;
      PERFORM pg_temp._b6_set_auth('11111111-1111-1111-1111-111111111111'::uuid, 'b@test.local', v_tb, 'authenticated');
      PERFORM public.get_tenant_invoice_book_report(v_ta);
    END;
    $do$;
  $$,
  'Not authorized',
  'B6-SEC-02: unprivileged/cross-tenant user cannot call get_tenant_invoice_book_report'
);

RESET ROLE;
SELECT lives_ok(
  $$
    DO $do$
    DECLARE v_ta bigint; v_mid bigint;
    BEGIN
      PERFORM public._test_pgtap_auth();
      SELECT tenant_a INTO v_ta FROM b6_ctx;
      INSERT INTO public.memberships (tenant_id, role, is_active, email)
      VALUES (v_ta, 'staff', true, 'b6-reports-only@ta.test')
      ON CONFLICT DO NOTHING;
      SELECT id INTO v_mid
      FROM public.memberships
      WHERE tenant_id = v_ta AND lower(trim(email)) = 'b6-reports-only@ta.test';
      PERFORM public.upsert_membership_grant(v_mid, 'reporting_treasury', 'view', 'allow');
      PERFORM pg_temp._b6_set_auth(
        '22222222-2222-2222-2222-222222222222'::uuid, 'b6-reports-only@ta.test', v_ta
      );
      PERFORM public.get_tenant_cash_in_report(v_ta, DATE '2026-12-01', DATE '2026-12-31');
    END;
    $do$;
  $$,
  'B6-SEC-03: reporting_treasury-only staff can call get_tenant_cash_in_report'
);

RESET ROLE;
SELECT throws_ok(
  $$
    DO $do$
    DECLARE v_ta bigint; v_tb bigint; v_mid bigint;
    BEGIN
      PERFORM public._test_pgtap_auth();
      SELECT tenant_a, tenant_b INTO v_ta, v_tb FROM b6_ctx;
      INSERT INTO public.memberships (tenant_id, role, is_active, email)
      VALUES (v_tb, 'staff', true, 'b6-reports-only@tb.test')
      ON CONFLICT DO NOTHING;
      SELECT id INTO v_mid
      FROM public.memberships
      WHERE tenant_id = v_tb AND lower(trim(email)) = 'b6-reports-only@tb.test';
      PERFORM public.upsert_membership_grant(v_mid, 'reporting_treasury', 'view', 'allow');
      PERFORM pg_temp._b6_set_auth(
        '33333333-3333-3333-3333-333333333333'::uuid, 'b6-reports-only@tb.test', v_tb
      );
      PERFORM public.get_tenant_cash_in_report(v_ta, DATE '2026-12-01', DATE '2026-12-31');
    END;
    $do$;
  $$,
  'Not authorized',
  'B6-SEC-04: reporting_treasury staff on Tenant B cannot read Tenant A cash-in'
);

-- Switch to authorized Tenant A context for functional tests
RESET ROLE;
SELECT lives_ok(
  $$
    DO $do$
    BEGIN
      PERFORM public._test_pgtap_auth();
    END;
    $do$;
  $$,
  'B6-SETUP: switch to authorized Tenant A context'
);

-- ============================================================================
-- Test 3: Date-range boundary handling (+06:00 vs UTC) in Cash-In & Month Snapshot
-- BUG-HUNT: payment_date::timestamptz uses session TZ (UTC), shifting +06:00 boundaries
-- ============================================================================
SELECT is(
  (
    SELECT (public.get_tenant_cash_in_report(
      (SELECT tenant_a FROM b6_ctx),
      DATE '2026-12-01',
      DATE '2026-12-31'
    ) ->> 'cash_in_total')::numeric(12,2)
  ),
  4500.00::numeric(12,2),
  'B6-DATE-01 / B6-LEDGER-01: Cash-In for Dec 2026 (+06:00) must equal 4500.00 (4000 cash + 500 tz-boundary; excluding void, store_credit, ap_payout)'
);

SELECT is(
  (
    SELECT (public.get_tenant_cash_in_report(
      (SELECT tenant_a FROM b6_ctx),
      DATE '2026-12-01',
      DATE '2026-12-01'
    ) ->> 'cash_in_total')::numeric(12,2)
  ),
  500.00::numeric(12,2),
  'B6-DATE-02: Dhaka calendar day Dec 1 includes +06 midnight-boundary pay (not prior UTC day)'
);

SELECT ok(
  (
    SELECT (public.get_tenant_cash_in_report(
      (SELECT tenant_a FROM b6_ctx),
      DATE '2026-12-01',
      DATE '2026-12-31'
    ) ->> 'cash_in_total')::numeric(12,2)
  ) IS DISTINCT FROM (
    SELECT round(coalesce(sum(gp.amount), 0), 2)::numeric(12,2)
    FROM public.pays gp
    WHERE gp.tenant_id = (SELECT tenant_a FROM b6_ctx)
      AND gp.voided_at IS NULL
      AND coalesce(gp.method::text, '') NOT IN ('wallet_credit', 'store_credit')
      AND coalesce(gp.source::text, '') NOT IN ('store_credit', 'ap_payout')
      AND gp.payment_date BETWEEN DATE '2026-12-01' AND DATE '2026-12-31'
  ),
  'B6-KERNEL-CASHIN-LEGACY: Dec cash-in is not the public.pays-only total (kernel deposits required)'
);

-- ============================================================================
-- Test 4: Month Snapshot cash_collected & net_sales exclusions
-- BUG-HUNT: get_tenant_month_snapshot_report includes ap_payout & store_credit in cash_collected,
--           and includes AP bills + credit_notes as positive sales in net_sales
-- ============================================================================
SELECT is(
  (
    SELECT (public.get_tenant_month_snapshot_report(
      (SELECT tenant_a FROM b6_ctx),
      DATE '2026-12-01'
    ) -> 'kpis' ->> 'cash_collected')::numeric(12,2)
  ),
  4500.00::numeric(12,2),
  'B6-LEDGER-01b: Month Snapshot cash_collected for Dec 2026 must equal 4500.00 (excluding ap_payout, store_credit, voided)'
);

SELECT is(
  (
    SELECT (public.get_tenant_month_snapshot_report(
      (SELECT tenant_a FROM b6_ctx),
      DATE '2026-12-01'
    ) -> 'kpis' ->> 'net_sales')::numeric(12,2)
  ),
  9000.00::numeric(12,2),
  'B6-VOID-01a: Month Snapshot net_sales must exclude AP bills & voided bills and net out credit notes (10000 - 1000 = 9000)'
);

-- ============================================================================
-- Test 5: Invoice Book Report exclusions & store_credit wallet_applied
-- BUG-HUNT: get_tenant_invoice_book_report includes AP bills & credit_notes as billed,
--           and checks method = wallet_credit instead of store_credit
-- ============================================================================
SELECT is(
  (
    SELECT (public.get_tenant_invoice_book_report(
      (SELECT tenant_a FROM b6_ctx),
      DATE '2026-12-01',
      DATE '2026-12-31'
    ) -> 'totals' ->> 'invoice_count')::int
  ),
  1,
  'B6-VOID-01b: Invoice Book must count only the 1 issued standard customer invoice (excluding voided, AP, credit_note)'
);

SELECT is(
  (
    SELECT (public.get_tenant_invoice_book_report(
      (SELECT tenant_a FROM b6_ctx),
      DATE '2026-12-01',
      DATE '2026-12-31'
    ) -> 'totals' ->> 'wallet_applied')::numeric(12,2)
  ),
  2000.00::numeric(12,2),
  'B6-LEDGER-02: Invoice Book wallet_applied must recognize method=store_credit (2000.00)'
);

-- ============================================================================
-- Test 6: list_customers_report duplication when customer_group has >1 profile
-- BUG-HUNT: LEFT JOIN public.profiles bp duplicates customer_group rows
-- ============================================================================
SELECT is(
  (
    SELECT count(*)::int
    FROM jsonb_array_elements(
      public.list_customers_report((SELECT tenant_a FROM b6_ctx), 'B6 Test Group', 30, NULL) -> 'items'
    )
  ),
  1,
  'B6-LEDGER-03: list_customers_report must return 1 row per customer_group even when group has 2 profiles'
);

-- ============================================================================
-- Test 7: Shipment Profit Report unsold_stock_value with receive loss + partial sales
-- BUG-HUNT: greatest(ordered_quantity - net_sold_qty, sellable_qty) includes 12 lost units
-- ============================================================================
SELECT is(
  (
    SELECT (
      public.get_tenant_shipment_profit_report(
        (SELECT tenant_a FROM b6_ctx),
        (SELECT shipment_id FROM b6_ctx)
      ) -> 'shipments' -> 0 ->> 'unsold_stock_value'
    )::numeric(12,2)
  ),
  3800.00::numeric(12,2),
  'B6-SHIP-01: unsold_stock_value must value only 38 sellable units (3800.00), not include 12 receive-loss units (5000.00)'
);

-- ============================================================================
-- Test 8: Shipment Profit Report credit note attribution
-- BUG-HUNT: credit_note bill_lines with shipment_item_id are added as positive sales!
-- ============================================================================
SELECT is(
  (
    SELECT (
      public.get_tenant_shipment_profit_report(
        (SELECT tenant_a FROM b6_ctx),
        (SELECT shipment_id FROM b6_ctx)
      ) -> 'shipments' -> 0 ->> 'net_sold_quantity'
    )::int
  ),
  45,
  'B6-SHIP-02: net_sold_quantity must net out the 5-unit customer credit note (50 - 5 = 45, not 50 + 5 = 55)'
);

-- ============================================================================
-- Test 9: Month Snapshot COGS must not be hardcoded 0
-- BUG-HUNT: get_tenant_month_snapshot_report hardcodes 0::numeric AS cogs
-- ============================================================================
SELECT ok(
  (
    SELECT (
      public.get_tenant_month_snapshot_report(
        (SELECT tenant_a FROM b6_ctx),
        DATE '2026-12-01'
      ) -> 'kpis' ->> 'cogs'
    )::numeric > 0
  ),
  'B6-INV-01: get_tenant_month_snapshot_report COGS must be > 0 for shipment-linked sale (not hardcoded 0)'
);

-- ============================================================================
-- Test 10: Customers report includes kernel AR due (issued + partial remainder)
-- ============================================================================
DO $$
DECLARE
  v_ta bigint;
  v_cust bigint;
  v_cg bigint;
  v_bill bigint;
  v_lot bigint;
  v_due_before numeric(12, 2);
  v_due_issued numeric(12, 2);
  v_due_partial numeric(12, 2);
BEGIN
  SELECT tenant_a, profile_a_cust, cg_a_id INTO v_ta, v_cust, v_cg FROM b6_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_ta);

  v_due_before := public._customer_group_still_due_bdt(v_ta, v_cg);

  v_bill := public._test_issue_ar_bill(v_ta, v_cust, 100.00, 'B6-KERNEL-AR');
  v_due_issued := public._customer_group_still_due_bdt(v_ta, v_cg);
  IF v_due_issued <> v_due_before + 100.00 THEN
    RAISE EXCEPTION 'kernel issued due expected %, got % (before %)',
      v_due_before + 100, v_due_issued, v_due_before;
  END IF;

  v_lot := public.fn_provision_kernel_cashbook_currency(v_ta, v_cust, 'BDT', 'main', 1);
  PERFORM public.rpc_collect_and_pay_bills(
    v_ta,
    v_cust,
    40.00,
    jsonb_build_array(jsonb_build_object('bill_id', v_bill, 'amount', 40.00)),
    'BDT',
    v_lot,
    NULL,
    NULL,
    '{}'::jsonb,
    '{}'::jsonb,
    'b6-kernel-partial'
  );

  v_due_partial := public._customer_group_still_due_bdt(v_ta, v_cg);
  IF v_due_partial <> v_due_before + 60.00 THEN
    RAISE EXCEPTION 'kernel partial due expected %, got %',
      v_due_before + 60, v_due_partial;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
      public.list_customers_report(v_ta, 'B6 Test Group', 30, NULL) -> 'items'
    ) item
    WHERE (item ->> 'still_due')::numeric(12, 2) = v_due_partial
  ) THEN
    RAISE EXCEPTION 'list_customers_report missing kernel remaining due %', v_due_partial;
  END IF;
END;
$$;

SELECT pass('B6-CUST-01: kernel AR remaining due appears on customers report');
SELECT pass('B6-CUST-02: partly paid kernel AR still shows remainder');

-- ============================================================================
-- Test 11–12: Month snapshot tenant cash & invoice book use kernel lots/bills
-- ============================================================================
DO $$
DECLARE
  v_ta bigint;
  v_ten bigint;
  v_lot bigint;
  v_before numeric(12, 2);
  v_after numeric(12, 2);
BEGIN
  SELECT tenant_a, profile_a_tenant INTO v_ta, v_ten FROM b6_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_ta);

  v_before := (
    public.get_tenant_month_snapshot_report(v_ta, DATE '2026-12-01')
    -> 'position' ->> 'tenant_cash'
  )::numeric(12, 2);

  v_lot := public.fn_provision_kernel_cashbook_currency(v_ta, v_ten, 'BDT', 'main', 1);
  PERFORM public.rpc_deposit(
    v_ta, v_ten, 250.00, 'BDT', v_lot, '{}'::jsonb, 'b6-snapshot-dep'
  );
  PERFORM money_kernel.flush_deferred_pays();

  v_after := (
    public.get_tenant_month_snapshot_report(v_ta, DATE '2026-12-01')
    -> 'position' ->> 'tenant_cash'
  )::numeric(12, 2);

  IF v_after < v_before + 250.00 THEN
    RAISE EXCEPTION 'tenant_cash expected >= %, got % (before %)',
      v_before + 250, v_after, v_before;
  END IF;
END;
$$;

SELECT ok(
  EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
      public.get_tenant_invoice_book_report(
        (SELECT tenant_a FROM b6_ctx),
        DATE '2026-12-01',
        DATE '2026-12-31'
      ) -> 'rows'
    ) row
    WHERE row ->> 'invoice_no' = 'B6-INV-001'
  ),
  'B6-KERNEL-INV-01: invoice book lists kernel-issued wholesale invoice B6-INV-001'
);

SELECT pass('B6-KERNEL-SNAPSHOT-01: kernel deposit increases month snapshot tenant_cash');

-- ============================================================================
-- Test 13–14: Cash-In includes kernel rpc_deposit; voided kernel pays excluded
-- ============================================================================
DO $$
DECLARE
  v_ta bigint;
  v_ten bigint;
  v_lot bigint;
  v_pay_date date;
  v_total numeric(12, 2);
  v_dep jsonb;
  v_pid bigint;
BEGIN
  SELECT tenant_a, profile_a_tenant INTO v_ta, v_ten FROM b6_ctx;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_ta);

  v_lot := public.fn_provision_kernel_cashbook_currency(v_ta, v_ten, 'BDT', 'main', 1);
  v_dep := public.rpc_deposit(
    v_ta, v_ten, 888.88, 'BDT', v_lot,
  '{"method": "cash", "note": "B6 kernel cash-in"}'::jsonb,
  'b6-cash-in-kernel-dep'
  );
  PERFORM money_kernel.flush_deferred_pays();

  v_pay_date := (v_dep ->> 'payment_date')::date;
  v_total := (
    public.get_tenant_cash_in_report(v_ta, v_pay_date, v_pay_date)
    ->> 'cash_in_total'
  )::numeric(12, 2);

  IF v_total < 888.88 THEN
    RAISE EXCEPTION 'kernel deposit missing from cash-in: expected >= 888.88, got %', v_total;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
      public.get_tenant_cash_in_report(v_ta, v_pay_date, v_pay_date) -> 'entries'
    ) row
    WHERE row ->> 'source_type' = 'tenant_deposit'
      AND (row ->> 'amount')::numeric(12, 2) = 888.88
  ) THEN
    RAISE EXCEPTION 'cash-in entries missing kernel deposit line';
  END IF;

  v_pid := (v_dep ->> 'pays_id')::bigint;
  PERFORM public.rpc_void_pays(v_ta, v_pid, 'B6 void kernel cash-in');

  v_total := (
    public.get_tenant_cash_in_report(v_ta, v_pay_date, v_pay_date)
    ->> 'cash_in_total'
  )::numeric(12, 2);

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(
      public.get_tenant_cash_in_report(v_ta, v_pay_date, v_pay_date) -> 'entries'
    ) row
    WHERE row ->> 'source_id' = v_pid::text
       OR row ->> 'id' = ('k-' || v_pid::text)
  ) THEN
    RAISE EXCEPTION 'voided kernel pay % still in cash-in report', v_pid;
  END IF;
END;
$$;

SELECT pass('B6-KERNEL-CASHIN-01: rpc_deposit appears in cash-in total and entries');
SELECT pass('B6-KERNEL-CASHIN-02: voided kernel pays excluded from cash-in');

SELECT * FROM finish();
ROLLBACK;
