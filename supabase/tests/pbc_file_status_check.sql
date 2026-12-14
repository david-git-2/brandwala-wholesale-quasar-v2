-- Product costing file status must be a known workflow name.
-- A known skip (pending -> closed) stays allowed for the override path.

BEGIN;

SELECT plan(2);

INSERT INTO public.tenants (name, slug, is_active)
VALUES ('PBC Status Co', 'pbc-status-' || substr(md5(random()::text), 1, 6), true);

INSERT INTO public.global_currencies (code, name, symbol)
SELECT 'GBP', 'British Pound', '£'
WHERE NOT EXISTS (SELECT 1 FROM public.global_currencies WHERE code = 'GBP');

INSERT INTO public.global_currencies (code, name, symbol)
SELECT 'BDT', 'Bangladeshi Taka', '৳'
WHERE NOT EXISTS (SELECT 1 FROM public.global_currencies WHERE code = 'BDT');

INSERT INTO public.product_based_costing_files (
  tenant_id, name, status,
  buy_currency_id, buy_currency_code, sell_currency_id, sell_currency_code
)
SELECT t.id, 'Status file', 'pending', gbp.id, 'GBP', bdt.id, 'BDT'
FROM public.tenants t
CROSS JOIN public.global_currencies gbp
CROSS JOIN public.global_currencies bdt
WHERE t.name = 'PBC Status Co'
  AND gbp.code = 'GBP'
  AND bdt.code = 'BDT'
ORDER BY t.id DESC
LIMIT 1;

SELECT throws_ok(
  $$
    UPDATE public.product_based_costing_files
    SET status = 'typo'
    WHERE name = 'Status file'
  $$,
  '23514',
  'new row for relation "product_based_costing_files" violates check constraint "product_based_costing_files_status_check"',
  'unknown status is rejected'
);

SELECT lives_ok(
  $$
    UPDATE public.product_based_costing_files
    SET status = 'closed'
    WHERE name = 'Status file' AND status = 'pending'
  $$,
  'known skip from pending to closed is allowed'
);

SELECT * FROM finish();

ROLLBACK;
