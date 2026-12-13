-- AP multi-bill payout goes through rpc_pay_bills.

-- AP payout: kernel rpc_pay_bills (same path as a single bill pay).

CREATE OR REPLACE FUNCTION public._kernel_bundle_for_ap_payout(
  p_books_id bigint,
  p_profile_id bigint,
  p_cashbook_point_id bigint,
  p_cashbook_point_pot_id bigint,
  p_currency_code text
) RETURNS bigint
LANGUAGE plpgsql
STABLE
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_ccy text := upper(coalesce(nullif(btrim(p_currency_code), ''), 'BDT'));
  v_id bigint;
  v_code text;
BEGIN
  IF p_cashbook_point_pot_id IS NOT NULL THEN
    SELECT cb.id INTO v_id
    FROM money_kernel.cash_bundles cb
    JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
    JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
    WHERE cb.id = p_cashbook_point_pot_id
      AND cb.tenant_id = p_books_id
      AND a.profile_id = p_profile_id
      AND cb.closed_at IS NULL;
    IF v_id IS NOT NULL THEN
      RETURN v_id;
    END IF;
  END IF;

  IF p_cashbook_point_id IS NOT NULL THEN
    SELECT cp.code INTO v_code
    FROM public.cashbook_points cp
    WHERE cp.id = p_cashbook_point_id;

    IF v_code IS NOT NULL THEN
      SELECT cb.id INTO v_id
      FROM money_kernel.cash_bundles cb
      JOIN money_kernel.cash_locations cl ON cl.id = cb.cash_location_id
      JOIN money_kernel.cashbooks a ON a.id = cl.cashbook_id
      WHERE a.tenant_id = p_books_id
        AND a.profile_id = p_profile_id
        AND cl.location_code = v_code
        AND cb.closed_at IS NULL
        AND cb.currency_code = v_ccy
      ORDER BY cb.id
      LIMIT 1;
      IF v_id IS NOT NULL THEN
        RETURN v_id;
      END IF;
    END IF;
  END IF;

  RETURN public.fn_provision_kernel_cashbook_currency(
    p_books_id,
    p_profile_id,
    v_ccy,
    'main',
    1
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public._kernel_bundle_for_ap_payout(bigint, bigint, bigint, bigint, text)
  TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.post_ap_payout_with_allocations(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_paid_on date,
  p_cashbook_point_id bigint,
  p_note text DEFAULT NULL,
  p_reference text DEFAULT NULL,
  p_instruments jsonb DEFAULT '[]'::jsonb,
  p_allocations jsonb DEFAULT '[]'::jsonb,
  p_settlement_currency_code text DEFAULT 'BDT',
  p_foreign_amount numeric DEFAULT NULL,
  p_exchange_rate numeric DEFAULT NULL,
  p_source_currency_code text DEFAULT NULL,
  p_transaction_rate numeric DEFAULT NULL,
  p_cashbook_point_pot_id bigint DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL,
  p_from_profile_id bigint DEFAULT NULL,
  p_to_profile_id bigint DEFAULT NULL,
  p_description text DEFAULT NULL
) RETURNS public.pays
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, money_kernel
AS $$
DECLARE
  v_parent_id bigint;
  v_pay public.pays;
  v_line record;
  v_amount numeric(18, 4) := 0;
  v_line_count int := 0;
  v_ccy text;
  v_from_bundle bigint;
  v_res jsonb;
  v_pays_id bigint;
  v_sid bigint;
BEGIN
  IF p_tenant_id IS NULL THEN
    RAISE EXCEPTION 'Tenant is required';
  END IF;
  IF p_profile_id IS NULL THEN
    RAISE EXCEPTION 'Profile is required';
  END IF;

  v_parent_id := public.resolve_books_tenant_id(p_tenant_id);

  v_pay := public._kernel_claim_pay_idempotency(v_parent_id, p_idempotency_key);
  IF v_pay.id IS NOT NULL THEN
    RETURN v_pay;
  END IF;

  IF NOT (
    coalesce(auth.role(), '') = 'service_role'
    OR public.user_can_manage_books_tenant(v_parent_id)
    OR public.membership_has_module_action(p_tenant_id, 'payments', 'collect_payment')
    OR EXISTS (
      SELECT 1 FROM public.memberships m
      WHERE m.tenant_id = p_tenant_id
        AND lower(trim(m.email)) = public.current_user_email()
        AND m.is_active = true
        AND m.role IN ('admin', 'staff')
    )
  ) THEN
    RAISE EXCEPTION 'Permission denied: cannot record AP payouts for this tenant';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles pr
    WHERE pr.id = p_profile_id AND pr.tenant_id = v_parent_id
  ) THEN
    RAISE EXCEPTION 'Profile % does not belong to these books', p_profile_id;
  END IF;

  IF p_cashbook_point_id IS NULL THEN
    RAISE EXCEPTION 'Choose a cash point for this pay out';
  END IF;

  IF coalesce(jsonb_typeof(p_instruments), 'null') = 'array' THEN
    FOR v_line IN SELECT value FROM jsonb_array_elements(p_instruments)
    LOOP
      IF round(coalesce((v_line.value ->> 'amount')::numeric, 0), 4) <= 0 THEN
        CONTINUE;
      END IF;
      v_amount := v_amount + round(coalesce((v_line.value ->> 'amount')::numeric, 0), 4);
      v_line_count := v_line_count + 1;
    END LOOP;
  END IF;

  IF v_line_count = 0 THEN
    RAISE EXCEPTION 'Enter at least one payment line';
  END IF;

  v_ccy := upper(coalesce(nullif(btrim(p_settlement_currency_code), ''), 'BDT'));
  v_from_bundle := public._kernel_bundle_for_ap_payout(
    v_parent_id,
    p_profile_id,
    p_cashbook_point_id,
    p_cashbook_point_pot_id,
    coalesce(nullif(btrim(p_source_currency_code), ''), v_ccy)
  );

  v_res := public.rpc_pay_bills(
    v_parent_id,
    p_profile_id,
    v_from_bundle,
    v_amount,
    p_allocations,
    NULL,
    NULL,
    jsonb_build_object(
      'source', 'ap_payout',
      'note', p_note,
      'reference', p_reference,
      'cashbook_point_id', p_cashbook_point_id
    ),
    p_idempotency_key
  );
  PERFORM money_kernel.flush_deferred_pays();

  v_pays_id := nullif(v_res ->> 'pays_id', '')::bigint;
  IF v_pays_id IS NULL THEN
    RAISE EXCEPTION 'kernel AP pay failed: %', v_res;
  END IF;

  FOR v_sid IN
    SELECT DISTINCT coalesce(b.ap_shipment_id, nullif(b.source_id, '')::bigint)
    FROM public.bills b
    WHERE b.id IN (
      SELECT coalesce(
        nullif(elem ->> 'bill_id', '')::bigint,
        nullif(elem ->> 'invoice_id', '')::bigint
      )
      FROM jsonb_array_elements(coalesce(p_allocations, '[]'::jsonb)) AS elem
    )
      AND (
        b.ap_shipment_id IS NOT NULL
        OR b.source_type = 'shipment_cost'
      )
  LOOP
    IF v_sid IS NULL THEN
      CONTINUE;
    END IF;
    PERFORM public.refresh_global_shipment_fx_from_ap_payments(v_sid);
    PERFORM public.stamp_global_shipment_landed_costs(v_sid);
  END LOOP;

  SELECT p.* INTO v_pay FROM public.pays p WHERE p.id = v_pays_id;
  IF v_pay.id IS NULL THEN
    v_pay.id := v_pays_id;
    v_pay.tenant_id := v_parent_id;
    v_pay.profile_id := p_profile_id;
    v_pay.amount := v_amount;
    v_pay.source := 'ap_payout';
    v_pay.payment_date := coalesce(p_paid_on, current_date);
    v_pay.note := p_note;
    v_pay.reference := p_reference;
    v_pay.cashbook_point_id := p_cashbook_point_id;
    v_pay.cashbook_point_pot_id := v_from_bundle;
    v_pay.settlement_currency_code := v_ccy;
  END IF;

  RETURN v_pay;
END;
$$;

CREATE OR REPLACE FUNCTION public.post_ap_payout_with_allocations_snapshot(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_paid_on date,
  p_cashbook_point_id bigint,
  p_note text DEFAULT NULL,
  p_reference text DEFAULT NULL,
  p_instruments jsonb DEFAULT '[]'::jsonb,
  p_allocations jsonb DEFAULT '[]'::jsonb,
  p_settlement_currency_code text DEFAULT 'BDT',
  p_foreign_amount numeric DEFAULT NULL,
  p_exchange_rate numeric DEFAULT NULL,
  p_source_currency_code text DEFAULT NULL,
  p_transaction_rate numeric DEFAULT NULL,
  p_cashbook_point_pot_id bigint DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_pay public.pays;
  v_bill_id bigint;
BEGIN
  v_pay := public.post_ap_payout_with_allocations(
    p_tenant_id,
    p_profile_id,
    p_paid_on,
    p_cashbook_point_id,
    p_note,
    p_reference,
    p_instruments,
    p_allocations,
    p_settlement_currency_code,
    p_foreign_amount,
    p_exchange_rate,
    p_source_currency_code,
    p_transaction_rate,
    p_cashbook_point_pot_id,
    p_idempotency_key
  );

  IF p_allocations IS NOT NULL AND jsonb_typeof(p_allocations) = 'array' THEN
    SELECT (elem ->> 'bill_id')::bigint
    INTO v_bill_id
    FROM jsonb_array_elements(p_allocations) AS elem
    WHERE nullif(trim(elem ->> 'bill_id'), '') IS NOT NULL
    LIMIT 1;
  END IF;

  IF v_bill_id IS NULL THEN
    RETURN jsonb_build_object('pay', to_jsonb(v_pay));
  END IF;

  RETURN jsonb_build_object(
    'pay', to_jsonb(v_pay),
    'bill', (SELECT to_jsonb(b) FROM public.bills b WHERE b.id = v_bill_id),
    'net_balances', public.get_bill_net_balances(v_bill_id),
    'payment_history', public.list_invoice_payment_history(p_tenant_id, v_bill_id)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.post_money_out(
  p_tenant_id bigint,
  p_profile_id bigint,
  p_paid_on date,
  p_amount numeric,
  p_source text DEFAULT 'ap_payout',
  p_note text DEFAULT NULL,
  p_reference text DEFAULT NULL,
  p_cashbook_point_id bigint DEFAULT NULL,
  p_instruments jsonb DEFAULT '[]'::jsonb,
  p_allocations jsonb DEFAULT '[]'::jsonb,
  p_settlement_currency_code text DEFAULT 'BDT',
  p_foreign_amount numeric DEFAULT NULL,
  p_exchange_rate numeric DEFAULT NULL,
  p_source_type text DEFAULT NULL,
  p_source_id text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL,
  p_cashbook_point_pot_id bigint DEFAULT NULL,
  p_payout_method text DEFAULT 'bank_transfer',
  p_purpose_code text DEFAULT NULL,
  p_counterparty_name text DEFAULT NULL
) RETURNS public.pays
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  v_pay public.pays;
  v_purpose text := coalesce(nullif(btrim(p_purpose_code), ''), public._kernel_purpose_from_source(p_source));
BEGIN
  IF v_purpose = 'owner_withdraw' THEN
    RETURN public._kernel_post_owner_withdraw(
      p_tenant_id,
      p_paid_on,
      p_amount,
      p_cashbook_point_id,
      p_note,
      p_reference,
      p_idempotency_key
    );
  END IF;

  IF coalesce(p_source_type, '') = 'commission' OR p_source = 'commission' THEN
    v_pay := public._kernel_post_commission_payout(
      p_tenant_id,
      p_profile_id,
      p_paid_on,
      p_amount,
      p_note,
      p_reference,
      p_payout_method,
      p_cashbook_point_id,
      p_cashbook_point_pot_id,
      p_source_id,
      p_idempotency_key
    );
  ELSE
    IF p_cashbook_point_id IS NULL THEN
      RAISE EXCEPTION 'cashbook_point_id required for pay out';
    END IF;

    v_pay := public.post_ap_payout_with_allocations(
      p_tenant_id,
      p_profile_id,
      p_paid_on,
      p_cashbook_point_id,
      p_note,
      p_reference,
      p_instruments,
      p_allocations,
      p_settlement_currency_code,
      p_foreign_amount,
      p_exchange_rate,
      null,
      null,
      null,
      p_idempotency_key
    );
  END IF;

  IF EXISTS (SELECT 1 FROM public.pays p WHERE p.id = v_pay.id) THEN
    UPDATE public.pays
    SET
      purpose_code = coalesce(v_purpose, purpose_code),
      source_type = coalesce(p_source_type, source_type),
      source_id = coalesce(p_source_id, source_id),
      counterparty_name = coalesce(p_counterparty_name, counterparty_name)
    WHERE id = v_pay.id;

    SELECT * INTO v_pay FROM public.pays WHERE id = v_pay.id;
  END IF;
  RETURN v_pay;
END;
$$;
