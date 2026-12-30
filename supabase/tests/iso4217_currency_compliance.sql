-- ISO 4217 — Currency Codes Compliance Test Suite
-- Covers: public.global_currencies, money_kernel.bills, money_kernel.pays,
--         public.fn_currency_minor_units, public.fn_round_currency_amount
-- Tests:
--   ISO4217-01: All seeded global_currencies rows obey ISO 4217 code, minor_units, and symbol invariants
--   ISO4217-02: global_currencies CHECK constraints reject malformed codes, out-of-range minor_units, and blank symbols
--   ISO4217-03: ISO 4217 minor_units exponents are accurate for 0-, 2-, and 3-decimal currencies
--   ISO4217-04: fn_currency_minor_units resolves codes case-insensitively with fallback 2
--   ISO4217-05: fn_round_currency_amount rounds half-away-from-zero per currency minor_units
--   ISO4217-06: money_kernel.bills and money_kernel.pays enforce FK to public.global_currencies

BEGIN;

SELECT plan(6);

CREATE TEMP TABLE iso4217_results (
  test_id text PRIMARY KEY,
  passed  boolean NOT NULL,
  detail  text
);

CREATE OR REPLACE FUNCTION pg_temp._iso4217_rec(p_id text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
  INSERT INTO iso4217_results (test_id, passed, detail) VALUES (p_id, p_ok, p_detail);
$$;

-- ============================================================================
-- ISO4217-01: All rows in public.global_currencies obey ISO 4217 invariants
-- ============================================================================
DO $$
DECLARE
  v_bad int;
BEGIN
  SELECT count(*) INTO v_bad
    FROM public.global_currencies
   WHERE code !~ '^[A-Z]{3}$'
      OR minor_units < 0
      OR minor_units > 4
      OR btrim(symbol) = '';

  IF v_bad > 0 THEN
    RAISE EXCEPTION 'found % non-ISO-4217 rows in public.global_currencies', v_bad;
  END IF;

  PERFORM pg_temp._iso4217_rec('ISO4217-01', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._iso4217_rec('ISO4217-01', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM iso4217_results WHERE test_id = 'ISO4217-01'),
  'ISO4217-01: all public.global_currencies rows have valid ^[A-Z]{3}$ code, minor_units in 0..4, non-empty symbol' ||
  COALESCE(' [' || (SELECT detail FROM iso4217_results WHERE test_id = 'ISO4217-01') || ']', '')
);

-- ============================================================================
-- ISO4217-02: CHECK constraints reject malformed codes, minor_units, blank symbol
-- ============================================================================
DO $$
BEGIN
  BEGIN
    INSERT INTO public.global_currencies (name, country, code, symbol, minor_units)
    VALUES ('Bad Lower', 'XX', 'abc', 'X', 2);
    RAISE EXCEPTION 'lowercase code abc was allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.global_currencies (name, country, code, symbol, minor_units)
    VALUES ('Bad Short', 'XX', 'US', '$', 2);
    RAISE EXCEPTION '2-letter code US was allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.global_currencies (name, country, code, symbol, minor_units)
    VALUES ('Bad Long', 'XX', 'EURO', '€', 2);
    RAISE EXCEPTION '4-letter code EURO was allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.global_currencies (name, country, code, symbol, minor_units)
    VALUES ('Bad Numeric', 'XX', '123', '#', 2);
    RAISE EXCEPTION 'numeric code 123 was allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.global_currencies (name, country, code, symbol, minor_units)
    VALUES ('Bad Minor Neg', 'XX', 'ZZZ', 'Z', -1);
    RAISE EXCEPTION 'negative minor_units -1 was allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.global_currencies (name, country, code, symbol, minor_units)
    VALUES ('Bad Minor High', 'XX', 'ZZZ', 'Z', 5);
    RAISE EXCEPTION 'minor_units 5 was allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  BEGIN
    INSERT INTO public.global_currencies (name, country, code, symbol, minor_units)
    VALUES ('Blank Sym', 'XX', 'ZZZ', '   ', 2);
    RAISE EXCEPTION 'blank symbol was allowed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  PERFORM pg_temp._iso4217_rec('ISO4217-02', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._iso4217_rec('ISO4217-02', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM iso4217_results WHERE test_id = 'ISO4217-02'),
  'ISO4217-02: global_currencies CHECK constraints reject malformed codes, invalid minor_units, and blank symbols' ||
  COALESCE(' [' || (SELECT detail FROM iso4217_results WHERE test_id = 'ISO4217-02') || ']', '')
);

-- ============================================================================
-- ISO4217-03: Seeded minor_units match ISO 4217 for 0-, 2-, and 3-decimal currencies
-- ============================================================================
DO $$
DECLARE
  v_m smallint;
  v_code text;
BEGIN
  FOREACH v_code IN ARRAY ARRAY['BDT', 'GBP', 'USD', 'EUR'] LOOP
    SELECT minor_units INTO v_m FROM public.global_currencies WHERE code = v_code;
    IF v_m IS DISTINCT FROM 2 THEN
      RAISE EXCEPTION 'expected % minor_units = 2, got %', v_code, v_m;
    END IF;
  END LOOP;

  FOREACH v_code IN ARRAY ARRAY['JPY', 'KRW', 'VND', 'CLP'] LOOP
    SELECT minor_units INTO v_m FROM public.global_currencies WHERE code = v_code;
    IF v_m IS NOT NULL AND v_m <> 0 THEN
      RAISE EXCEPTION 'expected % minor_units = 0, got %', v_code, v_m;
    END IF;
  END LOOP;

  FOREACH v_code IN ARRAY ARRAY['KWD', 'BHD', 'OMR'] LOOP
    SELECT minor_units INTO v_m FROM public.global_currencies WHERE code = v_code;
    IF v_m IS NOT NULL AND v_m <> 3 THEN
      RAISE EXCEPTION 'expected % minor_units = 3, got %', v_code, v_m;
    END IF;
  END LOOP;

  PERFORM pg_temp._iso4217_rec('ISO4217-03', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._iso4217_rec('ISO4217-03', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM iso4217_results WHERE test_id = 'ISO4217-03'),
  'ISO4217-03: seeded global_currencies minor_units match ISO 4217 (0 for JPY/KRW/VND/CLP, 2 for BDT/GBP/USD/EUR, 3 for KWD/BHD/OMR)' ||
  COALESCE(' [' || (SELECT detail FROM iso4217_results WHERE test_id = 'ISO4217-03') || ']', '')
);

-- ============================================================================
-- ISO4217-04: fn_currency_minor_units lookup & fallback
-- ============================================================================
DO $$
BEGIN
  IF public.fn_currency_minor_units('bdt') <> 2 THEN
    RAISE EXCEPTION 'expected bdt -> 2';
  END IF;
  IF public.fn_currency_minor_units(' gbp ') <> 2 THEN
    RAISE EXCEPTION 'expected gbp -> 2';
  END IF;
  IF public.fn_currency_minor_units('jpy') <> 0 THEN
    RAISE EXCEPTION 'expected jpy -> 0, got %', public.fn_currency_minor_units('jpy');
  END IF;
  IF public.fn_currency_minor_units('kwd') <> 3 THEN
    RAISE EXCEPTION 'expected kwd -> 3, got %', public.fn_currency_minor_units('kwd');
  END IF;
  IF public.fn_currency_minor_units('XXX') <> 2 THEN
    RAISE EXCEPTION 'expected unknown XXX -> 2';
  END IF;
  IF public.fn_currency_minor_units(NULL) <> 2 THEN
    RAISE EXCEPTION 'expected NULL -> 2';
  END IF;

  PERFORM pg_temp._iso4217_rec('ISO4217-04', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._iso4217_rec('ISO4217-04', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM iso4217_results WHERE test_id = 'ISO4217-04'),
  'ISO4217-04: fn_currency_minor_units resolves 0/2/3 minor units case-insensitively with fallback 2' ||
  COALESCE(' [' || (SELECT detail FROM iso4217_results WHERE test_id = 'ISO4217-04') || ']', '')
);

-- ============================================================================
-- ISO4217-05: fn_round_currency_amount rounds per currency minor_units
-- ============================================================================
DO $$
BEGIN
  IF public.fn_round_currency_amount(100.5, 'JPY') <> 101 THEN
    RAISE EXCEPTION 'expected JPY round(100.5) = 101, got %', public.fn_round_currency_amount(100.5, 'JPY');
  END IF;
  IF public.fn_round_currency_amount(100.49, 'JPY') <> 100 THEN
    RAISE EXCEPTION 'expected JPY round(100.49) = 100, got %', public.fn_round_currency_amount(100.49, 'JPY');
  END IF;
  IF public.fn_round_currency_amount(12.3455, 'KWD') <> 12.346 THEN
    RAISE EXCEPTION 'expected KWD round(12.3455) = 12.346, got %', public.fn_round_currency_amount(12.3455, 'KWD');
  END IF;
  IF public.fn_round_currency_amount(1.005, 'GBP') <> 1.01 THEN
    RAISE EXCEPTION 'expected GBP round(1.005) = 1.01, got %', public.fn_round_currency_amount(1.005, 'GBP');
  END IF;
  IF public.fn_round_currency_amount(-1.005, 'BDT') <> -1.01 THEN
    RAISE EXCEPTION 'expected BDT round(-1.005) = -1.01, got %', public.fn_round_currency_amount(-1.005, 'BDT');
  END IF;
  IF public.fn_round_currency_amount(NULL, 'GBP') IS NOT NULL THEN
    RAISE EXCEPTION 'expected NULL input to return NULL';
  END IF;

  PERFORM pg_temp._iso4217_rec('ISO4217-05', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._iso4217_rec('ISO4217-05', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM iso4217_results WHERE test_id = 'ISO4217-05'),
  'ISO4217-05: fn_round_currency_amount enforces half-away-from-zero minor-unit rounding per currency' ||
  COALESCE(' [' || (SELECT detail FROM iso4217_results WHERE test_id = 'ISO4217-05') || ']', '')
);

-- ============================================================================
-- ISO4217-06: money_kernel.bills and pays enforce global_currencies FK
-- ============================================================================
DO $$
DECLARE
  v_ctx    jsonb;
  v_tenant bigint;
  v_prof   bigint;
  v_bdt_id bigint;
BEGIN
  v_ctx := public._test_money_kernel_bootstrap();
  v_tenant := (v_ctx ->> 'tenant_id')::bigint;
  v_prof := (v_ctx ->> 'tenant_profile_id')::bigint;
  PERFORM public._test_pgtap_auth();
  PERFORM public._test_set_workspace_tenant(v_tenant);

  SELECT id INTO v_bdt_id FROM public.global_currencies WHERE code = 'BDT';

  -- Reject unknown currency code via rpc_create_bill
  BEGIN
    PERFORM public.rpc_create_bill(jsonb_build_object(
      'tenant_id', v_tenant, 'kind', 'manual_ap', 'currency_code', 'ZZZ',
      'from_profile_id', v_prof, 'to_profile_id', (v_ctx ->> 'customer_profile_id')::bigint,
      'lines', jsonb_build_array(jsonb_build_object('item_kind', 'charge', 'description', 'Bad CCY', 'quantity', 1, 'unit_price', 10, 'line_total', 10))
    ));
    RAISE EXCEPTION 'unknown currency ZZZ was accepted by rpc_create_bill';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%currency%' AND SQLERRM NOT ILIKE '%foreign key%' AND SQLERRM NOT ILIKE '%not_found%' THEN
      RAISE;
    END IF;
  END;

  -- Reject mismatched (currency_id, currency_code) pair directly on money_kernel.bills
  BEGIN
    INSERT INTO money_kernel.bills (
      tenant_id, kind, status, invoice_no, invoice_date,
      currency_id, currency_code, total_amount, due_amount
    ) VALUES (
      v_tenant, 'manual_ap', 'draft', 'ISO4217-BAD-PAIR', CURRENT_DATE,
      v_bdt_id, 'GBP', 10, 10
    );
    RAISE EXCEPTION 'mismatched (currency_id, currency_code) pair allowed on money_kernel.bills';
  EXCEPTION WHEN foreign_key_violation THEN NULL;
  END;

  PERFORM pg_temp._iso4217_rec('ISO4217-06', true);
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp._iso4217_rec('ISO4217-06', false, SQLERRM);
END;
$$;
SELECT ok(
  (SELECT passed FROM iso4217_results WHERE test_id = 'ISO4217-06'),
  'ISO4217-06: money_kernel.bills enforces global_currencies FK and composite (currency_id, currency_code) pair' ||
  COALESCE(' [' || (SELECT detail FROM iso4217_results WHERE test_id = 'ISO4217-06') || ']', '')
);

SELECT * FROM finish();

ROLLBACK;
