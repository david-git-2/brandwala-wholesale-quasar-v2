-- Rates stay editable while pending, and lock after the offer is sent.

BEGIN;

SELECT plan(2);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('PBC Lock Co', 'pbc-lock-' || substr(md5(random()::text), 1, 6), true);

INSERT INTO public.global_currencies (code, name, symbol)
SELECT 'GBP', 'British Pound', '£'
WHERE NOT EXISTS (SELECT 1 FROM public.global_currencies WHERE code = 'GBP');

INSERT INTO public.global_currencies (code, name, symbol)
SELECT 'BDT', 'Bangladeshi Taka', '৳'
WHERE NOT EXISTS (SELECT 1 FROM public.global_currencies WHERE code = 'BDT');

INSERT INTO public.product_based_costing_files (
  tenant_id, name, status, cargo_rate_kg_gbp, conversion_rate, profit_rate, vat_rate,
  buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
)
SELECT t.id, 'Lock file', 'pending', 8, 150, 10, 0, gbp.id, 'GBP', bdt.id, 'BDT'
FROM public.tenants t
CROSS JOIN public.global_currencies gbp
CROSS JOIN public.global_currencies bdt
WHERE t.name = 'PBC Lock Co'
  AND gbp.code = 'GBP'
  AND bdt.code = 'BDT'
ORDER BY t.id DESC
LIMIT 1;

UPDATE public.product_based_costing_files
SET cargo_rate_kg_gbp = 9
WHERE name = 'Lock file';

UPDATE public.product_based_costing_files
SET status = 'offered'
WHERE name = 'Lock file';

SELECT lives_ok(
  $$
    UPDATE public.product_based_costing_files
    SET name = 'Lock file renamed'
    WHERE name = 'Lock file'
  $$,
  'non-rate fields can still change after the offer'
);

SELECT throws_ok(
  $$
    UPDATE public.product_based_costing_files
    SET conversion_rate = 160
    WHERE name = 'Lock file renamed'
  $$,
  'P0001',
  'rates are locked after the offer is sent',
  'FX change after offered is rejected'
);

SELECT * FROM finish();

ROLLBACK;
