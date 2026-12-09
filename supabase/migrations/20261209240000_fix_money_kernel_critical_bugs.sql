-- Fix critical money_kernel bugs:
-- 1. Add missing RLS SELECT policies on money_kernel.pays and money_kernel.bill_settlements
-- 2. Fix cross-currency transfer reversal in rpc_revert_pays + fn_pays_apply exact_to_amount
-- 3. Validate and lock p_bundle_debits in fn_apply_pay_bundle_debits / rpc_pay_bills / rpc_void_pays

-- 1. RLS SELECT policies
DROP POLICY IF EXISTS mk_pays_select ON money_kernel.pays;
CREATE POLICY mk_pays_select ON money_kernel.pays
  FOR SELECT TO authenticated
  USING (tenant_id = (SELECT public.auth_tenant_id()));

DROP POLICY IF EXISTS mk_bill_settlements_select ON money_kernel.bill_settlements;
CREATE POLICY mk_bill_settlements_select ON money_kernel.bill_settlements
  FOR SELECT TO authenticated
  USING (tenant_id = (SELECT public.auth_tenant_id()));

-- 2. fn_apply_pay_bundle_debits (with ownership, currency, lock, and total validation)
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

-- 3. fn_pays_apply (support exact_to_amount for zero-drift FX transfer reversals)
CREATE OR REPLACE FUNCTION money_kernel.fn_pays_apply()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  line        record;
  v_to_credit numeric(18, 4);
  v_from_bal     numeric(18, 4);
  v_to_bal       numeric(18, 4);
  v_line_cnt     int;
  v_cur_status   text;
  v_cur_from_bal numeric(18, 4);
  v_cur_to_bal   numeric(18, 4);
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status = 'posted' THEN
    SELECT p.status, p.from_balance_after, p.to_balance_after
      INTO v_cur_status, v_cur_from_bal, v_cur_to_bal
      FROM money_kernel.pays p
     WHERE p.id = NEW.id;

    IF NOT FOUND
       OR v_cur_status <> 'posted'
       OR v_cur_from_bal IS NOT NULL
       OR v_cur_to_bal IS NOT NULL THEN
      RETURN NEW;
    END IF;

    PERFORM set_config('money.bundle_writer', '1', true);

    SELECT count(*)::int INTO v_line_cnt
      FROM money_kernel.pay_bundle_lines pll
     WHERE pll.tenant_id = NEW.tenant_id AND pll.pay_id = NEW.id;

    IF v_line_cnt > 0 THEN
      FOR line IN
        SELECT pll.direction, pll.cash_bundle_id, pll.amount, pll.tenant_id
          FROM money_kernel.pay_bundle_lines pll
         WHERE pll.tenant_id = NEW.tenant_id AND pll.pay_id = NEW.id
         ORDER BY pll.direction DESC, pll.cash_bundle_id
      LOOP
        IF line.direction = 'debit' THEN
          UPDATE money_kernel.cash_bundles
             SET amount = amount - line.amount,
                 updated_at = now()
           WHERE id = line.cash_bundle_id
             AND tenant_id = line.tenant_id
             AND amount >= line.amount;
          IF NOT FOUND THEN
            RAISE EXCEPTION
              'insufficient_balance: lot % cannot cover debit % for pays %',
              line.cash_bundle_id, line.amount, NEW.id;
          END IF;
        ELSE
          v_to_credit := line.amount;
          IF NEW.kind = 'transfer'
             AND NEW.to_cash_bundle_id IS NOT NULL
             AND line.cash_bundle_id = NEW.to_cash_bundle_id THEN
            v_to_credit := COALESCE(
              nullif(NEW.refs ->> 'exact_to_amount', '')::numeric(18, 4),
              round(NEW.amount * NEW.exchange_rate, 4)
            );
          END IF;
          UPDATE money_kernel.cash_bundles
             SET amount = amount + v_to_credit,
                 updated_at = now()
           WHERE id = line.cash_bundle_id
             AND tenant_id = line.tenant_id;
          IF NOT FOUND THEN
            RAISE EXCEPTION 'not_found: lot % for pays credit', line.cash_bundle_id;
          END IF;
        END IF;
      END LOOP;
    ELSE
      RAISE EXCEPTION 'pay_bundle_lines_required: pays % has no lot lines', NEW.id;
    END IF;

    IF NEW.from_cash_bundle_id IS NOT NULL THEN
      SELECT amount INTO v_from_bal
        FROM money_kernel.cash_bundles
       WHERE id = NEW.from_cash_bundle_id;
    END IF;
    IF NEW.to_cash_bundle_id IS NOT NULL THEN
      SELECT amount INTO v_to_bal
        FROM money_kernel.cash_bundles
       WHERE id = NEW.to_cash_bundle_id;
    END IF;

    UPDATE money_kernel.pays
       SET from_balance_after = v_from_bal,
           to_balance_after   = v_to_bal,
           updated_at         = now()
     WHERE id = NEW.id;
  END IF;

  IF TG_OP = 'UPDATE'
     AND NEW.status = 'voided'
     AND OLD.status = 'posted' THEN
    PERFORM set_config('money.bundle_writer', '1', true);

    FOR line IN
      SELECT pll.direction, pll.cash_bundle_id, pll.amount, pll.tenant_id
        FROM money_kernel.pay_bundle_lines pll
       WHERE pll.tenant_id = OLD.tenant_id AND pll.pay_id = OLD.id
       ORDER BY pll.direction, pll.cash_bundle_id
    LOOP
      IF line.direction = 'debit' THEN
        UPDATE money_kernel.cash_bundles
           SET amount = amount + line.amount,
               updated_at = now()
         WHERE id = line.cash_bundle_id AND tenant_id = line.tenant_id;
      ELSE
        v_to_credit := line.amount;
        IF OLD.kind = 'transfer'
           AND OLD.to_cash_bundle_id IS NOT NULL
           AND line.cash_bundle_id = OLD.to_cash_bundle_id THEN
          v_to_credit := COALESCE(
            nullif(OLD.refs ->> 'exact_to_amount', '')::numeric(18, 4),
            round(OLD.amount * OLD.exchange_rate, 4)
          );
        END IF;
        UPDATE money_kernel.cash_bundles
           SET amount = amount - v_to_credit,
               updated_at = now()
         WHERE id = line.cash_bundle_id
           AND tenant_id = line.tenant_id
           AND amount >= v_to_credit;
        IF NOT FOUND THEN
          RAISE EXCEPTION
            'insufficient_balance: cannot void pays %; lot % missing credit %',
            OLD.id, line.cash_bundle_id, v_to_credit;
        END IF;
      END IF;
    END LOOP;
  END IF;

  RETURN NEW;
END;
$$;

-- 4. rpc_pay_bills
CREATE OR REPLACE FUNCTION public.rpc_pay_bills(
  p_tenant_id        bigint,
  p_payer_profile_id bigint,
  p_from_pot_id      bigint,
  p_amount           numeric,
  p_allocations      jsonb,
  p_to_pot_id        bigint DEFAULT NULL,
  p_bundle_debits    jsonb DEFAULT NULL,
  p_meta             jsonb DEFAULT '{}'::jsonb,
  p_idempotency_key  text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  
  v_books_rate numeric(15,6);
  v_exchange_rate numeric(15,6);
v_pays money_kernel.pays;
  v_from_lot money_kernel.cash_bundles;
  v_to_lot money_kernel.cash_bundles;
  v_to_lot_id  bigint;
  v_books      numeric(18,4);
  v_bill_ids   bigint[];
  v_bill_id    bigint;
  v_alloc_amt  numeric(18,4);
  v_alloc      jsonb;
  v_bill money_kernel.bills;
  v_settlements jsonb := '[]'::jsonb;
  v_settlement money_kernel.bill_settlements;
  v_sum_alloc  numeric(18,4);
  v_settle_books numeric(18,4);
  v_books_left numeric(18,4);
  v_line_books numeric(18,4);
  v_alloc_n    int;
  v_alloc_i    int;
  v_err        text;
  v_payee_profile_id bigint;
  v_payee_cashbook_enabled boolean;
BEGIN

  v_exchange_rate := 1;
  PERFORM public.assert_kernel_money_access(p_tenant_id);

  SELECT coalesce(nullif(cb.books_rate, 0), 1::numeric(15, 6)) INTO v_books_rate
    FROM money_kernel.cash_bundles cb
   WHERE cb.id = p_from_pot_id AND cb.tenant_id = p_tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: from bundle %', p_from_pot_id;
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_amount: must be > 0';
  END IF;
  IF p_allocations IS NULL OR jsonb_typeof(p_allocations) <> 'array'
     OR jsonb_array_length(p_allocations) = 0 THEN
    RAISE EXCEPTION 'invalid_arguments: p_allocations must be a non-empty array';
  END IF;
  IF (
    SELECT count(*) <> count(DISTINCT (a->>'bill_id')::bigint)
      FROM jsonb_array_elements(p_allocations) a
  ) THEN
    RAISE EXCEPTION 'invalid_arguments: duplicate bill_id in p_allocations';
  END IF;

  -- Payee bundle: only when payee profile has cashbook_enabled (AR collect inflow).
  -- AP vendor pay: debit payer bundle only; to_cash_bundle_id stays NULL (money spec).
  IF p_to_pot_id IS NOT NULL THEN
    v_to_lot_id := p_to_pot_id;
  ELSE
    v_to_lot_id := NULL;
  END IF;

  -- Idempotency before locks
  -- [CORRECTED: was kind+amount only → also pots, books_rate, allocations]
  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_pays FROM money_kernel.pays
     WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key
       AND status = 'posted';
    IF FOUND THEN
      IF v_pays.kind <> 'payment'
         OR v_pays.amount <> p_amount
         OR v_pays.from_cash_bundle_id IS DISTINCT FROM p_from_pot_id
         OR v_pays.to_cash_bundle_id IS DISTINCT FROM v_to_lot_id
         OR v_pays.books_amount <> round(p_amount * v_books_rate, 4)
         OR COALESCE(v_pays.refs->'allocations', 'null'::jsonb)
            IS DISTINCT FROM COALESCE(p_allocations, 'null'::jsonb)
      THEN
        RAISE EXCEPTION 'idempotency_conflict: key % used for different parameters', p_idempotency_key;
      END IF;
      RETURN jsonb_build_object(
        'pays_id', v_pays.id, 'amount', v_pays.amount, 'status', v_pays.status,
        'idempotent', true
      );
    END IF;
  END IF;

  SELECT COALESCE(array_agg(x ORDER BY x), '{}') INTO v_bill_ids
    FROM (
      SELECT DISTINCT (a->>'bill_id')::bigint AS x
        FROM jsonb_array_elements(p_allocations) a
    ) s;

  -- One lock statement for all bills (ascending id)
  PERFORM 1 FROM money_kernel.bills
   WHERE tenant_id = p_tenant_id AND id = ANY(v_bill_ids)
   ORDER BY id
   FOR UPDATE;

  IF v_to_lot_id IS NULL AND p_to_pot_id IS NULL THEN
    SELECT b.to_profile_id, coalesce(pr.cashbook_enabled, false)
      INTO v_payee_profile_id, v_payee_cashbook_enabled
      FROM money_kernel.bills b
      JOIN public.profiles pr
        ON pr.id = b.to_profile_id AND pr.tenant_id = b.tenant_id
     WHERE b.tenant_id = p_tenant_id AND b.id = v_bill_ids[1];
    IF v_payee_cashbook_enabled THEN
      v_to_lot_id := public.fn_provision_kernel_cashbook_currency(
        p_tenant_id,
        v_payee_profile_id,
        (SELECT currency_code FROM money_kernel.bills
          WHERE tenant_id = p_tenant_id AND id = v_bill_ids[1]),
        'main',
        NULL
      );
      IF v_to_lot_id IS NULL THEN
        RAISE EXCEPTION 'not_found: payee bundle for profile %', v_payee_profile_id;
      END IF;
    END IF;
  END IF;

  IF v_payee_profile_id IS NULL AND coalesce(array_length(v_bill_ids, 1), 0) > 0 THEN
    SELECT b.to_profile_id INTO v_payee_profile_id
      FROM money_kernel.bills b
     WHERE b.tenant_id = p_tenant_id AND b.id = v_bill_ids[1];
  END IF;

  SELECT * INTO v_from_lot
    FROM money_kernel.cash_bundles
   WHERE id = p_from_pot_id AND tenant_id = p_tenant_id
   FOR UPDATE;
  IF v_from_lot.id IS NULL THEN
    RAISE EXCEPTION 'not_found: from bundle %', p_from_pot_id;
  END IF;

  IF v_to_lot_id IS NOT NULL THEN
    IF p_from_pot_id = v_to_lot_id THEN
      RAISE EXCEPTION 'invalid_arguments: from and to bundle must differ';
    END IF;
  END IF;

  IF v_to_lot_id IS NOT NULL THEN
    IF p_from_pot_id < v_to_lot_id THEN
      SELECT * INTO v_to_lot FROM money_kernel.cash_bundles WHERE id = v_to_lot_id FOR UPDATE;
    ELSE
      SELECT * INTO v_to_lot FROM money_kernel.cash_bundles WHERE id = v_to_lot_id FOR UPDATE;
    END IF;
    IF v_to_lot.id IS NULL THEN
      RAISE EXCEPTION 'not_found: to bundle %', v_to_lot_id;
    END IF;
    IF v_to_lot.tenant_id <> p_tenant_id THEN
      RAISE EXCEPTION 'invalid_arguments: to bundle must belong to tenant %', p_tenant_id;
    END IF;
  END IF;

  v_books_rate := coalesce(nullif(v_from_lot.books_rate, 0), 1::numeric(15, 6));

  PERFORM public.money_kernel_assert_profile_in_tenant(p_tenant_id, p_payer_profile_id);

  PERFORM 1 FROM money_kernel.cash_bundles pp
    JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
    JOIN money_kernel.cashbooks a ON a.id = pt.cashbook_id
   WHERE pp.id = p_from_pot_id AND a.profile_id = p_payer_profile_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: from bundle % does not belong to profile %', p_from_pot_id, p_payer_profile_id;
  END IF;

  IF v_from_lot.amount < p_amount THEN
    RAISE EXCEPTION 'insufficient_balance: bundle % has %, payment is %',
      p_from_pot_id, v_from_lot.amount, p_amount;
  END IF;

  -- Set-based allocation validation (one join pass; first failure wins)
  SELECT x.err INTO v_err
    FROM (
      SELECT
        (a.elem->>'bill_id')::bigint AS bill_id,
        round((a.elem->>'amount')::numeric, 2) AS alloc_amt,
        CASE
          WHEN round((a.elem->>'amount')::numeric, 2) IS NULL
            OR round((a.elem->>'amount')::numeric, 2) <= 0
            THEN 'invalid_amount: each allocation amount must be > 0'
          WHEN b.id IS NULL
            THEN format('not_found: bill %s', a.elem->>'bill_id')
          WHEN b.kind = 'credit_note' OR COALESCE(r.can_be_paid, true) = false
            THEN format(
              'invalid_arguments: bill %s kind %s cannot be cash-paid; use rpc_apply_document_settlement',
              b.id, b.kind)
          WHEN b.status IN ('draft','voided')
            THEN format('invalid_state: cannot pay bill %s status %s', b.id, b.status)
          WHEN b.from_profile_id IS NULL OR b.from_profile_id <> p_payer_profile_id
            THEN format(
              'invalid_arguments: payer_profile %s must equal bill.from_profile_id %s',
              p_payer_profile_id, b.from_profile_id)
          WHEN b.currency_code <> v_from_lot.currency_code
            THEN format(
              'invalid_arguments: bill %s currency %s must match payer bundle %s',
              b.id, b.currency_code, v_from_lot.currency_code)
          WHEN v_to_lot_id IS NOT NULL AND b.currency_code <> v_to_lot.currency_code
            THEN format(
              'invalid_arguments: bill %s currency %s must match payee bundle %s',
              b.id, b.currency_code, v_to_lot.currency_code)
          WHEN round((a.elem->>'amount')::numeric, 2) > b.due_amount
            THEN format(
              'invalid_amount: allocation %s exceeds bill %s due %s',
              round((a.elem->>'amount')::numeric, 2), b.id, b.due_amount)
          ELSE NULL
        END AS err
      FROM jsonb_array_elements(p_allocations) WITH ORDINALITY AS a(elem, ord)
      LEFT JOIN money_kernel.bills b
        ON b.id = (a.elem->>'bill_id')::bigint AND b.tenant_id = p_tenant_id
      LEFT JOIN money_kernel.bill_kind_registry r ON r.kind = b.kind
      ORDER BY a.ord
    ) x
   WHERE x.err IS NOT NULL
   LIMIT 1;
  IF v_err IS NOT NULL THEN
    RAISE EXCEPTION '%', v_err;
  END IF;

  SELECT COALESCE(SUM(round((a->>'amount')::numeric, 2)), 0) INTO v_sum_alloc
    FROM jsonb_array_elements(p_allocations) a;
  IF v_sum_alloc > round(p_amount, 2) THEN
    RAISE EXCEPTION 'invalid_amount: sum(allocations) % exceeds pays amount %',
      v_sum_alloc, p_amount;
  END IF;

  v_books := round(p_amount * v_books_rate, 4);
  -- Books for settlements cover allocated cash only; unapplied cash leaves books on pays
  v_settle_books := round(v_sum_alloc * v_books_rate, 4);
  v_books_left := v_settle_books;
  v_alloc_n := jsonb_array_length(p_allocations);

  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, from_profile_id, to_profile_id,
      from_cash_bundle_id, to_cash_bundle_id,
      amount, currency_code, books_amount, books_rate, exchange_rate,
      payment_date, status, idempotency_key, refs, meta, created_by
    ) VALUES (
      p_tenant_id, 'payment', p_payer_profile_id, v_payee_profile_id,
      p_from_pot_id, v_to_lot_id,
      p_amount, v_from_lot.currency_code, v_books, v_books_rate, 1,
      CURRENT_DATE, 'posted', p_idempotency_key,
      jsonb_build_object('allocations', p_allocations),
      COALESCE(p_meta, '{}'::jsonb), auth.uid()
    ) RETURNING * INTO v_pays;
  EXCEPTION WHEN unique_violation THEN
    SELECT * INTO v_pays FROM money_kernel.pays
     WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key
       AND status = 'posted';
    IF NOT FOUND THEN RAISE; END IF;
    -- [CORRECTED: same full param match as pre-lock path]
    IF v_pays.kind <> 'payment'
       OR v_pays.amount <> p_amount
       OR v_pays.from_cash_bundle_id IS DISTINCT FROM p_from_pot_id
       OR v_pays.to_cash_bundle_id IS DISTINCT FROM v_to_lot_id
       OR v_pays.books_amount <> round(p_amount * v_books_rate, 4)
       OR COALESCE(v_pays.refs->'allocations', 'null'::jsonb)
          IS DISTINCT FROM COALESCE(p_allocations, 'null'::jsonb)
    THEN
      RAISE EXCEPTION 'idempotency_conflict: key % used for different parameters', p_idempotency_key;
    END IF;
    RETURN jsonb_build_object(
      'pays_id', v_pays.id, 'amount', v_pays.amount, 'status', v_pays.status,
      'idempotent', true
    );
  END;

  IF p_bundle_debits IS NOT NULL AND jsonb_array_length(p_bundle_debits) > 0 THEN
    PERFORM money_kernel.fn_apply_pay_bundle_debits(
      p_tenant_id,
      v_pays.id,
      p_bundle_debits,
      v_books_rate,
      p_payer_profile_id,
      v_from_lot.currency_code,
      p_amount
    );
  END IF;
  PERFORM money_kernel.fn_ensure_header_pay_bundle_lines(p_tenant_id, v_pays.id);

  v_alloc_i := 0;
  FOR v_alloc IN SELECT * FROM jsonb_array_elements(p_allocations) LOOP
    v_alloc_i := v_alloc_i + 1;
    v_bill_id := (v_alloc->>'bill_id')::bigint;
    v_alloc_amt := round((v_alloc->>'amount')::numeric, 2);
    IF v_alloc_i = v_alloc_n THEN
      v_line_books := v_books_left;  -- absorb rounding residue
    ELSE
      v_line_books := round(v_alloc_amt * v_books_rate, 4);
      v_books_left := v_books_left - v_line_books;
    END IF;
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, source_bill_id,
      allocated_amount, allocated_books_amount
    ) VALUES (
      p_tenant_id, v_bill_id, 'pay', v_pays.id, NULL,
      v_alloc_amt, v_line_books
    ) RETURNING * INTO v_settlement;
    v_settlements := v_settlements || jsonb_build_object(
      'settlement_id', v_settlement.id,
      'bill_id', v_bill_id,
      'allocated_amount', v_alloc_amt
    );
  END LOOP;

  RETURN jsonb_build_object(
    'pays_id', v_pays.id, 'amount', p_amount, 'books_amount', v_books,
    'from_cash_bundle_id', p_from_pot_id, 'to_cash_bundle_id', v_to_lot_id,
    'settlements', v_settlements, 'status', 'posted', 'idempotent', false
  );
END;
$$;

-- 5. rpc_void_pays
CREATE OR REPLACE FUNCTION public.rpc_void_pays(
  p_tenant_id bigint,
  p_pays_id   bigint,
  p_reason    text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_pays money_kernel.pays;
  v_from_bal  numeric(18,4);
  v_to_bal    numeric(18,4);
  v_bill_ids  bigint[];
  v_impacts   jsonb := '[]'::jsonb;
  v_lot_ids   bigint[];
  v_to_credit numeric(18,4);
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');

  -- Peek pays (no lock) so we can follow bills → pots → pays lock order
  SELECT * INTO v_pays FROM money_kernel.pays
    WHERE id = p_pays_id AND tenant_id = p_tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: pays % in tenant %', p_pays_id, p_tenant_id;
  END IF;

  IF v_pays.status = 'voided' THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
    SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
    RETURN jsonb_build_object(
      'pays_id', v_pays.id, 'status', 'voided', 'kind', v_pays.kind,
      'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
      'bill_impacts', '[]'::jsonb, 'idempotent', true
    );
  END IF;

  SELECT COALESCE(array_agg(bill_id ORDER BY bill_id), '{}')
    INTO v_bill_ids
    FROM (SELECT DISTINCT bill_id FROM money_kernel.bill_settlements WHERE pays_id = p_pays_id) s;

  SELECT COALESCE(array_agg(DISTINCT x ORDER BY x), '{}')
    INTO v_lot_ids
    FROM (
      SELECT unnest(ARRAY[v_pays.from_cash_bundle_id, v_pays.to_cash_bundle_id]) AS x
      UNION ALL
      SELECT pll.cash_bundle_id AS x
        FROM money_kernel.pay_bundle_lines pll
       WHERE pll.tenant_id = p_tenant_id
         AND pll.pay_id = p_pays_id
    ) s
   WHERE x IS NOT NULL;

  IF cardinality(v_bill_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.bills WHERE id = ANY(v_bill_ids) ORDER BY id FOR UPDATE;
  END IF;
  IF cardinality(v_lot_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.cash_bundles WHERE id = ANY(v_lot_ids) ORDER BY id FOR UPDATE;
  END IF;

  -- Lock pays last; re-check status under lock
  SELECT * INTO v_pays FROM money_kernel.pays
    WHERE id = p_pays_id AND tenant_id = p_tenant_id FOR UPDATE;
  IF v_pays.status = 'voided' THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
    SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
    RETURN jsonb_build_object(
      'pays_id', v_pays.id, 'status', 'voided', 'kind', v_pays.kind,
      'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
      'bill_impacts', '[]'::jsonb, 'idempotent', true
    );
  END IF;

  -- Must match T1 fn_pays_apply credit expression (I22); pot rows already locked
  v_to_credit := CASE
    WHEN v_pays.kind = 'transfer' THEN round(v_pays.amount * v_pays.exchange_rate, 4)
    ELSE v_pays.amount
  END;
  IF v_pays.to_cash_bundle_id IS NOT NULL THEN
    SELECT amount INTO v_to_bal FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
    IF v_to_bal < v_to_credit THEN
      RAISE EXCEPTION
        'insufficient_balance: cannot void pays %; to_pot % has % but reverse needs %',
        p_pays_id, v_pays.to_cash_bundle_id, v_to_bal, v_to_credit;
    END IF;
  END IF;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_settlements
   WHERE pays_id = p_pays_id AND settlement_kind = 'pay';

  UPDATE money_kernel.pays
     SET status = 'voided',
         voided_at = now(),
         updated_at = now(),
         meta = COALESCE(meta, '{}'::jsonb)
                || jsonb_build_object('void_reason', p_reason)
   WHERE id = p_pays_id;

  SELECT COALESCE(
           jsonb_agg(
             jsonb_build_object('bill_id', id, 'due_after', due_amount)
             ORDER BY id
           ),
           '[]'::jsonb
         )
    INTO v_impacts
    FROM money_kernel.bills
   WHERE id = ANY(v_bill_ids);

  IF v_pays.from_cash_bundle_id IS NOT NULL THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
  END IF;
  IF v_pays.to_cash_bundle_id IS NOT NULL THEN
    SELECT amount INTO v_to_bal FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
  END IF;

  RETURN jsonb_build_object(
    'pays_id', v_pays.id, 'kind', v_pays.kind, 'amount', v_pays.amount,
    'status', 'voided',
    'from_cash_bundle_id', v_pays.from_cash_bundle_id, 'to_cash_bundle_id', v_pays.to_cash_bundle_id,
    'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
    'bill_impacts', v_impacts, 'idempotent', false
  );
END;
$$;

-- 6. rpc_revert_pays
CREATE OR REPLACE FUNCTION public.rpc_revert_pays(
  p_tenant_id       bigint,
  p_pays_id         bigint,
  p_reason          text,
  p_idempotency_key text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_reason          text;
  v_orig            money_kernel.pays;
  v_rev             money_kernel.pays;
  v_rev_kind        text;
  v_from_bundle     bigint;
  v_to_bundle       bigint;
  v_from_bal        numeric(18,4);
  v_lot_ids         bigint[];
  v_books_rate      numeric(15,6);
  v_rev_amount      numeric(18,4);
  v_rev_currency    text;
  v_rev_ex_rate     numeric(15,6);
  v_rev_books_amt   numeric(18,4);
  v_rev_refs        jsonb;
BEGIN
  v_reason := nullif(trim(coalesce(p_reason, '')), '');
  IF v_reason IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: reason is required';
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');

  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_rev FROM money_kernel.pays
     WHERE tenant_id = p_tenant_id
       AND idempotency_key = p_idempotency_key
       AND status = 'posted';
    IF FOUND THEN
      IF (v_rev.refs->>'reverses_pays_id')::bigint = p_pays_id THEN
        RETURN jsonb_build_object(
          'original_pays_id', p_pays_id,
          'reversal_pays_id', v_rev.id,
          'kind', v_rev.kind,
          'idempotent', true
        );
      END IF;
      RAISE EXCEPTION 'idempotency_conflict: key % already used by pays %',
        p_idempotency_key, v_rev.id;
    END IF;
  END IF;

  SELECT * INTO v_orig FROM money_kernel.pays
   WHERE id = p_pays_id AND tenant_id = p_tenant_id
   FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: pays % in tenant %', p_pays_id, p_tenant_id;
  END IF;

  IF v_orig.status <> 'posted' THEN
    RAISE EXCEPTION 'invalid_state: pays % is not posted', p_pays_id;
  END IF;

  IF v_orig.meta ? 'reverted_at' THEN
    RAISE EXCEPTION 'invalid_state: pays % already reverted', p_pays_id;
  END IF;

  IF v_orig.refs ? 'reverses_pays_id' THEN
    RAISE EXCEPTION 'invalid_arguments: cannot revert a reversal pays %', p_pays_id;
  END IF;

  IF v_orig.kind NOT IN ('deposit', 'withdrawal', 'transfer') THEN
    RAISE EXCEPTION 'invalid_arguments: kind % cannot be reverted here', v_orig.kind;
  END IF;

  IF v_orig.kind = 'deposit' THEN
    v_rev_kind := 'withdrawal';
    v_from_bundle := v_orig.to_cash_bundle_id;
    v_to_bundle := NULL;
    IF v_from_bundle IS NULL THEN
      RAISE EXCEPTION 'invalid_state: deposit % has no to_cash_bundle_id', p_pays_id;
    END IF;
  ELSIF v_orig.kind = 'withdrawal' THEN
    v_rev_kind := 'deposit';
    v_from_bundle := NULL;
    v_to_bundle := v_orig.from_cash_bundle_id;
    IF v_to_bundle IS NULL THEN
      RAISE EXCEPTION 'invalid_state: withdrawal % has no from_cash_bundle_id', p_pays_id;
    END IF;
  ELSE
    v_rev_kind := 'transfer';
    v_from_bundle := v_orig.to_cash_bundle_id;
    v_to_bundle := v_orig.from_cash_bundle_id;
    IF v_from_bundle IS NULL OR v_to_bundle IS NULL OR v_from_bundle = v_to_bundle THEN
      RAISE EXCEPTION 'invalid_state: transfer % missing distinct bundles', p_pays_id;
    END IF;
  END IF;

  v_lot_ids := ARRAY(
    SELECT x FROM unnest(ARRAY[v_from_bundle, v_to_bundle]) AS x WHERE x IS NOT NULL ORDER BY x
  );
  IF cardinality(v_lot_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.cash_bundles
     WHERE id = ANY(v_lot_ids) ORDER BY id FOR UPDATE;
  END IF;

  v_rev_amount := v_orig.amount;
  v_rev_currency := v_orig.currency_code;
  v_books_rate := v_orig.books_rate;
  v_rev_ex_rate := v_orig.exchange_rate;
  v_rev_books_amt := v_orig.books_amount;
  v_rev_refs := jsonb_build_object('reverses_pays_id', v_orig.id);

  IF v_rev_kind = 'transfer' THEN
    SELECT cb.currency_code, coalesce(nullif(cb.books_rate, 0), 1::numeric(15,6))
      INTO v_rev_currency, v_books_rate
      FROM money_kernel.cash_bundles cb
     WHERE cb.id = v_from_bundle;

    IF v_orig.exchange_rate IS NOT NULL AND v_orig.exchange_rate <> 1 THEN
      v_rev_amount := round(v_orig.amount * v_orig.exchange_rate, 4);
      v_rev_ex_rate := round(v_orig.amount / NULLIF(v_rev_amount, 0), 6);
      v_rev_books_amt := round(v_rev_amount * v_books_rate, 4);
      v_rev_refs := v_rev_refs || jsonb_build_object('exact_to_amount', v_orig.amount);
    ELSE
      v_rev_ex_rate := 1;
      v_rev_books_amt := v_orig.books_amount;
      v_books_rate := v_orig.books_rate;
    END IF;
  END IF;

  IF v_rev_kind IN ('withdrawal', 'transfer') AND v_from_bundle IS NOT NULL THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_from_bundle;
    IF v_from_bal < v_rev_amount THEN
      RAISE EXCEPTION
        'insufficient_balance: bundle % has % but reversal needs %',
        v_from_bundle, v_from_bal, v_rev_amount;
    END IF;
  END IF;

  INSERT INTO money_kernel.pays (
    tenant_id, kind,
    from_profile_id, to_profile_id,
    from_cash_bundle_id, to_cash_bundle_id,
    amount, currency_code, books_amount, books_rate, exchange_rate,
    payment_date, status, idempotency_key, refs, meta, created_by
  ) VALUES (
    p_tenant_id, v_rev_kind,
    v_orig.to_profile_id, v_orig.from_profile_id,
    v_from_bundle, v_to_bundle,
    v_rev_amount, v_rev_currency, v_rev_books_amt, v_books_rate,
    v_rev_ex_rate,
    CURRENT_DATE, 'posted', p_idempotency_key,
    v_rev_refs,
    jsonb_build_object('reversal', true, 'revert_reason', v_reason),
    auth.uid()
  ) RETURNING * INTO v_rev;

  IF v_rev_kind = 'transfer' AND v_orig.exchange_rate IS NOT NULL AND v_orig.exchange_rate <> 1 THEN
    PERFORM money_kernel.fn_insert_pay_bundle_line(
      p_tenant_id, v_rev.id, 'credit', v_to_bundle,
      v_orig.amount, v_orig.books_rate, v_orig.books_amount
    );
  END IF;
  PERFORM money_kernel.fn_ensure_header_pay_bundle_lines(p_tenant_id, v_rev.id);

  PERFORM set_config('money.revert_writer', '1', true);
  UPDATE money_kernel.pays
     SET meta = COALESCE(meta, '{}'::jsonb) || jsonb_build_object(
           'revert_reason', v_reason,
           'reverted_at', to_jsonb(now()),
           'reversal_pays_id', v_rev.id
         ),
         updated_at = now()
   WHERE id = v_orig.id;

  RETURN jsonb_build_object(
    'original_pays_id', v_orig.id,
    'reversal_pays_id', v_rev.id,
    'reversal_kind', v_rev.kind,
    'idempotent', false
  );
END;
$$;
