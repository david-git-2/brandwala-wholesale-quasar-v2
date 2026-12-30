-- IAS 21 (IFRS) — Foreign Currency & FX Gain/Loss Compliance
-- 1. Adds booking_books_rate, settlement_books_rate, fx_realized_gain_loss_bdt to money_kernel.bill_settlements.
-- 2. Guards booking_exchange_rate immutability on issued money_kernel.bills.
-- 3. Adds p_as_of_date to money_kernel.fn_resolve_books_rate (excludes future-dated rates).
-- 4. Stamps immutable booking_exchange_rate in rpc_issue_bill for foreign-currency bills.
-- 5. Computes realized FX gain/loss on AP & AR settlements in rpc_pay_bills and fixes multi-lot idempotency check.
-- 6. Preserves pays.books_rate in rpc_transfer_same_profile & rpc_transfer_p2p and credit-leg books_rate in fn_ensure_header_pay_bundle_lines.
-- 7. Adds public.rpc_fx_unrealized_revaluation (IAS 21.23(a)) and public.rpc_fx_realized_summary (IAS 21.28).
-- 8. Fixes legacy public._kernel_settlement_amounts_from_pay_alloc cross-currency rate mismatch guard.

-- 1. bill_settlements FX audit columns
ALTER TABLE money_kernel.bill_settlements
  ADD COLUMN IF NOT EXISTS booking_books_rate        numeric(15, 6),
  ADD COLUMN IF NOT EXISTS settlement_books_rate     numeric(15, 6),
  ADD COLUMN IF NOT EXISTS fx_realized_gain_loss_bdt numeric(18, 4) NOT NULL DEFAULT 0;

-- 2. Immutable booking_exchange_rate guard on issued bills
CREATE OR REPLACE FUNCTION money_kernel.fn_bills_guard_financial_spine()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  v_has_settlements boolean;
BEGIN
  IF OLD.status = 'voided' THEN
    IF NEW.tenant_id             IS DISTINCT FROM OLD.tenant_id
       OR NEW.invoice_no         IS DISTINCT FROM OLD.invoice_no
       OR NEW.kind               IS DISTINCT FROM OLD.kind
       OR NEW.parent_bill_id     IS DISTINCT FROM OLD.parent_bill_id
       OR NEW.currency_code      IS DISTINCT FROM OLD.currency_code
       OR NEW.from_profile_id    IS DISTINCT FROM OLD.from_profile_id
       OR NEW.to_profile_id      IS DISTINCT FROM OLD.to_profile_id
       OR NEW.counterparty_profile_id IS DISTINCT FROM OLD.counterparty_profile_id
       OR NEW.counterparty_tenant_id  IS DISTINCT FROM OLD.counterparty_tenant_id
       OR NEW.source_entity      IS DISTINCT FROM OLD.source_entity
       OR NEW.source_type        IS DISTINCT FROM OLD.source_type
       OR NEW.source_id          IS DISTINCT FROM OLD.source_id
       OR NEW.source_key         IS DISTINCT FROM OLD.source_key
       OR NEW.total_amount       IS DISTINCT FROM OLD.total_amount
       OR NEW.due_amount         IS DISTINCT FROM OLD.due_amount
       OR NEW.paid_amount        IS DISTINCT FROM OLD.paid_amount
       OR NEW.written_off_amount IS DISTINCT FROM OLD.written_off_amount
       OR NEW.status             IS DISTINCT FROM OLD.status
       OR NEW.note               IS DISTINCT FROM OLD.note
       OR NEW.meta               IS DISTINCT FROM OLD.meta
       OR NEW.created_by         IS DISTINCT FROM OLD.created_by THEN
      RAISE EXCEPTION 'voided bill % cannot be updated', OLD.id;
    END IF;
    RETURN NEW;
  END IF;

  IF OLD.status = 'draft' THEN
    IF NEW.status IS DISTINCT FROM OLD.status
       AND NEW.status NOT IN ('issued', 'voided') THEN
      RAISE EXCEPTION
        'illegal status transition for bill %: draft → %', OLD.id, NEW.status;
    END IF;
    RETURN NEW;
  END IF;

  IF NEW.tenant_id             <> OLD.tenant_id
     OR NEW.invoice_no         <> OLD.invoice_no
     OR NEW.kind               <> OLD.kind
     OR NEW.parent_bill_id     IS DISTINCT FROM OLD.parent_bill_id
     OR NEW.currency_code      <> OLD.currency_code
     OR NEW.from_profile_id    IS DISTINCT FROM OLD.from_profile_id
     OR NEW.to_profile_id      IS DISTINCT FROM OLD.to_profile_id
     OR NEW.counterparty_profile_id IS DISTINCT FROM OLD.counterparty_profile_id
     OR NEW.counterparty_tenant_id  IS DISTINCT FROM OLD.counterparty_tenant_id
     OR NEW.source_entity      IS DISTINCT FROM OLD.source_entity
     OR NEW.source_type        IS DISTINCT FROM OLD.source_type
     OR NEW.source_id          IS DISTINCT FROM OLD.source_id
     OR NEW.source_key         IS DISTINCT FROM OLD.source_key THEN
    RAISE EXCEPTION
      'issued bill % — structural columns are immutable (void and recreate if needed)', OLD.id;
  END IF;

  IF (OLD.meta ? 'booking_exchange_rate')
     AND (NEW.meta ->> 'booking_exchange_rate') IS DISTINCT FROM (OLD.meta ->> 'booking_exchange_rate') THEN
    RAISE EXCEPTION
      'issued bill % — booking_exchange_rate is immutable once set (IAS 21.21)', OLD.id;
  END IF;

  IF NEW.total_amount IS DISTINCT FROM OLD.total_amount THEN
    SELECT EXISTS (
      SELECT 1 FROM money_kernel.bill_settlements
       WHERE bill_id = OLD.id OR source_bill_id = OLD.id
    ) INTO v_has_settlements;
    IF v_has_settlements THEN
      RAISE EXCEPTION
        'bill % has settlements — total_amount cannot change', OLD.id;
    END IF;
  END IF;

  IF NEW.status <> OLD.status THEN
    IF NOT (
      (OLD.status = 'issued' AND NEW.status IN ('partial', 'paid', 'written_off', 'voided')) OR
      (OLD.status = 'partial' AND NEW.status IN ('issued', 'paid', 'written_off', 'voided')) OR
      (OLD.status = 'paid' AND NEW.status IN ('partial', 'issued', 'voided')) OR
      (OLD.status = 'written_off' AND NEW.status IN ('partial', 'issued', 'voided'))
    ) THEN
      RAISE EXCEPTION
        'illegal status transition for bill %: % → %', OLD.id, OLD.status, NEW.status;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

-- 3. Date-effective spot rate lookup (drop 4-arg signature to avoid overload ambiguity)
DROP FUNCTION IF EXISTS money_kernel.fn_resolve_books_rate(bigint, text, boolean, numeric);

CREATE OR REPLACE FUNCTION money_kernel.fn_resolve_books_rate(
  p_tenant_id      bigint,
  p_currency_code  text,
  p_allow_override boolean DEFAULT false,
  p_override_rate  numeric DEFAULT NULL,
  p_as_of_date     date DEFAULT NULL
) RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_rate  numeric(15, 6);
  v_code  text := upper(btrim(p_currency_code));
  v_as_of date := COALESCE(p_as_of_date, CURRENT_DATE);
BEGIN
  IF v_code = 'BDT' THEN
    RETURN 1;
  END IF;

  IF p_allow_override AND p_override_rate IS NOT NULL AND p_override_rate > 0 THEN
    IF NOT money_kernel.membership_has_money_action(auth.uid(), p_tenant_id, 'fx_override') THEN
      RAISE EXCEPTION 'access_denied: fx_override required';
    END IF;
    RETURN p_override_rate;
  END IF;

  SELECT r.rate INTO v_rate
    FROM public.books_exchange_rates r
   WHERE r.tenant_id = p_tenant_id
     AND upper(r.quote_currency_code) = v_code
     AND upper(r.base_currency_code) = 'BDT'
     AND (r.rate_date IS NULL OR r.rate_date <= v_as_of)
   ORDER BY r.rate_date DESC NULLS LAST, r.id DESC
   LIMIT 1;

  IF v_rate IS NULL OR v_rate <= 0 THEN
    RAISE EXCEPTION 'not_found: books rate for % as of %', v_code, v_as_of;
  END IF;
  RETURN v_rate;
END;
$$;

-- 4. Fix credit-leg books_rate & books_amount in fn_ensure_header_pay_bundle_lines
CREATE OR REPLACE FUNCTION money_kernel.fn_ensure_header_pay_bundle_lines(
  p_tenant_id bigint,
  p_pay_id    bigint
) RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, pg_temp
AS $$
DECLARE
  v_pay           money_kernel.pays;
  v_credit_amt    numeric(18, 4);
  v_credit_books  numeric(18, 4);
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

-- 5. Fix pays.books_rate in rpc_transfer_same_profile and rpc_transfer_p2p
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
  v_books_rate    numeric(15,6);
  v_exchange_rate numeric(15,6);
  v_pays          money_kernel.pays;
  v_from_lot      money_kernel.cash_bundles;
  v_to_lot        money_kernel.cash_bundles;
  v_from_bal      numeric(18,4);
  v_to_bal        numeric(18,4);
  v_to_amount     numeric(18,4);
  v_books         numeric(18,4);
  v_from_profile  bigint;
  v_to_profile    bigint;
  v_meta          jsonb;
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

  IF p_from_pot_id < p_to_pot_id THEN
    SELECT * INTO v_from_lot FROM money_kernel.cash_bundles WHERE id = p_from_pot_id FOR UPDATE;
    SELECT * INTO v_to_lot   FROM money_kernel.cash_bundles WHERE id = p_to_pot_id   FOR UPDATE;
  ELSE
    SELECT * INTO v_to_lot   FROM money_kernel.cash_bundles WHERE id = p_to_pot_id   FOR UPDATE;
    SELECT * INTO v_from_lot FROM money_kernel.cash_bundles WHERE id = p_from_pot_id FOR UPDATE;
  END IF;

  IF v_from_lot.id IS NULL THEN RAISE EXCEPTION 'not_found: from_lot %', p_from_pot_id; END IF;
  IF v_to_lot.id IS NULL   THEN RAISE EXCEPTION 'not_found: to_lot %', p_to_pot_id;     END IF;
  IF v_from_lot.tenant_id <> p_tenant_id OR v_to_lot.tenant_id <> p_tenant_id THEN
    RAISE EXCEPTION 'invalid_arguments: both pots must belong to tenant %', p_tenant_id;
  END IF;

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
    RAISE EXCEPTION 'invalid_rate: exchange_rate must be 1 for same-currency transfer';
  END IF;

  IF v_from_lot.amount < p_amount THEN
    RAISE EXCEPTION
      'insufficient_balance: pot % has %, transfer is %',
      p_from_pot_id, v_from_lot.amount, p_amount;
  END IF;

  v_to_amount  := round(p_amount * v_exchange_rate, 4);
  v_books_rate := COALESCE(NULLIF(v_from_lot.books_rate, 0), v_books_rate);
  v_books      := round(p_amount * v_books_rate, 4);
  v_meta       := COALESCE(p_meta, '{}'::jsonb);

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
      amount, currency_code, books_amount, books_rate, exchange_rate,
      payment_date, status, idempotency_key, refs, meta, created_by
    ) VALUES (
      p_tenant_id, 'transfer', p_from_pot_id, p_to_pot_id,
      p_amount, v_from_lot.currency_code, v_books, v_books_rate, v_exchange_rate,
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

CREATE OR REPLACE FUNCTION public.rpc_transfer_p2p(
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
  v_books_rate    numeric(15,6);
  v_exchange_rate numeric(15,6);
  v_pays          money_kernel.pays;
  v_from_lot      money_kernel.cash_bundles;
  v_to_lot        money_kernel.cash_bundles;
  v_from_bal      numeric(18,4);
  v_to_bal        numeric(18,4);
  v_to_amount     numeric(18,4);
  v_books         numeric(18,4);
  v_from_profile  bigint;
  v_meta          jsonb;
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
        'books_amount', v_pays.books_amount,
        'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
        'status', v_pays.status, 'idempotent', true
      );
    END IF;
  END IF;

  IF p_from_pot_id < p_to_pot_id THEN
    SELECT * INTO v_from_lot FROM money_kernel.cash_bundles WHERE id = p_from_pot_id FOR UPDATE;
    SELECT * INTO v_to_lot   FROM money_kernel.cash_bundles WHERE id = p_to_pot_id   FOR UPDATE;
  ELSE
    SELECT * INTO v_to_lot   FROM money_kernel.cash_bundles WHERE id = p_to_pot_id   FOR UPDATE;
    SELECT * INTO v_from_lot FROM money_kernel.cash_bundles WHERE id = p_from_pot_id FOR UPDATE;
  END IF;

  IF v_from_lot.id IS NULL THEN RAISE EXCEPTION 'not_found: from_lot %', p_from_pot_id; END IF;
  IF v_to_lot.id IS NULL   THEN RAISE EXCEPTION 'not_found: to_lot %', p_to_pot_id;     END IF;
  IF v_from_lot.tenant_id <> p_tenant_id OR v_to_lot.tenant_id <> p_tenant_id THEN
    RAISE EXCEPTION 'invalid_arguments: both pots must belong to tenant %', p_tenant_id;
  END IF;

  IF v_from_lot.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: bundle % is closed', p_from_pot_id;
  END IF;
  IF v_to_lot.closed_at IS NOT NULL THEN
    RAISE EXCEPTION 'invalid_state: bundle % is closed', p_to_pot_id;
  END IF;

  IF v_from_lot.currency_code = v_to_lot.currency_code AND v_exchange_rate <> 1 THEN
    RAISE EXCEPTION 'invalid_rate: exchange_rate must be 1 for same-currency transfer';
  END IF;

  IF v_from_lot.amount < p_amount THEN
    RAISE EXCEPTION
      'insufficient_balance: pot % has %, transfer is %',
      p_from_pot_id, v_from_lot.amount, p_amount;
  END IF;

  v_to_amount  := round(p_amount * v_exchange_rate, 4);
  v_books_rate := COALESCE(NULLIF(v_from_lot.books_rate, 0), v_books_rate);
  v_books      := round(p_amount * v_books_rate, 4);
  v_meta       := COALESCE(p_meta, '{}'::jsonb);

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
      amount, currency_code, books_amount, books_rate, exchange_rate,
      payment_date, status, idempotency_key, refs, meta, created_by
    ) VALUES (
      p_tenant_id, 'transfer', p_from_pot_id, p_to_pot_id,
      p_amount, v_from_lot.currency_code, v_books, v_books_rate, v_exchange_rate,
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
      'books_amount', v_pays.books_amount,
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

-- 6. Realized FX gain/loss on settlement + preserve booking_exchange_rate in rpc_pay_bills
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
  v_books_rate             numeric(15,6);
  v_exchange_rate          numeric(15,6);
  v_pays                   money_kernel.pays;
  v_from_lot               money_kernel.cash_bundles;
  v_to_lot                 money_kernel.cash_bundles;
  v_to_lot_id              bigint;
  v_books                  numeric(18,4);
  v_bill_ids               bigint[];
  v_bill_id                bigint;
  v_alloc_amt              numeric(18,4);
  v_alloc                  jsonb;
  v_bill                   money_kernel.bills;
  v_settlements            jsonb := '[]'::jsonb;
  v_settlement             money_kernel.bill_settlements;
  v_sum_alloc              numeric(18,4);
  v_settle_books           numeric(18,4);
  v_books_left             numeric(18,4);
  v_line_books             numeric(18,4);
  v_alloc_n                int;
  v_alloc_i                int;
  v_err                    text;
  v_payee_profile_id       bigint;
  v_payee_cashbook_enabled boolean;
  v_to_lot_profile_id      bigint;
  v_has_debits             boolean;
  v_lock_bundle_ids        bigint[];
  v_expected_books         numeric(18,4);
  v_from_ccy               text;
  v_bill_ccy               text;
  v_booking_rate           numeric(15,6);
  v_settle_rate            numeric(15,6);
  v_booking_books          numeric(18,4);
  v_fx_delta               numeric(18,4);
  v_is_ar_bill             boolean;
  v_base_ccy               text := 'BDT';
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

  IF p_to_pot_id IS NOT NULL THEN
    v_to_lot_id := p_to_pot_id;
  ELSE
    v_to_lot_id := NULL;
  END IF;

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
      v_line_books := v_books_left;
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
        v_fx_delta := v_line_books - v_booking_books;
      ELSE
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

-- 7. Stamp immutable booking_exchange_rate at issue in rpc_issue_bill
CREATE OR REPLACE FUNCTION public.rpc_issue_bill(
  p_tenant_id bigint,
  p_bill_id   bigint
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_rate    numeric(15,6);
  v_exchange_rate numeric(15,6);
  v_bill          money_kernel.bills;
  v_registry      bill_kind_registry;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  SELECT * INTO v_bill FROM money_kernel.bills
    WHERE id = p_bill_id AND tenant_id = p_tenant_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill % in tenant %', p_bill_id, p_tenant_id;
  END IF;

  IF v_bill.status = 'issued' THEN
    RETURN jsonb_build_object(
      'bill_id', v_bill.id, 'invoice_no', v_bill.invoice_no,
      'status', 'issued', 'idempotent', true
    );
  END IF;
  IF v_bill.status <> 'draft' THEN
    RAISE EXCEPTION 'invalid_state: cannot issue bill with status %', v_bill.status;
  END IF;
  IF v_bill.from_profile_id IS NULL OR v_bill.to_profile_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: from_profile_id and to_profile_id required before issue';
  END IF;

  IF v_bill.total_amount IS NULL OR v_bill.total_amount <= 0 THEN
    RAISE EXCEPTION 'invalid_arguments: bill must have total_amount > 0 before issue';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM money_kernel.bill_lines bl
    WHERE bl.tenant_id = p_tenant_id AND bl.bill_id = p_bill_id
  ) THEN
    RAISE EXCEPTION 'invalid_arguments: at least one line is required before issue';
  END IF;

  SELECT * INTO v_registry FROM money_kernel.bill_kind_registry WHERE kind = v_bill.kind;
  IF NOT v_registry.can_be_issued THEN
    RAISE EXCEPTION 'invalid_state: kind % cannot be issued', v_bill.kind;
  END IF;

  IF EXISTS (
    SELECT 1
      FROM money_kernel.bill_lines bl
      LEFT JOIN public.global_shipment_items gsi ON gsi.id = bl.shipment_item_id
     WHERE bl.bill_id = p_bill_id
       AND bl.item_kind = 'stock'
       AND (
         bl.shipment_item_id IS NULL
         OR bl.global_stock_id IS NULL
         OR (
           bl.shipment_id IS NOT NULL
           AND gsi.id IS NOT NULL
           AND bl.shipment_id IS DISTINCT FROM gsi.shipment_id
         )
       )
  ) THEN
    RAISE EXCEPTION
      'invalid_arguments: stock bill lines require shipment_item_id, global_stock_id, and consistent shipment_id';
  END IF;

  IF (
    v_bill.kind = 'manual_warehouse_sale'
    OR (
      v_bill.source_type = 'compose'
      AND EXISTS (
        SELECT 1
          FROM money_kernel.bill_lines bl
         WHERE bl.bill_id = p_bill_id
           AND bl.global_stock_id IS NOT NULL
      )
    )
  ) THEN
    PERFORM public.commit_sales_bill_stock(p_bill_id);
  END IF;

  PERFORM public.release_draft_sales_bill_stock(p_bill_id);

  IF upper(btrim(coalesce(v_bill.currency_code, 'BDT'))) <> 'BDT' THEN
    v_books_rate := COALESCE(
      NULLIF(v_bill.meta->>'booking_exchange_rate', '')::numeric,
      NULLIF(v_bill.meta->>'books_exchange_rate', '')::numeric
    );
    IF v_books_rate IS NULL OR v_books_rate <= 0 THEN
      BEGIN
        v_books_rate := money_kernel.fn_resolve_books_rate(
          p_tenant_id, v_bill.currency_code, false, NULL, v_bill.invoice_date
        );
      EXCEPTION WHEN OTHERS THEN
        v_books_rate := NULL;
      END;
    END IF;
  END IF;

  UPDATE money_kernel.bills
     SET status = 'issued',
         meta = CASE
                  WHEN v_books_rate IS NOT NULL AND v_books_rate > 0 THEN
                    COALESCE(meta, '{}'::jsonb)
                    || jsonb_build_object('booking_exchange_rate', v_books_rate)
                    || CASE
                         WHEN NULLIF(meta->>'books_exchange_rate', '') IS NULL
                           THEN jsonb_build_object('books_exchange_rate', v_books_rate)
                         ELSE '{}'::jsonb
                       END
                  ELSE meta
                END,
         updated_at = now()
   WHERE id = p_bill_id;

  RETURN jsonb_build_object(
    'bill_id', v_bill.id, 'invoice_no', v_bill.invoice_no,
    'status', 'issued', 'idempotent', false
  );
END;
$$;

-- 8. Unrealized FX revaluation RPC (IAS 21.23(a)) & Realized FX summary RPC (IAS 21.28)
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

CREATE OR REPLACE FUNCTION public.rpc_fx_realized_summary(
  p_tenant_id bigint,
  p_from_date date DEFAULT NULL,
  p_to_date   date DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_count  int := 0;
  v_gain   numeric(18, 4) := 0;
  v_loss   numeric(18, 4) := 0;
  v_net    numeric(18, 4) := 0;
  v_by_ccy jsonb := '[]'::jsonb;
BEGIN
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'bills');

  WITH settled AS (
    SELECT
      bs.id AS settlement_id,
      upper(btrim(b.currency_code)) AS currency_code,
      bs.fx_realized_gain_loss_bdt AS fx_bdt
    FROM money_kernel.bill_settlements bs
    JOIN money_kernel.bills b
      ON b.id = bs.bill_id AND b.tenant_id = bs.tenant_id
    JOIN money_kernel.pays p
      ON p.id = bs.pays_id AND p.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND p.status = 'posted'
      AND (p_from_date IS NULL OR p.payment_date >= p_from_date)
      AND (p_to_date IS NULL OR p.payment_date <= p_to_date)
  )
  SELECT
    COUNT(*)::int,
    COALESCE(SUM(fx_bdt) FILTER (WHERE fx_bdt > 0), 0),
    COALESCE(SUM(fx_bdt) FILTER (WHERE fx_bdt < 0), 0),
    COALESCE(SUM(fx_bdt), 0)
  INTO v_count, v_gain, v_loss, v_net
  FROM settled;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'currency_code', currency_code,
        'settlement_count', cnt,
        'realized_gain_bdt', gain_bdt,
        'realized_loss_bdt', loss_bdt,
        'net_realized_fx_bdt', net_bdt
      )
      ORDER BY currency_code
    ),
    '[]'::jsonb
  )
  INTO v_by_ccy
  FROM (
    SELECT
      upper(btrim(b.currency_code)) AS currency_code,
      COUNT(*)::int AS cnt,
      COALESCE(SUM(bs.fx_realized_gain_loss_bdt) FILTER (WHERE bs.fx_realized_gain_loss_bdt > 0), 0) AS gain_bdt,
      COALESCE(SUM(bs.fx_realized_gain_loss_bdt) FILTER (WHERE bs.fx_realized_gain_loss_bdt < 0), 0) AS loss_bdt,
      COALESCE(SUM(bs.fx_realized_gain_loss_bdt), 0) AS net_bdt
    FROM money_kernel.bill_settlements bs
    JOIN money_kernel.bills b
      ON b.id = bs.bill_id AND b.tenant_id = bs.tenant_id
    JOIN money_kernel.pays p
      ON p.id = bs.pays_id AND p.tenant_id = bs.tenant_id
    WHERE bs.tenant_id = p_tenant_id
      AND bs.settlement_kind = 'pay'
      AND p.status = 'posted'
      AND (p_from_date IS NULL OR p.payment_date >= p_from_date)
      AND (p_to_date IS NULL OR p.payment_date <= p_to_date)
    GROUP BY upper(btrim(b.currency_code))
  ) sub;

  RETURN jsonb_build_object(
    'from_date', p_from_date,
    'to_date', p_to_date,
    'settlement_count', v_count,
    'total_realized_gain_bdt', v_gain,
    'total_realized_loss_bdt', v_loss,
    'net_realized_fx_gain_loss_bdt', v_net,
    'by_currency', v_by_ccy
  );
END;
$$;

REVOKE ALL ON FUNCTION public.rpc_fx_unrealized_revaluation(bigint, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_fx_unrealized_revaluation(bigint, date) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.rpc_fx_realized_summary(bigint, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rpc_fx_realized_summary(bigint, date, date) TO authenticated, service_role;

-- 9. Fix legacy bills_pays._kernel_settlement_amounts_from_pay_alloc cross-currency rate mismatch
CREATE OR REPLACE FUNCTION public._kernel_settlement_amounts_from_pay_alloc(
  p_bill public.bills,
  p_pay public.pays,
  p_alloc_books numeric
) RETURNS TABLE (
  allocated_txn_amount numeric,
  allocated_books_amount numeric,
  books_rate_at_alloc numeric,
  fx_realized_books_delta numeric
)
LANGUAGE plpgsql
STABLE
AS $$
declare
  v_books numeric(12, 2);
  v_txn numeric(12, 2);
  v_bill_rate numeric(15, 6);
  v_pay_rate numeric(15, 6);
  v_txn_ccy text;
  v_books_ccy text;
begin
  v_books := round(coalesce(p_alloc_books, 0), 2);
  v_bill_rate := coalesce(nullif(p_bill.books_exchange_rate, 0), 1.000000);
  v_txn_ccy := upper(btrim(coalesce(p_bill.txn_currency_code, p_bill.currency_code, 'BDT')));
  v_books_ccy := upper(btrim(coalesce(p_bill.currency_code, 'BDT')));

  if v_txn_ccy = v_books_ccy or v_bill_rate <= 0 then
    v_txn := v_books;
    v_pay_rate := 1.000000;
  else
    if p_pay.id is not null
       and upper(btrim(coalesce(p_pay.settlement_currency_code, 'BDT'))) = v_txn_ccy
       and coalesce(p_pay.exchange_rate, 0) > 0
    then
      v_txn := round(v_books / p_pay.exchange_rate, 2);
      v_pay_rate := p_pay.exchange_rate;
    else
      v_txn := round(v_books / v_bill_rate, 2);
      v_pay_rate := v_bill_rate;
    end if;
  end if;

  if v_txn > 0 then
    v_pay_rate := round(v_books / v_txn, 6);
  end if;

  return query
  select
    v_txn,
    v_books,
    v_pay_rate,
    v_books - round(v_txn * v_bill_rate, 2);
end;
$$;
