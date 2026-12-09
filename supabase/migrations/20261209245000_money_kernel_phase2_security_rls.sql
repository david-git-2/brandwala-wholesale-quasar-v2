-- Phase 2 security & RLS fixes (P0-1, P2-6, Clarif #2)

CREATE OR REPLACE FUNCTION money_kernel.membership_has_money_action(
  p_uid       uuid,
  p_tenant_id bigint,
  p_action    text
) RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, auth, pg_temp
AS $$
DECLARE
  v_module text;
  v_grant  text;
  v_email  text;
BEGIN
  CASE p_action
    WHEN 'deposit' THEN v_module := 'payments'; v_grant := 'collect_payment';
    WHEN 'withdraw' THEN v_module := 'payments'; v_grant := 'collect_payment';
    WHEN 'transfer' THEN v_module := 'payments'; v_grant := 'allocate_payment';
    WHEN 'pay' THEN v_module := 'payments'; v_grant := 'allocate_payment';
    WHEN 'void' THEN v_module := 'payments'; v_grant := 'void';
    WHEN 'write_off' THEN v_module := 'global_invoice'; v_grant := 'edit';
    WHEN 'fx_override' THEN v_module := 'payments'; v_grant := 'allocate_payment';
    WHEN 'bills' THEN v_module := 'global_invoice'; v_grant := 'edit';
    ELSE RETURN false;
  END CASE;

  IF p_uid IS NOT NULL AND p_uid IS DISTINCT FROM auth.uid() THEN
    SELECT u.email INTO v_email FROM auth.users u WHERE u.id = p_uid;
    IF v_email IS NULL THEN
      RETURN false;
    END IF;
    RETURN public.membership_has_module_action_for_email(v_email, p_tenant_id, v_module, v_grant);
  END IF;

  RETURN public.membership_has_module_action(p_tenant_id, v_module, v_grant);
END;
$$;

CREATE OR REPLACE FUNCTION money_kernel.can_read_money_kernel(
  p_tenant_id bigint
) RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF p_tenant_id IS NULL THEN
    RETURN false;
  END IF;
  IF v_uid IS NULL THEN
    RETURN current_setting('request.jwt.claim.role', true) = 'service_role';
  END IF;
  RETURN money_kernel.membership_has_money_action(v_uid, p_tenant_id, 'pay')
      OR money_kernel.membership_has_money_action(v_uid, p_tenant_id, 'deposit')
      OR public.membership_has_module_action(p_tenant_id, 'global_invoice', 'view')
      OR public.membership_has_module_action(p_tenant_id, 'payments', 'view');
END;
$$;

GRANT EXECUTE ON FUNCTION money_kernel.can_read_money_kernel(bigint) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION money_kernel.assert_kernel_money_read(
  p_tenant_id bigint
) RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'access_denied: invalid_arguments';
  END IF;
  IF v_uid IS NULL THEN
    IF current_setting('request.jwt.claim.role', true) = 'service_role' THEN
      RETURN;
    END IF;
    RAISE EXCEPTION 'access_denied: not_authenticated';
  END IF;
  IF money_kernel.can_read_money_kernel(p_tenant_id) THEN
    RETURN;
  END IF;
  RAISE EXCEPTION 'access_denied: tenant %', p_tenant_id;
END;
$$;

-- Money spine v2 — RLS and grants (kernel tables; new rpc_* only).

ALTER TABLE money_kernel.cashbooks ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.cash_locations ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.cash_bundles ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bills ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bill_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bill_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bill_kind_registry ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.pays ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.pay_bundle_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bill_settlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.invoice_no_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.money_outbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bill_bundles ENABLE ROW LEVEL SECURITY;
ALTER TABLE money_kernel.bill_bundle_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS mk_cashbooks_select ON money_kernel.cashbooks;
DROP POLICY IF EXISTS mk_cash_locations_select ON money_kernel.cash_locations;
DROP POLICY IF EXISTS mk_cash_bundles_select ON money_kernel.cash_bundles;
DROP POLICY IF EXISTS mk_bills_select ON money_kernel.bills;
DROP POLICY IF EXISTS mk_bill_lines_select ON money_kernel.bill_lines;
DROP POLICY IF EXISTS mk_bill_events_select ON money_kernel.bill_events;
DROP POLICY IF EXISTS mk_bill_kind_registry_select ON money_kernel.bill_kind_registry;
DROP POLICY IF EXISTS mk_pays_select ON money_kernel.pays;
DROP POLICY IF EXISTS mk_bill_settlements_select ON money_kernel.bill_settlements;
CREATE POLICY mk_cashbooks_select ON money_kernel.cashbooks
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

CREATE POLICY mk_cash_locations_select ON money_kernel.cash_locations
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

CREATE POLICY mk_cash_bundles_select ON money_kernel.cash_bundles
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

DROP POLICY IF EXISTS mk_pay_bundle_lines_select ON money_kernel.pay_bundle_lines;
CREATE POLICY mk_pay_bundle_lines_select ON money_kernel.pay_bundle_lines
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

CREATE POLICY mk_bills_select ON money_kernel.bills
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

CREATE POLICY mk_bill_lines_select ON money_kernel.bill_lines
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

CREATE POLICY mk_bill_events_select ON money_kernel.bill_events
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

CREATE POLICY mk_bill_kind_registry_select ON money_kernel.bill_kind_registry
  FOR SELECT TO authenticated
  USING (true);

CREATE POLICY mk_pays_select ON money_kernel.pays
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

CREATE POLICY mk_bill_settlements_select ON money_kernel.bill_settlements
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

DROP POLICY IF EXISTS mk_bill_bundles_select ON money_kernel.bill_bundles;
CREATE POLICY mk_bill_bundles_select ON money_kernel.bill_bundles
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

DROP POLICY IF EXISTS mk_bill_bundle_items_select ON money_kernel.bill_bundle_items;
CREATE POLICY mk_bill_bundle_items_select ON money_kernel.bill_bundle_items
  FOR SELECT TO authenticated
  USING (
    tenant_id = (SELECT public.auth_tenant_id())
    AND (SELECT money_kernel.can_read_money_kernel((SELECT public.auth_tenant_id())))
  );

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
  v_books     := round(p_amount * v_books_rate, 4);

  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, from_cash_bundle_id, to_cash_bundle_id,
      amount, currency_code, books_amount, exchange_rate,
      payment_date, status, idempotency_key, refs, meta, created_by
    ) VALUES (
      p_tenant_id, 'transfer', p_from_pot_id, p_to_pot_id,
      p_amount, v_from_lot.currency_code, v_books, v_exchange_rate,
      CURRENT_DATE, 'posted', p_idempotency_key, '{}'::jsonb, p_meta, auth.uid()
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
  
  v_books_rate numeric(15,6);
  v_exchange_rate numeric(15,6);
v_pays money_kernel.pays;
  v_from_lot money_kernel.cash_bundles;
  v_to_lot money_kernel.cash_bundles;
  v_from_bal numeric(18,4);
  v_to_bal   numeric(18,4);
  v_to_amount numeric(18,4);
  v_books    numeric(18,4);
  v_from_profile bigint;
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

  IF v_from_lot.currency_code = v_to_lot.currency_code AND v_exchange_rate <> 1 THEN
    RAISE EXCEPTION 'invalid_rate: exchange_rate must be 1 for same-currency transfer';
  END IF;

  IF v_from_lot.amount < p_amount THEN
    RAISE EXCEPTION
      'insufficient_balance: pot % has %, transfer is %',
      p_from_pot_id, v_from_lot.amount, p_amount;
  END IF;

  v_to_amount := round(p_amount * v_exchange_rate, 4);
  v_books     := round(p_amount * v_books_rate, 4);

  BEGIN
    INSERT INTO money_kernel.pays (
      tenant_id, kind, from_cash_bundle_id, to_cash_bundle_id,
      amount, currency_code, books_amount, exchange_rate,
      payment_date, status, idempotency_key, refs, meta, created_by
    ) VALUES (
      p_tenant_id, 'transfer', p_from_pot_id, p_to_pot_id,
      p_amount, v_from_lot.currency_code, v_books, v_exchange_rate,
      CURRENT_DATE, 'posted', p_idempotency_key, '{}'::jsonb, p_meta, auth.uid()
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
  
  v_books_rate numeric(15,6);
  v_exchange_rate numeric(15,6);
v_old       pays;
  v_new       pays;
  v_bill money_kernel.bills;
  v_from_lot money_kernel.cash_bundles;
  v_to_lot money_kernel.cash_bundles;
  v_settle    bill_settlements;
  v_from_bal  numeric(18,4);
  v_to_bal    numeric(18,4);
  v_to_amt    numeric(18,4);
  v_alloc     numeric(12,2);
  v_books     numeric(18,4);
  v_lot_ids   bigint[];
  v_bill_ids  bigint[];
  v_new_refs  jsonb;
  v_from_profile_id bigint;
BEGIN
  IF p_from_pot_id IS NOT NULL THEN
    SELECT cb.profile_id INTO v_from_profile_id
      FROM money_kernel.cash_bundles b
      JOIN money_kernel.cash_locations loc ON loc.id = b.cash_location_id
      JOIN money_kernel.cashbooks cb ON cb.id = loc.cashbook_id
     WHERE b.id = p_from_pot_id AND b.tenant_id = p_tenant_id;
  END IF;
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'void');
  PERFORM public.assert_kernel_money_access(p_tenant_id, 'pay', v_from_profile_id);

  -- Idempotency before locks
  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_new FROM money_kernel.pays
      WHERE tenant_id = p_tenant_id AND idempotency_key = p_idempotency_key
        AND status = 'posted';
    IF FOUND THEN
      IF (v_new.refs->>'replaces_pays_id')::bigint = p_pays_id THEN
        SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = v_new.from_cash_bundle_id;
        SELECT amount INTO v_to_bal   FROM money_kernel.cash_bundles WHERE id = v_new.to_cash_bundle_id;
        RETURN jsonb_build_object(
          'voided_pays_id', p_pays_id, 'new_pays_id', v_new.id,
          'kind', v_new.kind, 'amount', v_new.amount, 'status', v_new.status,
          'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
          'idempotent', true
        );
      ELSE
        RAISE EXCEPTION
          'idempotency_conflict: key % already used by pays %', p_idempotency_key, v_new.id;
      END IF;
    END IF;
  END IF;

  -- Peek original pays (lock later: bills → pots → pays)
  SELECT * INTO v_old FROM money_kernel.pays
    WHERE id = p_pays_id AND tenant_id = p_tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: pays %', p_pays_id;
  END IF;
  IF v_old.status = 'voided' THEN
    RAISE EXCEPTION 'invalid_state: pays % already voided', p_pays_id;
  END IF;

  v_books_rate := COALESCE(
    NULLIF(v_old.books_rate, 0),
    money_kernel.fn_resolve_books_rate(p_tenant_id, COALESCE(v_old.currency_code, 'BDT'))
  );
  v_exchange_rate := COALESCE(NULLIF(v_old.exchange_rate, 0), 1);

  -- Multi-bill payment: void + rpc_pay_bills (this RPC re-settles at most one bill)
  IF (
    SELECT count(*) FROM money_kernel.bill_settlements
     WHERE pays_id = p_pays_id AND settlement_kind = 'pay'
  ) > 1 THEN
    RAISE EXCEPTION
      'invalid_arguments: pays % has multiple bill settlements; use rpc_void_pays + rpc_pay_bills',
      p_pays_id;
  END IF;

  -- Validation
  IF p_kind NOT IN ('deposit','withdrawal','transfer','payment') THEN
    RAISE EXCEPTION 'invalid_arguments: unknown kind %', p_kind;
  END IF;
  IF p_kind = 'deposit' AND (p_from_pot_id IS NOT NULL OR p_to_pot_id IS NULL) THEN
    RAISE EXCEPTION 'invalid_arguments: deposit requires from=NULL, to!=NULL';
  END IF;
  IF p_kind = 'withdrawal' AND (p_from_pot_id IS NULL OR p_to_pot_id IS NOT NULL) THEN
    RAISE EXCEPTION 'invalid_arguments: withdrawal requires from!=NULL, to=NULL';
  END IF;
  IF p_kind IN ('transfer','payment')
     AND (p_from_pot_id IS NULL OR p_to_pot_id IS NULL OR p_from_pot_id = p_to_pot_id) THEN
    RAISE EXCEPTION 'invalid_arguments: % requires distinct from/to pots', p_kind;
  END IF;
  IF p_kind = 'payment' AND p_bill_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: payment requires p_bill_id';
  END IF;
  IF p_amount <= 0 THEN RAISE EXCEPTION 'invalid_amount'; END IF;
  IF v_exchange_rate <= 0 OR v_books_rate <= 0 THEN RAISE EXCEPTION 'invalid_rate'; END IF;

  -- Lock bills → pots → pays (set-based)
  SELECT COALESCE(array_agg(x ORDER BY x), '{}') INTO v_bill_ids
    FROM (
      SELECT DISTINCT bill_id AS x FROM money_kernel.bill_settlements
       WHERE pays_id = p_pays_id AND settlement_kind = 'pay'
      UNION
      SELECT p_bill_id WHERE p_kind = 'payment' AND p_bill_id IS NOT NULL
    ) s;
  SELECT COALESCE(array_agg(x ORDER BY x), '{}') INTO v_lot_ids
    FROM unnest(ARRAY[
      v_old.from_cash_bundle_id, v_old.to_cash_bundle_id, p_from_pot_id, p_to_pot_id
    ]) AS x
   WHERE x IS NOT NULL;

  IF cardinality(v_bill_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.bills WHERE id = ANY(v_bill_ids) ORDER BY id FOR UPDATE;
  END IF;
  IF cardinality(v_lot_ids) > 0 THEN
    PERFORM 1 FROM money_kernel.cash_bundles WHERE id = ANY(v_lot_ids) ORDER BY id FOR UPDATE;
  END IF;
  SELECT * INTO v_old FROM money_kernel.pays
    WHERE id = p_pays_id AND tenant_id = p_tenant_id FOR UPDATE;
  IF v_old.status = 'voided' THEN
    RAISE EXCEPTION 'invalid_state: pays % already voided', p_pays_id;
  END IF;

  IF p_from_pot_id IS NOT NULL THEN
    SELECT * INTO v_from_lot FROM money_kernel.cash_bundles WHERE id = p_from_pot_id;
    IF v_from_lot.tenant_id <> p_tenant_id THEN
      RAISE EXCEPTION 'invalid_arguments: from_pot % not in tenant', p_from_pot_id;
    END IF;
  END IF;
  IF p_to_pot_id IS NOT NULL THEN
    SELECT * INTO v_to_lot FROM money_kernel.cash_bundles WHERE id = p_to_pot_id;
    IF v_to_lot.tenant_id <> p_tenant_id THEN
      RAISE EXCEPTION 'invalid_arguments: to_pot % not in tenant', p_to_pot_id;
    END IF;
  END IF;
  IF v_from_lot.id IS NOT NULL AND v_to_lot.id IS NOT NULL
     AND v_from_lot.currency_code = v_to_lot.currency_code
     AND v_exchange_rate <> 1 THEN
    RAISE EXCEPTION 'invalid_rate: exchange_rate must be 1 for same-currency';
  END IF;

  -- I20: old to-pot must still hold credit before reverse (same as rpc_void_pays)
  IF v_old.to_cash_bundle_id IS NOT NULL THEN
    v_to_amt := CASE
      WHEN v_old.kind = 'transfer' THEN round(v_old.amount * v_old.exchange_rate, 4)
      ELSE v_old.amount
    END;
    SELECT amount INTO v_to_bal FROM money_kernel.cash_bundles WHERE id = v_old.to_cash_bundle_id;
    IF v_to_bal < v_to_amt THEN
      RAISE EXCEPTION
        'insufficient_balance: cannot update pays %; to_pot % has % but reverse needs %',
        p_pays_id, v_old.to_cash_bundle_id, v_to_bal, v_to_amt;
    END IF;
  END IF;

  -- Reverse old
  PERFORM money_kernel.fn_kernel_settlement_delete_allowed();
  DELETE FROM money_kernel.bill_settlements
   WHERE pays_id = p_pays_id AND settlement_kind = 'pay';
  UPDATE money_kernel.pays
     SET status = 'voided', voided_at = now(), updated_at = now(),
         meta = COALESCE(meta, '{}'::jsonb)
                || jsonb_build_object(
                     'void_reason', p_reason,
                     'replaced_by_key', p_idempotency_key
                   )
   WHERE id = p_pays_id;

  -- Validate new payment against restored due
  IF p_kind = 'payment' THEN
    SELECT * INTO v_bill FROM money_kernel.bills WHERE id = p_bill_id;
    IF v_bill.id IS NULL OR v_bill.tenant_id <> p_tenant_id THEN
      RAISE EXCEPTION 'not_found: bill %', p_bill_id;
    END IF;
    IF v_bill.kind = 'credit_note' THEN
      RAISE EXCEPTION
        'invalid_arguments: credit_note cannot be cash-paid; use rpc_apply_document_settlement';
    END IF;
    IF v_bill.status = 'voided' THEN
      RAISE EXCEPTION 'invalid_state: cannot pay voided bill %', p_bill_id;
    END IF;
    -- from_pot must belong to bill.from_profile_id (payer)
    IF v_bill.from_profile_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM money_kernel.cash_bundles pp
        JOIN money_kernel.cash_locations pt ON pt.id = pp.cash_location_id
        JOIN money_kernel.cashbooks a ON a.id = pt.cashbook_id
       WHERE pp.id = p_from_pot_id
         AND a.profile_id IS NOT NULL
         AND a.entity_id = v_bill.from_profile_id
    ) THEN
      RAISE EXCEPTION
        'invalid_arguments: from_pot must belong to bill.from_profile_id %',
        v_bill.from_profile_id;
    END IF;
    IF v_from_lot.currency_code <> v_bill.currency_code
       OR v_to_lot.currency_code <> v_bill.currency_code THEN
      RAISE EXCEPTION 'invalid_arguments: both pots must match bill currency for payment';
    END IF;
    IF v_exchange_rate <> 1 THEN
      RAISE EXCEPTION 'invalid_rate: exchange_rate must be 1 for kind=payment';
    END IF;
    v_alloc := round(p_amount, 2);
    v_to_amt := p_amount;
    IF v_alloc > v_bill.due_amount THEN
      RAISE EXCEPTION
        'invalid_amount: allocation % exceeds bill due % (post-void)',
        v_alloc, v_bill.due_amount;
    END IF;
  END IF;

  -- After reverse, from-pot must cover the new debit
  IF p_from_pot_id IS NOT NULL THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = p_from_pot_id;
    IF v_from_bal < p_amount THEN
      RAISE EXCEPTION
        'insufficient_balance: pot % has % after reverse; new pays needs %',
        p_from_pot_id, v_from_bal, p_amount;
    END IF;
  END IF;

  v_books := round(p_amount * v_books_rate, 4);

  -- Build refs with traceability
  v_new_refs := COALESCE(p_refs, '{}'::jsonb)
                || jsonb_build_object('replaces_pays_id', p_pays_id);
  IF p_kind = 'payment' AND p_bill_id IS NOT NULL THEN
    v_new_refs := v_new_refs || jsonb_build_object('bill_id', p_bill_id);
  END IF;

  INSERT INTO money_kernel.pays (
    tenant_id, kind, from_cash_bundle_id, to_cash_bundle_id,
    amount, currency_code, books_amount, exchange_rate,
    payment_date, status, idempotency_key, refs, meta, created_by
  ) VALUES (
    p_tenant_id, p_kind, p_from_pot_id, p_to_pot_id,
    p_amount,
    COALESCE(v_from_lot.currency_code, v_to_lot.currency_code),
    v_books,
    CASE WHEN p_kind = 'payment' THEN 1 ELSE v_exchange_rate END,
    CURRENT_DATE, 'posted', p_idempotency_key, v_new_refs,
    COALESCE(p_meta, '{}'::jsonb) || jsonb_build_object('update_reason', p_reason),
    auth.uid()
  ) RETURNING * INTO v_new;

  IF p_kind = 'payment' THEN
    INSERT INTO money_kernel.bill_settlements (
      tenant_id, bill_id, settlement_kind, pays_id, source_bill_id,
      allocated_amount, allocated_books_amount
    ) VALUES (
      p_tenant_id, p_bill_id, 'pay', v_new.id, NULL, v_alloc, v_books
    ) RETURNING * INTO v_settle;
  END IF;

  IF p_from_pot_id IS NOT NULL THEN
    SELECT amount INTO v_from_bal FROM money_kernel.cash_bundles WHERE id = p_from_pot_id;
  END IF;
  IF p_to_pot_id IS NOT NULL THEN
    SELECT amount INTO v_to_bal FROM money_kernel.cash_bundles WHERE id = p_to_pot_id;
  END IF;

  RETURN jsonb_build_object(
    'voided_pays_id', p_pays_id, 'new_pays_id', v_new.id, 'kind', p_kind,
    'amount', p_amount, 'currency_code', v_new.currency_code,
    'to_amount', v_to_amt, 'allocated_amount', v_alloc, 'bill_id', p_bill_id,
    'from_cash_bundle_id', p_from_pot_id, 'to_cash_bundle_id', p_to_pot_id,
    'from_balance_after', v_from_bal, 'to_balance_after', v_to_bal,
    'status', 'posted', 'idempotent', false
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_provision_cashbook_currency(
  p_tenant_id     bigint,
  p_profile_id    bigint,
  p_currency_code text,
  p_point_code    text DEFAULT 'main',
  p_books_rate    numeric DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_books_rate numeric(15,6);
  v_ccy text;
  v_account_id bigint;
  v_point_id   bigint;
  v_lot_id     bigint;
BEGIN
  v_ccy := upper(btrim(coalesce(p_currency_code, 'BDT')));

  PERFORM public.assert_kernel_money_access(p_tenant_id, 'deposit');
  IF p_books_rate IS NOT NULL THEN
    PERFORM public.assert_kernel_money_access(p_tenant_id, 'fx_override');
  END IF;

  v_account_id := public.fn_provision_kernel_cashbook_for_profile_row(p_tenant_id, p_profile_id);
  IF v_account_id IS NULL THEN
    RAISE EXCEPTION
      'not_found: cashbook for profile %; profile may not exist or cashbook_enabled=false', p_profile_id;
  END IF;

  v_lot_id := public.fn_provision_kernel_cashbook_currency(
    p_tenant_id, p_profile_id, v_ccy, p_point_code, p_books_rate
  );

  SELECT cp.id INTO v_point_id
    FROM money_kernel.cash_locations cp
   WHERE cp.cashbook_id = v_account_id AND cp.location_code = p_point_code
   LIMIT 1;

  SELECT books_rate INTO v_books_rate
    FROM money_kernel.cash_bundles
   WHERE id = v_lot_id;

  RETURN jsonb_build_object(
    'cashbook_id', v_account_id,
    'cash_location_id', v_point_id,
    'pot_id', v_lot_id,
    'currency_code', v_ccy,
    'books_rate', v_books_rate
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_query_bills(
  p_tenant_id          bigint,
  p_kinds              text[]      DEFAULT NULL,
  p_statuses           text[]      DEFAULT NULL,
  p_source_type        text        DEFAULT NULL,
  p_source_id          text        DEFAULT NULL,
  p_source_key         text        DEFAULT NULL,
  p_counterparty_profile_id  bigint  DEFAULT NULL,
  p_counterparty_tenant_id   bigint  DEFAULT NULL,
  p_parent_bill_id     bigint      DEFAULT NULL,
  p_invoice_no         text        DEFAULT NULL,
  p_from_date          date        DEFAULT NULL,
  p_to_date            date        DEFAULT NULL,
  p_due_before         date        DEFAULT NULL,
  p_has_due            boolean     DEFAULT NULL,
  p_changed_since      timestamptz DEFAULT NULL,
  p_include_voided     boolean     DEFAULT false,
  p_include            text[]      DEFAULT '{summary}',
    -- any subset of: summary | lines | settlements | events
  p_group_by           text        DEFAULT NULL,
    -- NULL (rows) | kind | status | counterparty | month  (groups: no cursor; full agg)
  p_order_by           text        DEFAULT 'invoice_date DESC, id DESC',
  p_limit              int         DEFAULT 50,
  p_cursor             jsonb       DEFAULT NULL
    -- {"k": "...", "id": 123}; null = first page
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
  v_order_mode text;
  v_result     jsonb;
  v_rows       jsonb;
  v_groups     jsonb;
  v_filters    jsonb;
  v_has_more   boolean := false;
  v_next       jsonb := NULL;
  v_cursor_id  bigint;
  v_cursor_k   text;
  v_include_lines        boolean := 'lines'       = ANY(p_include);
  v_include_settlements  boolean := 'settlements' = ANY(p_include);
  v_include_events       boolean := 'events'      = ANY(p_include);
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id required';
  END IF;
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);
  IF p_limit < 1 OR p_limit > 500 THEN
    RAISE EXCEPTION 'invalid_arguments: limit must be 1..500';
  END IF;
  IF p_group_by IS NULL
     AND (v_include_lines OR v_include_settlements OR v_include_events)
     AND p_limit > 50 THEN
    RAISE EXCEPTION 'invalid_arguments: heavy includes require limit <= 50';
  END IF;
  IF p_group_by IS NOT NULL AND p_group_by NOT IN ('kind','status','counterparty','month') THEN
    RAISE EXCEPTION
      'invalid_arguments: group_by must be kind/status/counterparty/month, got %', p_group_by;
  END IF;
  IF p_cursor IS NOT NULL AND (p_cursor ? 'id') IS NOT TRUE THEN
    RAISE EXCEPTION 'invalid_arguments: cursor requires id';
  END IF;

  v_order_mode := CASE
    WHEN p_order_by LIKE '%created_at%'   THEN 'created_at'
    WHEN p_order_by LIKE '%updated_at%'   THEN 'updated_at'
    WHEN p_order_by LIKE '%due_date%'     THEN 'due_date'
    WHEN p_order_by LIKE '%total_amount%' THEN 'total_amount'
    WHEN p_order_by LIKE '%due_amount%'   THEN 'due_amount'
    ELSE 'invoice_date'
  END;

  IF p_cursor IS NOT NULL THEN
    v_cursor_id := (p_cursor->>'id')::bigint;
    v_cursor_k  := p_cursor->>'k';
    IF v_cursor_id IS NULL OR v_cursor_k IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: cursor requires k and id';
    END IF;
  END IF;

  -- Rows mode (cursor keyset)
  IF p_group_by IS NULL THEN
    WITH filtered AS (
      SELECT b.*
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND (p_kinds IS NULL OR b.kind = ANY(p_kinds))
        AND (p_statuses IS NULL OR b.status = ANY(p_statuses))
        AND (p_include_voided OR b.status <> 'voided')
        AND (p_source_type IS NULL OR b.source_type = p_source_type)
        AND (p_source_id IS NULL OR b.source_id = p_source_id)
        AND (p_source_key IS NULL OR b.source_key = p_source_key)
        AND (p_counterparty_profile_id IS NULL OR b.counterparty_profile_id = p_counterparty_profile_id)
        AND (p_counterparty_tenant_id IS NULL OR b.counterparty_tenant_id = p_counterparty_tenant_id)
        AND (p_parent_bill_id IS NULL OR b.parent_bill_id = p_parent_bill_id)
        AND (p_invoice_no IS NULL
             OR b.invoice_no = p_invoice_no
             OR b.invoice_no ILIKE p_invoice_no || '%')
        AND (p_from_date IS NULL OR b.invoice_date >= p_from_date)
        AND (p_to_date IS NULL OR b.invoice_date <= p_to_date)
        AND (p_due_before IS NULL OR (b.due_amount > 0 AND b.due_date <= p_due_before))
        AND (p_has_due IS NULL OR
             (p_has_due = true  AND b.due_amount > 0) OR
             (p_has_due = false AND b.due_amount = 0))
        AND (p_changed_since IS NULL OR b.updated_at > p_changed_since)
        AND (
          p_cursor IS NULL
          OR CASE v_order_mode
               WHEN 'invoice_date' THEN
                 (b.invoice_date, b.id) < (v_cursor_k::date, v_cursor_id)
               WHEN 'created_at' THEN
                 (b.created_at, b.id) < (v_cursor_k::timestamptz, v_cursor_id)
               WHEN 'updated_at' THEN
                 (b.updated_at, b.id) < (v_cursor_k::timestamptz, v_cursor_id)
               WHEN 'due_date' THEN
                 (b.due_date, b.id) < (v_cursor_k::date, v_cursor_id)
               WHEN 'total_amount' THEN
                 (b.total_amount, b.id) < (v_cursor_k::numeric, v_cursor_id)
               WHEN 'due_amount' THEN
                 (b.due_amount, b.id) < (v_cursor_k::numeric, v_cursor_id)
             END
        )
      ORDER BY
        CASE v_order_mode WHEN 'invoice_date'  THEN b.invoice_date  END DESC NULLS LAST,
        CASE v_order_mode WHEN 'created_at'    THEN b.created_at    END DESC NULLS LAST,
        CASE v_order_mode WHEN 'updated_at'    THEN b.updated_at    END DESC NULLS LAST,
        CASE v_order_mode WHEN 'due_date'      THEN b.due_date      END DESC NULLS LAST,
        CASE v_order_mode WHEN 'total_amount'  THEN b.total_amount  END DESC NULLS LAST,
        CASE v_order_mode WHEN 'due_amount'    THEN b.due_amount    END DESC NULLS LAST,
        b.id DESC
      LIMIT p_limit + 1
    ),
    page_rows AS (
      SELECT f.*, row_number() OVER () AS _rn
        FROM filtered f
       LIMIT p_limit
    )
    SELECT
      (SELECT count(*) > p_limit FROM filtered),
      COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'bill_id',                 b.id,
          'tenant_id',               b.tenant_id,
          'kind',                    b.kind,
          'status',                  b.status,
          'invoice_no',              b.invoice_no,
          'invoice_date',            b.invoice_date,
          'due_date',                b.due_date,
          'counterparty_profile_id', b.counterparty_profile_id,
          'counterparty_tenant_id',  b.counterparty_tenant_id,
          'currency_code',           b.currency_code,
          'total_amount',            b.total_amount,
          'paid_amount',             b.paid_amount,
          'due_amount',              b.due_amount,
          'written_off_amount',      b.written_off_amount,
          'parent_bill_id',          b.parent_bill_id,
          'source_entity',           b.source_entity,
          'source_type',             b.source_type,
          'source_id',               b.source_id,
          'source_key',              b.source_key,
          'note',                    b.note,
          'meta',                    b.meta,
          'created_at',              b.created_at,
          'updated_at',              b.updated_at,
          'lines', CASE WHEN v_include_lines THEN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
              'id', bl.id, 'line_no', bl.line_no, 'item_kind', bl.item_kind,
              'product_id', bl.product_id, 'description', bl.description,
              'quantity', bl.quantity, 'unit_price', bl.unit_price,
              'line_total', bl.line_total,
              'shipment_item_id', bl.shipment_item_id,
              'global_stock_id', bl.global_stock_id,
              'shipment_id', bl.shipment_id,
              'source_entity', bl.source_entity,
              'source_id', bl.source_id,
              'meta', bl.meta
            ) ORDER BY bl.line_no)
            FROM money_kernel.bill_lines bl WHERE bl.bill_id = b.id
          ), '[]'::jsonb) ELSE NULL END,
          'settlements', CASE WHEN v_include_settlements THEN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
              'settlement_id', bs.id,
              'pays_id', bs.pays_id,
              'allocated_amount', bs.allocated_amount,
              'payment_date', p.payment_date,
              'payment_status', p.status
            ) ORDER BY bs.created_at DESC)
            FROM money_kernel.bill_settlements bs
            LEFT JOIN money_kernel.pays p ON p.id = bs.pays_id
            WHERE bs.bill_id = b.id
          ), '[]'::jsonb) ELSE NULL END,
          'events', CASE WHEN v_include_events THEN COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
              'event_id', be.id, 'event_type', be.event_type,
              'payload', be.payload, 'created_at', be.created_at
            ) ORDER BY be.created_at DESC)
            FROM money_kernel.bill_events be WHERE be.bill_id = b.id
          ), '[]'::jsonb) ELSE NULL END
        ) ORDER BY
          CASE v_order_mode WHEN 'invoice_date' THEN b.invoice_date END DESC NULLS LAST,
          CASE v_order_mode WHEN 'created_at'   THEN b.created_at   END DESC NULLS LAST,
          CASE v_order_mode WHEN 'updated_at'   THEN b.updated_at   END DESC NULLS LAST,
          CASE v_order_mode WHEN 'due_date'     THEN b.due_date     END DESC NULLS LAST,
          CASE v_order_mode WHEN 'total_amount' THEN b.total_amount END DESC NULLS LAST,
          CASE v_order_mode WHEN 'due_amount'   THEN b.due_amount   END DESC NULLS LAST,
          b.id DESC
        )
        FROM page_rows b
      ), '[]'::jsonb),
      (
        SELECT CASE v_order_mode
          WHEN 'invoice_date'  THEN jsonb_build_object('k', b.invoice_date::text,  'id', b.id)
          WHEN 'created_at'    THEN jsonb_build_object('k', b.created_at::text,    'id', b.id)
          WHEN 'updated_at'    THEN jsonb_build_object('k', b.updated_at::text,    'id', b.id)
          WHEN 'due_date'      THEN jsonb_build_object('k', b.due_date::text,      'id', b.id)
          WHEN 'total_amount'  THEN jsonb_build_object('k', b.total_amount::text,  'id', b.id)
          WHEN 'due_amount'    THEN jsonb_build_object('k', b.due_amount::text,    'id', b.id)
        END
        FROM page_rows b
        WHERE b._rn = (SELECT max(_rn) FROM page_rows)
      )
    INTO v_has_more, v_rows, v_next;

    IF NOT v_has_more THEN v_next := NULL; END IF;

    v_result := jsonb_build_object(
      'rows',         v_rows,
      'limit',        p_limit,
      'has_more',     v_has_more,
      'next_cursor',  v_next
    );

  -- Group mode: full aggregation (no cursor / no totals envelope)
  ELSE
    WITH filtered AS (
      SELECT b.*
      FROM money_kernel.bills b
      WHERE b.tenant_id = p_tenant_id
        AND (p_kinds IS NULL OR b.kind = ANY(p_kinds))
        AND (p_statuses IS NULL OR b.status = ANY(p_statuses))
        AND (p_include_voided OR b.status <> 'voided')
        AND (p_source_type IS NULL OR b.source_type = p_source_type)
        AND (p_source_id IS NULL OR b.source_id = p_source_id)
        AND (p_source_key IS NULL OR b.source_key = p_source_key)
        AND (p_counterparty_profile_id IS NULL OR b.counterparty_profile_id = p_counterparty_profile_id)
        AND (p_counterparty_tenant_id IS NULL OR b.counterparty_tenant_id = p_counterparty_tenant_id)
        AND (p_parent_bill_id IS NULL OR b.parent_bill_id = p_parent_bill_id)
        AND (p_invoice_no IS NULL
             OR b.invoice_no = p_invoice_no
             OR b.invoice_no ILIKE p_invoice_no || '%')
        AND (p_from_date IS NULL OR b.invoice_date >= p_from_date)
        AND (p_to_date IS NULL OR b.invoice_date <= p_to_date)
        AND (p_due_before IS NULL OR (b.due_amount > 0 AND b.due_date <= p_due_before))
        AND (p_has_due IS NULL OR
             (p_has_due = true  AND b.due_amount > 0) OR
             (p_has_due = false AND b.due_amount = 0))
        AND (p_changed_since IS NULL OR b.updated_at > p_changed_since)
    ),
    grouped AS (
      SELECT
        CASE p_group_by
          WHEN 'kind'         THEN b.kind
          WHEN 'status'       THEN b.status
          WHEN 'counterparty' THEN COALESCE(b.counterparty_profile_id::text,
                                            b.counterparty_tenant_id::text,
                                            '(none)')
          WHEN 'month'        THEN to_char(b.invoice_date, 'YYYY-MM')
        END AS group_key,
        COUNT(*)                                      AS cnt,
        COALESCE(SUM(b.total_amount),       0)::numeric(18,4) AS sum_total,
        COALESCE(SUM(b.paid_amount),        0)::numeric(18,4) AS sum_paid,
        COALESCE(SUM(b.due_amount),         0)::numeric(18,4) AS sum_due,
        COALESCE(SUM(b.written_off_amount), 0)::numeric(18,4) AS sum_written_off
      FROM filtered b
      GROUP BY 1
    )
    SELECT COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'key',              g.group_key,
        'count',            g.cnt,
        'sum_total_amount', g.sum_total,
        'sum_paid_amount',  g.sum_paid,
        'sum_due_amount',   g.sum_due,
        'sum_written_off_amount', g.sum_written_off
      ) ORDER BY g.group_key ASC NULLS LAST)
      FROM grouped g
    ), '[]'::jsonb)
    INTO v_groups;

    v_result := jsonb_build_object(
      'groups',   v_groups,
      'group_by', p_group_by
    );
  END IF;

  v_filters := jsonb_build_object(
    'tenant_id',            p_tenant_id,
    'kinds',                p_kinds,
    'statuses',             p_statuses,
    'source_type',          p_source_type,
    'source_id',            p_source_id,
    'source_key',           p_source_key,
    'counterparty_profile_id', p_counterparty_profile_id,
    'counterparty_tenant_id',  p_counterparty_tenant_id,
    'parent_bill_id',       p_parent_bill_id,
    'invoice_no',           p_invoice_no,
    'from_date',            p_from_date,
    'to_date',              p_to_date,
    'due_before',           p_due_before,
    'has_due',              p_has_due,
    'changed_since',        p_changed_since,
    'include_voided',       p_include_voided,
    'include',              to_jsonb(p_include),
    'group_by',             p_group_by,
    'order_by',             p_order_by,
    'limit',                p_limit,
    'cursor',               p_cursor
  );

  RETURN v_result || jsonb_build_object('echoed_filters', v_filters);
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_profile_transactions(
  p_tenant_id        bigint,
  p_profile_id       bigint,
  p_from_date        date    DEFAULT NULL,
  p_to_date          date    DEFAULT NULL,
  p_kind             text    DEFAULT NULL,
  p_currency_code    text    DEFAULT NULL,
  p_pot_id           bigint  DEFAULT NULL,
  p_bill_id          bigint  DEFAULT NULL,
  p_include_voided   boolean DEFAULT false,
  p_limit            int     DEFAULT 20,
  p_cursor           jsonb   DEFAULT NULL
    -- {"created_at":"...","pays_id":N,"direction":"in"|"out"}
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
AS $$
DECLARE
  v_result jsonb;
  v_c_at   timestamptz;
  v_c_pays bigint;
  v_c_dir  text;
BEGIN
  IF p_tenant_id IS NULL OR p_profile_id IS NULL THEN
    RAISE EXCEPTION 'invalid_arguments: tenant_id and profile_id required';
  END IF;
  IF p_limit < 1 OR p_limit > 500 THEN
    RAISE EXCEPTION 'invalid_arguments: limit must be 1..500';
  END IF;
  IF p_from_date IS NOT NULL AND p_to_date IS NOT NULL AND p_from_date > p_to_date THEN
    RAISE EXCEPTION 'invalid_arguments: from_date must be <= to_date';
  END IF;
  IF p_cursor IS NOT NULL THEN
    v_c_at   := (p_cursor->>'created_at')::timestamptz;
    v_c_pays := (p_cursor->>'pays_id')::bigint;
    v_c_dir  := p_cursor->>'direction';
    IF v_c_at IS NULL OR v_c_pays IS NULL OR v_c_dir IS NULL THEN
      RAISE EXCEPTION 'invalid_arguments: cursor requires created_at, pays_id, direction';
    END IF;
  END IF;

  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);
  PERFORM public.money_kernel_assert_profile_in_tenant(p_tenant_id, p_profile_id);

  WITH my_pots AS (
    SELECT pp.id AS pot_id, pp.currency_code, pp.amount AS current_balance
      FROM money_kernel.cash_bundles pp
      JOIN money_kernel.cash_locations    pt ON pt.id = pp.cash_location_id
      JOIN money_kernel.cashbooks  a  ON a.id  = pt.cashbook_id
     WHERE a.tenant_id = p_tenant_id
       AND a.profile_id = p_profile_id
       AND (p_pot_id IS NULL OR pp.id = p_pot_id)
       AND (p_currency_code IS NULL OR pp.currency_code = p_currency_code)
  ),
  legs AS (
    SELECT p.id AS pays_id, p.kind, p.payment_date, p.created_at,
           mp.pot_id, mp.currency_code AS pot_currency, mp.current_balance,
           p.books_amount, p.exchange_rate, p.refs, p.meta, p.status,
           'out'::text AS direction,
           p.amount           AS leg_amount,
           -p.amount          AS signed_amount,
           CASE WHEN p.status = 'posted' THEN -p.amount ELSE 0 END AS signed_for_balance,
           p.to_cash_bundle_id        AS other_pot_id
      FROM money_kernel.pays p
      JOIN my_pots mp ON mp.pot_id = p.from_cash_bundle_id
     WHERE p.tenant_id = p_tenant_id
       AND p.from_cash_bundle_id IS NOT NULL
       AND (p_include_voided OR p.status = 'posted')
       AND (p_from_date IS NULL OR p.payment_date >= p_from_date)
       AND (p_to_date   IS NULL OR p.payment_date <= p_to_date)
       AND (p_kind      IS NULL OR p.kind = p_kind)
       AND (p_bill_id   IS NULL OR EXISTS (
         SELECT 1 FROM money_kernel.bill_settlements bs
          WHERE bs.pays_id = p.id AND bs.bill_id = p_bill_id))

    UNION ALL

    SELECT p.id, p.kind, p.payment_date, p.created_at,
           mp.pot_id, mp.currency_code, mp.current_balance,
           p.books_amount, p.exchange_rate, p.refs, p.meta, p.status,
           'in'::text,
           CASE WHEN p.kind = 'transfer' THEN p.amount * p.exchange_rate ELSE p.amount END,
           CASE WHEN p.kind = 'transfer' THEN p.amount * p.exchange_rate ELSE p.amount END,
           CASE WHEN p.status = 'posted'
                THEN (CASE WHEN p.kind = 'transfer'
                           THEN p.amount * p.exchange_rate ELSE p.amount END)
                ELSE 0 END,
           p.from_cash_bundle_id
      FROM money_kernel.pays p
      JOIN my_pots mp ON mp.pot_id = p.to_cash_bundle_id
     WHERE p.tenant_id = p_tenant_id
       AND p.to_cash_bundle_id IS NOT NULL
       AND (p_include_voided OR p.status = 'posted')
       AND (p_from_date IS NULL OR p.payment_date >= p_from_date)
       AND (p_to_date   IS NULL OR p.payment_date <= p_to_date)
       AND (p_kind      IS NULL OR p.kind = p_kind)
       AND (p_bill_id   IS NULL OR EXISTS (
         SELECT 1 FROM money_kernel.bill_settlements bs
          WHERE bs.pays_id = p.id AND bs.bill_id = p_bill_id))
  ),
  with_balance AS MATERIALIZED (
    SELECT l.*,
           l.current_balance - COALESCE(
             SUM(l.signed_for_balance) OVER (
               PARTITION BY l.pot_id
               ORDER BY l.created_at DESC, l.pays_id DESC, l.direction DESC
               ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
             ), 0
           ) AS balance_after
      FROM legs l
  ),
  filtered AS (
    SELECT *
      FROM with_balance wb
     WHERE p_cursor IS NULL
        OR (wb.created_at, wb.pays_id, wb.direction)
             < (v_c_at, v_c_pays, v_c_dir)
     ORDER BY created_at DESC, pays_id DESC, direction DESC
     LIMIT p_limit + 1
  ),
  page_rows AS (
    SELECT f.*, row_number() OVER () AS _rn
      FROM filtered f
     LIMIT p_limit
  )
  SELECT jsonb_build_object(
    'profile_id',  p_profile_id,
    'limit',       p_limit,
    'has_more',    (SELECT count(*) > p_limit FROM filtered),
    'next_cursor', CASE
      WHEN (SELECT count(*) > p_limit FROM filtered) THEN (
        SELECT jsonb_build_object(
          'created_at', b.created_at,
          'pays_id',    b.pays_id,
          'direction',  b.direction
        )
        FROM page_rows b
        WHERE b._rn = (SELECT max(_rn) FROM page_rows)
      )
      ELSE NULL
    END,
    'balances', jsonb_build_object(
      'by_pot', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'pot_id', pot_id, 'currency', currency_code, 'balance', current_balance
        ) ORDER BY pot_id)
        FROM my_pots
      ), '[]'::jsonb),
      'by_currency', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'currency', c.currency_code, 'balance', c.balance
        ) ORDER BY c.currency_code)
        FROM (
          SELECT currency_code, SUM(current_balance) AS balance
          FROM my_pots
          GROUP BY currency_code
        ) c
      ), '[]'::jsonb)
    ),
    'transactions', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'pays_id',       pd.pays_id,
        'kind',          pd.kind,
        'payment_date',  pd.payment_date,
        'created_at',    pd.created_at,
        'status',        pd.status,
        'direction',     pd.direction,
        'signed_amount', pd.signed_amount,
        'leg_amount',    pd.leg_amount,
        'pot_id',        pd.pot_id,
        'pot_currency',  pd.pot_currency,
        'balance_after', pd.balance_after,
        'books_amount',  pd.books_amount,
        'exchange_rate', pd.exchange_rate,
        'other_side', CASE
          WHEN pd.other_pot_id IS NULL
            THEN jsonb_build_object('kind', 'external')
          ELSE (
            SELECT jsonb_build_object(
              'pot_id',   pp.id,
              'currency', pp.currency_code,
              'kind',     a.entity_type,
              'id',       a.entity_id,
              'name',     COALESCE(pr.name, t.name, a.entity_type)
            )
            FROM money_kernel.cash_bundles pp
            JOIN money_kernel.cash_locations    pt ON pt.id = pp.cash_location_id
            JOIN money_kernel.cashbooks  a  ON a.id  = pt.cashbook_id
            LEFT JOIN public.profiles      pr ON pr.id = a.profile_id AND pr.tenant_id = a.tenant_id
            LEFT JOIN public.tenants       t  ON t.id = a.profile_id AND pr.profile_type = 'tenant'
            WHERE pp.id = pd.other_pot_id
          )
        END,
        'refs', pd.refs,
        'meta', pd.meta
      ) ORDER BY pd.created_at DESC, pd.pays_id DESC, pd.direction DESC)
      FROM page_rows pd
    ), '[]'::jsonb),
    'echoed_filters', jsonb_build_object(
      'tenant_id',      p_tenant_id,
      'profile_id',     p_profile_id,
      'from_date',      p_from_date,
      'to_date',        p_to_date,
      'kind',           p_kind,
      'currency_code',  p_currency_code,
      'pot_id',         p_pot_id,
      'bill_id',        p_bill_id,
      'include_voided', p_include_voided,
      'limit',          p_limit,
      'cursor',         p_cursor
    )
  ) INTO v_result;

  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_get_bill_bundle(
  p_tenant_id bigint,
  p_bundle_id bigint
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_bundle  money_kernel.bill_bundles%ROWTYPE;
  v_summary jsonb;
  v_bills   jsonb;
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  SELECT * INTO v_bundle
  FROM money_kernel.bill_bundles bb
  WHERE bb.id = p_bundle_id AND bb.tenant_id = p_tenant_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'not_found: bill bundle %', p_bundle_id USING ERRCODE = 'P0002';
  END IF;

  SELECT jsonb_build_object(
    'bill_count', COUNT(*) FILTER (WHERE b.status <> 'voided'),
    'total_amount', COALESCE(SUM(b.total_amount) FILTER (WHERE b.status <> 'voided'), 0),
    'paid_amount', COALESCE(SUM(b.paid_amount) FILTER (WHERE b.status <> 'voided'), 0),
    'due_amount', COALESCE(SUM(b.due_amount) FILTER (WHERE b.status <> 'voided'), 0),
    'written_off_amount', COALESCE(SUM(b.written_off_amount) FILTER (WHERE b.status <> 'voided'), 0)
  )
  INTO v_summary
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bills b
    ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
  WHERE bi.tenant_id = p_tenant_id AND bi.bundle_id = p_bundle_id;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'bundle_item_id', bi.id,
        'sort_order', bi.sort_order,
        'bill_id', b.id,
        'kind', b.kind,
        'status', b.status,
        'invoice_no', b.invoice_no,
        'invoice_date', b.invoice_date,
        'currency_code', b.currency_code,
        'total_amount', b.total_amount,
        'paid_amount', b.paid_amount,
        'due_amount', b.due_amount,
        'written_off_amount', b.written_off_amount,
        'note', b.note,
        'meta', b.meta
      )
      ORDER BY bi.sort_order ASC, b.id ASC
    ),
    '[]'::jsonb
  )
  INTO v_bills
  FROM money_kernel.bill_bundle_items bi
  JOIN money_kernel.bills b
    ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
  WHERE bi.tenant_id = p_tenant_id AND bi.bundle_id = p_bundle_id;

  RETURN jsonb_build_object(
    'bundle', jsonb_build_object(
      'id', v_bundle.id,
      'bundle_no', v_bundle.bundle_no,
      'bundle_kind', v_bundle.bundle_kind,
      'title', v_bundle.title,
      'status', v_bundle.status,
      'counterparty_profile_id', v_bundle.counterparty_profile_id,
      'currency_code', v_bundle.currency_code,
      'meta', v_bundle.meta,
      'note', v_bundle.note,
      'created_at', v_bundle.created_at,
      'updated_at', v_bundle.updated_at
    ),
    'summary', v_summary,
    'bills', v_bills
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.rpc_list_bill_bundles(
  p_tenant_id               bigint,
  p_bundle_kind             text DEFAULT NULL,
  p_counterparty_profile_id bigint DEFAULT NULL,
  p_status                  text DEFAULT NULL,
  p_limit                   integer DEFAULT 100
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = money_kernel, public, pg_temp
AS $$
DECLARE
  v_limit integer := greatest(1, least(COALESCE(p_limit, 100), 500));
BEGIN
  PERFORM money_kernel.assert_kernel_money_read(p_tenant_id);

  RETURN (
    SELECT COALESCE(jsonb_agg(q.row_json ORDER BY q.id DESC), '[]'::jsonb)
    FROM (
      SELECT
        bb.id,
        jsonb_build_object(
          'id', bb.id,
          'bundle_no', bb.bundle_no,
          'bundle_kind', bb.bundle_kind,
          'title', bb.title,
          'status', bb.status,
          'counterparty_profile_id', bb.counterparty_profile_id,
          'currency_code', bb.currency_code,
          'meta', bb.meta,
          'note', bb.note,
          'created_at', bb.created_at,
          'updated_at', bb.updated_at,
          'bill_count', COALESCE(agg.bill_count, 0),
          'total_amount', COALESCE(agg.total_amount, 0),
          'paid_amount', COALESCE(agg.paid_amount, 0),
          'due_amount', COALESCE(agg.due_amount, 0),
          'written_off_amount', COALESCE(agg.written_off_amount, 0)
        ) AS row_json
      FROM money_kernel.bill_bundles bb
      LEFT JOIN LATERAL (
        SELECT
          COUNT(*) FILTER (WHERE b.status <> 'voided')::int AS bill_count,
          COALESCE(SUM(b.total_amount) FILTER (WHERE b.status <> 'voided'), 0) AS total_amount,
          COALESCE(SUM(b.paid_amount) FILTER (WHERE b.status <> 'voided'), 0) AS paid_amount,
          COALESCE(SUM(b.due_amount) FILTER (WHERE b.status <> 'voided'), 0) AS due_amount,
          COALESCE(SUM(b.written_off_amount) FILTER (WHERE b.status <> 'voided'), 0) AS written_off_amount
        FROM money_kernel.bill_bundle_items bi
        JOIN money_kernel.bills b
          ON b.id = bi.bill_id AND b.tenant_id = bi.tenant_id
        WHERE bi.tenant_id = bb.tenant_id AND bi.bundle_id = bb.id
      ) agg ON true
      WHERE bb.tenant_id = p_tenant_id
        AND (p_bundle_kind IS NULL OR bb.bundle_kind = p_bundle_kind)
        AND (p_counterparty_profile_id IS NULL OR bb.counterparty_profile_id = p_counterparty_profile_id)
        AND (p_status IS NULL OR bb.status = p_status)
        AND (p_status IS NOT NULL OR bb.status <> 'voided')
      ORDER BY bb.id DESC
      LIMIT v_limit
    ) q
  );
END;
$$;
