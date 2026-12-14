-- Recalculate must not invent FX 140 or profit 25 when the file rates are empty.

BEGIN;

SELECT plan(3);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('PBC Rate Co', 'pbc-rate-' || substr(md5(random()::text), 1, 6), true);

INSERT INTO public.memberships (tenant_id, email, role, is_active)
SELECT id, 'pbc-rate@kernel.test', 'staff', true
FROM public.tenants
WHERE name = 'PBC Rate Co'
ORDER BY id DESC
LIMIT 1;

INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
SELECT id, 'shop_order_mgmt', true
FROM public.tenants
WHERE name = 'PBC Rate Co'
ORDER BY id DESC
LIMIT 1
ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
SELECT m.id, 'shop_order_mgmt', 'view', 'allow'
FROM public.memberships m
JOIN public.tenants t ON t.id = m.tenant_id
WHERE t.name = 'PBC Rate Co' AND m.email = 'pbc-rate@kernel.test';

INSERT INTO public.product_based_costing_files (
  tenant_id, name, cargo_rate_kg_gbp, profit_rate, conversion_rate, vat_rate,
  offer_pricing_mode, status
)
SELECT id, 'Rates file', 10, NULL, NULL, 0, 'landed_cost_plus', 'pending'
FROM public.tenants
WHERE name = 'PBC Rate Co'
ORDER BY id DESC
LIMIT 1;

SELECT set_config(
  'request.jwt.claims',
  json_build_object('email', 'pbc-rate@kernel.test', 'role', 'authenticated')::text,
  true
);

INSERT INTO public.product_based_costing_items (
  product_based_costing_file_id, name, quantity, price_gbp, product_weight, package_weight, offer_price
)
SELECT f.id, 'Line', 1, 10, 100, 0, 1
FROM public.product_based_costing_files f
WHERE f.name = 'Rates file'
ORDER BY f.id DESC
LIMIT 1;

SELECT throws_ok(
  format(
    'SELECT public.recalculate_product_based_costing_file_offer_prices(%s)',
    (SELECT id FROM public.product_based_costing_files WHERE name = 'Rates file' ORDER BY id DESC LIMIT 1)
  ),
  'P0001',
  'conversion rate is required before recalculating offers',
  'missing FX does not write offers'
);

SELECT is(
  (SELECT offer_price FROM public.product_based_costing_items i
    JOIN public.product_based_costing_files f ON f.id = i.product_based_costing_file_id
    WHERE f.name = 'Rates file' ORDER BY i.id DESC LIMIT 1),
  1::numeric,
  'offer stays unchanged when FX is missing'
);

UPDATE public.product_based_costing_files
SET conversion_rate = 150, profit_rate = 10, cargo_rate_kg_gbp = 0
WHERE name = 'Rates file';

SELECT lives_ok(
  format(
    'SELECT public.recalculate_product_based_costing_file_offer_prices(%s)',
    (SELECT id FROM public.product_based_costing_files WHERE name = 'Rates file' ORDER BY id DESC LIMIT 1)
  ),
  'complete rates still recalculate unlocked lines'
);

SELECT * FROM finish();
ROLLBACK;
