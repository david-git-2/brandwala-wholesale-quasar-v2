-- IAS 21 FX Audit Fixes:
-- 1. rpc_pay_bills: use weighted settlement rate when auto-provisioning AR payee bundle on multi-lot payments
-- 2. rpc_apply_document_settlement: prefer booking_exchange_rate, pass invoice_date to rate lookup, record IAS 21 FX columns
-- 3. rpc_void_pays: recompute bills.meta->>'books_exchange_rate' from remaining settlements or revert to booking_exchange_rate
-- 4. rpc_fx_unrealized_revaluation: exclude future-dated bills (invoice_date > p_as_of_date)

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
  v_booking_rate numeric(15,6);
  v_settle_rate  numeric(15,6);
  v_booking_books numeric(18,4);
  v_fx_delta      numeric(18,4);
  v_is_ar_bill    boolean;
  v_base_ccy      text := 'BDT';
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
        CASE
          WHEN v_bill_ccy = v_from_ccy THEN
            CASE
              WHEN v_has_debits AND v_expected_books > 0 AND round(p_amount, 4) > 0
                THEN round(v_expected_books / round(p_amount, 4), 6)
              ELSE v_books_rate
            END
          ELSE NULL
        END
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
       OR v_pays.books_amount <> v_books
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
    SELECT * INTO v_bill
      FROM money_kernel.bills
     WHERE id = v_bill_id AND tenant_id = p_tenant_id;

    IF upper(btrim(coalesce(v_bill.currency_code, v_base_ccy))) = v_base_ccy THEN
      v_booking_rate := 1;
      v_settle_rate  := 1;
      v_fx_delta     := 0;
    ELSE
      v_booking_rate := COALESCE(
        NULLIF(v_bill.meta->>'booking_exchange_rate', '')::numeric,
        NULLIF(v_bill.meta->>'books_exchange_rate', '')::numeric
      );
      IF v_booking_rate IS NULL OR v_booking_rate <= 0 THEN
        BEGIN
          v_booking_rate := money_kernel.fn_resolve_books_rate(
            p_tenant_id, v_bill.currency_code, false, NULL, v_bill.invoice_date
          );
        EXCEPTION WHEN OTHERS THEN
          v_booking_rate := v_books_rate;
        END;
      END IF;
      v_settle_rate := CASE
        WHEN v_alloc_amt > 0 THEN round(v_line_books / v_alloc_amt, 6)
        ELSE v_books_rate
      END;
      v_booking_books := round(v_alloc_amt * v_booking_rate, 4);
      SELECT EXISTS (
        SELECT 1
          FROM public.profiles pr
         WHERE pr.id = v_bill.to_profile_id
           AND pr.tenant_id = p_tenant_id
           AND pr.profile_type = 'tenant'::public.profile_party_type
      ) INTO v_is_ar_bill;
      IF v_is_ar_bill THEN
        -- AR (Receivable): higher settlement rate = more BDT received = FX Gain (+)
        v_fx_delta := v_line_books - v_booking_books;
      ELSE
        -- AP (Payable): higher settlement rate = more BDT paid = FX Loss (-)
        v_fx_delta := v_booking_books - v_line_books;
      END IF;
    END IF;

    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, source_bill_id,
      allocated_amount, allocated_books_amount,
      booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt
    ) VALUES (
      p_tenant_id, v_bill_id, 'pay', v_pays.id, NULL,
      v_alloc_amt, v_line_books,
      v_booking_rate, v_settle_rate, v_fx_delta
    ) RETURNING * INTO v_settlement;

    IF v_alloc_amt > 0 AND v_line_books > 0 THEN
      UPDATE money_kernel.bills b
      SET meta = COALESCE(b.meta, '{}'::jsonb)
        || CASE
             WHEN NOT (COALESCE(b.meta, '{}'::jsonb) ? 'booking_exchange_rate') AND v_booking_rate IS NOT NULL
               THEN jsonb_build_object('booking_exchange_rate', v_booking_rate)
             ELSE '{}'::jsonb
           END
        || jsonb_build_object(
        'books_exchange_rate',
        (
          SELECT round(SUM(bs2.allocated_books_amount) / NULLIF(SUM(bs2.allocated_amount), 0), 6)
          FROM money_kernel.bill_settlements bs2
          LEFT JOIN money_kernel.pays p2 ON p2.id = bs2.pays_id
          WHERE bs2.bill_id = b.id
            AND bs2.tenant_id = b.tenant_id
            AND (bs2.pays_id IS NULL OR p2.status <> 'voided')
            AND bs2.allocated_books_amount > 0
            AND bs2.allocated_amount > 0
        )
      )
      WHERE b.id = v_bill_id
        AND b.tenant_id = p_tenant_id
        AND upper(btrim(coalesce(b.currency_code, 'BDT'))) <> 'BDT';
    END IF;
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

CREATE OR REPLACE FUNCTION public.rpc_apply_document_settlement(
  p_tenant_id       bigint,
  p_source_bill_id  bigint,
  p_target_bill_id  bigint,
  p_amount          numeric,
  p_idempotency_key text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_rate numeric(15,6);
  v_exchange_rate numeric(15,6);
  v_source bills;
  v_target bills;
  v_settle bill_settlements;
  v_amt    numeric(18,4);
  v_first       bigint;
  v_second      bigint;
  v_alloc_books   numeric(18,4);
  v_base_ccy      text;
  v_booking_rate  numeric(15,6);
  v_cn_rate       numeric(15,6);
  v_booking_books numeric(18,4);
  v_fx_delta      numeric(18,4) := 0;
  v_is_ar_bill    boolean := false;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id);

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_amount: must be > 0';
  END IF;
  IF p_source_bill_id = p_target_bill_id THEN
    RAISE EXCEPTION 'invalid_arguments: source and target must differ';
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_settle FROM money_kernel.bill_settlements
     WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key;
    IF FOUND THEN
      IF v_settle.settlement_kind <> 'document'
         OR v_settle.bill_id <> p_target_bill_id
         OR v_settle.source_bill_id <> p_source_bill_id
         OR v_settle.allocated_amount <> round(p_amount, 4) THEN
        RAISE EXCEPTION 'idempotency_conflict: key %', p_idempotency_key;
      END IF;
      RETURN jsonb_build_object(
        'settlement_id', v_settle.id,
        'source_bill_id', p_source_bill_id,
        'target_bill_id', p_target_bill_id,
        'allocated_amount', v_settle.allocated_amount,
        'idempotent', true
      );
    END IF;
  END IF;

  v_amt := round(p_amount, 4);
  IF p_source_bill_id < p_target_bill_id THEN
    v_first := p_source_bill_id; v_second := p_target_bill_id;
  ELSE
    v_first := p_target_bill_id; v_second := p_source_bill_id;
  END IF;
  PERFORM 1 FROM money_kernel.bills
   WHERE tenant_id = p_tenant_id AND id = ANY(ARRAY[v_first, v_second])
   ORDER BY id
   FOR UPDATE;

  SELECT * INTO v_source FROM money_kernel.bills WHERE id = p_source_bill_id;
  SELECT * INTO v_target FROM money_kernel.bills WHERE id = p_target_bill_id;
  IF v_source.id IS NULL OR v_target.id IS NULL THEN
    RAISE EXCEPTION 'not_found: bill';
  END IF;
  IF v_source.kind <> 'credit_note' THEN
    RAISE EXCEPTION 'invalid_arguments: source must be credit_note, got %', v_source.kind;
  END IF;
  IF v_target.kind = 'credit_note' THEN
    RAISE EXCEPTION 'invalid_arguments: cannot apply credit_note onto another credit_note';
  END IF;
  IF v_source.status IN ('draft','voided') OR v_target.status IN ('draft','voided') THEN
    RAISE EXCEPTION 'invalid_state: both bills must be live (issued/partial/paid/written_off)';
  END IF;
  IF v_source.currency_code <> v_target.currency_code THEN
    RAISE EXCEPTION 'invalid_arguments: currency mismatch';
  END IF;
  -- I29: CN parties are swap of obligation; target must be same pair (payer/payee)
  IF v_target.from_profile_id IS DISTINCT FROM v_source.to_profile_id
     OR v_target.to_profile_id IS DISTINCT FROM v_source.from_profile_id THEN
    RAISE EXCEPTION
      'invalid_arguments: document apply requires target.from=source.to and target.to=source.from';
  END IF;
  IF v_amt > v_target.due_amount THEN
    RAISE EXCEPTION 'invalid_amount: % exceeds target due %', v_amt, v_target.due_amount;
  END IF;
  IF v_amt > v_source.due_amount THEN
    RAISE EXCEPTION 'invalid_amount: % exceeds credit remaining %', v_amt, v_source.due_amount;
  END IF;

  v_base_ccy := upper(coalesce(nullif(btrim(public.resolve_tenant_base_currency_code(p_tenant_id)), ''), 'BDT'));
  IF upper(btrim(v_target.currency_code)) = v_base_ccy THEN
    v_booking_rate := 1;
    v_cn_rate      := 1;
    v_alloc_books  := v_amt;
    v_fx_delta     := 0;
  ELSE
    v_booking_rate := coalesce(
      nullif(v_target.meta->>'booking_exchange_rate', '')::numeric,
      nullif(v_target.meta->>'books_exchange_rate', '')::numeric
    );
    IF v_booking_rate IS NULL OR v_booking_rate <= 0 THEN
      BEGIN
        v_booking_rate := money_kernel.fn_resolve_books_rate(
          p_tenant_id, v_target.currency_code, false, NULL, v_target.invoice_date
        );
      EXCEPTION WHEN OTHERS THEN
        v_booking_rate := 1;
      END;
    END IF;
    v_cn_rate := coalesce(
      nullif(v_source.meta->>'booking_exchange_rate', '')::numeric,
      nullif(v_source.meta->>'books_exchange_rate', '')::numeric,
      v_booking_rate
    );
    IF v_cn_rate IS NULL OR v_cn_rate <= 0 THEN
      v_cn_rate := v_booking_rate;
    END IF;
    v_alloc_books   := round(v_amt * v_cn_rate, 4);
    v_booking_books := round(v_amt * v_booking_rate, 4);
    SELECT EXISTS (
      SELECT 1
        FROM public.profiles pr
       WHERE pr.id = v_target.to_profile_id
         AND pr.tenant_id = p_tenant_id
         AND pr.profile_type = 'tenant'::public.profile_party_type
    ) INTO v_is_ar_bill;
    IF v_is_ar_bill THEN
      v_fx_delta := v_alloc_books - v_booking_books;
    ELSE
      v_fx_delta := v_booking_books - v_alloc_books;
    END IF;
  END IF;

  BEGIN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, source_bill_id,
      allocated_amount, allocated_books_amount,
      booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt,
      idempotency_key
    ) VALUES (
      p_tenant_id, p_target_bill_id, 'document', NULL, p_source_bill_id,
      v_amt, v_alloc_books,
      v_booking_rate, v_cn_rate, v_fx_delta,
      p_idempotency_key
    ) RETURNING * INTO v_settle;
  EXCEPTION WHEN unique_violation THEN
    SELECT * INTO v_settle FROM money_kernel.bill_settlements
     WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key;
    IF NOT FOUND THEN RAISE; END IF;
    IF v_settle.settlement_kind <> 'document'
       OR v_settle.bill_id <> p_target_bill_id
       OR v_settle.source_bill_id <> p_source_bill_id
       OR v_settle.allocated_amount <> v_amt THEN
      RAISE EXCEPTION 'idempotency_conflict: key %', p_idempotency_key;
    END IF;
    RETURN jsonb_build_object(
      'settlement_id', v_settle.id,
      'source_bill_id', p_source_bill_id,
      'target_bill_id', p_target_bill_id,
      'allocated_amount', v_settle.allocated_amount,
      'idempotent', true
    );
  END;

  RETURN jsonb_build_object(
    'settlement_id', v_settle.id,
    'source_bill_id', p_source_bill_id,
    'target_bill_id', p_target_bill_id,
    'allocated_amount', v_amt,
    'idempotent', false
  );
END;
$$;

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
  v_credit_short money_kernel.pay_bundle_lines%ROWTYPE;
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

  IF v_pays.meta ? 'reverted_at' THEN
    RAISE EXCEPTION 'invalid_state: pays % has already been reverted', p_pays_id;
  END IF;
  IF v_pays.refs ? 'reverses_pays_id' THEN
    RAISE EXCEPTION 'invalid_state: cannot void reversal pays %', p_pays_id;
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

  IF v_pays.meta ? 'reverted_at' THEN
    RAISE EXCEPTION 'invalid_state: pays % has already been reverted', p_pays_id;
  END IF;
  IF v_pays.refs ? 'reverses_pays_id' THEN
    RAISE EXCEPTION 'invalid_state: cannot void reversal pays %', p_pays_id;
  END IF;

  -- Void apply subtracts credit line amounts; fail early if a lot cannot cover one
  SELECT pll.* INTO v_credit_short
    FROM money_kernel.pay_bundle_lines pll
    JOIN money_kernel.cash_bundles cb
      ON cb.id = pll.cash_bundle_id AND cb.tenant_id = pll.tenant_id
   WHERE pll.tenant_id = p_tenant_id
     AND pll.pay_id = p_pays_id
     AND pll.direction = 'credit'
     AND cb.amount < pll.amount
   ORDER BY pll.id
   LIMIT 1;
  IF FOUND THEN
    SELECT amount INTO v_to_bal FROM money_kernel.cash_bundles WHERE id = v_credit_short.cash_bundle_id;
    RAISE EXCEPTION
      'insufficient_balance: cannot void pays %; to_pot % has % but reverse needs %',
      p_pays_id, v_credit_short.cash_bundle_id, v_to_bal, v_credit_short.amount;
  END IF;

  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_settlements
   WHERE pays_id = p_pays_id AND settlement_kind = 'pay';

  -- IAS 21: Recompute books_exchange_rate on affected foreign bills from remaining active
  -- settlements, or revert to immutable booking_exchange_rate when no settlements remain.
  IF cardinality(v_bill_ids) > 0 THEN
    UPDATE money_kernel.bills b
       SET meta = COALESCE(b.meta, '{}'::jsonb) || jsonb_build_object(
             'books_exchange_rate',
             COALESCE(
               (
                 SELECT round(SUM(bs2.allocated_books_amount) / NULLIF(SUM(bs2.allocated_amount), 0), 6)
                   FROM money_kernel.bill_settlements bs2
                   LEFT JOIN money_kernel.pays p2 ON p2.id = bs2.pays_id
                  WHERE bs2.bill_id = b.id
                    AND bs2.tenant_id = b.tenant_id
                    AND (bs2.pays_id IS NULL OR p2.status <> 'voided')
                    AND bs2.allocated_books_amount > 0
                    AND bs2.allocated_amount > 0
               ),
               NULLIF(b.meta->>'booking_exchange_rate', '')::numeric,
               NULLIF(b.meta->>'books_exchange_rate', '')::numeric
             )
           )
     WHERE b.id = ANY(v_bill_ids)
       AND b.tenant_id = p_tenant_id
       AND upper(btrim(coalesce(b.currency_code, 'BDT'))) <> 'BDT'
       AND (
         (b.meta ? 'booking_exchange_rate')
         OR (b.meta ? 'books_exchange_rate')
       );
  END IF;

  UPDATE money_kernel.pays
     SET status = 'voided',
         voided_at = now(),
         voided_by = auth.uid(),
         updated_at = now(),
         meta = COALESCE(meta, '{}'::jsonb)
                || jsonb_build_object('void_reason', p_reason)
                || CASE
                     WHEN EXISTS (
                       SELECT 1
                         FROM money_kernel.pay_bundle_lines pll
                         JOIN money_kernel.cash_bundles cb ON cb.id = pll.cash_bundle_id
                        WHERE pll.tenant_id = p_tenant_id
                          AND pll.pay_id = p_pays_id
                          AND pll.direction = 'debit'
                          AND cb.closed_at IS NOT NULL
                     ) THEN jsonb_build_object('reopened_by_pay_id', p_pays_id)
                     ELSE '{}'::jsonb
                   END
   WHERE id = p_pays_id;

  SET CONSTRAINTS money_kernel.trg_pays_apply IMMEDIATE;
  SET CONSTRAINTS money_kernel.trg_pays_apply DEFERRED;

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

CREATE OR REPLACE FUNCTION public.rpc_fx_unrealized_revaluation(
  p_tenant_id  bigint,
  p_as_of_date date DEFAULT CURRENT_DATE
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_as_of          date := COALESCE(p_as_of_date, CURRENT_DATE);
  v_base_ccy       text;
  v_open_bills     jsonb := '[]'::jsonb;
  v_open_bundles   jsonb := '[]'::jsonb;
  v_ar_unr         numeric(18, 4) := 0;
  v_ap_unr         numeric(18, 4) := 0;
  v_cash_unr       numeric(18, 4) := 0;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  v_base_ccy := upper(COALESCE(NULLIF(btrim(public.resolve_tenant_base_currency_code(p_tenant_id)), ''), 'BDT'));

  WITH bill_positions AS (
    SELECT
      b.id AS bill_id,
      b.invoice_no,
      b.kind,
      b.status,
      b.invoice_date,
      upper(btrim(b.currency_code)) AS currency_code,
      b.due_amount AS open_txn_amount,
      CASE
        WHEN pr_to.profile_type = 'tenant'::public.profile_party_type THEN 'ar'
        ELSE 'ap'
      END AS position_type,
      COALESCE(
        NULLIF(b.meta->>'booking_exchange_rate', '')::numeric,
        NULLIF(b.meta->>'books_exchange_rate', '')::numeric,
        (
          SELECT r.rate
            FROM public.books_exchange_rates r
           WHERE r.tenant_id = p_tenant_id
             AND upper(r.quote_currency_code) = upper(btrim(b.currency_code))
             AND upper(r.base_currency_code) = v_base_ccy
             AND (r.rate_date IS NULL OR r.rate_date <= b.invoice_date)
           ORDER BY r.rate_date DESC NULLS LAST, r.id DESC
           LIMIT 1
        )
      ) AS booking_rate,
      (
        SELECT r.rate
          FROM public.books_exchange_rates r
         WHERE r.tenant_id = p_tenant_id
           AND upper(r.quote_currency_code) = upper(btrim(b.currency_code))
           AND upper(r.base_currency_code) = v_base_ccy
           AND (r.rate_date IS NULL OR r.rate_date <= v_as_of)
         ORDER BY r.rate_date DESC NULLS LAST, r.id DESC
         LIMIT 1
      ) AS closing_rate
    FROM money_kernel.bills b
    LEFT JOIN public.profiles pr_to
      ON pr_to.id = b.to_profile_id AND pr_to.tenant_id = b.tenant_id
    WHERE b.tenant_id = p_tenant_id
      AND b.status IN ('issued', 'partial')
      AND b.due_amount > 0
      AND (b.invoice_date IS NULL OR b.invoice_date <= v_as_of)
      AND upper(btrim(b.currency_code)) <> v_base_ccy
  ),
  bill_calc AS (
    SELECT
      bp.*,
      round(bp.open_txn_amount * bp.booking_rate, 4) AS carrying_books_amount,
      round(bp.open_txn_amount * bp.closing_rate, 4) AS revalued_books_amount,
      CASE
        WHEN bp.booking_rate IS NULL OR bp.closing_rate IS NULL THEN NULL
        WHEN bp.position_type = 'ar'
          THEN round(bp.open_txn_amount * bp.closing_rate, 4) - round(bp.open_txn_amount * bp.booking_rate, 4)
        ELSE
          round(bp.open_txn_amount * bp.booking_rate, 4) - round(bp.open_txn_amount * bp.closing_rate, 4)
      END AS unrealized_fx_gain_loss_bdt
    FROM bill_positions bp
  )
  SELECT
    COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'bill_id', bill_id,
          'invoice_no', invoice_no,
          'kind', kind,
          'status', status,
          'invoice_date', invoice_date,
          'position_type', position_type,
          'currency_code', currency_code,
          'open_txn_amount', open_txn_amount,
          'booking_rate', booking_rate,
          'closing_rate', closing_rate,
          'carrying_books_amount', carrying_books_amount,
          'revalued_books_amount', revalued_books_amount,
          'unrealized_fx_gain_loss_bdt', unrealized_fx_gain_loss_bdt
        )
        ORDER BY bill_id
      ),
      '[]'::jsonb
    ),
    COALESCE(SUM(unrealized_fx_gain_loss_bdt) FILTER (WHERE position_type = 'ar'), 0),
    COALESCE(SUM(unrealized_fx_gain_loss_bdt) FILTER (WHERE position_type = 'ap'), 0)
  INTO v_open_bills, v_ar_unr, v_ap_unr
  FROM bill_calc;

  WITH cash_positions AS (
    SELECT
      cb.id AS cash_bundle_id,
      a.profile_id,
      upper(btrim(cb.currency_code)) AS currency_code,
      cb.amount AS open_txn_amount,
      cb.books_rate AS booking_rate,
      (
        SELECT r.rate
          FROM public.books_exchange_rates r
         WHERE r.tenant_id = p_tenant_id
           AND upper(r.quote_currency_code) = upper(btrim(cb.currency_code))
           AND upper(r.base_currency_code) = v_base_ccy
           AND (r.rate_date IS NULL OR r.rate_date <= v_as_of)
         ORDER BY r.rate_date DESC NULLS LAST, r.id DESC
         LIMIT 1
      ) AS closing_rate
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations loc ON loc.id = cb.cash_location_id
    JOIN money_kernel.cashbooks a ON a.id = loc.cashbook_id
    JOIN public.profiles pr
      ON pr.id = a.profile_id
     AND pr.tenant_id = a.tenant_id
     AND pr.profile_type = 'tenant'::public.profile_party_type
    WHERE cb.tenant_id = p_tenant_id
      AND cb.closed_at IS NULL
      AND cb.amount > 0
      AND upper(btrim(cb.currency_code)) <> v_base_ccy
  ),
  cash_calc AS (
    SELECT
      cp.*,
      round(cp.open_txn_amount * cp.booking_rate, 4) AS carrying_books_amount,
      round(cp.open_txn_amount * cp.closing_rate, 4) AS revalued_books_amount,
      CASE
        WHEN cp.closing_rate IS NULL THEN NULL
        ELSE round(cp.open_txn_amount * cp.closing_rate, 4) - round(cp.open_txn_amount * cp.booking_rate, 4)
      END AS unrealized_fx_gain_loss_bdt
    FROM cash_positions cp
  )
  SELECT
    COALESCE(
      jsonb_agg(
        jsonb_build_object(
          'cash_bundle_id', cash_bundle_id,
          'profile_id', profile_id,
          'currency_code', currency_code,
          'open_txn_amount', open_txn_amount,
          'booking_rate', booking_rate,
          'closing_rate', closing_rate,
          'carrying_books_amount', carrying_books_amount,
          'revalued_books_amount', revalued_books_amount,
          'unrealized_fx_gain_loss_bdt', unrealized_fx_gain_loss_bdt
        )
        ORDER BY cash_bundle_id
      ),
      '[]'::jsonb
    ),
    COALESCE(SUM(unrealized_fx_gain_loss_bdt), 0)
  INTO v_open_bundles, v_cash_unr
  FROM cash_calc;

  RETURN jsonb_build_object(
    'as_of_date', v_as_of,
    'base_currency_code', v_base_ccy,
    'open_bills', v_open_bills,
    'open_cash_bundles', v_open_bundles,
    'total_ar_unrealized_bdt', v_ar_unr,
    'total_ap_unrealized_bdt', v_ap_unr,
    'total_cash_unrealized_bdt', v_cash_unr,
    'net_unrealized_fx_gain_loss_bdt', v_ar_unr + v_ap_unr + v_cash_unr
  );
END;
$$;
