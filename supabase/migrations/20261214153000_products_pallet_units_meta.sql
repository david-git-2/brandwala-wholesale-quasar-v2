-- Add pallet_qty, units_per_case, and meta jsonb to public.products
-- Supports Brand Factory (and other UK wholesale feeds) while keeping
-- list_price_amount as the single-unit price.

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS pallet_qty integer,
  ADD COLUMN IF NOT EXISTS units_per_case integer,
  ADD COLUMN IF NOT EXISTS meta jsonb NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.products
  DROP CONSTRAINT IF EXISTS products_pallet_qty_non_negative,
  ADD CONSTRAINT products_pallet_qty_non_negative
    CHECK (pallet_qty IS NULL OR pallet_qty >= 0);

ALTER TABLE public.products
  DROP CONSTRAINT IF EXISTS products_units_per_case_positive,
  ADD CONSTRAINT products_units_per_case_positive
    CHECK (units_per_case IS NULL OR units_per_case > 0);
