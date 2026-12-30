-- ISO 4217 — Currency Codes Compliance
-- 1. Correct ISO 4217 minor_units for 0-decimal (JPY, KRW, VND, CLP) and 3-decimal (KWD, BHD, OMR) currencies.
-- 2. Enforce ISO 4217 code format (^[A-Z]{3}$), minor_units range (0..4), and non-empty symbol on public.global_currencies.
-- 3. Provide canonical minor-unit lookup and rounding helpers driven by public.global_currencies.

-- Fix ISO 4217 minor_units exponents on existing seeded rows
UPDATE public.global_currencies
   SET minor_units = 0
 WHERE code IN ('JPY', 'KRW', 'VND', 'CLP', 'ISK', 'UGX', 'RWF', 'PYG', 'GNF', 'BIF', 'DJF', 'KMF', 'MGA', 'XAF', 'XOF', 'XPF')
   AND minor_units <> 0;

UPDATE public.global_currencies
   SET minor_units = 3
 WHERE code IN ('KWD', 'BHD', 'OMR', 'JOD', 'IQD', 'LYD', 'TND')
   AND minor_units <> 3;

-- Enforce ISO 4217 structural CHECK constraints on public.global_currencies
ALTER TABLE public.global_currencies
  DROP CONSTRAINT IF EXISTS chk_global_currencies_iso4217_code,
  DROP CONSTRAINT IF EXISTS chk_global_currencies_minor_units,
  DROP CONSTRAINT IF EXISTS chk_global_currencies_symbol_nonempty;

ALTER TABLE public.global_currencies
  ADD CONSTRAINT chk_global_currencies_iso4217_code CHECK (code ~ '^[A-Z]{3}$'),
  ADD CONSTRAINT chk_global_currencies_minor_units CHECK (minor_units BETWEEN 0 AND 4),
  ADD CONSTRAINT chk_global_currencies_symbol_nonempty CHECK (btrim(symbol) <> '');

-- Canonical ISO 4217 minor-unit lookup driven by public.global_currencies
CREATE OR REPLACE FUNCTION public.fn_currency_minor_units(p_currency_code text)
RETURNS smallint
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT COALESCE(
    (
      SELECT gc.minor_units
        FROM public.global_currencies gc
       WHERE gc.code = upper(btrim(COALESCE(p_currency_code, 'BDT')))
       LIMIT 1
    ),
    2::smallint
  );
$$;

-- Canonical ISO 4217 currency amount rounding (half-away-from-zero via Postgres round(numeric, int))
CREATE OR REPLACE FUNCTION public.fn_round_currency_amount(
  p_amount        numeric,
  p_currency_code text
) RETURNS numeric
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT CASE
    WHEN p_amount IS NULL THEN NULL
    ELSE round(p_amount, public.fn_currency_minor_units(p_currency_code)::int)
  END;
$$;

REVOKE ALL ON FUNCTION public.fn_currency_minor_units(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_round_currency_amount(numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_currency_minor_units(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.fn_round_currency_amount(numeric, text) TO authenticated, service_role;
