BEGIN;

SELECT plan(46);

-- ============================================================================
-- Fixture setup: two isolated tenants, owners, a non-privileged viewer,
-- two investors in Tenant A, and a shipment with landed cost.
-- ============================================================================
CREATE TEMP TABLE _inv_ctx (
  k text PRIMARY KEY,
  v bigint
);
GRANT ALL ON TABLE _inv_ctx TO authenticated, anon;

INSERT INTO public.tenants (id, name, slug, is_active)
VALUES
  (999201, 'Investor Test Tenant A', 'investor-test-tenant-a', true),
  (999202, 'Investor Test Tenant B', 'investor-test-tenant-b', true)
ON CONFLICT (id) DO UPDATE SET is_active = true;

-- Ensure tenant_modules for investor + shipment + reporting are enabled for Tenant A & B
INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
SELECT t.id, m.k, true
FROM (VALUES (999201::bigint), (999202::bigint)) AS t(id)
CROSS JOIN (VALUES
  ('investor_profiles'),
  ('investor_capital_ledger'),
  ('investor_shipment_share'),
  ('investor_reports'),
  ('global_shipment'),
  ('reporting_treasury')
) AS m(k)
ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

INSERT INTO public.memberships (email, role, is_active, tenant_id)
VALUES
  ('owner-a@inv-test.local', 'owner', true, 999201),
  ('viewer-a@inv-test.local', 'viewer', true, 999201),
  ('owner-b@inv-test.local', 'owner', true, 999202);

-- Helper to switch caller context
CREATE OR REPLACE FUNCTION pg_temp.set_actor(p_sub text, p_email text, p_role text DEFAULT 'authenticated')
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_sub, 'email', p_email, 'role', p_role)::text,
    true
  );
  PERFORM set_config('request.jwt.claim.sub', p_sub, true);
  PERFORM set_config('request.jwt.claim.email', p_email, true);
  PERFORM set_config('request.jwt.claim.role', p_role, true);
END;
$$;

-- ============================================================================
-- 1. upsert_investor_profile: create, update, membership sync, isolation
-- ============================================================================
SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999201', 'owner-a@inv-test.local');

DO $$
DECLARE
  v_inv1 public.investors;
  v_inv2 public.investors;
BEGIN
  v_inv1 := public.upsert_investor_profile(
    NULL, 999201, 'Alice Investor', '+8801700000201', 'alice@inv-test.local',
    'Dhaka', true, 'BDT', 'Lead investor'
  );
  v_inv2 := public.upsert_investor_profile(
    NULL, 999201, 'Bob Investor', '+8801700000202', 'bob@inv-test.local',
    'Chattogram', true, 'BDT', 'Co-investor'
  );
  INSERT INTO _inv_ctx(k, v) VALUES ('inv1', v_inv1.id), ('inv2', v_inv2.id);
END;
$$;

SELECT ok(
  (SELECT v IS NOT NULL FROM _inv_ctx WHERE k = 'inv1'),
  'upsert_investor_profile creates investor A1'
);

SELECT is(
  (SELECT name FROM public.investors WHERE id = (SELECT v FROM _inv_ctx WHERE k = 'inv1')),
  'Alice Investor',
  'Created investor A1 has expected name'
);

-- Update investor A1
SELECT is(
  (public.upsert_investor_profile(
    (SELECT v FROM _inv_ctx WHERE k = 'inv1'),
    999201, 'Alice Updated', '+8801700000201', 'alice@inv-test.local',
    'Dhaka HQ', true, 'BDT', 'Updated note'
  )).name,
  'Alice Updated',
  'upsert_investor_profile updates existing investor profile'
);

-- Verify investor membership was synced for portal login
RESET ROLE;
SELECT ok(
  EXISTS (
    SELECT 1 FROM public.memberships m
    WHERE m.tenant_id = 999201
      AND lower(m.email) = 'alice@inv-test.local'
      AND m.investor_id = (SELECT v FROM _inv_ctx WHERE k = 'inv1')
      AND m.is_active = true
  ),
  'upsert_investor_profile syncs active investor membership for portal access'
);

-- Cross-tenant owner B cannot create or update investor in Tenant A
SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999202', 'owner-b@inv-test.local');

SELECT throws_ok(
  $$SELECT public.upsert_investor_profile(NULL, 999201, 'Evil', NULL, 'evil@inv-test.local', NULL, true, 'BDT', NULL)$$,
  'P0001',
  'not allowed',
  'Cross-tenant owner B cannot create investor in Tenant A'
);

-- Owner B passing Tenant B with Tenant A investor ID fails with investor not found
SELECT throws_ok(
  format(
    $$SELECT public.upsert_investor_profile(%s, 999202, 'Hijack', NULL, 'h@inv-test.local', NULL, true, 'BDT', NULL)$$,
    (SELECT v FROM _inv_ctx WHERE k = 'inv1')
  ),
  'P0001',
  'investor not found',
  'Cross-tenant update with foreign investor ID is rejected with investor not found'
);

-- ============================================================================
-- 2. list_investor_profiles: search, pagination, tenant isolation
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999201', 'owner-a@inv-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.list_investor_profiles(999201, 50, 0, NULL)),
  2,
  'list_investor_profiles returns both investors in Tenant A'
);

SELECT is(
  (SELECT count(*)::int FROM public.list_investor_profiles(999201, 50, 0, 'bob@inv-test')),
  1,
  'list_investor_profiles filters by search term'
);

SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999202', 'owner-b@inv-test.local');

SELECT throws_ok(
  $$SELECT * FROM public.list_investor_profiles(999201, 50, 0, NULL)$$,
  'P0001',
  'not allowed',
  'Cross-tenant owner B is rejected from list_investor_profiles for Tenant A'
);

-- ============================================================================
-- 3. record_investor_capital_adjustment: credit, debit, validation, isolation
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999201', 'owner-a@inv-test.local');

SELECT is(
  (public.record_investor_capital_adjustment(
    999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1'),
    50000.00, DATE '2026-12-01', 'bank'::public.investor_payment_method, 'Initial capital deposit'
  ) ->> 'ok')::boolean,
  true,
  'record_investor_capital_adjustment credits positive deposit'
);

SELECT is(
  (public.record_investor_capital_adjustment(
    999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1'),
    -5000.00, DATE '2026-12-05', 'cash'::public.investor_payment_method, 'Partial withdrawal'
  ) ->> 'ok')::boolean,
  true,
  'record_investor_capital_adjustment debits negative withdrawal'
);

SELECT throws_ok(
  format(
    $$SELECT public.record_investor_capital_adjustment(999201, %s, 0, DATE '2026-12-05', 'cash'::public.investor_payment_method, 'Zero')$$,
    (SELECT v FROM _inv_ctx WHERE k = 'inv1')
  ),
  'P0001',
  'amount must be non-zero',
  'record_investor_capital_adjustment rejects zero amount'
);

SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999202', 'owner-b@inv-test.local');

SELECT throws_ok(
  format(
    $$SELECT public.record_investor_capital_adjustment(999201, %s, 1000, DATE '2026-12-05', 'cash'::public.investor_payment_method, 'Cross tenant')$$,
    (SELECT v FROM _inv_ctx WHERE k = 'inv1')
  ),
  'P0001',
  'not allowed',
  'Cross-tenant owner B cannot record capital adjustment in Tenant A'
);

SELECT throws_ok(
  format(
    $$SELECT public.record_investor_capital_adjustment(999202, %s, 1000, DATE '2026-12-05', 'cash'::public.investor_payment_method, 'Foreign investor')$$,
    (SELECT v FROM _inv_ctx WHERE k = 'inv1')
  ),
  'P0001',
  'investor not found',
  'record_investor_capital_adjustment rejects investor belonging to another tenant'
);

-- ============================================================================
-- 4. Seed shipment + items for upsert_shipment_investment & profit invariants
-- ============================================================================
RESET ROLE;

DO $$
DECLARE
  v_ship_id bigint;
  v_ship_item_id bigint;
BEGIN
  INSERT INTO public.global_shipments (tenant_id, name, type, status)
  VALUES (999201, 'INV-SHIP-001', 'local', 'received')
  RETURNING id INTO v_ship_id;

  -- 10 units @ purchase_price = 1000.00 (local shipment => landed_unit_cost = 1000.00, total = 10,000.00)
  INSERT INTO public.global_shipment_items (
    shipment_id, name, ordered_quantity, add_method,
    purchase_price, product_weight, package_weight, sort_order
  ) VALUES (
    v_ship_id, 'Test Widget', 10, 'manual',
    1000.00, 0, 0, 1
  )
  RETURNING id INTO v_ship_item_id;

  INSERT INTO _inv_ctx(k, v) VALUES ('ship1', v_ship_id), ('ship_item1', v_ship_item_id);
END;
$$;

SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999201', 'owner-a@inv-test.local');

-- Allocate 60% to A1 and 40% to A2
DO $$
DECLARE
  v_si1 public.shipment_investments;
  v_si2 public.shipment_investments;
BEGIN
  v_si1 := public.upsert_shipment_investment(
    NULL, 999201,
    (SELECT v FROM _inv_ctx WHERE k = 'ship1'),
    (SELECT v FROM _inv_ctx WHERE k = 'inv1'),
    60.00
  );
  v_si2 := public.upsert_shipment_investment(
    NULL, 999201,
    (SELECT v FROM _inv_ctx WHERE k = 'ship1'),
    (SELECT v FROM _inv_ctx WHERE k = 'inv2'),
    40.00
  );
  INSERT INTO _inv_ctx(k, v) VALUES ('si1', v_si1.id), ('si2', v_si2.id);
END;
$$;

-- Check open state invariants: allocated_cost = 6000 / 4000, computed_profit = 0, profit_status = 'open'
SELECT is(
  (SELECT allocated_cost FROM public.shipment_investments WHERE id = (SELECT v FROM _inv_ctx WHERE k = 'si1')),
  6000.00::numeric,
  'upsert_shipment_investment computes 60% allocated_cost = 6000.00'
);

SELECT is(
  (SELECT profit_status FROM public.shipment_investments WHERE id = (SELECT v FROM _inv_ctx WHERE k = 'si1')),
  'open',
  'Unsold shipment has profit_status = open'
);

-- Reject out-of-range share percentage
SELECT throws_ok(
  format(
    $$SELECT public.upsert_shipment_investment(NULL, 999201, %s, %s, 105)$$,
    (SELECT v FROM _inv_ctx WHERE k = 'ship1'),
    (SELECT v FROM _inv_ctx WHERE k = 'inv1')
  ),
  'P0001',
  'cost share percentage must be between 0 and 100',
  'upsert_shipment_investment rejects cost_share_pct > 100'
);

-- Reject total active share exceeding 100%
SELECT throws_ok(
  format(
    $$SELECT public.upsert_shipment_investment(%s, 999201, %s, %s, 50)$$,
    (SELECT v FROM _inv_ctx WHERE k = 'si2'),
    (SELECT v FROM _inv_ctx WHERE k = 'ship1'),
    (SELECT v FROM _inv_ctx WHERE k = 'inv2')
  ),
  'P0001',
  'total cost share percentage cannot exceed 100%',
  'upsert_shipment_investment rejects total active cost share > 100%'
);

-- Update A1 down to 50% (leaving 50% + 40% = 90%)
SELECT is(
  (public.upsert_shipment_investment(
    (SELECT v FROM _inv_ctx WHERE k = 'si1'),
    999201,
    (SELECT v FROM _inv_ctx WHERE k = 'ship1'),
    (SELECT v FROM _inv_ctx WHERE k = 'inv1'),
    50.00
  )).allocated_cost,
  5000.00::numeric,
  'Updating A1 share to 50% recalculates allocated_cost to 5000.00'
);

-- ============================================================================
-- 5. refresh_shipment_investor_profits: partial -> realized & idempotency
-- ============================================================================
RESET ROLE;

-- Issue partial sale: 4 units @ 1500 BDT = 6000 revenue, 4000 sold cost => 2000 gross profit
DO $$
DECLARE
  v_bill_id bigint;
BEGIN
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, currency_code,
    total_amount, paid_amount, due_amount
  ) VALUES (
    999201, 'sales_invoice_wholesale', 'draft', 'INV-TEST-PARTIAL-1', 'BDT',
    6000.00, 0, 6000.00
  )
  RETURNING id INTO v_bill_id;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, shipment_item_id, item_kind, description,
    quantity, unit_price, line_total
  ) VALUES (
    999201, v_bill_id, 1, (SELECT v FROM _inv_ctx WHERE k = 'ship_item1'), 'stock', 'Test Widget',
    4, 1500.00, 6000.00
  );

  UPDATE money_kernel.bills SET status = 'issued' WHERE id = v_bill_id;

  INSERT INTO _inv_ctx(k, v) VALUES ('bill_partial', v_bill_id);
END;
$$;

SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999201', 'owner-a@inv-test.local');

SELECT is(
  (public.refresh_shipment_investor_profits((SELECT v FROM _inv_ctx WHERE k = 'ship1')) ->> 'profit_status'),
  'partial',
  'refresh_shipment_investor_profits marks partially sold shipment as partial'
);

SELECT is(
  (SELECT computed_profit FROM public.shipment_investments WHERE id = (SELECT v FROM _inv_ctx WHERE k = 'si1')),
  1000.00::numeric,
  'Partial profit invariant: 50% of 2000 gross profit = 1000.00'
);

SELECT is(
  (SELECT computed_profit FROM public.shipment_investments WHERE id = (SELECT v FROM _inv_ctx WHERE k = 'si2')),
  800.00::numeric,
  'Partial profit invariant: 40% of 2000 gross profit = 800.00'
);

-- Complete sale: remaining 6 units @ 1500 BDT = 9000 revenue => total gross profit = 5000.00
RESET ROLE;
DO $$
DECLARE
  v_bill_id bigint;
BEGIN
  INSERT INTO money_kernel.bills (
    tenant_id, kind, status, invoice_no, currency_code,
    total_amount, paid_amount, due_amount
  ) VALUES (
    999201, 'sales_invoice_wholesale', 'draft', 'INV-TEST-FINAL-2', 'BDT',
    9000.00, 0, 9000.00
  )
  RETURNING id INTO v_bill_id;

  INSERT INTO money_kernel.bill_lines (
    tenant_id, bill_id, line_no, shipment_item_id, item_kind, description,
    quantity, unit_price, line_total
  ) VALUES (
    999201, v_bill_id, 1, (SELECT v FROM _inv_ctx WHERE k = 'ship_item1'), 'stock', 'Test Widget',
    6, 1500.00, 9000.00
  );

  UPDATE money_kernel.bills SET status = 'issued' WHERE id = v_bill_id;
END;
$$;

SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999201', 'owner-a@inv-test.local');

SELECT is(
  (public.refresh_shipment_investor_profits((SELECT v FROM _inv_ctx WHERE k = 'ship1')) ->> 'profit_status'),
  'realized',
  'refresh_shipment_investor_profits marks fully sold shipment as realized'
);

SELECT is(
  (SELECT computed_profit FROM public.shipment_investments WHERE id = (SELECT v FROM _inv_ctx WHERE k = 'si1')),
  2500.00::numeric,
  'Realized profit invariant: 50% of 5000 gross profit = 2500.00'
);

-- Call refresh a second time to verify idempotency of profit ledger credit
SELECT is(
  (public.refresh_shipment_investor_profits((SELECT v FROM _inv_ctx WHERE k = 'ship1')) ->> 'updated_count')::int,
  2,
  'Second refresh_shipment_investor_profits call succeeds cleanly'
);

RESET ROLE;
SELECT is(
  (SELECT count(*)::int
   FROM public.cashbook_entries
   WHERE tenant_id = 999201
     AND entity_type = 'investor'
     AND entity_id = (SELECT v FROM _inv_ctx WHERE k = 'inv1')
     AND metadata->>'purpose' = 'shipment_investor_profit'
     AND source_id = (SELECT v::text FROM _inv_ctx WHERE k = 'ship1')),
  1,
  'Realized profit ledger credit is idempotent (exactly 1 cashbook entry per investor/shipment)'
);

-- Cross-tenant owner B cannot refresh Tenant A shipment profits
SET LOCAL ROLE authenticated;
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999202', 'owner-b@inv-test.local');

SELECT throws_ok(
  format($$SELECT public.refresh_shipment_investor_profits(%s)$$, (SELECT v FROM _inv_ctx WHERE k = 'ship1')),
  'P0001',
  'not allowed',
  'Cross-tenant owner B cannot call refresh_shipment_investor_profits on Tenant A shipment'
);

-- ============================================================================
-- 6. Admin reads: allocations, allocation detail, dashboard, portfolio, wallet
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999201', 'owner-a@inv-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.list_investor_allocations(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1'), 50, 0)),
  1,
  'Tenant owner can list investor A1 allocations'
);

SELECT is(
  (public.get_investor_allocation_detail(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1'), (SELECT v FROM _inv_ctx WHERE k = 'ship1')) ->> 'gross_profit')::numeric,
  5000.00::numeric,
  'Tenant owner get_investor_allocation_detail returns shipment gross_profit = 5000.00'
);

SELECT is(
  (public.get_investor_dashboard_summary(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1')) ->> 'deployed_capital')::numeric,
  5000.00::numeric,
  'get_investor_dashboard_summary returns deployed_capital = 5000.00'
);

SELECT is(
  (public.get_investor_dashboard_summary(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1')) ->> 'realized_profit')::numeric,
  2500.00::numeric,
  'get_investor_dashboard_summary returns realized_profit = 2500.00'
);

SELECT is(
  (public.get_investor_portfolio_summary((SELECT v FROM _inv_ctx WHERE k = 'inv1')) -> 'balances' ->> 'realized_profit')::numeric,
  2500.00::numeric,
  'get_investor_portfolio_summary returns realized_profit = 2500.00'
);

SELECT ok(
  (SELECT count(*)::int FROM public.list_investor_wallet_activity(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1'), 50, 0)) >= 2,
  'list_investor_wallet_activity returns capital adjustments for investor A1'
);

-- ============================================================================
-- 7. Investor Portal isolation: Investor A1 sees OWN data, denied A2's data
-- ============================================================================
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999211', 'alice@inv-test.local');

SELECT is(
  public.auth_investor_id(),
  (SELECT v FROM _inv_ctx WHERE k = 'inv1'),
  'auth_investor_id resolves Alice to investor A1'
);

-- Own reads succeed
SELECT is(
  (SELECT count(*)::int FROM public.list_investor_allocations(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1'), 50, 0)),
  1,
  'Investor A1 can list own allocations'
);

SELECT is(
  (public.get_investor_dashboard_summary(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1')) ->> 'deployed_capital')::numeric,
  5000.00::numeric,
  'Investor A1 can read own dashboard summary'
);

SELECT is(
  (public.get_investor_portfolio_summary((SELECT v FROM _inv_ctx WHERE k = 'inv1')) -> 'balances' ->> 'deployed')::numeric,
  5000.00::numeric,
  'Investor A1 can read own portfolio summary'
);

SELECT ok(
  (SELECT count(*)::int FROM public.list_investor_wallet_activity(999201, (SELECT v FROM _inv_ctx WHERE k = 'inv1'), 50, 0)) >= 2,
  'Investor A1 can list own wallet activity'
);

-- Other investor's reads MUST be rejected
SELECT throws_ok(
  format($$SELECT * FROM public.list_investor_allocations(999201, %s, 50, 0)$$, (SELECT v FROM _inv_ctx WHERE k = 'inv2')),
  'P0001',
  'not allowed',
  'Investor A1 cannot list Investor A2 allocations'
);

SELECT throws_ok(
  format($$SELECT public.get_investor_dashboard_summary(999201, %s)$$, (SELECT v FROM _inv_ctx WHERE k = 'inv2')),
  'P0001',
  'not allowed',
  'Investor A1 cannot read Investor A2 dashboard summary'
);

SELECT throws_ok(
  format($$SELECT public.get_investor_portfolio_summary(%s)$$, (SELECT v FROM _inv_ctx WHERE k = 'inv2')),
  'P0001',
  'not allowed',
  'Investor A1 cannot read Investor A2 portfolio summary'
);

SELECT throws_ok(
  $$SELECT * FROM public.list_investor_wallet_activity(999201, NULL, 50, 0)$$,
  'P0001',
  'not allowed',
  'Investor A1 cannot list tenant-wide wallet activity with NULL investor_id'
);

-- Direct RLS on shipment_investments: Investor A1 sees ONLY own row (1, not 2)
SELECT is(
  (SELECT count(*)::int FROM public.shipment_investments WHERE tenant_id = 999201),
  1,
  'RLS on shipment_investments limits Investor A1 to only their own row'
);

SELECT is(
  (SELECT investor_id FROM public.shipment_investments WHERE tenant_id = 999201 LIMIT 1),
  (SELECT v FROM _inv_ctx WHERE k = 'inv1'),
  'RLS on shipment_investments returns only Investor A1 row'
);

-- Cross-tenant owner B sees 0 rows in Tenant A investors & shipment_investments via RLS
SELECT pg_temp.set_actor('00000000-0000-0000-0000-000000999202', 'owner-b@inv-test.local');

SELECT is(
  (SELECT count(*)::int FROM public.investors WHERE tenant_id = 999201),
  0,
  'RLS on investors blocks cross-tenant Owner B from viewing Tenant A investors'
);

SELECT is(
  (SELECT count(*)::int FROM public.shipment_investments WHERE tenant_id = 999201),
  0,
  'RLS on shipment_investments blocks cross-tenant Owner B from viewing Tenant A allocations'
);

SELECT * FROM finish();
ROLLBACK;
