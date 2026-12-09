-- Restore Suite 4 fx_revaluation, v_rev_amount <= 0 guard, and flush_deferred_pays in rpc_revert_pays alongside Suite 9 fixes

CREATE OR REPLACE FUNCTION public.rpc_transfer_same_profile(
  p_tenant_id       bigint,
  p_from_pot_id     bigint,
  p_to_pot_id       bigint,
  p_amount          numeric,
  p_meta            jsonb   DEFAULT '{}'::jsonb,
  p_idempotency_key text    DEFAULT NULL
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
  v_from_bal     numeric(18,4);
  v_to_bal       numeric(18,4);
  v_to_amount    numeric(18,4);
  v_books        numeric(18,4);
  v_from_profile bigint;
  v_to_profile   bigint;
  v_meta         jsonb;
BEGIN

  v_exchange_rate := money_kernel.fn_resolve_transfer_rate(
    (SELECT currency_code FROM money_kernel.cash_bundles WHERE id = p_from_pot_id),
    (SELECT currency_code FROM money_kernel.cash_bundles WHERE id = p_to_pot_id),
    p_tenant_id);
  v_books_rate := money_kernel.fn_resolve_books_rate(
    p_tenant_id,
    COALESCE((SELECT currency_code FROM money_kernel.cash_bundles WHERE id = p_from_pot_id), 'BDT')
  );
  SELECT cb.profile_id INTO v_from_profile
    FROM money_kernel.cash_bundles b
    JOIN money_kernel.cash_locations loc ON loc.id = b.cash_location_id
    JOIN money_kernel.cashbooks cb ON cb.id = loc.cashbook_id
   WHERE b.id = p_from_pot_id AND b.tenant_id = p_tenant_id;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'transfer', v_from_profile);

  IF p_amount <= 0 THEN RAISE EXCEPTION 'invalid_amount'; END IF;
  IF v_exchange_rate <= 0 THEN RAISE EXCEPTION 'invalid_rate: exchange_rate'; END IF;
  IF v_books_rate <= 0 THEN RAISE EXCEPTION 'invalid_rate: books_rate'; END IF;
  IF p_from_pot_id = p_to_pot_id THEN
    RAISE EXCEPTION 'invalid_arguments: from_cash_bundle_id and to_cash_bundle_id must differ';
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_pays FROM money_kernel.pays
      WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key
       AND status = 'posted';
    IF FOUND THEN
      IF v_pays.kind <> 'transfer' OR v_pays.amount <> p_amount
         OR v_pays.from_cash_bundle_id IS DISTINCT FROM p_from_pot_id
         OR v_pays.to_cash_bundle_id IS DISTINCT FROM p_to_pot_id THEN
        RAISE EXCEPTION
          'idempotency_conflict: key % used for different parameters', p_idempotency_key;
      END IF;
      SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
      SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
      RETURN jsonb_build_object(
        'pays_id', v_pays.id, 'kind', 'transfer',
        'from_cash_bundle_id', v_pays.from_cash_bundle_id, 'to_cash_bundle_id', v_pays.to_cash_bundle_id,
        'amount', v_pays.amount, 'currency_code', v_pays.currency_code,
        'to_amount', round(v_pays.amount * v_pays.exchange_rate, 4),
        'books_amount', v_pays.books_amount, 'exchange_rate', v_pays.exchange_rate,
        'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
        'status', v_pays.status, 'idempotent', true
      );
    END IF;
  END IF;

  -- Lock both pots in id order (deadlock-safe)
  IF p_from_pot_id < p_to_pot_id THEN
    SELECT * INTO v_from_lot FROM money_kernel.cash_bundles WHERE id = p_from_pot_id FOR UPDATE;
    SELECT * INTO v_to_lot   FROM money_kernel.cash_bundles WHERE id = p_to_pot_id   FOR UPDATE;
  ELSE
    SELECT * INTO v_to_lot   FROM money_kernel.cash_bundles WHERE id = p_to_pot_id   FOR UPDATE;
    SELECT * INTO v_from_lot FROM money_kernel.cash_bundles WHERE id = p_from_pot_id FOR UPDATE;
  END IF;

  IF v_from_lot.id IS NULL THEN
    RAISE EXCEPTION 'not_found: from_lot %', p_from_pot_id;
  END IF;
  IF v_to_lot.id IS NULL THEN
    RAISE EXCEPTION 'not_found: to_lot %', p_to_pot_id;
  END IF;
  IF v_from_lot.tenant_id <> p_tenant_id OR v_to_lot.tenant_id <> p_tenant_id THEN
    RAISE EXCEPTION 'invalid_arguments: both pots must belong to tenant %', p_tenant_id;
  END IF;

  -- Both pots must belong to the same profile
  SELECT a.profile_id INTO v_from_profile
    FROM money_kernel.cash_locations pt
    JOIN money_kernel.cashbooks a ON a.id = pt.cashbook_id
   WHERE pt.id = v_from_lot.cash_location_id AND a.profile_id IS NOT NULL;
  SELECT a.profile_id INTO v_to_profile
    FROM money_kernel.cash_locations pt
    JOIN money_kernel.cashbooks a ON a.id = pt.cashbook_id
   WHERE pt.id = v_to_lot.cash_location_id AND a.profile_id IS NOT NULL;

  IF v_from_profile IS NULL OR v_to_profile IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: both pots must belong to a profile';
  END IF;
  IF v_from_profile <> v_to_profile THEN
    RAISE EXCEPTION
      'invalid_arguments: pots belong to different profiles (% vs %); use rpc_transfer_p2p',
      v_from_profile, v_to_profile;
  END IF;

  IF v_from_lot.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: bundle % is closed', p_from_pot_id;
  END IF;
  IF v_to_lot.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: bundle % is closed', p_to_pot_id;
  END IF;

  IF v_from_lot.currency_code = v_to_lot.currency_code AND v_exchange_rate <> 1 THEN
    RAISE EXCEPTION
      'invalid_rate: exchange_rate must be 1 for same-currency transfer';
  END IF;

  IF v_from_lot.amount < p_amount THEN
    RAISE EXCEPTION
      'insufficient_balance: pot % has %, transfer is %',
      p_from_pot_id, v_from_lot.amount, p_amount;
  END IF;

  v_to_amount := round(p_amount * v_exchange_rate, 4);
  v_books     := round(p_amount * COALESCE(NULLIF(v_from_lot.books_rate, 0), v_books_rate), 4);
  v_meta      := COALESCE(p_meta, '{}'::jsonb);

  IF v_from_lot.currency_code = v_to_lot.currency_code
     AND COALESCE(v_from_lot.books_rate, 0) > 0
     AND COALESCE(v_to_lot.books_rate, 0) > 0
     AND v_from_lot.books_rate <> v_to_lot.books_rate THEN
    v_meta := v_meta || jsonb_build_object(
      'fx_revaluation', jsonb_build_object(
        'from_books_rate', v_from_lot.books_rate,
        'to_books_rate', v_to_lot.books_rate,
        'revaluation_bdt', round(p_amount * (v_to_lot.books_rate - v_from_lot.books_rate), 4)
      )
    );
  END IF;

  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, from_cash_bundle_id, to_cash_bundle_id,
      amount, currency_code, books_amount, exchange_rate,
      payment_date, status, idempotency_key, refs, meta, created_by
    ) VALUES (
      p_tenant_id, 'transfer', p_from_pot_id, p_to_pot_id,
      p_amount, v_from_lot.currency_code, v_books, v_exchange_rate,
      money_kernel.fn_tenant_payment_date(p_tenant_id), 'posted', p_idempotency_key, '{}'::jsonb, v_meta, auth.uid()
    ) RETURNING * INTO v_pays;
  PERFORM money_kernel.fn_ensure_header_pay_bundle_lines(p_tenant_id, v_pays.id);
  PERFORM money_kernel.flush_deferred_pays();
  EXCEPTION WHEN unique_violation THEN
    SELECT * INTO v_pays FROM money_kernel.pays
     WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key
       AND status = 'posted';
    IF NOT FOUND THEN RAISE; END IF;
    IF v_pays.kind <> 'transfer' OR v_pays.amount <> p_amount
       OR v_pays.from_cash_bundle_id IS DISTINCT FROM p_from_pot_id
       OR v_pays.to_cash_bundle_id IS DISTINCT FROM p_to_pot_id THEN
      RAISE EXCEPTION
        'idempotency_conflict: key % used for different parameters', p_idempotency_key;
    END IF;
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_pays.from_cash_bundle_id;
    SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_pays.to_cash_bundle_id;
    RETURN jsonb_build_object(
      'pays_id', v_pays.id, 'kind', 'transfer',
      'from_cash_bundle_id', v_pays.from_cash_bundle_id, 'to_cash_bundle_id', v_pays.to_cash_bundle_id,
      'amount', v_pays.amount, 'currency_code', v_pays.currency_code,
      'to_amount', round(v_pays.amount * v_pays.exchange_rate, 4),
      'books_amount', v_pays.books_amount, 'exchange_rate', v_pays.exchange_rate,
      'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
      'status', v_pays.status, 'idempotent', true
    );
  END;

  SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = p_from_pot_id;
  SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = p_to_pot_id;

  RETURN jsonb_build_object(
    'pays_id', v_pays.id, 'kind', 'transfer',
    'from_cash_bundle_id', p_from_pot_id, 'to_cash_bundle_id', p_to_pot_id,
    'amount', p_amount, 'currency_code', v_from_lot.currency_code,
    'to_amount', v_to_amount, 'to_currency_code', v_to_lot.currency_code,
    'books_amount', v_books, 'exchange_rate', v_exchange_rate,
    'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
    'status', v_pays.status, 'idempotent', false
  );
END;
$$;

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
      IF v_rev_amount <= 0 THEN
        RAISE EXCEPTION 'invalid_amount: reversed transfer amount rounds to zero (orig %, rate %)',
          v_orig.amount, v_orig.exchange_rate;
      END IF;
      v_rev_ex_rate := round(v_orig.amount / v_rev_amount, 6);
      IF v_rev_ex_rate <= 0 THEN
        RAISE EXCEPTION 'invalid_rate: reversed transfer exchange_rate rounds to zero';
      END IF;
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
  PERFORM money_kernel.flush_deferred_pays();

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
