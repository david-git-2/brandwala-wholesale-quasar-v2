-- Helpers attached after 27 tables (included from 27 via comment reference; merged in 27 tail).

CREATE OR REPLACE FUNCTION money_kernel.fn_ensure_header_pay_bundle_lines(
  p_tenant_id bigint,
  p_pay_id    bigint
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  v_pay money_kernel.pays;
  v_credit_amt numeric(18, 4);
  v_credit_books numeric(18, 4);
  v_to_books_rate numeric(15, 6);
BEGIN
  SELECT * INTO v_pay
    FROM money_kernel.pays
   WHERE tenant_id = p_tenant_id AND id = p_pay_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: pays %', p_pay_id;
  END IF;

  IF v_pay.from_cash_bundle_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM money_kernel.pay_bundle_lines pll
        WHERE pll.tenant_id = p_tenant_id AND pll.pay_id = p_pay_id AND pll.direction = 'debit'
     ) THEN
    PERFORM money_kernel.fn_insert_pay_bundle_line(
      p_tenant_id, p_pay_id, 'debit', v_pay.from_cash_bundle_id,
      v_pay.amount, v_pay.books_rate, v_pay.books_amount
    );
  END IF;

  IF v_pay.to_cash_bundle_id IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM money_kernel.pay_bundle_lines pll
        WHERE pll.tenant_id = p_tenant_id AND pll.pay_id = p_pay_id AND pll.direction = 'credit'
     ) THEN
    SELECT COALESCE(NULLIF(cb.books_rate, 0), 1::numeric(15, 6))
      INTO v_to_books_rate
      FROM money_kernel.cash_bundles cb
     WHERE cb.id = v_pay.to_cash_bundle_id;
    v_to_books_rate := COALESCE(v_to_books_rate, v_pay.books_rate, 1);

    v_credit_amt := CASE
      WHEN v_pay.kind = 'transfer' THEN round(v_pay.amount * v_pay.exchange_rate, 4)
      ELSE v_pay.amount
    END;
    v_credit_books := CASE
      WHEN v_pay.kind = 'transfer' THEN round(v_credit_amt * v_to_books_rate, 4)
      ELSE v_pay.books_amount
    END;
    PERFORM money_kernel.fn_insert_pay_bundle_line(
      p_tenant_id, p_pay_id, 'credit', v_pay.to_cash_bundle_id,
      v_credit_amt,
      CASE WHEN v_pay.kind = 'transfer' THEN v_to_books_rate ELSE v_pay.books_rate END,
      v_credit_books
    );
  END IF;
END;
$$;

DROP FUNCTION IF EXISTS money_kernel.fn_apply_pay_bundle_debits(bigint, bigint, jsonb, numeric);

CREATE OR REPLACE FUNCTION money_kernel.fn_apply_pay_bundle_debits(
  p_tenant_id        bigint,
  p_pay_id           bigint,
  p_debits           jsonb,
  p_books_rate       numeric DEFAULT NULL,
  p_payer_profile_id bigint DEFAULT NULL,
  p_currency_code    text DEFAULT NULL,
  p_expected_total   numeric DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  v_elem     jsonb;
  v_lot_id   bigint;
  v_amt      numeric(18, 4);
  v_rate     numeric(15, 6);
  v_lot      money_kernel.cash_bundles;
  v_lot_prof bigint;
  v_sum      numeric(18, 4) := 0;
  v_lot_ids  bigint[];
BEGIN
  IF p_debits IS NULL OR jsonb_typeof(p_debits) <> 'array' OR jsonb_array_length(p_debits) = 0 THEN
    RETURN;
  END IF;

  SELECT COALESCE(array_agg(DISTINCT nullif(elem ->> 'cash_bundle_id', '')::bigint ORDER BY nullif(elem ->> 'cash_bundle_id', '')::bigint), '{}')
    INTO v_lot_ids
    FROM jsonb_array_elements(p_debits) AS elem;

  IF cardinality(v_lot_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.cash_bundles
     WHERE tenant_id = p_tenant_id AND id = ANY(v_lot_ids)
     ORDER BY id
     FOR UPDATE;
  END IF;

  FOR v_elem IN SELECT value FROM jsonb_array_elements(p_debits)
  LOOP
    v_lot_id := nullif(v_elem ->> 'cash_bundle_id', '')::bigint;
    v_amt := round(nullif(v_elem ->> 'amount', '')::numeric, 4);
    IF v_lot_id IS NULL OR v_amt IS NULL OR v_amt <= 0 THEN
      RAISE EXCEPTION 'invalid_lot_debit: %', v_elem;
    END IF;

    SELECT * INTO v_lot
      FROM money_kernel.cash_bundles
     WHERE id = v_lot_id AND tenant_id = p_tenant_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'not_found: lot %', v_lot_id;
    END IF;

    IF v_lot.closed_at IS NOT NULL THEN
      RAISE EXCEPTION 'invalid_state: bundle % is closed', v_lot_id;
    END IF;

    IF p_currency_code IS NOT NULL
       AND upper(btrim(v_lot.currency_code)) <> upper(btrim(p_currency_code)) THEN
      RAISE EXCEPTION 'invalid_arguments: debit lot % currency % must match %',
        v_lot_id, v_lot.currency_code, p_currency_code;
    END IF;

    IF p_payer_profile_id IS NOT NULL THEN
      SELECT a.profile_id INTO v_lot_prof
        FROM money_kernel.cash_locations pt
        JOIN money_kernel.cashbooks a ON a.id = pt.cashbook_id
       WHERE pt.id = v_lot.cash_location_id;
      IF v_lot_prof IS DISTINCT FROM p_payer_profile_id THEN
        RAISE EXCEPTION 'not_found: debit lot % does not belong to profile %',
          v_lot_id, p_payer_profile_id;
      END IF;
    END IF;

    IF v_lot.amount < v_amt THEN
      RAISE EXCEPTION 'insufficient_balance: lot % has %, debit is %',
        v_lot_id, v_lot.amount, v_amt;
    END IF;

    v_sum := v_sum + v_amt;
    v_rate := coalesce(nullif(p_books_rate, 0), nullif(v_lot.books_rate, 0), 1);

    PERFORM money_kernel.fn_insert_pay_bundle_line(
      p_tenant_id,
      p_pay_id,
      'debit',
      v_lot_id,
      v_amt,
      v_rate,
      round(v_amt * v_rate, 4)
    );
  END LOOP;

  IF p_expected_total IS NOT NULL AND v_sum <> round(p_expected_total, 4) THEN
    RAISE EXCEPTION 'invalid_amount: sum(bundle_debits) % must equal payment amount %',
      v_sum, round(p_expected_total, 4);
  END IF;
END;
$$;
