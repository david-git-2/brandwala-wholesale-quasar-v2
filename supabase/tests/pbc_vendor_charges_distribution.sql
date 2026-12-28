-- Vendor shipping, tax, other charges distribution into net_price_gbp (landed_cost_plus mode only).

BEGIN;

SELECT plan(9);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('PBC Charges Co', 'pbc-charges-' || substr(md5(random()::text), 1, 6), true);

INSERT INTO public.memberships (tenant_id, email, role, is_active)
SELECT id, 'pbc-charges@kernel.test', 'staff', true
FROM public.tenants
WHERE name = 'PBC Charges Co'
ORDER BY id DESC
LIMIT 1;

INSERT INTO public.tenant_modules (tenant_id, module_key, is_active)
SELECT id, 'shop_order_mgmt', true
FROM public.tenants
WHERE name = 'PBC Charges Co'
ORDER BY id DESC
LIMIT 1
ON CONFLICT (tenant_id, module_key) DO UPDATE SET is_active = true;

INSERT INTO public.membership_grants (membership_id, module_key, action, effect)
SELECT m.id, 'shop_order_mgmt', 'view', 'allow'
FROM public.memberships m
JOIN public.tenants t ON t.id = m.tenant_id
WHERE t.name = 'PBC Charges Co' AND m.email = 'pbc-charges@kernel.test';

INSERT INTO public.product_based_costing_files (
  tenant_id, name, cargo_rate_kg_gbp, profit_rate, conversion_rate, vat_rate,
  offer_pricing_mode, status,
  vendor_shipping_charge, vendor_tax_charge, vendor_other_charge
)
SELECT id, 'Charges file', 10, 20, 150, 0, 'landed_cost_plus', 'pending', 15, 10, 5
FROM public.tenants
WHERE name = 'PBC Charges Co'
ORDER BY id DESC
LIMIT 1;

SELECT set_config(
  'request.jwt.claims',
  json_build_object('email', 'pbc-charges@kernel.test', 'role', 'authenticated')::text,
  true
);

-- Item 1: qty 4, price 10, weight 0 -> with +3/unit => net_price_gbp = 13 -> 13 * 150 = 1950 -> +20% = 2340
INSERT INTO public.product_based_costing_items (
  product_based_costing_file_id, name, quantity, price_gbp, product_weight, package_weight
)
SELECT f.id, 'Item A', 4, 10, 0, 0
FROM public.product_based_costing_files f
WHERE f.name = 'Charges file'
ORDER BY f.id DESC
LIMIT 1;

-- Item 2 (manual locked): qty 6, price 20, weight 0 -> net_price_gbp = 23, offer_price stays 5000
INSERT INTO public.product_based_costing_items (
  product_based_costing_file_id, name, quantity, price_gbp, product_weight, package_weight,
  offer_price, is_offer_price_manual
)
SELECT f.id, 'Item B', 6, 20, 0, 0, 5000, true
FROM public.product_based_costing_files f
WHERE f.name = 'Charges file'
ORDER BY f.id DESC
LIMIT 1;

SELECT lives_ok(
  format(
    'SELECT public.distribute_pbc_vendor_charges(%s)',
    (SELECT id FROM public.product_based_costing_files WHERE name = 'Charges file' ORDER BY id DESC LIMIT 1)
  ),
  'distribute_pbc_vendor_charges succeeds in landed_cost_plus mode'
);

SELECT is(
  (SELECT net_price_gbp FROM public.product_based_costing_items i
    JOIN public.product_based_costing_files f ON f.id = i.product_based_costing_file_id
    WHERE f.name = 'Charges file' AND i.name = 'Item A' LIMIT 1),
  13.0000::numeric,
  'Item A net_price_gbp equals 10 + 30/10 = 13'
);

SELECT is(
  (SELECT offer_price FROM public.product_based_costing_items i
    JOIN public.product_based_costing_files f ON f.id = i.product_based_costing_file_id
    WHERE f.name = 'Charges file' AND i.name = 'Item A' LIMIT 1),
  2340.00::numeric,
  'Item A offer_price uses net_price_gbp (13 * 150 * 1.2 = 2340)'
);

SELECT is(
  (SELECT offer_price FROM public.product_based_costing_items i
    JOIN public.product_based_costing_files f ON f.id = i.product_based_costing_file_id
    WHERE f.name = 'Charges file' AND i.name = 'Item B' LIMIT 1),
  5000.00::numeric,
  'Locked manual line keeps offer_price 5000'
);

SELECT is(
  (SELECT vendor_charges_distributed_qty FROM public.product_based_costing_files WHERE name = 'Charges file' ORDER BY id DESC LIMIT 1),
  10.000::numeric,
  'Snapshot records distributed quantity = 10'
);

SELECT is(
  (SELECT vendor_charges_distributed_total FROM public.product_based_costing_files WHERE name = 'Charges file' ORDER BY id DESC LIMIT 1),
  30.00::numeric,
  'Snapshot records distributed total = 30'
);

-- Resetting charges to 0 and distributing clears snapshot and resets net_price_gbp = price_gbp
UPDATE public.product_based_costing_files
SET vendor_shipping_charge = 0, vendor_tax_charge = 0, vendor_other_charge = 0
WHERE name = 'Charges file';

SELECT lives_ok(
  format(
    'SELECT public.distribute_pbc_vendor_charges(%s)',
    (SELECT id FROM public.product_based_costing_files WHERE name = 'Charges file' ORDER BY id DESC LIMIT 1)
  ),
  'distributing zero charges succeeds'
);

SELECT is(
  (SELECT net_price_gbp FROM public.product_based_costing_items i
    JOIN public.product_based_costing_files f ON f.id = i.product_based_costing_file_id
    WHERE f.name = 'Charges file' AND i.name = 'Item A' LIMIT 1),
  10.0000::numeric,
  'Zero charges resets net_price_gbp back to price_gbp'
);

-- VAT-then-profit mode must reject distribute_pbc_vendor_charges
UPDATE public.product_based_costing_files
SET offer_pricing_mode = 'gbp_vat_then_profit'
WHERE name = 'Charges file';

SELECT throws_ok(
  format(
    'SELECT public.distribute_pbc_vendor_charges(%s)',
    (SELECT id FROM public.product_based_costing_files WHERE name = 'Charges file' ORDER BY id DESC LIMIT 1)
  ),
  'P0001',
  'vendor charges distribution is only available in Cost + Profit mode',
  'VAT mode rejects distribute_pbc_vendor_charges'
);

SELECT * FROM finish();
ROLLBACK;
