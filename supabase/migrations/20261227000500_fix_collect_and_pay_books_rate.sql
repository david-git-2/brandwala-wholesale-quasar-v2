-- Propagate p_books_rate / payer bundle books_rate when auto-provisioning cash bundles in rpc_pay_bills and rpc_collect_and_pay_bills.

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
  v_expected_books numeric(18,4);
  v_from_ccy text;
  v_bill_ccy text;
BEGIN

  v_exchange_rate := 1;
  PERFORM public.assert_kernel_money_access(p_tenant_id);

  SELECT coalesce(nullif(cb.books_rate, 0), 1::numeric(15, 6)),
         upper(btrim(cb.currency_code))
    INTO v_books_rate, v_from_ccy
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
  -- [CORRECTED: was kind+amount only → also pots, books_rate/bundle_debits, allocations]
  v_has_debits := (p_bundle_debits IS NOT NULL AND jsonb_typeof(p_bundle_debits) = 'array' AND jsonb_array_length(p_bundle_debits) > 0);
  IF v_has_debits THEN
    SELECT COALESCE(SUM(
      round(round(nullif(elem->>'amount', '')::numeric, 4) * coalesce(nullif(cb.books_rate, 0), 1), 4)
    ), 0)
      INTO v_expected_books
      FROM jsonb_array_elements(p_bundle_debits) elem
      LEFT JOIN money_kernel.cash_bundles cb
        ON cb.id = nullif(elem->>'cash_bundle_id', '')::bigint AND cb.tenant_id = p_tenant_id;
    IF v_expected_books <= 0 THEN
      v_expected_books := round(p_amount * v_books_rate, 4);
    END IF;
  ELSE
    v_expected_books := round(p_amount * v_books_rate, 4);
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_pays FROM money_kernel.pays
     WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key
       AND status = 'posted';
    IF FOUND THEN
      IF v_pays.kind <> 'payment'
         OR v_pays.amount <> p_amount
         OR v_pays.from_cash_bundle_id IS DISTINCT FROM p_from_pot_id
         OR (p_to_pot_id IS NOT NULL AND v_pays.to_cash_bundle_id IS DISTINCT FROM p_to_pot_id)
         OR v_pays.books_amount <> v_expected_books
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
    SELECT b.to_profile_id, coalesce(pr.cashbook_enabled, false), upper(btrim(b.currency_code))
      INTO v_payee_profile_id, v_payee_cashbook_enabled, v_bill_ccy
      FROM money_kernel.bills b
      JOIN public.profiles pr
        ON pr.id = b.to_profile_id AND pr.tenant_id = b.tenant_id
     WHERE b.tenant_id = p_tenant_id AND b.id = v_bill_ids[1];
    IF v_payee_cashbook_enabled THEN
      v_to_lot_id := public.fn_provision_kernel_cashbook_currency(
        p_tenant_id,
        v_payee_profile_id,
        v_bill_ccy,
        'main',
        CASE WHEN v_bill_ccy = v_from_ccy THEN v_books_rate ELSE NULL END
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
      money_kernel.fn_tenant_payment_date(p_tenant_id), 'posted', p_idempotency_key,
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

CREATE OR REPLACE FUNCTION public.rpc_collect_and_pay_bills(
  p_tenant_id         bigint,
  p_payer_profile_id  bigint,
  p_amount            numeric,
  p_allocations       jsonb,
  p_currency_code     text DEFAULT 'BDT',
  p_from_pot_id       bigint DEFAULT NULL,
  p_to_pot_id         bigint DEFAULT NULL,
  p_bundle_debits     jsonb DEFAULT NULL,
  p_meta              jsonb DEFAULT '{}'::jsonb,
  p_collect_meta      jsonb DEFAULT '{}'::jsonb,
  p_idempotency_key   text DEFAULT NULL,
  p_deposit_amount    numeric DEFAULT NULL,
  p_location_code     text DEFAULT NULL,
  p_books_rate        numeric DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_ccy          text;
  v_lot_id       bigint;
  v_deposit      jsonb;
  v_pay          jsonb;
  v_collect_key  text;
  v_deposit_amt  numeric;
  v_loc_code     text;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'deposit');

  v_ccy := upper(btrim(coalesce(p_currency_code, 'BDT')));
  v_deposit_amt := coalesce(p_deposit_amount, p_amount);
  v_loc_code := nullif(btrim(coalesce(p_location_code, '')), '');
  v_lot_id := p_from_pot_id;

  IF v_lot_id IS NULL AND v_loc_code IS NULL THEN
    v_lot_id := public.fn_provision_kernel_cashbook_currency(
      p_tenant_id, p_payer_profile_id, v_ccy, 'main', p_books_rate
    );
    IF v_lot_id IS NULL THEN
      RAISE EXCEPTION 'not_found: customer cash bundle for %', v_ccy;
    END IF;
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    v_collect_key := p_idempotency_key || '-collect';
  END IF;

  v_deposit := public.rpc_deposit(
    p_tenant_id,
    p_payer_profile_id,
    v_deposit_amt,
    v_ccy,
    v_lot_id,
    coalesce(p_collect_meta, '{}'::jsonb),
    v_collect_key,
    p_books_rate,
    v_loc_code
  );

  v_lot_id := coalesce((v_deposit ->> 'cash_bundle_id')::bigint, v_lot_id);

  v_pay := public.rpc_pay_bills(
    p_tenant_id,
    p_payer_profile_id,
    v_lot_id,
    p_amount,
    p_allocations,
    p_to_pot_id,
    p_bundle_debits,
    coalesce(p_meta, '{}'::jsonb),
    p_idempotency_key
  );

  RETURN v_pay || jsonb_build_object(
    'deposit_pays_id', (v_deposit ->> 'pays_id')::bigint,
    'deposit_idempotent', coalesce((v_deposit ->> 'idempotent')::boolean, false),
    'cash_bundle_id', v_lot_id
  );
END;
$$;
