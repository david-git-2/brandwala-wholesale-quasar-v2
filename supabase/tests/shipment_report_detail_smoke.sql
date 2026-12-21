-- Shipment Report Detail invariants & security smoke tests (read-only against local DB)
BEGIN;
SELECT plan(8);

-- 1. Function execute grant for authenticated role
SELECT ok(
  pg_catalog.has_function_privilege(
    'authenticated',
    'public.get_tenant_shipment_report_detail(bigint, bigint)',
    'EXECUTE'
  ),
  'authenticated can execute get_tenant_shipment_report_detail'
);

-- 2. Null guard
SELECT throws_ok(
  $$SELECT public.get_tenant_shipment_report_detail(NULL, 46)$$,
  'tenant_id and shipment_id are required',
  'null tenant_id raises required error'
);

-- 3. Unauthorized caller guard (no JWT claims)
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims = '{}';
SELECT throws_ok(
  $$SELECT public.get_tenant_shipment_report_detail(15, 46)$$,
  'Not authorized',
  'unauthenticated/non-member caller is rejected'
);

-- 4. Authorized tenant 15 owner: non-existent shipment guard
SET LOCAL request.jwt.claims = '{"email": "davidubl007@gmail.com", "role": "authenticated"}';
SELECT throws_ok(
  $$SELECT public.get_tenant_shipment_report_detail(15, 999999)$$,
  'shipment not found',
  'non-existent shipment_id raises shipment not found'
);

-- 5-8. Shipment 46 (SHP-0046) accounting & quantity invariants
WITH p AS (
  SELECT public.get_tenant_shipment_report_detail(15, 46)::jsonb AS j
),
pm AS (
  SELECT j->'profit_matrix' AS m, j->'qty_summary' AS q, j->'cost_buckets' AS cb FROM p
)
SELECT ok(
  (q->>'arrived')::int = (q->>'sold')::int + (q->>'warehouse_remaining')::int + COALESCE((q->>'warehouse_stalled')::int, 0),
  'TC-SR-01: arrived qty equals sold + warehouse_remaining + warehouse_stalled'
) FROM pm;

WITH p AS (
  SELECT public.get_tenant_shipment_report_detail(15, 46)::jsonb AS j
),
pm AS (
  SELECT j->'profit_matrix' AS m FROM p
)
SELECT ok(
  abs(((m->>'total_cost_bdt')::numeric - (m->>'vendor_credit_bdt')::numeric) - (m->>'net_cost_bdt')::numeric) < 0.01,
  'TC-SR-01: net_cost_bdt equals total_cost_bdt - vendor_credit_bdt'
) FROM pm;

WITH p AS (
  SELECT public.get_tenant_shipment_report_detail(15, 46)::jsonb AS j
),
pm AS (
  SELECT j->'profit_matrix' AS m FROM p
)
SELECT ok(
  abs(((m->>'total_sell_bdt')::numeric - (m->>'net_cost_bdt')::numeric) - (m->>'net_profit_loss_bdt')::numeric) < 0.01,
  'TC-SR-01: net_profit_loss_bdt equals total_sell_bdt - net_cost_bdt'
) FROM pm;

WITH p AS (
  SELECT public.get_tenant_shipment_report_detail(15, 46)::jsonb AS j
)
SELECT ok(
  abs(
    (SELECT coalesce(sum((b->>'bdt_amount')::numeric), 0) FROM jsonb_array_elements(j->'cost_buckets') AS b)
    - (j->'profit_matrix'->>'total_cost_bdt')::numeric
  ) < 0.01,
  'TC-SR-01: cost_buckets sum equals total_cost_bdt'
) FROM p;

SELECT * FROM finish();
ROLLBACK;
