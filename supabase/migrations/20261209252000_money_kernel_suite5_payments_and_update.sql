-- Suite 5 / P0-2, P0-3, P0-4, P1-1, Clarif #2/#3 fixes

CREATE OR REPLACE FUNCTION money_kernel.fn_lock_cash_bundles(
  p_tenant_id  bigint,
  p_bundle_ids bigint[]
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  v_sorted bigint[];
BEGIN
  IF p_bundle_ids IS NULL OR cardinality(p_bundle_ids) = 0 THEN
    RETURN;
  END IF;

  SELECT COALESCE(array_agg(x ORDER BY x), '{}')
    INTO v_sorted
    FROM (SELECT DISTINCT x FROM unnest(p_bundle_ids) AS x WHERE x IS NOT NULL) s;

  IF cardinality(v_sorted) > 0 THEN
    PERFORM 1
      FROM money_kernel.cash_bundles
     WHERE tenant_id = p_tenant_id
       AND id = ANY(v_sorted)
     ORDER BY id ASC
     FOR UPDATE;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION money_kernel.fn_check_pays_overalloc()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  v_alloc_amt   numeric(18, 4);
  v_alloc_books numeric(18, 4);
  v_pay_amt     numeric(18, 4);
  v_pay_books   numeric(18, 4);
BEGIN
  IF NEW.settlement_kind <> 'pay' OR NEW.pays_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT COALESCE(SUM(allocated_amount), 0),
         COALESCE(SUM(allocated_books_amount), 0)
    INTO v_alloc_amt, v_alloc_books
    FROM money_kernel.bill_settlements
   WHERE pays_id = NEW.pays_id
     AND settlement_kind = 'pay';

  SELECT amount, books_amount
    INTO v_pay_amt, v_pay_books
    FROM money_kernel.pays
   WHERE id = NEW.pays_id;

  IF v_alloc_amt > v_pay_amt THEN
    RAISE EXCEPTION
      'over-allocated pays %: allocated % > pays amount %',
      NEW.pays_id, v_alloc_amt, v_pay_amt;
  END IF;

  IF v_alloc_books > v_pay_books + 0.0001 THEN
    RAISE EXCEPTION
      'over-allocated pays %: books-allocated % > books-amount %',
      NEW.pays_id, v_alloc_books, v_pay_books;
  END IF;

  RETURN NEW;
END;
$$;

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
  v_to_lot_profile_id bigint;
  v_has_debits boolean;
  v_lock_bundle_ids bigint[];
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

  IF v_to_lot_id IS NOT NULL AND p_from_pot_id = v_to_lot_id THEN
    RAISE EXCEPTION 'invalid_arguments: from and to bundle must differ';
  END IF;

  v_has_debits := (p_bundle_debits IS NOT NULL AND jsonb_typeof(p_bundle_debits) = 'array' AND jsonb_array_length(p_bundle_debits) > 0);

  SELECT ARRAY[p_from_pot_id, v_to_lot_id] || COALESCE(
    (SELECT array_agg(DISTINCT (elem->>'cash_bundle_id')::bigint)
       FROM jsonb_array_elements(COALESCE(p_bundle_debits, '[]'::jsonb)) AS elem
      WHERE v_has_debits AND nullif(elem->>'cash_bundle_id', '') IS NOT NULL),
    '{}'::bigint[]
  ) INTO v_lock_bundle_ids;

  PERFORM money_kernel.fn_lock_cash_bundles(p_tenant_id, v_lock_bundle_ids);

  SELECT * INTO v_from_lot
    FROM money_kernel.cash_bundles
   WHERE id = p_from_pot_id AND tenant_id = p_tenant_id;
  IF v_from_lot.id IS NULL THEN
    RAISE EXCEPTION 'not_found: from bundle %', p_from_pot_id;
  END IF;
  IF v_from_lot.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: bundle % is closed', p_from_pot_id;
  END IF;

  IF v_to_lot_id IS NOT NULL THEN
    SELECT * INTO v_to_lot FROM money_kernel.cash_bundles WHERE id = v_to_lot_id;
    IF v_to_lot.id IS NULL THEN
      RAISE EXCEPTION 'not_found: to bundle %', v_to_lot_id;
    END IF;
    IF v_to_lot.closed_at IS NOT NULL THEN
      RAISE EXCEPTION 'invalid_state: bundle % is closed', v_to_lot_id;
    END IF;
    IF v_to_lot.tenant_id <> p_tenant_id THEN
      RAISE EXCEPTION 'invalid_arguments: to bundle must belong to tenant %', p_tenant_id;
    END IF;
    SELECT a.profile_id INTO v_to_lot_profile_id
      FROM money_kernel.cash_locations pt
      JOIN money_kernel.cashbooks a ON a.id = pt.cashbook_id
     WHERE pt.id = v_to_lot.cash_location_id;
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

  IF (p_bundle_debits IS NULL OR jsonb_typeof(p_bundle_debits) <> 'array' OR jsonb_array_length(p_bundle_debits) = 0)
     AND v_from_lot.amount < p_amount THEN
    RAISE EXCEPTION 'insufficient_balance: bundle % has %, payment is %',
      p_from_pot_id, v_from_lot.amount, p_amount;
  END IF;

  -- Set-based allocation validation (one join pass; first failure wins)
  SELECT x.err INTO v_err
    FROM (
      SELECT
        (a.elem->>'bill_id')::bigint AS bill_id,
        round((a.elem->>'amount')::numeric, 4) AS alloc_amt,
        CASE
          WHEN round((a.elem->>'amount')::numeric, 4) IS NULL
            OR round((a.elem->>'amount')::numeric, 4) <= 0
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
          WHEN v_to_lot_profile_id IS NOT NULL AND b.to_profile_id IS DISTINCT FROM v_to_lot_profile_id
            THEN format(
              'invalid_arguments: bill %s to_profile_id %s must match payee bundle profile %s',
              b.id, b.to_profile_id, v_to_lot_profile_id)
          WHEN b.currency_code <> v_from_lot.currency_code
            THEN format(
              'invalid_arguments: bill %s currency %s must match payer bundle %s',
              b.id, b.currency_code, v_from_lot.currency_code)
          WHEN v_to_lot_id IS NOT NULL AND b.currency_code <> v_to_lot.currency_code
            THEN format(
              'invalid_arguments: bill %s currency %s must match payee bundle %s',
              b.id, b.currency_code, v_to_lot.currency_code)
          WHEN round((a.elem->>'amount')::numeric, 4) > b.due_amount
            THEN format(
              'invalid_amount: allocation %s exceeds bill %s due %s',
              round((a.elem->>'amount')::numeric, 4), b.id, b.due_amount)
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

  SELECT COALESCE(SUM(round((a->>'amount')::numeric, 4)), 0) INTO v_sum_alloc
    FROM jsonb_array_elements(p_allocations) a;
  IF v_sum_alloc > round(p_amount, 4) THEN
    RAISE EXCEPTION 'invalid_amount: sum(allocations) % exceeds pays amount %',
      v_sum_alloc, p_amount;
  END IF;

  IF v_has_debits THEN
    SELECT COALESCE(SUM(
      round(round(nullif(elem->>'amount', '')::numeric, 4) * coalesce(nullif(cb.books_rate, 0), 1), 4)
    ), 0)
      INTO v_books
      FROM jsonb_array_elements(p_bundle_debits) elem
      LEFT JOIN money_kernel.cash_bundles cb
        ON cb.id = nullif(elem->>'cash_bundle_id', '')::bigint AND cb.tenant_id = p_tenant_id;
    IF v_books <= 0 THEN
      v_books := round(p_amount * v_books_rate, 4);
    ELSE
      v_books_rate := round(v_books / p_amount, 6);
    END IF;
  ELSE
    v_books := round(p_amount * v_books_rate, 4);
  END IF;

  -- Exact allocation books amount (zero drift when fully allocated)
  IF v_sum_alloc = round(p_amount, 4) THEN
    v_settle_books := v_books;
  ELSE
    v_settle_books := round(v_books * (v_sum_alloc / round(p_amount, 4)), 4);
  END IF;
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
      CASE WHEN v_has_debits THEN NULL ELSE v_books_rate END,
      p_payer_profile_id,
      v_from_lot.currency_code,
      p_amount
    );
  END IF;
  PERFORM money_kernel.fn_ensure_header_pay_bundle_lines(p_tenant_id, v_pays.id);
  PERFORM money_kernel.flush_deferred_pays();

  v_alloc_i := 0;
  FOR v_alloc IN SELECT * FROM jsonb_array_elements(p_allocations) LOOP
    v_alloc_i := v_alloc_i + 1;
    v_bill_id := (v_alloc->>'bill_id')::bigint;
    v_alloc_amt := round((v_alloc->>'amount')::numeric, 4);
    IF v_alloc_i = v_alloc_n THEN
      v_line_books := v_books_left;  -- absorb rounding residue
    ELSE
      v_line_books := round(v_settle_books * (v_alloc_amt / v_sum_alloc), 4);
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

CREATE OR REPLACE FUNCTION public.rpc_update_pays(
  p_tenant_id        bigint,
  p_pays_id          bigint,
  p_kind             text,
  p_from_pot_id      bigint,
  p_to_pot_id        bigint,
  p_amount           numeric,
  p_bill_id          bigint  DEFAULT NULL,
  p_meta             jsonb   DEFAULT '{}'::jsonb,
  p_refs             jsonb   DEFAULT '{}'::jsonb,
  p_idempotency_key  text    DEFAULT NULL,
  p_reason           text    DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_old             money_kernel.pays;
  v_new             money_kernel.pays;
  v_from_profile_id bigint;
  v_to_profile_id   bigint;
  v_req_hash        text;
  v_settle_cnt      int;
  v_bill_ids        bigint[];
  v_lot_ids         bigint[];
  v_meta            jsonb;
  v_res             jsonb;
  v_from_bal        numeric(18,4);
  v_to_bal          numeric(18,4);
  v_from_ccy        text;
  v_to_ccy          text;
BEGIN
  IF p_from_pot_id IS NOT NULL THEN
    SELECT cb.profile_id, b.currency_code
      INTO v_from_profile_id, v_from_ccy
      FROM money_kernel.cash_bundles b
      JOIN money_kernel.cash_locations loc ON loc.id = b.cash_location_id
      JOIN money_kernel.cashbooks cb ON cb.id = loc.cashbook_id
     WHERE b.id = p_from_pot_id AND b.tenant_id = p_tenant_id;
  END IF;
  IF p_to_pot_id IS NOT NULL THEN
    SELECT cb.profile_id, b.currency_code
      INTO v_to_profile_id, v_to_ccy
      FROM money_kernel.cash_bundles b
      JOIN money_kernel.cash_locations loc ON loc.id = b.cash_location_id
      JOIN money_kernel.cashbooks cb ON cb.id = loc.cashbook_id
     WHERE b.id = p_to_pot_id AND b.tenant_id = p_tenant_id;
  END IF;

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'pay', v_from_profile_id);

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_amount: must be > 0';
  END IF;
  IF p_kind NOT IN ('deposit', 'withdrawal', 'transfer', 'payment') THEN
    RAISE EXCEPTION 'invalid_arguments: unknown kind %', p_kind;
  END IF;

  v_req_hash := md5(jsonb_build_object(
    'pays_id', p_pays_id,
    'kind', p_kind,
    'from_pot_id', p_from_pot_id,
    'to_pot_id', p_to_pot_id,
    'amount', round(p_amount, 4),
    'bill_id', p_bill_id,
    'meta', COALESCE(p_meta, '{}'::jsonb),
    'refs', COALESCE(p_refs, '{}'::jsonb),
    'reason', p_reason
  )::text);

  -- Idempotency check at very top before checking old pays state (handles timeout retries)
  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_new
      FROM money_kernel.pays
     WHERE tenant_id = p_tenant_id
       AND idempotency_key = p_idempotency_key
       AND status = 'posted';
    IF FOUND THEN
      IF (v_new.meta ->> 'replaces_pays_id')::bigint IS DISTINCT FROM p_pays_id
         OR (v_new.meta ->> 'update_request_hash') IS DISTINCT FROM v_req_hash THEN
        RAISE EXCEPTION 'idempotency_conflict: key % used for different rpc_update_pays parameters', p_idempotency_key;
      END IF;
      SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_new.from_cash_bundle_id;
      SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_new.to_cash_bundle_id;
      RETURN jsonb_build_object(
        'voided_pays_id', p_pays_id,
        'new_pays_id', v_new.id,
        'pays_id', v_new.id,
        'kind', v_new.kind,
        'amount', v_new.amount,
        'currency_code', v_new.currency_code,
        'from_cash_bundle_id', v_new.from_cash_bundle_id,
        'to_cash_bundle_id', v_new.to_cash_bundle_id,
        'from_balance_after', v_from_bal,
        'to_balance_after', v_to_bal,
        'status', v_new.status,
        'idempotent', true
      );
    END IF;
  END IF;

  SELECT * INTO v_old
    FROM money_kernel.pays
   WHERE id = p_pays_id AND tenant_id = p_tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: pays % in tenant %', p_pays_id, p_tenant_id;
  END IF;
  IF v_old.status <> 'posted' THEN
    RAISE EXCEPTION 'invalid_state: pays % is %, cannot update', p_pays_id, v_old.status;
  END IF;

  SELECT count(*)::int INTO v_settle_cnt
    FROM money_kernel.bill_settlements
   WHERE tenant_id = p_tenant_id AND pays_id = p_pays_id;
  IF v_settle_cnt > 1 THEN
    RAISE EXCEPTION 'invalid_state: cannot update pays % with % multiple settlements', p_pays_id, v_settle_cnt;
  END IF;

  -- Global lock order: bills -> cash_bundles -> pays
  SELECT COALESCE(array_agg(x ORDER BY x), '{}')
    INTO v_bill_ids
    FROM (
      SELECT bill_id AS x FROM money_kernel.bill_settlements WHERE tenant_id = p_tenant_id AND pays_id = p_pays_id
      UNION
      SELECT p_bill_id AS x WHERE p_bill_id IS NOT NULL
    ) s;
  IF cardinality(v_bill_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.bills WHERE tenant_id = p_tenant_id AND id = ANY(v_bill_ids) ORDER BY id FOR UPDATE;
  END IF;

  SELECT COALESCE(array_agg(x ORDER BY x), '{}')
    INTO v_lot_ids
    FROM (
      SELECT unnest(ARRAY[v_old.from_cash_bundle_id, v_old.to_cash_bundle_id, p_from_pot_id, p_to_pot_id]) AS x
      UNION
      SELECT pll.cash_bundle_id AS x FROM money_kernel.pay_bundle_lines pll WHERE pll.tenant_id = p_tenant_id AND pll.pay_id = p_pays_id
    ) s
   WHERE x IS NOT NULL;
  PERFORM money_kernel.fn_lock_cash_bundles(p_tenant_id, v_lot_ids);

  PERFORM 1 FROM money_kernel.pays WHERE id = p_pays_id AND tenant_id = p_tenant_id FOR UPDATE;

  -- Step 1: Void old pays & flush deferred trigger so refunded funds are immediately available
  PERFORM public.rpc_void_pays(p_tenant_id, p_pays_id, COALESCE(p_reason, 'replaced by rpc_update_pays'));

  -- Step 2: Dispatch to target write RPC
  v_meta := COALESCE(p_meta, '{}'::jsonb) || jsonb_build_object(
    'replaces_pays_id', p_pays_id,
    'update_request_hash', v_req_hash,
    'update_reason', p_reason
  );

  IF p_kind = 'deposit' THEN
    IF v_to_profile_id IS NULL THEN
      RAISE EXCEPTION 'not_found: to_pot_id %', p_to_pot_id;
    END IF;
    v_res := public.rpc_deposit(
      p_tenant_id, v_to_profile_id, p_amount, COALESCE(v_to_ccy, 'BDT'),
      p_to_pot_id, v_meta, p_idempotency_key
    );
  ELSIF p_kind = 'withdrawal' THEN
    IF v_from_profile_id IS NULL THEN
      RAISE EXCEPTION 'not_found: from_pot_id %', p_from_pot_id;
    END IF;
    v_res := public.rpc_withdraw(
      p_tenant_id, v_from_profile_id, p_amount, COALESCE(v_from_ccy, 'BDT'),
      p_from_pot_id, v_meta, p_idempotency_key
    );
  ELSIF p_kind = 'transfer' THEN
    IF v_from_profile_id = v_to_profile_id THEN
      v_res := public.rpc_transfer_same_profile(
        p_tenant_id, p_from_pot_id, p_to_pot_id, p_amount, v_meta, p_idempotency_key
      );
    ELSE
      v_res := public.rpc_transfer_p2p(
        p_tenant_id, p_from_pot_id, p_to_pot_id, p_amount, v_meta, p_idempotency_key
      );
    END IF;
  ELSE
    IF p_bill_id IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: bill_id required for payment';
    END IF;
    IF v_from_profile_id IS NULL THEN
      RAISE EXCEPTION 'not_found: from_pot_id %', p_from_pot_id;
    END IF;
    v_res := public.rpc_pay_bills(
      p_tenant_id,
      v_from_profile_id,
      p_from_pot_id,
      p_amount,
      jsonb_build_array(jsonb_build_object('bill_id', p_bill_id, 'amount', p_amount)),
      p_to_pot_id,
      NULL,
      v_meta,
      p_idempotency_key
    );
  END IF;

  RETURN jsonb_build_object(
    'voided_pays_id', p_pays_id,
    'new_pays_id', (v_res ->> 'pays_id')::bigint,
    'pays_id', (v_res ->> 'pays_id')::bigint,
    'kind', p_kind,
    'amount', p_amount,
    'from_cash_bundle_id', p_from_pot_id,
    'to_cash_bundle_id', p_to_pot_id,
    'bill_id', p_bill_id,
    'status', 'posted',
    'idempotent', false,
    'dispatch', v_res
  );
END;
$$;
